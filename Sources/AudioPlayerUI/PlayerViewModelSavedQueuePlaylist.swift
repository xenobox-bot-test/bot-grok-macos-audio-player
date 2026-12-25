import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var canSaveQueueAsPlaylist: Bool {
        !controller.queue.isEmpty
    }

    public var suggestedQueuePlaylistName: String {
        SavedQueuePlaylist.suggestedName(existing: userPlaylists)
    }

    @discardableResult
    public func saveQueueAsPlaylist(named name: String) -> UUID? {
        guard canSaveQueueAsPlaylist else {
            queuePlaylistStatusText = "The queue is empty, so there is nothing to save"
            touch()
            return nil
        }
        guard let normalized = UserPlaylist.normalizedName(name) else {
            queuePlaylistStatusText = "Enter a playlist name"
            touch()
            return nil
        }
        guard !UserPlaylistCollection.containsName(normalized, in: userPlaylists) else {
            queuePlaylistStatusText = "A playlist named \(normalized) already exists"
            touch()
            return nil
        }
        let playlist = UserPlaylist(name: normalized, trackIDs: controller.queue.map(\.id))
        userPlaylists.append(playlist)
        libraryStore?.saveUserPlaylists(userPlaylists)
        queuePlaylistStatusText = SavedQueuePlaylist.savedStatusText(name: playlist.name, trackCount: playlist.trackIDs.count)
        touch()
        return playlist.id
    }

    public func canLoadUserPlaylistIntoQueue(_ playlistID: UUID) -> Bool {
        guard let playlist = userPlaylist(id: playlistID) else { return false }
        return !userPlaylistTracks(playlist).isEmpty
    }

    @discardableResult
    public func loadUserPlaylistIntoQueue(_ playlistID: UUID) -> Bool {
        guard let playlist = userPlaylist(id: playlistID) else {
            queuePlaylistStatusText = "That playlist no longer exists"
            touch()
            return false
        }
        let tracks = userPlaylistTracks(playlist)
        guard !tracks.isEmpty else {
            queuePlaylistStatusText = "\(playlist.name) is empty, so there is nothing to load"
            touch()
            return false
        }
        let plan = SavedQueuePlaylist.plan(playlistTracks: tracks, currentTrack: currentTrack)
        let before = controller.queueArrangement()
        guard controller.replaceQueue(with: plan.tracks, keepingCurrent: currentTrack?.id) else {
            queuePlaylistStatusText = "The queue already matches \(playlist.name)"
            touch()
            return false
        }
        queueBeforePlaylistLoad = before
        queueAfterPlaylistLoad = controller.queueArrangement()
        queuePlaylistStatusText = SavedQueuePlaylist.restoredStatusText(
            name: playlist.name,
            playlistTrackCount: tracks.count,
            keptCurrentTrackOutsidePlaylist: plan.keptCurrentTrackOutsidePlaylist
        )
        touch()
        return true
    }

    @discardableResult
    public func appendUserPlaylistToQueue(_ playlistID: UUID) -> Int {
        guard let playlist = userPlaylist(id: playlistID) else {
            queuePlaylistStatusText = "That playlist no longer exists"
            touch()
            return 0
        }
        let tracks = userPlaylistTracks(playlist)
        guard !tracks.isEmpty else {
            queuePlaylistStatusText = "\(playlist.name) is empty, so there is nothing to add"
            touch()
            return 0
        }
        var added = 0
        for track in tracks where controller.enqueue(track) {
            added += 1
        }
        queuePlaylistStatusText = SavedQueuePlaylist.appendedStatusText(
            name: playlist.name,
            addedCount: added,
            alreadyQueuedCount: tracks.count - added
        )
        touch()
        return added
    }

    public var canUndoLoadPlaylistIntoQueue: Bool {
        guard let before = queueBeforePlaylistLoad, let after = queueAfterPlaylistLoad else { return false }
        return controller.queueArrangement() == after && before != after
    }

    @discardableResult
    public func undoLoadPlaylistIntoQueue() -> Bool {
        guard canUndoLoadPlaylistIntoQueue, let before = queueBeforePlaylistLoad else { return false }
        guard controller.restoreQueueArrangement(before) else {
            queueBeforePlaylistLoad = nil
            queueAfterPlaylistLoad = nil
            queuePlaylistStatusText = "The queue before loading cannot be restored because the playing track changed"
            touch()
            return false
        }
        queueBeforePlaylistLoad = nil
        queueAfterPlaylistLoad = nil
        queuePlaylistStatusText = "Restored the queue from before loading the playlist"
        touch()
        return true
    }

    public func clearQueuePlaylistStatus() {
        guard queuePlaylistStatusText != nil else { return }
        queuePlaylistStatusText = nil
        touch()
    }
}
