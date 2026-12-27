import Foundation
import AudioPlayerCore

public enum ReviewArchiveDestinationMode: String, CaseIterable, Identifiable, Sendable {
    case original = "Original Playlists"
    case existing = "Another Playlist"
    case new = "New Playlist"

    public var id: String { rawValue }
}

@MainActor
public final class ReviewClipArchiveModel: ObservableObject {
    public let replay: ReviewReplayModel
    public weak var library: ReviewNotesLibraryModel?

    @Published public var activeSelection = Set<ReviewAnnotationLocation>()
    @Published public var archiveSelection = Set<UUID>()
    @Published public var activeSearch = ""
    @Published public var archiveSearch = ""
    @Published public var folderFilter: String?
    @Published public var folder = ""
    @Published public var reason = ""
    @Published public var defaultFolder = ""
    @Published public var resetProgress = false
    @Published public var destinationMode: ReviewArchiveDestinationMode = .original
    @Published public var destinationPlaylistID: UUID?
    @Published public var newPlaylistTitle = ""
    @Published public var renameFolderText = ""
    @Published public private(set) var errorText: String?
    @Published public private(set) var statusText: String?

    public init(replay: ReviewReplayModel, library: ReviewNotesLibraryModel? = nil) {
        self.replay = replay
        self.library = library
        let archive = replay.saved.clipArchive ?? ReviewClipArchiveState()
        folder = archive.defaultFolder
        defaultFolder = archive.defaultFolder
        resetProgress = archive.resetProgressOnRestore
        activeSelection = Set(library?.selectedResults.map(\.id) ?? [])
        destinationPlaylistID = replay.saved.selectedID ?? replay.saved.playlists.first?.id
    }

    public var canModify: Bool {
        !replay.loadFailed && replay.canEdit && replay.annotationDraft == nil
    }

    public var archive: ReviewClipArchiveState {
        replay.saved.clipArchive ?? ReviewClipArchiveState()
    }

    public var activeEntries: [ReviewNotesLibraryEntry] {
        let all = replay.saved.notesLibraryEntries()
        let term = ReviewNotesText.fold(PodcastGlossaryText.clean(activeSearch))
        guard !term.isEmpty else { return all }
        return all.filter {
            ReviewNotesText.fold([$0.clip.title, $0.playlistTitle, $0.clip.source.episodeTitle].joined(separator: " ")).contains(term)
        }
    }

    public var archivedClips: [ReviewArchivedClip] {
        archive.search(archiveSearch, folder: folderFilter)
    }

    public func selectCompleted() {
        activeSelection = Set(activeEntries.filter { $0.clip.status == .completed }.map(\.id))
    }

    public func toggleActive(_ id: ReviewAnnotationLocation) {
        if activeSelection.contains(id) { activeSelection.remove(id) } else { activeSelection.insert(id) }
    }

    public func toggleArchived(_ id: UUID) {
        if archiveSelection.contains(id) { archiveSelection.remove(id) } else { archiveSelection.insert(id) }
    }

    @discardableResult
    public func archiveSelected() -> Bool {
        let locations = activeSelection
        let folder = self.folder
        let reason = self.reason
        let date = replay.now
        guard !locations.isEmpty else {
            errorText = "Select at least one clip to archive"
            return false
        }
        let success = perform("Archived review clips", structural: true) { state in
            try state.archiveReviewClips(locations, folder: folder, reason: reason, at: date)
        }
        if success {
            activeSelection.removeAll()
            library?.selection.subtract(locations)
            self.reason = ""
            statusText = "Archived \(locations.count) \(locations.count == 1 ? "clip" : "clips")"
        }
        return success
    }

    @discardableResult
    public func restoreSelected() -> Bool {
        let ids = archiveSelection
        let destination: ReviewArchiveRestoreDestination
        switch destinationMode {
        case .original:
            destination = .original
        case .existing:
            guard let id = destinationPlaylistID else {
                errorText = "Choose a destination review playlist"
                return false
            }
            destination = .playlist(id)
        case .new:
            destination = .newPlaylist(newPlaylistTitle)
        }
        let reset = resetProgress
        let date = replay.now
        var result = ReviewArchiveRestoreResult()
        let success = perform("Restored archived review clips", structural: true) { state in
            result = try state.restoreArchivedClips(ids, destination: destination, resetProgress: reset, at: date)
        }
        if success {
            archiveSelection = Set(result.skipped)
            var message = "Restored \(result.restored.count) \(result.restored.count == 1 ? "clip" : "clips")"
            if !result.skipped.isEmpty {
                message += ". \(result.skipped.count) duplicate clips remain in the archive"
            }
            statusText = message
            if destinationMode == .new { newPlaylistTitle = "" }
            clearMissingFolderFilter()
        }
        return success
    }

