import Combine
import Foundation
import AudioPlayerCore

struct ReviewDeletionHistory {
    let before: ReviewReplayState
    let after: ReviewReplayState
    let undoDepth: Int
    var isUndone: Bool

    static func sameContent(_ lhs: ReviewReplayState, _ rhs: ReviewReplayState) -> Bool {
        guard lhs.savedSmartCollections == rhs.savedSmartCollections,
              lhs.playlists.map(\.id) == rhs.playlists.map(\.id) else { return false }
        for (left, right) in zip(lhs.playlists, rhs.playlists) {
            guard left.title == right.title,
                  left.clips.map(\.id) == right.clips.map(\.id),
                  left.clips.map(\.clipTags) == right.clips.map(\.clipTags) else { return false }
        }
        return true
    }
}

@MainActor
public final class ReviewDeletionModel: ObservableObject, Identifiable {
    public let id = UUID()
    public let replay: ReviewReplayModel
    private weak var library: ReviewNotesLibraryModel?
    @Published public private(set) var preview: ReviewDeletionPreview
    @Published public private(set) var errorText: String?
    @Published public private(set) var isApplied = false
    @Published public private(set) var statusText: String?
    @Published private var history: ReviewDeletionHistory?

    init(replay: ReviewReplayModel, library: ReviewNotesLibraryModel?, preview: ReviewDeletionPreview) {
        self.replay = replay
        self.library = library
        self.preview = preview
    }

    public var canEdit: Bool {
        replay.canEdit && replay.annotationDraft == nil
    }

    public var isStale: Bool {
        !isApplied && replay.saved.deletionPreviewIsStale(preview)
    }

    public var canApply: Bool {
        canEdit && !isApplied && !isStale
    }

    public var canUndo: Bool {
        guard canEdit, let history, !history.isUndone, let previous = replay.undoStack.last else { return false }
        return replay.undoStack.count == history.undoDepth &&
            ReviewDeletionHistory.sameContent(previous, history.before) &&
            ReviewDeletionHistory.sameContent(replay.saved, history.after)
    }

    public var canRedo: Bool {
        guard canEdit, let history, history.isUndone, let next = replay.redoStack.last else { return false }
        return replay.undoStack.count == max(0, history.undoDepth - 1) &&
            ReviewDeletionHistory.sameContent(next, history.after) &&
            ReviewDeletionHistory.sameContent(replay.saved, history.before)
    }

