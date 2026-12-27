import Combine
import Foundation
import AudioPlayerCore

public struct ChapterTimelineImportPreview: Equatable {
    public var trackID: UUID
    public var format: ChapterTimelineFormat
    public var imported: [Chapter]
    public var result: [Chapter]
    public var before: [Chapter]
}

@MainActor
public final class ChapterTimelineEditorModel: ObservableObject {
    @Published public private(set) var state = ChapterTimelineEditorState()
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var importPreview: ChapterTimelineImportPreview?
    @Published public var selection = Set<UUID>()
    @Published public private(set) var revision = 0

    private var store: StudyFileStore<ChapterTimelineEditorState>?
    private weak var player: PlayerViewModel?
    private var undoHistory: [UUID: [[Chapter]]] = [:]
    private var redoHistory: [UUID: [[Chapter]]] = [:]
    private var unsavedDrafts: [UUID: ChapterTimelineDraft] = [:]

    public init() {}

    public func attach(_ store: StudyFileStore<ChapterTimelineEditorState>) {
        self.store = store
        reload()
    }

    public func connect(player: PlayerViewModel) {
        self.player = player
        publishOverrides()
    }

    public func reload() {
        guard let store else { return }
        do {
            state = try store.load() ?? ChapterTimelineEditorState()
            loadFailed = false
            errorText = nil
            undoHistory = [:]
            redoHistory = [:]
            unsavedDrafts = [:]
            importPreview = nil
            selection = []
            publishOverrides()
        } catch {
            loadFailed = true
            errorText = "Could not read saved chapter timelines: \(error.localizedDescription)"
        }
    }

    public var tracks: [AudioTrack] {
        guard let player else { return [] }
        let hidden = Set(player.hiddenTracks.map { $0.trackID })
        return player.batchTranscriptChapterTracks.filter { !hidden.contains($0.id) }
    }

    public var trackID: UUID? { state.selectedTrackID }

    public var track: AudioTrack? {
        guard let trackID else { return nil }
        return player?.batchTranscriptChapterTrack(trackID)
    }

    public var duration: TimeInterval {
        guard let player, let track else { return 0 }
        if track.duration > 0 { return track.duration }
        if player.currentTrack?.id == track.id { return player.controller.duration }
        return 0
    }

    public var chapters: [Chapter] {
        guard let trackID else { return [] }
        if let unsaved = unsavedDrafts[trackID] { return unsaved.chapters }
        if let draft = state.record(for: trackID).draft { return draft.chapters }
        return currentChapters(for: trackID)
    }

    public var hasDraft: Bool {
        guard let trackID else { return false }
        return unsavedDrafts[trackID] != nil || state.record(for: trackID).draft != nil
    }

    var hasAnyUnsavedBackupDraft: Bool { !unsavedDrafts.isEmpty }

    public var hasUnsavedDraft: Bool {
        guard let trackID else { return false }
        return unsavedDrafts[trackID] != nil
    }

    public var isCustomized: Bool {
        guard let trackID else { return false }
        return state.record(for: trackID).applied != nil
    }

    public var versions: [ChapterTimelineVersion] {
        guard let trackID else { return [] }
        return state.record(for: trackID).versions.reversed()
    }

    public var issues: [ChapterTimelineIssue] {
        guard let trackID else { return [] }
        return ChapterTimelineEditor.issues(chapters, trackID: trackID, duration: duration)
    }

    public var hasConflict: Bool {
        guard let trackID else { return false }
        guard let draft = unsavedDrafts[trackID] ?? state.record(for: trackID).draft else { return false }
        return draft.baseline != currentChapters(for: trackID)
    }

    public var canUndo: Bool {
        guard let trackID else { return false }
        return !(undoHistory[trackID] ?? []).isEmpty
    }

    public var canRedo: Bool {
        guard let trackID else { return false }
        return !(redoHistory[trackID] ?? []).isEmpty
    }

    public func currentChapters(for id: UUID) -> [Chapter] {
        player?.batchTranscriptChapters(for: id) ?? []
    }

    @discardableResult
    public func selectTrack(_ id: UUID) -> Bool {
        guard let player, player.batchTranscriptChapterTrack(id) != nil else {
            errorText = "This episode is no longer in the library or queue"
            return false
        }
        if state.selectedTrackID == id { return true }
        var next = state
        next.selectedTrackID = id
        guard commit(next) else { return false }
        selection = []
        importPreview = nil
        return true
    }

