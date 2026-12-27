import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class ReviewNotesLibraryModel: ObservableObject {
    public let replay: ReviewReplayModel
    @Published public var query = ReviewNotesQuery()
    @Published public var selection = Set<ReviewAnnotationLocation>()
    @Published public var importPolicy: ReviewNotesImportPolicy = .keepExisting {
        didSet {
            if oldValue != importPolicy, importPreview != nil {
                refreshImportPreview()
            }
        }
    }
    @Published public private(set) var importPreview: ReviewNotesImportPreview?
    @Published public private(set) var importName = ""
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?

    public init(replay: ReviewReplayModel) {
        self.replay = replay
    }

    public var results: [ReviewNotesLibraryEntry] {
        replay.saved.searchNotesLibrary(query, at: replay.now)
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
        selection.removeAll()
    }

    public func toggleSelection(_ id: ReviewAnnotationLocation) {
        if selection.contains(id) {
            selection.remove(id)
        } else {
            selection.insert(id)
        }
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
