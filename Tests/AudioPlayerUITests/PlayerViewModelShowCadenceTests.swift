import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelShowCadenceTests: XCTestCase {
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

    private func createDatedFile(_ name: String, modifiedAt: Date) throws -> URL {
        let url = tempDir.appendingPathComponent(name)
        try Data(repeating: 1, count: 64).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: modifiedAt], ofItemAtPath: url.path)
        return url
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

    func testAnalyzeOverrideQueuePlayAndCopyWorkEndToEnd() throws {
        let now = Date(timeIntervalSince1970: 1_750_000_000)
        let url1 = try createDatedFile("w1.mp3", modifiedAt: now.addingTimeInterval(-14 * 86_400))
        let url2 = try createDatedFile("w2.mp3", modifiedAt: now.addingTimeInterval(-7 * 86_400))
        let url3 = try createDatedFile("w3.mp3", modifiedAt: now.addingTimeInterval(-1 * 86_400))

        let ep1 = AudioTrack(url: url1, title: "Tech Ep 1", album: "Weekly Tech", duration: 2400, kind: .podcast)
        let ep2 = AudioTrack(url: url2, title: "Tech Ep 2", album: "Weekly Tech", duration: 2400, kind: .podcast)
        let ep3 = AudioTrack(url: url3, title: "Tech Ep 3", album: "Weekly Tech", duration: 2400, kind: .podcast)

        let store = InMemoryLibraryStore(tracks: [ep1, ep2, ep3])
        let model = makeModel(tracks: [ep1, ep2, ep3], store: store)
        model.presentShowCadence(now: now)

        XCTAssertTrue(model.isShowCadencePresented)
        let entry = try XCTUnwrap(model.showCadenceReport.entries.first)
        XCTAssertEqual(entry.detectedCadence, .weekly)
        XCTAssertEqual(entry.health, .growing)
        XCTAssertEqual(entry.oldestUnplayedTrackID, ep1.id)
        XCTAssertEqual(model.showCadenceButtonTitle, "Cadence (1)")

        XCTAssertTrue(model.queueOldestUnplayedFromCadenceShow(showKey: entry.showKey))
        XCTAssertTrue(model.playOldestUnplayedFromCadenceShow(showKey: entry.showKey))
        XCTAssertEqual(model.currentTrack?.id, ep1.id)

        model.setShowCadenceOverride(
            showKey: entry.showKey,
            showName: entry.showName,
            cadence: .hiatus,
            isOnHiatus: true,
            now: now
        )
        XCTAssertEqual(model.showCadenceReport.entries.first?.health, .hiatus)
        XCTAssertEqual(store.loadShowCadencePreferences().overrides.count, 1)

        model.clearShowCadenceOverride(showKey: entry.showKey, now: now)
        XCTAssertEqual(model.showCadenceReport.entries.first?.health, .growing)

        let markdown = model.copyShowCadenceMarkdown()
        XCTAssertTrue(markdown.contains("Weekly Tech"))
    }

    func testFileLibraryStorePersistenceAndCorruptStoreGuard() throws {
        let storeURL = tempDir.appendingPathComponent("library.json")
        let ep = AudioTrack(url: URL(fileURLWithPath: "/tmp/c1.mp3"), title: "Ep 1", album: "Show C", duration: 1200, kind: .podcast)
        let fileStore = FileLibraryStore(fileURL: storeURL)
        fileStore.saveLibrary([ep])

        let model = makeModel(tracks: [ep], store: fileStore)
        model.setShowCadenceLookbackWeeks(8)
        model.setShowCadenceSortOrder(.unplayedDurationDescending)

        let reloaded = FileLibraryStore(fileURL: storeURL).loadShowCadencePreferences()
        XCTAssertEqual(reloaded.lookbackWeeks, 8)
        XCTAssertEqual(reloaded.sortOrder, .unplayedDurationDescending)

        let corruptURL = tempDir.appendingPathComponent("corrupt.json")
        try Data("{corrupt".utf8).write(to: corruptURL)
        let corruptStore = FileLibraryStore(fileURL: corruptURL)
        let corruptModel = makeModel(tracks: [], store: corruptStore)
        XCTAssertNotNil(corruptStore.corruptionBackupURL)
        corruptModel.setShowCadenceLookbackWeeks(2)
        XCTAssertEqual(try String(contentsOf: corruptURL, encoding: .utf8), "{corrupt")
    }
}