    @discardableResult
    public func add(title: String, at time: TimeInterval) -> Bool {
        edit { chapters, id, duration in
            let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
            return try ChapterTimelineEditor.adding(
                to: chapters, trackID: id,
                title: name.isEmpty ? "Chapter \(chapters.count + 1)" : name,
                at: time, duration: duration
            )
        }
    }

    @discardableResult
    public func update(_ chapterID: UUID, title: String, time: TimeInterval) -> Bool {
        edit { chapters, id, duration in
            try ChapterTimelineEditor.updating(chapters, id: chapterID, title: title, time: time, trackID: id, duration: duration)
        }
    }

    @discardableResult
    public func split(_ chapterID: UUID, at time: TimeInterval, title: String = "") -> Bool {
        edit { chapters, id, duration in
            try ChapterTimelineEditor.splitting(chapters, id: chapterID, at: time, title: title, trackID: id, duration: duration)
        }
    }

    @discardableResult
    public func mergeSelection(title: String? = nil) -> Bool {
        let ids = selection
        let first = ChapterTimelineEditor.ordered(chapters).first { ids.contains($0.id) }?.id
        let changed = edit { chapters, _, _ in
            try ChapterTimelineEditor.merging(chapters, ids: ids, title: title)
        }
        if changed, let first { selection = [first] }
        return changed
    }

    @discardableResult
    public func deleteSelection() -> Bool {
        let ids = selection
        guard !ids.isEmpty else {
            errorText = "Select chapters to delete"
            return false
        }
        return edit { chapters, _, _ in chapters.filter { !ids.contains($0.id) } }
    }

    @discardableResult
    public func shift(by offset: TimeInterval) -> Bool {
        let ids = selection
        return edit { chapters, id, duration in
            try ChapterTimelineEditor.shifting(chapters, ids: ids, by: offset, trackID: id, duration: duration)
        }
    }

    @discardableResult
    public func divide(every interval: TimeInterval, prefix: String) -> Bool {
        edit { _, id, duration in
            try ChapterTimelineEditor.dividing(trackID: id, duration: duration, every: interval, prefix: prefix)
        }
    }

    @discardableResult
    public func replaceTitles(find: String, replacement: String) -> Bool {
        let ids = selection
        return edit { chapters, _, _ in
            try ChapterTimelineEditor.replacingTitles(chapters, ids: ids, find: find, replacement: replacement)
        }
    }

    @discardableResult
    public func numberTitles() -> Bool {
        let ids = selection
        return edit { chapters, _, _ in
            try ChapterTimelineEditor.ordered(chapters).enumerated().map { index, chapter in
                guard ids.isEmpty || ids.contains(chapter.id) else { return chapter }
                let prefix = "\(index + 1). "
                guard prefix.count + chapter.title.count <= 200 else {
                    throw ChapterPlaylistError.invalid("Numbering would make \(chapter.title) too long")
                }
                return Chapter(id: chapter.id, trackID: chapter.trackID, title: prefix + chapter.title, startTime: chapter.startTime)
            }
        }
    }

    @discardableResult
    public func repair() -> Bool {
        edit { chapters, id, duration in
            try ChapterTimelineEditor.repairing(chapters, trackID: id, duration: duration)
        }
    }

    @discardableResult
    public func clear() -> Bool {
        edit { _, _, _ in [] }
    }

    @discardableResult
    public func previewImport(_ text: String, format: ChapterTimelineFormat?, mode: ChapterTimelineImportMode) -> Bool {
        importPreview = nil
        do {
            guard !loadFailed else {
                throw ChapterPlaylistError.invalid("Recover saved chapter timelines before importing")
            }
            guard let trackID, track != nil else {
                throw ChapterPlaylistError.invalid("Choose an episode first")
            }
            let chosen = format ?? ChapterTimelineEditor.detectFormat(text)
            let imported = try ChapterTimelineEditor.parse(text, format: chosen, trackID: trackID)
            let before = chapters
            let result = try ChapterTimelineEditor.importing(imported, into: before, mode: mode, trackID: trackID, duration: duration)
            importPreview = ChapterTimelineImportPreview(trackID: trackID, format: chosen, imported: imported, result: result, before: before)
            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    public func readImportFile(_ url: URL) -> String? {
        do {
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard size <= 2_000_000 else {
                throw ChapterPlaylistError.invalid("The chapter file is larger than 2 MB")
            }
            let data = try Data(contentsOf: url)
            guard data.count <= 2_000_000 else {
                throw ChapterPlaylistError.invalid("The chapter file is larger than 2 MB")
            }
            if let text = String(data: data, encoding: .utf8) {
                errorText = nil
                return text
            }
            if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]),
               let text = String(data: data, encoding: .utf16) {
                errorText = nil
                return text
            }
            throw ChapterPlaylistError.invalid("Save the chapter file as UTF-8 text and try again")
        } catch {
            errorText = "Could not open chapters: \(error.localizedDescription)"
            return nil
        }
    }

