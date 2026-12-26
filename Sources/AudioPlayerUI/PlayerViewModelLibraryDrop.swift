import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    public func setLibraryDropTargeted(_ targeted: Bool) {
        guard isLibraryDropTargeted != targeted else { return }
        isLibraryDropTargeted = targeted
        touch()
    }

    @discardableResult
    public func importDroppedItems(_ urls: [URL]) async -> LibraryDropSummary {
        if isLibraryDropTargeted {
            isLibraryDropTargeted = false
        }
        let plan = LibraryDropImport.plan(for: urls)
        var mediaURLs = plan.importableURLs
        for playlistURL in plan.playlistURLs {
            mediaURLs.append(contentsOf: LibraryDropImport.referencedLocalFiles(inPlaylistAt: playlistURL))
        }
        var imported: [AudioTrack] = []
        var duplicateCount = plan.repeatedDropCount
        var rejectedCount = 0
        if !mediaURLs.isEmpty {
            let result = await importAudio(from: mediaURLs)
            imported = result.tracks
            duplicateCount += result.duplicateCount
            rejectedCount += result.rejections.count
            clearImportSummary()
        }
        var createdPlaylistCount = 0
        var failedPlaylistCount = 0
        for playlistURL in plan.playlistURLs {
            if importUserPlaylist(from: playlistURL) != nil {
                createdPlaylistCount += 1
            } else {
                failedPlaylistCount += 1
            }
        }
        let summary = LibraryDropSummary(
            importedCount: imported.count,
            duplicateCount: duplicateCount,
            rejectedCount: rejectedCount,
            createdPlaylistCount: createdPlaylistCount,
            failedPlaylistCount: failedPlaylistCount
        )
        libraryDropImportedTracks = imported
        libraryDropSummaryText = summary.text
        touch()
        return summary
    }

    public func clearLibraryDropSummary() {
        guard libraryDropSummaryText != nil else { return }
        libraryDropSummaryText = nil
        libraryDropImportedTracks = []
        touch()
    }

    public var canEnqueueLibraryDropImportedTracks: Bool {
        !libraryDropImportedTracks.isEmpty
    }

    @discardableResult
    public func enqueueLibraryDropImportedTracks() -> Int {
        var added = 0
        for track in libraryDropImportedTracks where controller.enqueue(track) {
            added += 1
        }
        if added > 0 {
            touch()
        }
        return added
    }
}
