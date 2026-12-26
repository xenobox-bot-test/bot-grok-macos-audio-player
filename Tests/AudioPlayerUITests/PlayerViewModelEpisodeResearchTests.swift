import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelEpisodeResearchTests: XCTestCase {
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

    func testCaptureCycleJumpExportImportAndPersistence() throws {
        let storeURL = tempDir.appendingPathComponent("library.json")
        let track = AudioTrack(url: tempDir.appendingPathComponent("ep.mp3"), title: "AI Deep Dive", album: "Tech Lab", duration: 1800, kind: .podcast)
        let fileStore = FileLibraryStore(fileURL: storeURL)
        let model = makeModel(tracks: [track], store: fileStore)

        model.presentEpisodeResearch()
        XCTAssertTrue(model.isEpisodeResearchPresented)

        XCTAssertTrue(model.playFromLibrary(trackID: track.id))
        XCTAssertTrue(model.seek(to: 310))

        let item = try XCTUnwrap(model.captureCurrentTrackResearchItem(
            kind: .book,
            priority: .high,
            headline: "Designing Data-Intensive Applications",
            detail: "Recommended for storage internals",
            sourceURLString: "https://dataintensive.net",
            tagsText: "systems, database"
        ))
        XCTAssertEqual(item.timestampSeconds, 310)
        XCTAssertEqual(model.episodeResearchButtonTitle, "Research (1)")

        XCTAssertTrue(model.cycleEpisodeResearchStatus(id: item.id))
        XCTAssertEqual(model.episodeResearchStats.verifiedCount, 1)

        XCTAssertTrue(model.jumpToResearchItem(item))
        XCTAssertEqual(model.currentTrack?.id, track.id)

        let md = try XCTUnwrap(model.copyEpisodeResearchMarkdown())
        XCTAssertTrue(md.contains("Designing Data-Intensive Applications"))

        let csv = try XCTUnwrap(model.copyEpisodeResearchCSV())
        XCTAssertTrue(csv.contains("Tech Lab"))

        let json = try XCTUnwrap(model.copyEpisodeResearchJSON())
        XCTAssertTrue(model.deleteEpisodeResearchItem(id: item.id))
        XCTAssertEqual(model.episodeResearchPreferences.items.count, 0)

        let imported = try XCTUnwrap(model.importEpisodeResearchJSON(json))
        XCTAssertEqual(imported, 1)

        let reloaded = FileLibraryStore(fileURL: storeURL).loadEpisodeResearchPreferences()
        XCTAssertEqual(reloaded.items.count, 1)
    }

    func testValidationErrorsAndCorruptStoreGuard() throws {
        let corruptURL = tempDir.appendingPathComponent("corrupt.json")
        try Data("bad".utf8).write(to: corruptURL)
        let corruptStore = FileLibraryStore(fileURL: corruptURL)
        _ = corruptStore.loadLibrary()
        XCTAssertNotNil(corruptStore.corruptionBackupURL)

        let track = AudioTrack(url: tempDir.appendingPathComponent("ep.mp3"), title: "Ep", duration: 600, kind: .podcast)
        let model = makeModel(tracks: [track], store: corruptStore)

        XCTAssertNil(model.captureCurrentTrackResearchItem(headline: "No track playing"))
        XCTAssertNotNil(model.episodeResearchErrorText)

        XCTAssertNotNil(model.addEpisodeResearchItem(trackID: track.id, timestampSeconds: 15, headline: "Saved in memory"))
        XCTAssertTrue(corruptStore.loadEpisodeResearchPreferences().items.isEmpty)
    }
}
