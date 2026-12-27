import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class ReviewNotesLibraryModel: ObservableObject {
    public let replay: ReviewReplayModel
    @Published public var query = ReviewNotesQuery()
    @Published public internal(set) var activeSmartCollectionID: UUID?
    @Published public var smartCollectionSortOrder: ReviewSmartCollectionSortOrder = .manual
    @Published public var smartCollectionSearchText = ""
    @Published public var showingNewOnlyForSmartCollection = false
    private var smartCollectionSubscription: AnyCancellable?
    @Published public var selection = Set<ReviewAnnotationLocation>()
    public var selectionAnchor: ReviewAnnotationLocation?
    @Published public var importPolicy: ReviewNotesImportPolicy = .keepExisting {
        didSet {
            if oldValue != importPolicy, importPreview != nil {
                refreshImportPreview()
            }
        }
    }
    @Published public private(set) var importPreview: ReviewNotesImportPreview?
    @Published public private(set) var importName = ""
    @Published public internal(set) var smartCollectionsImportPreview: ReviewSmartCollectionImportPreview?
    @Published public internal(set) var smartCollectionsImportName = ""
    var smartCollectionsImportSource: URL?
    @Published public var smartCollectionsImportMode: ReviewSmartCollectionImportMode = .keepExisting
    @Published public internal(set) var smartCollectionsBackupError: String?
    @Published public internal(set) var smartCollectionsBackupStatus: String?
    @Published public internal(set) var savedSmartCollectionsRepairPreview: ReviewSavedSmartCollectionsRepairPreview?
    @Published public internal(set) var savedSmartCollectionsRepairError: String?
    @Published public internal(set) var savedSmartCollectionsRepairStatus: String?
    @Published var savedSmartCollectionsRepairHistory: ReviewSavedSmartCollectionsRepairHistory?
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?

    public init(replay: ReviewReplayModel) {
        self.replay = replay
        var previous = replay.saved
        smartCollectionSubscription = replay.$saved.dropFirst().sink { [weak self] current in
            let before = previous
            previous = current
            guard before.smartCollections != current.smartCollections else { return }
            self?.synchronizeActiveSmartCollection(before: before, after: current)
        }
    }

    private func synchronizeActiveSmartCollection(before: ReviewReplayState, after: ReviewReplayState) {
        guard let id = activeSmartCollectionID else { return }
        guard let updated = after.smartCollection(id) else {
            activeSmartCollectionID = nil
            showingNewOnlyForSmartCollection = false
            return
        }
        guard let old = before.smartCollection(id), old.query != updated.query else { return }
        if old.matches(query) {
            query = updated.query
            pruneSelection()
        }
    }

    public var results: [ReviewNotesLibraryEntry] {
        if showingNewOnlyForSmartCollection,
           let id = activeSmartCollectionID,
           !activeSmartCollectionHasChanges,
           let diff = replay.saved.smartCollectionDiff(id, at: replay.now) {
            return diff.added
        }
        return replay.saved.searchNotesLibrary(query, at: replay.now)
    }

    public var selectedResults: [ReviewNotesLibraryEntry] {
        results.filter { selection.contains($0.id) }
    }

    public var actionEntries: [ReviewNotesLibraryEntry] {
        let selected = selectedResults
        return selected.isEmpty ? results : selected
    }

    public var canChange: Bool {
        replay.canEdit && replay.annotationDraft == nil
    }

    public func resetFilters() {
        let sort = query.sort
        query = ReviewNotesQuery()
        query.sort = sort
        activeSmartCollectionID = nil
        showingNewOnlyForSmartCollection = false
        selection.removeAll()
    }

    func reportSmartCollectionError(_ message: String) {
        errorText = message
    }

    func reportSmartCollection(_ message: String) {
        errorText = nil
        statusText = message
    }

    public func toggleSelection(_ id: ReviewAnnotationLocation) {
        if selection.contains(id) {
            selection.remove(id)
        } else {
            selection.insert(id)
        }
        selectionAnchor = id
    }

    fileprivate func reportTagError(_ message: String) {
        errorText = message
    }

    fileprivate func reportTagStatus(_ message: String) {
        errorText = nil
        statusText = message
    }

    fileprivate func reportTagSuccess(_ changed: Int) {
        reportTagStatus(changed == 0
            ? "No clip tags needed to change"
            : "Changed tags on \(changed) \(changed == 1 ? "clip" : "clips"). Use Undo to restore the previous tags.")
    }

    public func selectAllResults() {
        selection = Set(results.map(\.id))
    }

    public func clearSelection() {
        selection.removeAll()
    }

    public func dismissError() {
        errorText = nil
    }

    @discardableResult
    public func edit(_ entry: ReviewNotesLibraryEntry) -> Bool {
        guard let current = replay.saved.notesLibraryEntries().first(where: { $0.id == entry.id && $0.key == entry.key }) else {
            errorText = "This clip is no longer in its review playlist"
            return false
        }
        if replay.annotationDraft != nil {
            errorText = "Save or cancel the notes and memory cue you are editing first"
            return false
        }
        let success = replay.beginAnnotation(current.recallItem)
        errorText = success ? nil : replay.errorText
        return success
    }

    @discardableResult
    public func togglePlayback(_ entry: ReviewNotesLibraryEntry) -> Bool {
        let success = replay.toggleNotesLibraryPlayback(entry)
        errorText = success ? nil : replay.errorText
        return success
    }

    @discardableResult
    public func export(to url: URL, format: ReviewNotesFormat) -> Bool {
        do {
            guard !replay.loadFailed else {
                throw ReviewReplayError.invalid("Recover the saved review playlists before exporting")
            }
            guard replay.annotationDraft == nil, replay.draft == nil else {
                throw ReviewReplayError.invalid("Save or cancel your current edits before exporting")
            }
            guard url.isFileURL, url.pathExtension.lowercased() == format.fileExtension else {
                throw ReviewReplayError.invalid("Save this export as a .\(format.fileExtension) file")
            }
            guard !replay.notesLibraryExportIsProtected(url) else {
                throw ReviewReplayError.invalid("Choose another file to avoid overwriting audio or saved review data")
            }
            let entries = actionEntries
            guard !entries.isEmpty else {
                throw ReviewReplayError.invalid("There are no clips to export")
            }
            let data = try ReviewNotesArchive(entries: entries).data(format: format)
            try data.write(to: url, options: .atomic)
            errorText = nil
            statusText = "Exported \(entries.count) \(entries.count == 1 ? "clip" : "clips") to \(url.lastPathComponent)"
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func loadImport(from url: URL) -> Bool {
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped { url.stopAccessingSecurityScopedResource() }
        }
        do {
            guard !replay.loadFailed else {
                throw ReviewReplayError.invalid("Recover the saved review playlists before importing")
            }
            guard url.isFileURL else {
                throw ReviewReplayError.invalid("Choose a local JSON or Markdown file")
            }
            let format: ReviewNotesFormat
            switch url.pathExtension.lowercased() {
            case "json": format = .json
            case "md", "markdown": format = .markdown
            default:
                throw ReviewReplayError.invalid("Choose a JSON or Markdown file exported from the Review Notes Library")
            }
            let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
            guard values.isRegularFile == true else {
                throw ReviewReplayError.invalid("Choose a regular review notes file")
            }
            guard (values.fileSize ?? 0) <= ReviewNotesArchive.maximumBytes else {
                throw ReviewReplayError.invalid("Choose a review notes file smaller than 20 MB")
            }
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            let data = try handle.read(upToCount: ReviewNotesArchive.maximumBytes + 1) ?? Data()
            let archive = try ReviewNotesArchive.decode(data, format: format)
            let preview = try replay.saved.previewNotesImport(archive, policy: importPolicy)
            importPreview = preview
            importName = url.lastPathComponent
            errorText = nil
            statusText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func refreshImportPreview() -> Bool {
        guard let previous = importPreview else { return false }
        do {
            importPreview = try replay.saved.previewNotesImport(previous.archive, policy: importPolicy)
            errorText = nil
            return true
        } catch {
            importPreview = ReviewNotesImportPreview.unavailable(from: previous, policy: importPolicy)
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func applyImport() -> Bool {
        guard let preview = importPreview else { return false }
        guard !preview.changes.isEmpty else {
            errorText = "There are no imported changes to apply"
            return false
        }
        let date = replay.now
        var result = ReviewNotesImportResult(changedClips: 0)
        let success = replay.changeNotesLibrary("Imported review notes and memory cues") { state in
            result = try state.applyNotesImport(preview, at: date)
        }
        if success {
            importPreview = nil
            importName = ""
            errorText = nil
            statusText = "Imported notes or memory cues for \(result.changedClips) \(result.changedClips == 1 ? "clip" : "clips"). Use Undo to restore the previous notes."
        } else {
            errorText = replay.errorText
        }
        return success
    }

    public func cancelImport() {
        importPreview = nil
        importName = ""
        errorText = nil
    }

    @discardableResult
    public func createPlaylist(title: String) -> UUID? {
        let locations = Set(actionEntries.map(\.id))
        let date = replay.now
        var created: UUID?
        let success = replay.changeNotesLibrary("Created a review playlist from notes") { state in
            created = try state.createNotesPlaylist(title: title, locations: locations, at: date)
        }
        if success {
            errorText = nil
            selection.removeAll()
            statusText = "Created review playlist \"\(title.trimmingCharacters(in: .whitespacesAndNewlines))\""
            return created
        }
        errorText = replay.errorText
        return nil
    }
}

public extension ReviewNotesLibraryModel {
    var tagSummaries: [ReviewTagSummary] {
        replay.saved.reviewTagSummaries()
    }

    var selectedTags: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for entry in selectedResults {
            for tag in entry.clip.clipTags where seen.insert(tag).inserted {
                result.append(tag)
            }
        }
        return result.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func toggleTagFilter(_ input: String) {
        guard let tag = try? ReviewClipTags.normalize(input) else { return }
        var next = query
        next.untaggedOnly = false
        if next.tags.contains(tag) {
            next.tags.removeAll { $0 == tag }
        } else {
            next.tags.append(tag)
        }
        query = next
        pruneSelection()
    }

    func toggleUntaggedFilter() {
        var next = query
        next.untaggedOnly.toggle()
        next.tags = []
        next.removedTags = []
        query = next
        pruneSelection()
    }

    func clearTagFilters() {
        var next = query
        next.tags = []
        next.untaggedOnly = false
        next.removedTags = []
        query = next
        pruneSelection()
    }

    func pruneSelection() {
        let visible = Set(results.map(\.id))
        let remaining = selection.intersection(visible)
        if remaining != selection { selection = remaining }
    }

    func invertSelection() {
        let visible = Set(results.map(\.id))
        selection = visible.subtracting(selection)
    }

    func selectTaggedResults() {
        selection = Set(results.filter { !$0.clip.clipTags.isEmpty }.map(\.id))
    }

    func selectRange(to id: ReviewAnnotationLocation) {
        let visible = results.map(\.id)
        guard let end = visible.firstIndex(of: id) else { return }
        guard let anchor = selectionAnchor, let start = visible.firstIndex(of: anchor) else {
            selection.insert(id)
            selectionAnchor = id
            return
        }
        for index in min(start, end)...max(start, end) {
            selection.insert(visible[index])
        }
    }

    @discardableResult
    func changeSelectedTags(_ edit: ReviewTagEdit) -> Bool {
        let locations = Set(selectedResults.map(\.id))
        guard !locations.isEmpty else {
            reportTagError("Select at least one clip to change its tags")
            return false
        }
        return changeTags(edit, at: locations)
    }

    @discardableResult
    func changeTags(_ edit: ReviewTagEdit, at locations: Set<ReviewAnnotationLocation>) -> Bool {
        var changed = 0
        let success = performTagChange("Changed clip tags") { state in
            changed = try state.editClipTags(edit, at: locations)
        }
        if success { reportTagSuccess(changed) }
        return success
    }

    @discardableResult
    func addTags(_ input: String, to location: ReviewAnnotationLocation? = nil) -> Bool {
        do {
            let tags = try ReviewClipTags.parse(input)
            if let location {
                return changeTags(.add(tags), at: [location])
            }
            return changeSelectedTags(.add(tags))
        } catch {
            reportTagError(error.localizedDescription)
            return false
        }
    }

    @discardableResult
    func replaceTags(_ input: String, for location: ReviewAnnotationLocation) -> Bool {
        do {
            let tags = input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? [] : try ReviewClipTags.parse(input)
            return changeTags(.replace(tags), at: [location])
        } catch {
            reportTagError(error.localizedDescription)
            return false
        }
    }

    @discardableResult
    func renameTag(_ old: String, to new: String) -> Bool {
        var changed = 0
        let success = performTagChange("Renamed clip tag") { state in
            changed = try state.renameClipTag(old, to: new)
        }
        if success {
            if let source = try? ReviewClipTags.normalize(old),
               let destination = try? ReviewClipTags.normalize(new) {
                var updated: [String] = []
                for tag in query.tags {
                    let value = tag == source ? destination : tag
                    if !updated.contains(value) { updated.append(value) }
                }
                query.tags = updated
                pruneSelection()
            }
            reportTagSuccess(changed)
        }
        return success
    }

    @discardableResult
    func deleteTag(_ tag: String) -> Bool {
        var changed = 0
        let success = performTagChange("Removed clip tag from all clips") { state in
            changed = try state.deleteClipTag(tag)
        }
        if success {
            let normalized = (try? ReviewClipTags.normalize(tag)) ?? tag
            query.tags.removeAll { $0 == normalized }
            pruneSelection()
            reportTagSuccess(changed)
        }
        return success
    }

    @discardableResult
    func normalizeTags() -> Bool {
        var changed = 0
        let success = performTagChange("Normalized clip tags") { state in
            changed = try state.normalizeAllClipTags()
        }
        if success { reportTagSuccess(changed) }
        return success
    }

    @discardableResult
    func createPlaylist(fromTag input: String, play: Bool = false) -> UUID? {
        do {
            let tag = try ReviewClipTags.normalize(input)
            let entries = replay.saved.notesLibraryEntries().filter { $0.clip.clipTags.contains(tag) }
            guard !entries.isEmpty else {
                throw ReviewReplayError.invalid("No clips have the tag \"\(tag)\"")
            }
            return makeTaggedPlaylist(entries: entries, title: tag, play: play, skipped: 0)
        } catch {
            reportTagError(error.localizedDescription)
            return nil
        }
    }

    @discardableResult
    func createPlaylistFromSelectedTaggedClips(title: String = "", play: Bool = false) -> UUID? {
        let selected = selectedResults
        guard !selected.isEmpty else {
            reportTagError("Select at least one tagged clip")
            return nil
        }
        let tagged = selected.filter { !$0.clip.clipTags.isEmpty }
        guard !tagged.isEmpty else {
            reportTagError("Add tags to the selected clips before making a tagged playlist")
            return nil
        }
        var name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty {
            var tags: [String] = []
            for entry in tagged {
                for tag in entry.clip.clipTags where !tags.contains(tag) {
                    tags.append(tag)
                }
            }
            let preferred = query.tags.filter { tags.contains($0) }
            name = String((preferred.isEmpty ? tags : preferred).prefix(3).joined(separator: ", ").prefix(180))
        }
        return makeTaggedPlaylist(
            entries: tagged,
            title: name,
            play: play,
            skipped: selected.count - tagged.count
        )
    }

    @discardableResult
    func undoChange() -> Bool {
        guard canChange else {
            reportTagError("Save or cancel your current edits before undoing a change")
            return false
        }
        guard replay.undo() else {
            reportTagError(replay.errorText ?? "There is no change to undo")
            return false
        }
        finishHistoryChange("Undid the last change")
        return true
    }

    @discardableResult
    func redoChange() -> Bool {
        guard canChange else {
            reportTagError("Save or cancel your current edits before redoing a change")
            return false
        }
        guard replay.redo() else {
            reportTagError(replay.errorText ?? "There is no change to redo")
            return false
        }
        finishHistoryChange("Redid the last change")
        return true
    }
}

private extension ReviewNotesLibraryModel {
    func performTagChange(_ message: String, _ body: (inout ReviewReplayState) throws -> Void) -> Bool {
        guard canChange else {
            reportTagError(replay.loadFailed
                ? "Recover the saved review playlists before making changes"
                : "Save or cancel your current edits before changing tags")
            return false
        }
        let success = replay.changeNotesLibrary(message, body)
        if !success {
            reportTagError(replay.errorText ?? "Could not change the clip tags")
        } else {
            pruneSelection()
        }
        return success
    }

    func makeTaggedPlaylist(
        entries: [ReviewNotesLibraryEntry],
        title: String,
        play: Bool,
        skipped: Int
    ) -> UUID? {
        guard canChange else {
            reportTagError("Save or cancel your current edits before creating a playlist")
            return nil
        }
        if play && !entries.contains(where: { replay.isAvailable($0.clip) }) {
            reportTagError("None of these clips has audio available in your library")
            return nil
        }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        var name = trimmed
        if !trimmed.isEmpty && trimmed.count <= 200 {
            let existing = Set(replay.saved.playlists.map(\.title))
            var number = 2
            while existing.contains(name) {
                let suffix = " (\(number))"
                name = String(trimmed.prefix(200 - suffix.count)) + suffix
                number += 1
            }
        }
        let ordered = entries.map(\.id)
        let date = replay.now
        var created: UUID?
        if play { replay.pause() }
        let success = replay.changeNotesLibrary("Created a review playlist from tagged clips") { state in
            created = try state.createNotesPlaylist(
                title: name,
                locations: Set(ordered),
                at: date,
                ordered: ordered
            )
            if play, let created { state.selectedID = created }
        }
        guard success, let id = created else {
            reportTagError(replay.errorText ?? "Could not create the review playlist")
            return nil
        }
        selection.removeAll()
        selectionAnchor = nil
        pruneSelection()
        let excluded = skipped > 0
            ? " Left out \(skipped) \(skipped == 1 ? "clip" : "clips") without tags."
            : ""
        if play {
            if replay.playNotesLibraryPlaylist(id) {
                reportTagStatus("Playing review playlist \"\(name)\".\(excluded)")
            } else {
                reportTagStatus("Created review playlist \"\(name)\", but playback did not start.\(excluded)")
                reportTagError(replay.errorText ?? "Could not play this review playlist")
            }
        } else {
            reportTagStatus("Created review playlist \"\(name)\".\(excluded)")
        }
        return id
    }

    func finishHistoryChange(_ message: String) {
        pruneSelection()
        reportTagStatus(message)
        if importPreview != nil { refreshImportPreview() }
    }
}