    @discardableResult
    public func choose(
        _ action: ReviewDeletionAction,
        for filter: ReviewDeletionFilter,
        collectionID: UUID? = nil
    ) -> Bool {
        guard !isApplied else { return false }
        do {
            preview = try replay.saved.choosingDeletionAction(
                action, for: filter, collectionID: collectionID, in: preview, at: replay.now
            )
            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func reset() -> Bool {
        guard !isApplied else { return false }
        do {
            preview = try replay.saved.previewDeletion(preview.target, at: replay.now)
            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func refresh() -> Bool {
        guard !isApplied else { return false }
        do {
            preview = try replay.saved.refreshedDeletionPreview(preview, at: replay.now)
            errorText = nil
            return true
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func apply() -> Bool {
        guard !isApplied else {
            errorText = "This deletion has already been applied"
            return false
        }
        guard canEdit else {
            errorText = replay.loadFailed
                ? "Recover the saved review playlists before making changes"
                : "Save or cancel your current edits before deleting"
            return false
        }
        if replay.saved.deletionPreviewIsStale(preview) {
            if refresh() {
                errorText = "Your library or smart collections changed after the preview. Review the updated preview before deleting."
            }
            return false
        }
        let before = replay.saved
        let current = preview
        var changed = 0
        let message: String
        switch current.target {
        case .tag:
            message = "Removed clip tag from all clips"
        case .playlist:
            message = "Deleted review playlist"
        }
        let success = replay.changeForDeletion(message, target: current.target) { state in
            changed = try state.applyDeletion(current)
        }
        guard success else {
            errorText = replay.errorText ?? "Could not save the deletion"
            return false
        }
        history = ReviewDeletionHistory(
            before: before,
            after: replay.saved,
            undoDepth: replay.undoStack.count,
            isUndone: false
        )
        isApplied = true
        errorText = nil
        let status = "Deleted \(current.title) and updated \(changed) smart \(changed == 1 ? "collection" : "collections"). Undo restores the deletion and all previous filters."
        statusText = status
        if let library {
            if case .tag(let tag) = current.target {
                if let active = library.activeSmartCollection, active.matches(library.query) {
                    library.query = active.query
                } else {
                    library.query.tags.removeAll { ((try? ReviewClipTags.normalize($0)) ?? $0) == tag }
                }
            }
            library.pruneSelection()
            library.reportSmartCollection(status)
        }
        return true
    }

    @discardableResult
    public func undo() -> Bool {
        guard canUndo else {
            errorText = "There is no deletion to undo"
            return false
        }
        let previousQuery = library?.query
        let activeBefore = library?.activeSmartCollection
        guard replay.undo() else {
            errorText = replay.errorText ?? "Could not undo the deletion"
            return false
        }
        history?.isUndone = true
        finishHistory("Restored \(preview.title) and the previous smart collection filters", previousQuery: previousQuery, activeBefore: activeBefore)
        return true
    }

    @discardableResult
    public func redo() -> Bool {
        guard canRedo else {
            errorText = "There is no deletion to redo"
            return false
        }
        let previousQuery = library?.query
        let activeBefore = library?.activeSmartCollection
        guard replay.redo() else {
            errorText = replay.errorText ?? "Could not redo the deletion"
            return false
        }
        history?.isUndone = false
        finishHistory("Deleted \(preview.title) again and restored the selected filter changes", previousQuery: previousQuery, activeBefore: activeBefore)
        return true
    }

    private func finishHistory(_ message: String, previousQuery: ReviewNotesQuery?, activeBefore: ReviewSmartCollection?) {
        errorText = nil
        statusText = message
        if let library {
            if let activeBefore, let previousQuery, activeBefore.matches(previousQuery),
               let active = library.activeSmartCollection {
                library.query = active.query
            }
            library.pruneSelection()
            library.reportSmartCollection(message)
        }
    }

    public func description(of query: ReviewNotesQuery) -> String {
        let source = history?.before ?? replay.saved
        return source.deletionQueryDescription(query, preview: preview)
    }

    public func issueDescription(_ issue: ReviewSavedSmartCollectionIssue) -> String {
        switch issue {
        case .missingTag(let tag):
            return "Tag #\(tag) will not be used by any clip"
        case .removedTag(let tag):
            return "Tag #\(tag) will remain as a removed filter that can be repaired later"
        case .missingPlaylist:
            return "This collection will refer to a deleted playlist"
        case .missingEpisode:
            return "The selected episode will no longer be in your library"
        case .episodeOutsidePlaylist:
            return "The selected episode will not be in the selected playlist"
        }
    }

    public func playlistLabel(_ playlist: ReviewDeletionPlaylist) -> String {
        let matches = preview.replacementPlaylists.filter { $0.title == playlist.title }
        guard matches.count > 1, let index = matches.firstIndex(where: { $0.id == playlist.id }) else {
            return playlist.title
        }
        return "\(playlist.title) (\(index + 1))"
    }
}

public extension ReviewReplayModel {
    func makeDeletionPreview(_ target: ReviewDeletionTarget) throws -> ReviewDeletionModel {
        guard canEdit, annotationDraft == nil else {
            throw ReviewReplayError.invalid(loadFailed
                ? "Recover the saved review playlists before making changes"
                : "Save or cancel your current edits before deleting")
        }
        let preview = try saved.previewDeletion(target, at: now)
        return ReviewDeletionModel(replay: self, library: nil, preview: preview)
    }
}

public extension ReviewNotesLibraryModel {
    func makeTagDeletionPreview(_ tag: String) -> ReviewDeletionModel? {
        do {
            guard canChange else {
                throw ReviewReplayError.invalid(replay.loadFailed
                    ? "Recover the saved review playlists before making changes"
                    : "Save or cancel your current edits before changing tags")
            }
            let preview = try replay.saved.previewDeletion(.tag(tag), at: replay.now)
            return ReviewDeletionModel(replay: replay, library: self, preview: preview)
        } catch {
            reportSmartCollectionError(error.localizedDescription)
            return nil
        }
    }
}
