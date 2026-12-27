import Foundation
import AudioPlayerCore

public extension ReviewNotesLibraryModel {
    var smartCollectionImportTags: [String] {
        replay.saved.reviewTagSummaries().map(\.name)
    }

    var smartCollectionImportTagIssues: [ReviewSmartCollectionTagIssue] {
        guard let preview = smartCollectionsImportPreview else { return [] }
        return replay.saved.smartCollectionImportTagIssues(preview)
    }

    var smartCollectionImportScopeIssues: [ReviewSmartCollection] {
        guard let preview = smartCollectionsImportPreview else { return [] }
        return replay.saved.smartCollectionImportScopeIssues(preview)
    }

    @discardableResult
    func repairSmartCollectionImportTag(_ tag: String, with repair: ReviewSmartCollectionTagRepair) -> Bool {
        updateSmartCollectionImportRepair { state, preview in
            try state.repairingSmartCollectionImportTag(tag, with: repair, in: preview)
        }
    }

    @discardableResult
    func repairSmartCollectionImportScope(_ collectionID: UUID, with scope: ReviewSmartCollectionScope?) -> Bool {
        updateSmartCollectionImportRepair { state, preview in
            try state.repairingSmartCollectionImportScope(collectionID, with: scope, in: preview)
        }
    }

    @discardableResult
    func resetSmartCollectionImportRepairs() -> Bool {
        updateSmartCollectionImportRepair { state, preview in
            try state.previewSmartCollectionsImport(preview.sourceBackup)
        }
    }

    func smartCollectionImportScopeDescription(_ scope: ReviewSmartCollectionScope) -> String {
        let playlist: String
        if let id = scope.playlistID {
            playlist = replay.saved.playlists.first { $0.id == id }?.title ?? "Unavailable playlist \(id.uuidString.prefix(8))"
        } else {
            playlist = "All playlists"
        }
        let episode: String
        if let id = scope.trackID {
            episode = replay.saved.smartCollectionImportEpisodes().first { $0.id == id }?.title ?? "Unavailable episode \(id.uuidString.prefix(8))"
        } else {
            episode = "All episodes"
        }
        return "\(playlist) / \(episode)"
    }

    func smartCollectionImportWarning(_ entry: ReviewSmartCollectionImportEntry) -> String? {
        guard entry.episodeOutsidePlaylist else { return nil }
        let scope = ReviewSmartCollectionScope(playlistID: entry.incoming.query.playlistID, trackID: entry.incoming.query.trackID)
        let containing = replay.saved.playlists.filter { playlist in
            playlist.clips.contains { $0.source.trackID == scope.trackID }
        }.map(\.title)
        var message = "The episode is not in the selected playlist"
        if let playlistID = scope.playlistID,
           let playlist = replay.saved.playlists.first(where: { $0.id == playlistID }) {
            let episode = replay.saved.smartCollectionImportEpisodes().first { $0.id == scope.trackID }?.title ?? "The episode"
            message = "Episode \"\(episode)\" is not in playlist \"\(playlist.title)\""
        }
        if !containing.isEmpty {
            message += ". Available in: " + containing.joined(separator: ", ")
        }
        return message
    }
}

extension ReviewNotesLibraryModel {
    func discardedRepairMessage(_ count: Int) -> String? {
        guard count > 0 else { return nil }
        if count == 1 {
            return "One repair was reset because its destination is no longer in your library."
        }
        return "\(count) repairs were reset because their destinations are no longer in your library."
    }

    private func updateSmartCollectionImportRepair(
        _ body: (ReviewReplayState, ReviewSmartCollectionImportPreview) throws -> ReviewSmartCollectionImportPreview
    ) -> Bool {
        do {
            guard !replay.loadFailed else {
                throw ReviewReplayError.invalid("Recover the saved review playlists before importing")
            }
            guard let preview = smartCollectionsImportPreview else {
                throw ReviewReplayError.invalid("Choose a smart collections backup and review the preview first")
            }
            guard !smartCollectionsImportIsStale else {
                throw ReviewReplayError.invalid("Your smart collections or library changed after the preview. Refresh the preview before repairing it.")
            }
            smartCollectionsImportPreview = try body(replay.saved, preview)
            smartCollectionsBackupError = nil
            smartCollectionsBackupStatus = nil
            return true
        } catch {
            smartCollectionsBackupError = error.localizedDescription
            return false
        }
    }
}