    @discardableResult
    public func update(_ id: UUID, folder: String, reason: String) -> Bool {
        let success = perform("Updated archived clip") { state in
            try state.updateArchivedClip(id, folder: folder, reason: reason)
        }
        if success {
            statusText = "Updated archived clip"
            clearMissingFolderFilter()
        }
        return success
    }

    @discardableResult
    public func moveSelectedToFolder() -> Bool {
        let ids = archiveSelection
        guard !ids.isEmpty else {
            errorText = "Select archived clips to move"
            return false
        }
        let target = PodcastGlossaryText.clean(folder)
        let success = perform("Moved archived review clips") { state in
            for id in ids {
                guard let item = state.clipArchive?.clips.first(where: { $0.id == id }) else {
                    throw ReviewReplayError.invalid("Some archived clips are no longer available")
                }
                try state.updateArchivedClip(id, folder: target, reason: item.reason)
            }
        }
        if success {
            statusText = target.isEmpty ? "Removed selected clips from their archive folders" : "Moved selected clips to \"\(target)\""
            clearMissingFolderFilter()
        }
        return success
    }

    @discardableResult
    public func renameFolder() -> Bool {
        guard let old = folderFilter, !old.isEmpty else {
            errorText = "Choose an archive folder to rename"
            return false
        }
        let name = PodcastGlossaryText.clean(renameFolderText)
        let success = perform("Renamed archive folder") { state in
            try state.renameArchiveFolder(old, to: name)
        }
        if success {
            folderFilter = archive.folders.first(where: { PodcastGlossaryText.key($0) == PodcastGlossaryText.key(name) })
            if PodcastGlossaryText.key(folder) == PodcastGlossaryText.key(old) {
                folder = folderFilter ?? name
            }
            defaultFolder = archive.defaultFolder
            renameFolderText = ""
            statusText = "Renamed archive folder"
        }
        return success
    }

    @discardableResult
    public func savePreferences() -> Bool {
        let folder = defaultFolder
        let reset = resetProgress
        let success = perform("Saved clip archive preferences") { state in
            try state.setClipArchivePreferences(defaultFolder: folder, resetProgressOnRestore: reset)
        }
        if success { statusText = "Saved archive preferences" }
        return success
    }

    @discardableResult
    public func deleteSelected() -> Bool {
        let ids = archiveSelection
        let success = perform("Deleted archived review clips") { state in
            try state.deleteArchivedClips(ids)
        }
        if success {
            archiveSelection.removeAll()
            statusText = "Deleted \(ids.count) archived \(ids.count == 1 ? "clip" : "clips"). Use Undo to recover them."
            clearMissingFolderFilter()
        }
        return success
    }

    public func undo() {
        guard checkEditable() else { return }
        if replay.undo() {
            synchronize("Undid the last change")
        } else {
            errorText = replay.errorText ?? "There is nothing to undo"
        }
    }

    public func redo() {
        guard checkEditable() else { return }
        if replay.redo() {
            synchronize("Redid the last change")
        } else {
            errorText = replay.errorText ?? "There is nothing to redo"
        }
    }

    public func dismissError() {
        errorText = nil
    }

    private func synchronize(_ message: String) {
        activeSelection.formIntersection(Set(replay.saved.notesLibraryEntries().map(\.id)))
        archiveSelection.formIntersection(Set(archive.clips.map(\.id)))
        defaultFolder = archive.defaultFolder
        resetProgress = archive.resetProgressOnRestore
        clearMissingFolderFilter()
        errorText = nil
        statusText = message
    }

    private func clearMissingFolderFilter() {
        if let filter = folderFilter, !filter.isEmpty,
           !archive.folders.contains(where: { PodcastGlossaryText.key($0) == PodcastGlossaryText.key(filter) }) {
            folderFilter = nil
        }
    }

    private func checkEditable() -> Bool {
        guard canModify else {
            errorText = replay.loadFailed
                ? "Recover the saved review playlists before making changes"
                : "Save or cancel your current edits before making changes"
            return false
        }
        return true
    }

    private func perform(
        _ message: String,
        structural: Bool = false,
        _ body: (inout ReviewReplayState) throws -> Void
    ) -> Bool {
        guard checkEditable() else { return false }
        let success: Bool
        if structural {
            success = replay.changeNotesLibraryStructure(message, body)
        } else {
            success = replay.changeNotesLibrary(message, body)
        }
        if success {
            errorText = nil
        } else {
            errorText = replay.errorText ?? "Could not save the clip archive"
        }
        return success
    }
}
