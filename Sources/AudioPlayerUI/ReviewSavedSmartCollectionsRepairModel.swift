import Foundation
import AudioPlayerCore

struct ReviewSavedSmartCollectionsRepairHistory {
    let beforeCollections: [ReviewSmartCollection]
    let afterCollections: [ReviewSmartCollection]
    let undoDepth: Int
    var isUndone: Bool
}

public extension ReviewNotesLibraryModel {
    var savedSmartCollectionsHealth: ReviewSavedSmartCollectionsHealthReport {
        replay.saved.savedSmartCollectionsHealth
    }

    var savedSmartCollectionsRepairIsStale: Bool {
        guard let preview = savedSmartCollectionsRepairPreview else { return false }
        return replay.saved.savedSmartCollectionsRepairIsStale(preview)
    }

    var canApplySavedSmartCollectionsRepair: Bool {
        guard canChange, let preview = savedSmartCollectionsRepairPreview else { return false }
        return !savedSmartCollectionsRepairIsStale && !preview.changedEntries.isEmpty
    }

    var canUndoSavedSmartCollectionsRepair: Bool {
        guard canChange, let history = savedSmartCollectionsRepairHistory, !history.isUndone else { return false }
        return replay.undoStack.count == history.undoDepth &&
            replay.undoStack.last?.savedSmartCollections == history.beforeCollections &&
            replay.saved.savedSmartCollections == history.afterCollections
    }

    var canRedoSavedSmartCollectionsRepair: Bool {
        guard canChange, let history = savedSmartCollectionsRepairHistory, history.isUndone else { return false }
        return replay.undoStack.count == history.undoDepth - 1 &&
            replay.redoStack.last?.savedSmartCollections == history.afterCollections &&
            replay.saved.savedSmartCollections == history.beforeCollections
    }

    @discardableResult
    func beginSavedSmartCollectionsRepair(focusID: UUID? = nil) -> Bool {
        do {
            guard !replay.loadFailed else {
                throw ReviewReplayError.invalid("Recover the saved review playlists before repairing smart collections")
            }
            savedSmartCollectionsRepairPreview = try replay.saved.previewSavedSmartCollectionsRepair(
                focusID: focusID, at: replay.now
            )
            savedSmartCollectionsRepairError = nil
            savedSmartCollectionsRepairStatus = nil
            return true
        } catch {
            savedSmartCollectionsRepairError = error.localizedDescription
            return false
        }
    }

    @discardableResult
    func repairSavedSmartCollectionTag(
        _ tag: String,
        with repair: ReviewSmartCollectionTagRepair,
        collectionID: UUID? = nil
    ) -> Bool {
        updateSavedSmartCollectionsRepair { state, preview, date in
            try state.repairingSavedSmartCollectionTag(
                tag, with: repair, collectionID: collectionID, in: preview, at: date
            )
        }
    }

    @discardableResult
    func repairSavedSmartCollectionScope(_ collectionID: UUID, with scope: ReviewSmartCollectionScope?) -> Bool {
        updateSavedSmartCollectionsRepair { state, preview, date in
            try state.repairingSavedSmartCollectionScope(collectionID, with: scope, in: preview, at: date)
        }
    }

    @discardableResult
    func resetSavedSmartCollectionsRepair() -> Bool {
        updateSavedSmartCollectionsRepair { state, preview, date in
            try state.previewSavedSmartCollectionsRepair(focusID: preview.focusID, at: date)
        }
    }

    @discardableResult
    func refreshSavedSmartCollectionsRepair() -> Bool {
        guard let preview = savedSmartCollectionsRepairPreview else { return false }
        guard !replay.loadFailed else {
            savedSmartCollectionsRepairError = "Recover the saved review playlists before repairing smart collections"
            return false
        }
        let refreshed = replay.saved.refreshedSavedSmartCollectionsRepair(preview, at: replay.now)
        savedSmartCollectionsRepairPreview = refreshed.preview
        savedSmartCollectionsRepairError = discardedRepairMessage(refreshed.discardedRepairs)
        return true
    }

    func savedSmartCollectionsRepairCounts(_ entry: ReviewSavedSmartCollectionRepairEntry) -> (before: Int, after: Int) {
        guard savedSmartCollectionsRepairIsStale else {
            return (entry.originalCount, entry.repairedCount)
        }
        let original = replay.saved.smartCollection(entry.id) ?? entry.original
        return (
            replay.saved.searchNotesLibrary(original.query, at: replay.now).count,
            replay.saved.searchNotesLibrary(entry.repaired.query, at: replay.now).count
        )
    }

