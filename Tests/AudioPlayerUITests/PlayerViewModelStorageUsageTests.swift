import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelStorageUsageTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() async throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    private func createFile(_ name: String, bytes: Int) throws -> URL {
        let url = tempDir.appendingPathComponent(name)
        try Data(repeating: 9, count: bytes).write(to: url)
        return url
    }

    private func makeModel(
        tracks: [AudioTrack],
        store: (any LibraryStore)? = nil,
        bookmarkStore: BookmarkStore = BookmarkStore()
    ) -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(
            library: tracks,
            controller: controller,
            bookmarkStore: bookmarkStore,
            libraryStore: store ?? InMemoryLibraryStore(tracks: tracks)
        )
    }

    func testScanPreferencesProtectionAndCleanupWorkEndToEnd() throws {
        let playedAURL = try createFile("played-a.mp3", bytes: 4_096)
        let pinnedPlayedAURL = try createFile("pinned-a.mp3", bytes: 2_048)
        let playedBURL = try createFile("played-b.mp3", bytes: 8_192)
        let unplayedBURL = try createFile("unplayed-b.mp3", bytes: 1_024)

        let playedA = AudioTrack(url: playedAURL, title: "Show A Ep 1", album: "Show A", duration: 600, kind: .podcast)
        let pinnedPlayedA = AudioTrack(url: pinnedPlayedAURL, title: "Show A Ep 2", album: "Show A", duration: 600, kind: .podcast)
        let playedB = AudioTrack(url: playedBURL, title: "Show B Ep 1", album: "Show B", duration: 600, kind: .podcast)
        let unplayedB = AudioTrack(url: unplayedBURL, title: "Show B Ep 2", album: "Show B", duration: 600, kind: .podcast)

        let store = InMemoryLibraryStore(tracks: [playedA, pinnedPlayedA, playedB, unplayedB])
        let bookmarks = BookmarkStore()
        XCTAssertNotNil(bookmarks.addBookmark(trackID: playedB.id, at: 30, title: "Key point"))
        let model = makeModel(tracks: [playedA, pinnedPlayedA, playedB, unplayedB], store: store, bookmarkStore: bookmarks)

        XCTAssertTrue(model.markPlayed(trackID: playedA.id))
        XCTAssertTrue(model.markPlayed(trackID: pinnedPlayedA.id))
        XCTAssertTrue(model.markPlayed(trackID: playedB.id))
        XCTAssertTrue(model.togglePinned(trackID: pinnedPlayedA.id))

        model.presentStorageUsage()
        XCTAssertTrue(model.isStorageUsagePresented)
        XCTAssertEqual(model.storageUsageReport.totalBytes, 15_360)
        XCTAssertEqual(model.storageUsageReport.reclaimableTrackIDs, [playedA.id])
        XCTAssertTrue(model.canRemoveAllReclaimablePlayedTracks)

        XCTAssertFalse(model.setStorageLargeEpisodeThresholdMB(5))
        XCTAssertNotNil(model.storageUsageErrorText)
        XCTAssertTrue(model.setStorageLargeEpisodeThresholdMB(75))
        XCTAssertEqual(store.loadStorageUsagePreferences().largeEpisodeThresholdMB, 75)

        model.setStorageBudgetPreset(.gb1)
        XCTAssertEqual(store.loadStorageUsagePreferences().budgetPreset, .gb1)

        model.setStorageKeepBookmarkedEpisodes(false)
        XCTAssertEqual(Set(model.storageUsageReport.reclaimableTrackIDs), Set([playedA.id, playedB.id]))

        let showBKey = try XCTUnwrap(ShowIdentity.key(for: playedB))
        let removedFromB = model.removeReclaimablePlayedTracks(forShowKey: showBKey)
        XCTAssertEqual(removedFromB, 1)
        XCTAssertFalse(model.library.contains(where: { $0.id == playedB.id }))

        model.setStorageKeepPinnedEpisodes(false)
        let removedAll = model.removeAllReclaimablePlayedTracks()
        XCTAssertEqual(removedAll, 2)
        XCTAssertEqual(model.library.map(\.id), [unplayedB.id])
        XCTAssertFalse(model.canRemoveAllReclaimablePlayedTracks)

        let markdown = model.copyStorageUsageMarkdown()
        XCTAssertTrue(markdown.contains("# Library Storage Report"))
    }

    func testCurrentlyPlayingTrackCannotBeRemovedFromStorageView() throws {
        let url = try createFile("playing.mp3", bytes: 4_096)
        let track = AudioTrack(url: url, title: "Now Playing", album: "Daily", duration: 600, kind: .podcast)
        let model = makeModel(tracks: [track])

        XCTAssertTrue(model.playFromLibrary(trackID: track.id))
        XCTAssertTrue(model.markPlayed(trackID: track.id))
        model.presentStorageUsage()

        XCTAssertTrue(model.storageUsageReport.reclaimableTrackIDs.isEmpty)
        XCTAssertFalse(model.removeStorageTrack(trackID: track.id))
        XCTAssertEqual(model.storageUsageErrorText, "Cannot remove the currently playing episode")
        XCTAssertEqual(model.library.count, 1)
    }

    func testCorruptedFileStoreIsNotOverwrittenWhenSavingStoragePreferences() throws {
        let url = try createFile("ep.mp3", bytes: 1_024)
        let track = AudioTrack(url: url, title: "Ep", album: "Daily", duration: 600, kind: .podcast)

        let storeURL = tempDir.appendingPathComponent("library.json")
        let corrupted = Data("{corrupt".utf8)
        try corrupted.write(to: storeURL)

        let fileStore = FileLibraryStore(fileURL: storeURL)
        _ = fileStore.loadLibrary()
        XCTAssertNotNil(fileStore.corruptionBackupURL)

        let model = makeModel(tracks: [track], store: fileStore)
        model.setStorageBudgetPreset(.gb5)
        XCTAssertEqual(try Data(contentsOf: storeURL), corrupted)
    }
}
