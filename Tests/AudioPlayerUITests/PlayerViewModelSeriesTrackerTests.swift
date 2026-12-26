import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelSeriesTrackerTests: XCTestCase {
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

    private func makeModel(tracks: [AudioTrack], store: (any LibraryStore)? = nil) -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(
            library: tracks,
            controller: controller,
            libraryStore: store ?? InMemoryLibraryStore(tracks: tracks)
        )
    }

    func testDetectAcceptPlayQueueReorderAndCopyWorkEndToEnd() throws {
        let u1 = tempDir.appendingPathComponent("p1.mp3")
        let u2 = tempDir.appendingPathComponent("p2.mp3")
        try Data(repeating: 1, count: 64).write(to: u1)
        try Data(repeating: 2, count: 64).write(to: u2)

        let ep1 = AudioTrack(url: u1, title: "Distributed Consensus - Part 1", album: "Systems Pod", duration: 1800, kind: .podcast)
        let ep2 = AudioTrack(url: u2, title: "Distributed Consensus - Part 2", album: "Systems Pod", duration: 1800, kind: .podcast)

        let store = InMemoryLibraryStore(tracks: [ep2, ep1])
        let model = makeModel(tracks: [ep2, ep1], store: store)
        model.presentSeriesTracker()

        XCTAssertTrue(model.isSeriesTrackerPresented)
        XCTAssertEqual(model.seriesAutoSuggestions.count, 1)

        let suggestion = try XCTUnwrap(model.seriesAutoSuggestions.first)
        let arc = try XCTUnwrap(model.acceptSeriesSuggestion(suggestion))
        XCTAssertEqual(arc.trackIDs, [ep1.id, ep2.id])
        XCTAssertTrue(model.seriesAutoSuggestions.isEmpty)

        XCTAssertTrue(model.playNextEpisodeInSeries(arcID: arc.id))
        XCTAssertEqual(model.currentTrack?.id, ep1.id)

        let queued = model.queueRemainingEpisodesInSeries(arcID: arc.id)
        XCTAssertGreaterThanOrEqual(queued, 1)

        XCTAssertTrue(model.moveSeriesTrack(arcID: arc.id, from: 0, to: 1))
        XCTAssertEqual(model.seriesTrackerPreferences.arcs.first?.trackIDs, [ep2.id, ep1.id])

        model.toggleSeriesArcPinned(id: arc.id)
        XCTAssertEqual(model.seriesTrackerPreferences.arcs.first?.isPinned, true)

        let markdown = model.copySeriesTrackerMarkdown()
        XCTAssertTrue(markdown.contains("Distributed Consensus"))
        XCTAssertEqual(store.loadSeriesTrackerPreferences().arcs.count, 1)
    }

    func testFileLibraryStorePersistenceAndCorruptStoreGuard() throws {
        let storeURL = tempDir.appendingPathComponent("library.json")
        let u1 = tempDir.appendingPathComponent("s1.mp3")
        try Data(repeating: 3, count: 64).write(to: u1)
        let ep1 = AudioTrack(url: u1, title: "Arc Ep 1", album: "Show", duration: 1200, kind: .podcast)

        let fileStore = FileLibraryStore(fileURL: storeURL)
        let model = makeModel(tracks: [ep1], store: fileStore)
        XCTAssertNotNil(model.createSeriesArc(name: "My Study Arc", note: "Q4", trackIDs: [ep1.id]))

        let reloaded = FileLibraryStore(fileURL: storeURL).loadSeriesTrackerPreferences()
        XCTAssertEqual(reloaded.arcs.count, 1)
        XCTAssertEqual(reloaded.arcs.first?.name, "My Study Arc")

        let corruptURL = tempDir.appendingPathComponent("corrupt.json")
        try Data("{bad-json".utf8).write(to: corruptURL)
        let corruptStore = FileLibraryStore(fileURL: corruptURL)
        _ = corruptStore.loadLibrary()
        XCTAssertNotNil(corruptStore.corruptionBackupURL)

        let corruptModel = makeModel(tracks: [ep1], store: corruptStore)
        _ = corruptModel.createSeriesArc(name: "Should Not Persist", trackIDs: [ep1.id])
        XCTAssertTrue(corruptStore.loadSeriesTrackerPreferences().arcs.isEmpty)
    }
}