    @discardableResult
    public func acceptImport() -> Bool {
        guard let preview = importPreview else {
            errorText = "Preview the imported chapters first"
            return false
        }
        guard preview.trackID == trackID, preview.before == chapters else {
            importPreview = nil
            errorText = "The chapters changed after the preview. Preview the import again"
            return false
        }
        let changed = edit { _, id, duration in
            try ChapterTimelineEditor.validate(preview.result, trackID: id, duration: duration)
            return preview.result
        }
        if changed || preview.result == chapters {
            importPreview = nil
            statusText = "Imported \(preview.imported.count) chapters into the draft"
            return true
        }
        return false
    }

    public func cancelImport() {
        importPreview = nil
    }

    @discardableResult
    public func undo() -> Bool {
        guard let trackID, let previous = undoHistory[trackID]?.last else { return false }
        let current = chapters
        guard storeDraft(previous, trackID: trackID) else { return false }
        undoHistory[trackID]?.removeLast()
        redoHistory[trackID, default: []].append(current)
        return true
    }

    @discardableResult
    public func redo() -> Bool {
        guard let trackID, let following = redoHistory[trackID]?.last else { return false }
        let current = chapters
        guard storeDraft(following, trackID: trackID) else { return false }
        redoHistory[trackID]?.removeLast()
        undoHistory[trackID, default: []].append(current)
        return true
    }

    @discardableResult
    public func retrySavingDraft() -> Bool {
        guard let trackID, let unsaved = unsavedDrafts[trackID] else { return false }
        return storeDraft(unsaved.chapters, trackID: trackID)
    }

    @discardableResult
    public func discardDraft() -> Bool {
        guard let trackID else { return false }
        var next = state
        var record = next.record(for: trackID)
        record.draft = nil
        next.set(record)
        guard commit(next) else { return false }
        unsavedDrafts[trackID] = nil
        clearHistory(trackID)
        statusText = "Discarded the chapter draft"
        return true
    }

