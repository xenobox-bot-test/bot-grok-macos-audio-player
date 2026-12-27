import Foundation
import AudioPlayerCore

public extension ReviewNotesLibraryModel {
    var activeSmartCollectionDiff: ReviewSmartCollectionDiff? {
        guard let id = activeSmartCollectionID, !activeSmartCollectionHasChanges else {
            return nil
        }
        return replay.saved.smartCollectionDiff(id, at: replay.now)
    }

    func smartCollectionDiff(for id: UUID) -> ReviewSmartCollectionDiff? {
        replay.saved.smartCollectionDiff(id, at: replay.now)
    }

    func smartCollectionDiffSummary(_ diff: ReviewSmartCollectionDiff) -> String {
        if !diff.hasChanges {
            return "Up to date since last check"
        }
        var parts: [String] = []
        if diff.addedCount > 0 {
            parts.append("\(diff.addedCount) new")
        }
        if diff.removedCount > 0 {
            parts.append("\(diff.removedCount) removed")
        }
        return parts.joined(separator: ", ") + " since last check"
    }

    @discardableResult
    func markSmartCollectionChecked(_ id: UUID) -> Bool {
        guard let collection = replay.saved.smartCollection(id) else {
            reportSmartCollectionError("This smart collection no longer exists")
            return false
        }
        let now = replay.now
        let success = changeSmartCollections("Marked smart collection checked") {
            try $0.markSmartCollectionChecked(id, at: now)
        }
        if success {
            if activeSmartCollectionID == id {
                showingNewOnlyForSmartCollection = false
            }
            reportSmartCollection("Saved baseline for \"\(collection.name)\"")
        }
        return success
    }

    @discardableResult
    func clearSmartCollectionSnapshot(_ id: UUID) -> Bool {
        guard let collection = replay.saved.smartCollection(id) else {
            reportSmartCollectionError("This smart collection no longer exists")
            return false
        }
        let success = changeSmartCollections("Cleared smart collection baseline") {
            try $0.clearSmartCollectionSnapshot(id)
        }
        if success {
            if activeSmartCollectionID == id {
                showingNewOnlyForSmartCollection = false
            }
            reportSmartCollection("Cleared baseline for \"\(collection.name)\"")
        }
        return success
    }

    @discardableResult
    func toggleShowNewOnlyForActiveCollection() -> Bool {
        if showingNewOnlyForSmartCollection {
            showingNewOnlyForSmartCollection = false
            pruneSelection()
            return true
        }
        guard let active = activeSmartCollection else {
            reportSmartCollectionError("Open a smart collection first to view new clips")
            return false
        }
        guard !activeSmartCollectionHasChanges else {
            reportSmartCollectionError("Update or revert the changed filters before viewing new clips")
            return false
        }
        guard replay.saved.smartCollectionDiff(active.id, at: replay.now) != nil else {
            reportSmartCollectionError("Save a baseline for \"\(active.name)\" first to track new clips")
            return false
        }
        showingNewOnlyForSmartCollection = true
        pruneSelection()
        return true
    }

    @discardableResult
    func createPlaylistFromNewSmartCollectionClips(_ id: UUID, play: Bool = false) -> UUID? {
        guard replay.saved.smartCollection(id) != nil else {
            reportSmartCollectionError("This smart collection no longer exists")
            return nil
        }
        var created: UUID?
        let now = replay.now
        let success = changeSmartCollections("Created review playlist from new smart collection clips") {
            created = try $0.createPlaylistFromNewSmartCollectionClips(id, at: now)
        }
        guard success, let playlistID = created else { return nil }
        let name = replay.saved.playlists.first(where: { $0.id == playlistID })?.title ?? "New Clips"
        if play {
            if replay.playNotesLibraryPlaylist(playlistID) {
                reportSmartCollection("Playing new clips playlist \"\(name)\"")
            } else {
                reportSmartCollectionError(replay.errorText ?? "Could not play the new review playlist")
            }
        } else {
            reportSmartCollection("Created review playlist \"\(name)\"")
        }
        return playlistID
    }
}
