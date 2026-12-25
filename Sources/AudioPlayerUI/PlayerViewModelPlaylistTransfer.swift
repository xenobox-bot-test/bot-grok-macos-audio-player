import AppKit
import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public func userPlaylistM3UText(_ playlistID: UUID) -> String? {
        guard let playlist = userPlaylist(id: playlistID) else { return nil }
        return PlaylistM3U.export(name: playlist.name, tracks: userPlaylistTracks(playlist))
    }

    public func suggestedM3UFileName(for playlistID: UUID) -> String {
        PlaylistM3U.suggestedFileName(for: userPlaylist(id: playlistID)?.name ?? "Playlist")
    }

    public func canExportUserPlaylist(_ playlistID: UUID) -> Bool {
        guard let playlist = userPlaylist(id: playlistID) else { return false }
        return !userPlaylistTracks(playlist).isEmpty
    }

    @discardableResult
    public func copyUserPlaylistAsM3U(_ playlistID: UUID, to pasteboard: NSPasteboard = .general) -> Bool {
        guard canExportUserPlaylist(playlistID), let text = userPlaylistM3UText(playlistID), let playlist = userPlaylist(id: playlistID) else { return false }
        pasteboard.clearContents()
        let copied = pasteboard.setString(text, forType: .string)
        playlistTransferStatusText = copied
            ? "Copied \(playlist.name) as M3U"
            : "Could not copy \(playlist.name)"
        touch()
        return copied
    }

    @discardableResult
    public func saveUserPlaylistAsM3U(_ playlistID: UUID, to url: URL) -> Bool {
        guard canExportUserPlaylist(playlistID), let text = userPlaylistM3UText(playlistID), let playlist = userPlaylist(id: playlistID) else { return false }
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            playlistTransferStatusText = "Saved \(playlist.name) to \(url.lastPathComponent)"
            touch()
            return true
        } catch {
            playlistTransferStatusText = "Could not save \(playlist.name)"
            touch()
            return false
        }
    }

    @discardableResult
    public func importUserPlaylist(from url: URL) -> UUID? {
        guard let data = try? Data(contentsOf: url) else {
            playlistTransferStatusText = "Could not read \(url.lastPathComponent)"
            touch()
            return nil
        }
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            playlistTransferStatusText = "Could not read \(url.lastPathComponent)"
            touch()
            return nil
        }
        return importUserPlaylist(m3uText: text, fallbackName: PlaylistM3U.fallbackPlaylistName(for: url), relativeTo: url.deletingLastPathComponent())
    }

    @discardableResult
    public func importUserPlaylist(m3uText text: String, fallbackName: String, relativeTo baseDirectory: URL?) -> UUID? {
        let document = PlaylistM3U.parse(text)
        guard !document.entries.isEmpty else {
            playlistTransferStatusText = "No tracks found in the playlist file"
            touch()
            return nil
        }
        var known: [AudioTrack] = []
        var knownIDs = Set<UUID>()
        for track in library + controller.queue where knownIDs.insert(track.id).inserted {
            known.append(track)
        }
        let match = PlaylistM3U.match(document.entries, library: known, relativeTo: baseDirectory)
        guard !match.trackIDs.isEmpty else {
            playlistTransferStatusText = "None of the \(document.entries.count) playlist files are in the library"
            touch()
            return nil
        }
        let preferred = document.name ?? fallbackName
        let name = PlaylistM3U.availableName(preferred: preferred, existing: userPlaylists)
        let playlist = UserPlaylist(name: name, trackIDs: match.trackIDs)
        userPlaylists.append(playlist)
        libraryStore?.saveUserPlaylists(userPlaylists)
        selectedPlaylistID = playlist.id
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
        playlistTransferStatusText = PlaylistM3U.importStatusText(
            playlistName: playlist.name,
            addedCount: match.trackIDs.count,
            unmatchedCount: match.unmatchedLocations.count,
            duplicateCount: match.duplicateCount
        )
        touch()
        return playlist.id
    }

    public func clearPlaylistTransferStatus() {
        guard playlistTransferStatusText != nil else { return }
        playlistTransferStatusText = nil
        touch()
    }
}