    @discardableResult
    func applySavedSmartCollectionsRepair() -> Bool {
        guard let preview = savedSmartCollectionsRepairPreview else {
            savedSmartCollectionsRepairError = "Open the smart collections repair panel first"
            return false
        }
        guard canChange else {
            savedSmartCollectionsRepairError = replay.loadFailed
                ? "Recover the saved review playlists before making changes"
                : "Save or cancel your current edits before changing smart collections"
            return false
        }
        if replay.saved.savedSmartCollectionsRepairIsStale(preview) {
            let refreshed = replay.saved.refreshedSavedSmartCollectionsRepair(preview, at: replay.now)
            savedSmartCollectionsRepairPreview = refreshed.preview
            var message = "Your smart collections or library changed after the preview. Review the updated preview before applying repairs."
            if let discarded = discardedRepairMessage(refreshed.discardedRepairs) {
                message += " " + discarded
            }
            savedSmartCollectionsRepairError = message
            return false
        }
        guard !preview.changedEntries.isEmpty else {
            savedSmartCollectionsRepairError = "Choose at least one repair before applying"
            return false
        }
        let before = replay.saved.savedSmartCollections
        var changed = 0
        let success = replay.changeNotesLibrary("Repaired saved smart collections") { state in
            changed = try state.applySavedSmartCollectionsRepair(preview)
        }
        guard success else {
            savedSmartCollectionsRepairError = replay.errorText ?? "Could not save the smart collection repairs"
            return false
        }
        pruneSelection()
        savedSmartCollectionsRepairHistory = ReviewSavedSmartCollectionsRepairHistory(
            beforeCollections: before,
            afterCollections: replay.saved.savedSmartCollections,
            undoDepth: replay.undoStack.count,
            isUndone: false
        )
        let message = "Repaired \(changed) smart \(changed == 1 ? "collection" : "collections"). Use Undo Repair to restore the previous filters."
        savedSmartCollectionsRepairError = nil
        savedSmartCollectionsRepairStatus = message
        reportSmartCollection(message)
        savedSmartCollectionsRepairPreview = try? replay.saved.previewSavedSmartCollectionsRepair(
            focusID: preview.focusID, at: replay.now
        )
        return true
    }

    @discardableResult
    func undoSavedSmartCollectionsRepair() -> Bool {
        guard canUndoSavedSmartCollectionsRepair else {
            savedSmartCollectionsRepairError = "There is no saved smart collection repair to undo"
            return false
        }
        guard undoChange() else {
            savedSmartCollectionsRepairError = errorText ?? "Could not undo the smart collection repair"
            return false
        }
        savedSmartCollectionsRepairHistory?.isUndone = true
        finishSavedSmartCollectionsRepairHistory("Undid the smart collection repair")
        return true
    }

    @discardableResult
    func redoSavedSmartCollectionsRepair() -> Bool {
        guard canRedoSavedSmartCollectionsRepair else {
            savedSmartCollectionsRepairError = "There is no saved smart collection repair to redo"
            return false
        }
        guard redoChange() else {
            savedSmartCollectionsRepairError = errorText ?? "Could not redo the smart collection repair"
            return false
        }
        savedSmartCollectionsRepairHistory?.isUndone = false
        finishSavedSmartCollectionsRepairHistory("Redid the smart collection repair")
        return true
    }

    func closeSavedSmartCollectionsRepair() {
        savedSmartCollectionsRepairPreview = nil
        savedSmartCollectionsRepairError = nil
        savedSmartCollectionsRepairStatus = nil
        savedSmartCollectionsRepairHistory = nil
    }

    func savedSmartCollectionIssueDescription(
        _ issue: ReviewSavedSmartCollectionIssue,
        collection: ReviewSmartCollection
    ) -> String {
        switch issue {
        case .missingTag(let tag):
            return "Tag #\(tag) is not used by any clip"
        case .removedTag(let tag):
            if replay.saved.playlists.contains(where: { $0.clips.contains { $0.clipTags.contains(tag) } }) {
                return "Tag #\(tag) was removed from this collection and is available again"
            }
            return "Tag #\(tag) was removed from this collection"
        case .missingPlaylist:
            return "The selected playlist was deleted"
        case .missingEpisode:
            return "The selected episode is no longer in your library"
        case .episodeOutsidePlaylist:
            let playlist = replay.saved.playlists.first { $0.id == collection.query.playlistID }?.title ?? "the selected playlist"
            let episode = replay.saved.notesLibraryEpisodes().first { $0.id == collection.query.trackID }?.title ?? "The selected episode"
            return "Episode \"\(episode)\" is not in playlist \"\(playlist)\""
        }
    }
}

private extension ReviewNotesLibraryModel {
    func updateSavedSmartCollectionsRepair(
        _ body: (ReviewReplayState, ReviewSavedSmartCollectionsRepairPreview, Date) throws -> ReviewSavedSmartCollectionsRepairPreview
    ) -> Bool {
        do {
            guard !replay.loadFailed else {
                throw ReviewReplayError.invalid("Recover the saved review playlists before repairing smart collections")
            }
            guard let preview = savedSmartCollectionsRepairPreview else {
                throw ReviewReplayError.invalid("Open the smart collections repair panel first")
            }
            savedSmartCollectionsRepairPreview = try body(replay.saved, preview, replay.now)
            savedSmartCollectionsRepairError = nil
            savedSmartCollectionsRepairStatus = nil
            return true
        } catch {
            savedSmartCollectionsRepairError = error.localizedDescription
            return false
        }
    }

    func finishSavedSmartCollectionsRepairHistory(_ message: String) {
        let focus = savedSmartCollectionsRepairPreview?.focusID
        let validFocus = focus.flatMap { replay.saved.smartCollection($0)?.id }
        savedSmartCollectionsRepairPreview = try? replay.saved.previewSavedSmartCollectionsRepair(
            focusID: validFocus, at: replay.now
        )
        savedSmartCollectionsRepairError = nil
        savedSmartCollectionsRepairStatus = message
    }
}
