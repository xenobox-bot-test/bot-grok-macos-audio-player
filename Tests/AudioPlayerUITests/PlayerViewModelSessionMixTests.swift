import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelSessionMixTests: XCTestCase {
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

    func testGenerateLockSwapQueuePlayAndSavePlaylistEndToEnd() {
        let epA = AudioTrack(url: URL(fileURLWithPath: "/tmp/sa1.mp3"), title: "Alpha 1", album: "Show Alpha", duration: 900, kind: .podcast)
        let epB = AudioTrack(url: URL(fileURLWithPath: "/tmp/sb1.mp3"), title: "Beta 1", album: "Show Beta", duration: 900, kind: .podcast)
        let epC = AudioTrack(url: URL(fileURLWithPath: "/tmp/sc1.mp3"), title: "Gamma 1", album: "Show Gamma", duration: 900, kind: .podcast)

        let model = makeModel(tracks: [epA, epB, epC])
        model.presentSessionMix()

        XCTAssertTrue(model.isSessionMixPresented)
        XCTAssertEqual(model.sessionMixPlan.items.count, 2)
        XCTAssertEqual(model.sessionMixPlan.uniqueShowCount, 2)

        let firstID = model.sessionMixPlan.items[0].trackID
        model.toggleSessionMixLock(trackID: firstID)
        XCTAssertTrue(model.sessionMixPlan.items.first?.isLocked == true)

        let secondID = model.sessionMixPlan.items[1].trackID
        model.excludeFromSessionMix(trackID: secondID)
        XCTAssertFalse(model.sessionMixPlan.trackIDs.contains(secondID))

        model.resetSessionMixOverrides()
        XCTAssertFalse(model.hasSessionMixOverrides)

        let queued = model.replaceUpNextWithSessionMix()
        XCTAssertGreaterThan(queued, 0)

        let savedID = model.saveSessionMixAsPlaylist(named: "My Morning Mix")
        XCTAssertNotNil(savedID)
        XCTAssertNil(model.saveSessionMixAsPlaylist(named: "My Morning Mix"))
        XCTAssertNotNil(model.sessionMixErrorText)

        XCTAssertTrue(model.playSessionMix())
        XCTAssertEqual(model.currentTrack?.id, model.sessionMixPlan.items.first?.trackID)
    }

    func testTemplateCRUDPersistenceAndCorruptStoreGuard() throws {
        let storeURL = tempDir.appendingPathComponent("library.json")
        let ep = AudioTrack(url: URL(fileURLWithPath: "/tmp/t1.mp3"), title: "Ep 1", album: "Show T", duration: 600, kind: .podcast)
        let fileStore = FileLibraryStore(fileURL: storeURL)
        fileStore.saveLibrary([ep])

        let model = makeModel(tracks: [ep], store: fileStore)
        XCTAssertNil(model.createSessionMixTemplate(named: "   "))
        XCTAssertEqual(model.sessionMixErrorText, "Template name cannot be empty")

        let created = try XCTUnwrap(model.createSessionMixTemplate(named: "Dog Walk", targetMinutes: 25, maxEpisodesPerShow: 1, pace: .quickWins))
        model.updateActiveSessionMixTemplate { $0.targetMinutes = 30 }

        let reloaded = FileLibraryStore(fileURL: storeURL).loadSessionMixPreferences()
        XCTAssertEqual(reloaded.activeTemplate.id, created.id)
        XCTAssertEqual(reloaded.activeTemplate.targetMinutes, 30)

        XCTAssertTrue(model.deleteSessionMixTemplate(id: created.id))

        let corruptURL = tempDir.appendingPathComponent("corrupt.json")
        try Data("bad json".utf8).write(to: corruptURL)
        let corruptStore = FileLibraryStore(fileURL: corruptURL)
        let corruptModel = makeModel(tracks: [], store: corruptStore)
        XCTAssertNotNil(corruptStore.corruptionBackupURL)
        _ = corruptModel.createSessionMixTemplate(named: "Blocked")
        XCTAssertEqual(try String(contentsOf: corruptURL, encoding: .utf8), "bad json")
    }
}
