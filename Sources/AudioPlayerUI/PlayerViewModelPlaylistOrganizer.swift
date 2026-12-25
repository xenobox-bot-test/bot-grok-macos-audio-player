import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public func duplicateUserPlaylistName(for playlistID: UUID) -> String? {
        guard let playlist = userPlaylist(id: playlistID) else { return nil }
        return UserPlaylistOrganizer.duplicateName(for: playlist.name, existing: userPlaylists)
    }

    @discardableResult
    public func duplicateUserPlaylist(_ playlistID: UUID) -> UUID? {
        guard let playlist = userPlaylist(id: playlistID) else {
            playlistTransferStatusText = "That playlist no longer exists"
            touch()
            return nil
        }
        let copy = UserPlaylist(
            name: UserPlaylistOrganizer.duplicateName(for: playlist.name, existing: userPlaylists),
            trackIDs: playlist.trackIDs
        )
        if let index = userPlaylists.firstIndex(where: { $0.id == playlistID }) {
            userPlaylists.insert(copy, at: index + 1)
        } else {
            userPlaylists.append(copy)
        }
        libraryStore?.saveUserPlaylists(userPlaylists)
        selectedPlaylistID = copy.id
        selectedTrackTagKey = nil
        selectedSmartPlaylistID = nil
        podcastFeedSelection = nil
        selectedSavedLibrarySearchID = nil
        isAudioClipLibrarySelected = false
        isHiddenTracksSelected = false
        isListenLaterSelected = false
        isRenamedTracksSelected = false
        isListeningRemindersSelected = false
        isEpisodeLinksSelected = false
        isListeningProfilesSelected = false
        isTimeBudgetsSelected = false
        playlistTransferStatusText = UserPlaylistOrganizer.duplicateStatusText(
            sourceName: playlist.name,
            copyName: copy.name,
            trackCount: copy.trackIDs.count
        )
        touch()
        return copy.id
    }

    public func userPlaylistMergeTargets(for sourceID: UUID) -> [UserPlaylist] {
        userPlaylists.filter { $0.id != sourceID }
    }

    public func canMergeUserPlaylistIntoAnyOther(_ sourceID: UUID) -> Bool {
        guard let source = userPlaylist(id: sourceID), !source.trackIDs.isEmpty else { return false }
        return userPlaylists.contains { $0.id != sourceID }
    }

    public func canMergeUserPlaylist(_ sourceID: UUID, into destinationID: UUID) -> Bool {
        guard sourceID != destinationID else { return false }
        guard let source = userPlaylist(id: sourceID), userPlaylist(id: destinationID) != nil else { return false }
        return !source.trackIDs.isEmpty
    }

    @discardableResult
    public func mergeUserPlaylist(_ sourceID: UUID, into destinationID: UUID) -> Int? {
        guard let source = userPlaylist(id: sourceID), let destination = userPlaylist(id: destinationID) else {
            playlistTransferStatusText = "That playlist no longer exists"
            touch()
            return nil
        }
        guard sourceID != destinationID else {
            playlistTransferStatusText = "A playlist cannot be merged into itself"
            touch()
            return nil
        }
        guard !source.trackIDs.isEmpty else {
            playlistTransferStatusText = "\(source.name) is empty, so there is nothing to merge"
            touch()
            return nil
        }
        let result = UserPlaylistOrganizer.merging(sourceTrackIDs: source.trackIDs, into: destination.trackIDs)
        if result.addedCount > 0, let index = userPlaylists.firstIndex(where: { $0.id == destinationID }) {
            userPlaylists[index].trackIDs = result.trackIDs
            libraryStore?.saveUserPlaylists(userPlaylists)
            selectedPlaylistID = destinationID
            selectedTrackTagKey = nil
            selectedSmartPlaylistID = nil
            podcastFeedSelection = nil
            selectedSavedLibrarySearchID = nil
            isAudioClipLibrarySelected = false
            isHiddenTracksSelected = false
            isListenLaterSelected = false
            isRenamedTracksSelected = false
            isListeningRemindersSelected = false
        isEpisodeLinksSelected = false
        isListeningProfilesSelected = false
        isTimeBudgetsSelected = false
        }
        playlistTransferStatusText = UserPlaylistOrganizer.mergeStatusText(
            sourceName: source.name,
            destinationName: destination.name,
            addedCount: result.addedCount,
            alreadyPresentCount: result.alreadyPresentCount
        )
        touch()
        return result.addedCount
    }
}