    @discardableResult
    public func apply(overwriteConflict: Bool = false) -> Bool {
        guard let trackID, track != nil else {
            errorText = "Choose an episode first"
            return false
        }
        guard hasDraft else {
            statusText = "There are no chapter changes to apply"
            return true
        }
        do {
            let value = ChapterTimelineEditor.ordered(chapters)
            try ChapterTimelineEditor.validate(value, trackID: trackID, duration: duration)
            if hasConflict && !overwriteConflict {
                throw ChapterPlaylistError.invalid("The episode's chapters changed while you were editing. Discard this draft or apply it over the current chapters")
            }
            var next = state
            var record = next.record(for: trackID)
            let current = currentChapters(for: trackID)
            record.versions.append(ChapterTimelineVersion(chapters: current))
            if record.versions.count > 20 {
                record.versions.removeFirst(record.versions.count - 20)
            }
            record.applied = value
            record.draft = nil
            next.set(record)
            guard commit(next) else { return false }
            unsavedDrafts[trackID] = nil
            clearHistory(trackID)
            publishOverrides()
            statusText = "Applied \(value.count) chapters to the episode"
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func restoreVersion(_ versionID: UUID) -> Bool {
        guard let version = versions.first(where: { $0.id == versionID }) else { return false }
        return edit { _, _, _ in version.chapters }
    }

    @discardableResult
    public func restoreOriginal() -> Bool {
        guard let player, let trackID else { return false }
        var next = state
        var record = next.record(for: trackID)
        guard record.applied != nil else {
            errorText = "This episode already uses its original chapters"
            return false
        }
        record.versions.append(ChapterTimelineVersion(chapters: currentChapters(for: trackID)))
        if record.versions.count > 20 {
            record.versions.removeFirst(record.versions.count - 20)
        }
        record.applied = nil
        record.draft = nil
        next.set(record)
        guard commit(next) else { return false }
        unsavedDrafts[trackID] = nil
        clearHistory(trackID)
        publishOverrides()
        player.refresh()
        statusText = "Restored the original chapters"
        return true
    }

    public func setExportFormat(_ format: ChapterTimelineFormat) {
        var next = state
        next.exportFormat = format
        _ = commit(next)
    }

    public func exportedText(format: ChapterTimelineFormat? = nil) -> String? {
        do {
            guard let trackID, track != nil else {
                throw ChapterPlaylistError.invalid("Choose an episode first")
            }
            let text = try ChapterTimelineEditor.export(chapters, format: format ?? state.exportFormat, trackID: trackID, duration: duration)
            if !loadFailed { errorText = nil }
            return text
        } catch {
            errorText = error.localizedDescription
            return nil
        }
    }

    @discardableResult
    public func export(to url: URL, format: ChapterTimelineFormat? = nil) -> Bool {
        guard let text = exportedText(format: format) else { return false }
        do {
            let target = url.standardizedFileURL.resolvingSymlinksInPath()
            if let player, player.batchTranscriptChapterTracks.contains(where: {
                $0.url.standardizedFileURL.resolvingSymlinksInPath() == target
            }) {
                throw ChapterPlaylistError.invalid("Choose a different file so the audio is not overwritten")
            }
            if let store {
                let saved = store.fileURL.standardizedFileURL.resolvingSymlinksInPath()
                let backup = store.backupURL.standardizedFileURL.resolvingSymlinksInPath()
                guard target != saved, target != backup else {
                    throw ChapterPlaylistError.invalid("Choose a different file from the saved chapter timelines")
                }
            }
            try Data(text.utf8).write(to: url, options: .atomic)
            errorText = nil
            statusText = "Exported chapters to \(url.lastPathComponent)"
            return true
        } catch {
            errorText = "Could not export chapters: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func play(_ chapterID: UUID) -> Bool {
        guard let player, let track, let chapter = chapters.first(where: { $0.id == chapterID }) else {
            errorText = "Choose a chapter to play"
            return false
        }
        do {
            let end = ChapterTimelineEditor.end(of: chapterID, in: chapters, duration: duration)
            guard end - chapter.startTime >= ChapterPlaylistEntry.minimumLength else {
                throw ChapterPlaylistError.invalid("This chapter is too short to play")
            }
            if track.url.isFileURL && !FileManager.default.fileExists(atPath: track.url.path) {
                throw ChapterPlaylistError.invalid("The audio file is missing")
            }
            let playlists = player.chapterPlaylists
            guard !playlists.loadFailed else {
                throw ChapterPlaylistError.invalid("Recover the saved chapter playlists before playing")
            }
            let before = playlists.saved
            var next = before
            let name = "Chapter Timeline Preview"
            let existingPreview = previewPlaylistID ?? state.previewPlaylistID
            var playlist = next.playlists.first(where: { $0.id == existingPreview }) ?? ChapterPlaylist(name: playlists.uniqueName(name))
            playlist.entries = [ChapterPlaylistEntry(
                trackID: track.id, chapterID: chapter.id, title: chapter.title,
                episodeTitle: player.displayTitle(for: track), startTime: chapter.startTime, endTime: end
            )]
            playlist.checkpoint = nil
            if let index = next.playlists.firstIndex(where: { $0.id == playlist.id }) {
                next.playlists[index] = playlist
            } else {
                next.playlists.append(playlist)
            }
            if playlists.isActive && playlists.activePlaylistID == playlist.id {
                playlists.stop()
            }
            guard playlists.commit(next, recordUndo: false) else {
                throw ChapterPlaylistError.invalid(playlists.errorText ?? "Could not prepare chapter playback")
            }
            player.chapterPlaylists.pendingAlerts.quickChoices.stopPreview(resume: false)
            guard playlists.start(player: player, playlistID: playlist.id) else {
                let message = playlists.errorText ?? "Could not play this chapter"
                var restored = playlists.saved
                restored.playlists.removeAll { $0.id == playlist.id }
                if let old = before.playlists.first(where: { $0.id == playlist.id }) {
                    restored.playlists.append(old)
                }
                restored.selectedID = before.selectedID
                _ = playlists.commit(restored, recordUndo: false)
                throw ChapterPlaylistError.invalid(message)
            }
            previewPlaylistID = playlist.id
            if state.previewPlaylistID != playlist.id {
                var saved = state
                saved.previewPlaylistID = playlist.id
                _ = commit(saved)
                if let errorText {
                    statusText = errorText
                    return true
                }
            }
            errorText = nil
            statusText = "Playing \(chapter.title)"
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    private var previewPlaylistID: UUID?

    @discardableResult
    public func recoverUnreadableData() -> Bool {
        guard loadFailed, let store else { return false }
        do {
            let empty = ChapterTimelineEditorState()
            try store.save(empty)
            state = empty
            loadFailed = false
            errorText = nil
            unsavedDrafts = [:]
            undoHistory = [:]
            redoHistory = [:]
            importPreview = nil
            selection = []
            publishOverrides()
            statusText = "Chapter timelines were reset and the unreadable file was backed up"
            return true
        } catch {
            errorText = "Could not recover chapter timelines: \(error.localizedDescription)"
            return false
        }
    }

    public func dismissError() {
        if !loadFailed { errorText = nil }
    }

    func report(_ error: Error) {
        errorText = error.localizedDescription
    }

    private func edit(_ operation: ([Chapter], UUID, TimeInterval) throws -> [Chapter]) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved chapter timelines before making changes"
            return false
        }
        guard let trackID, track != nil else {
            errorText = "Choose an episode first"
            return false
        }
        do {
            let before = chapters
            let after = ChapterTimelineEditor.ordered(try operation(before, trackID, duration))
            guard before != after else {
                errorText = nil
                return false
            }
            guard storeDraft(after, trackID: trackID, retainOnFailure: true) else { return false }
            undoHistory[trackID, default: []].append(before)
            if (undoHistory[trackID]?.count ?? 0) > 100 {
                undoHistory[trackID]?.removeFirst()
            }
            redoHistory[trackID] = []
            statusText = unsavedDrafts[trackID] == nil ? "Draft saved. Apply it to use these chapters in the player" : "Draft changes have not been saved"
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    private func storeDraft(_ value: [Chapter], trackID: UUID, retainOnFailure: Bool = false) -> Bool {
        var next = state
        var record = next.record(for: trackID)
        let current = currentChapters(for: trackID)
        let baseline = unsavedDrafts[trackID]?.baseline ?? record.draft?.baseline ?? current
        let draft = ChapterTimelineDraft(chapters: value, baseline: baseline)
        record.draft = value == baseline ? nil : draft
        next.set(record)
        if !commit(next) {
            if retainOnFailure {
                unsavedDrafts[trackID] = draft
                errorText = (errorText ?? "Could not save the chapter draft") + ". The changes are kept until you retry saving"
                updateSelection()
                revision += 1
                return true
            }
            return false
        }
        unsavedDrafts[trackID] = nil
        updateSelection()
        revision += 1
        return true
    }

    private func updateSelection() {
        selection.formIntersection(Set(chapters.map { $0.id }))
    }

    private func clearHistory(_ trackID: UUID) {
        undoHistory[trackID] = nil
        redoHistory[trackID] = nil
        importPreview = nil
        updateSelection()
        revision += 1
    }

    private func publishOverrides() {
        guard let player else { return }
        var overrides: [UUID: [Chapter]] = [:]
        for record in state.records {
            if let applied = record.applied {
                overrides[record.trackID] = applied
            }
        }
        if player.chapterTimelineOverrides != overrides {
            player.chapterTimelineOverrides = overrides
            player.chapterPlaylists.timelineDidChange()
        }
    }

    private func commit(_ next: ChapterTimelineEditorState) -> Bool {
        guard !loadFailed else {
            errorText = "Recover saved chapter timelines before making changes"
            return false
        }
        do {
            try next.validate()
            if next != state {
                try store?.save(next)
                state = next
            }
            errorText = nil
            return true
        } catch {
            errorText = "Could not save chapter timelines: \(error.localizedDescription)"
            return false
        }
    }
}

extension ChapterTimelineEditorModel {
    func updateApplied(_ chapters: [Chapter], trackID: UUID) -> Bool {
        guard let player else { return false }
        do {
            let track = player.batchTranscriptChapterTrack(trackID)
            var duration = track?.duration ?? 0
            if duration <= 0, player.currentTrack?.id == trackID {
                duration = player.controller.duration
            }
            let value = ChapterTimelineEditor.ordered(chapters)
            try ChapterTimelineEditor.validate(value, trackID: trackID, duration: duration)
            var next = state
            var record = next.record(for: trackID)
            record.versions.append(ChapterTimelineVersion(chapters: currentChapters(for: trackID)))
            if record.versions.count > 20 {
                record.versions.removeFirst(record.versions.count - 20)
            }
            record.applied = value
            next.set(record)
            guard commit(next) else { return false }
            publishOverrides()
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }
}
