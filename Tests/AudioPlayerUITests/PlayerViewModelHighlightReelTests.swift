import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelHighlightReelTests: XCTestCase {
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

    private func makeModel(
        tracks: [AudioTrack],
        bookmarks: [Bookmark] = [],
        store: (any LibraryStore)? = nil
    ) -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(
            library: tracks,
            controller: controller,
            bookmarks: bookmarks,
            libraryStore: store ?? InMemoryLibraryStore(tracks: tracks)
        )
    }

    func testCreateCaptureImportPlayQueueExportAndPersistence() throws {
        let storeURL = tempDir.appendingPathComponent("library.json")
        let track1 = AudioTrack(url: tempDir.appendingPathComponent("ep1.mp3"), title: "Episode 1", album: "Pod A", duration: 600, kind: .podcast)
        let track2 = AudioTrack(url: tempDir.appendingPathComponent("ep2.mp3"), title: "Episode 2", album: "Pod B", duration: 900, kind: .podcast)
        let bookmark = Bookmark(trackID: track2.id, title: "Great Quote", time: 180, note: "Worth saving")

        let fileStore = FileLibraryStore(fileURL: storeURL)
        let model = makeModel(tracks: [track1, track2], bookmarks: [bookmark], store: fileStore)
        model.presentHighlightReelStudio()
        XCTAssertTrue(model.isHighlightReelPresented)

        let reel = try XCTUnwrap(model.createHighlightReel(title: "Weekly Best", category: .quotes))
        XCTAssertEqual(model.highlightReelButtonTitle, "Reels (1)")

        XCTAssertTrue(model.playFromLibrary(trackID: track1.id))
        XCTAssertTrue(model.seek(to: 90))
        let captured = try XCTUnwrap(model.captureCurrentTrackHighlight(toReelID: reel.id, quoteText: "Captured live", speakerName: "Host"))
        XCTAssertEqual(captured.startTime, 90)
        XCTAssertEqual(captured.endTime, 120)

        let importedCount = model.importBookmarksIntoHighlightReel(reelID: reel.id)
        XCTAssertEqual(importedCount, 1)
        XCTAssertEqual(model.selectedHighlightReel?.segments.count, 2)

        XCTAssertTrue(model.playHighlightSegment(captured))
        XCTAssertEqual(model.currentTrack?.id, track1.id)

        let queued = model.queueHighlightReelTracks(reelID: reel.id)
        XCTAssertEqual(queued, 1)
        XCTAssertEqual(model.queue.count, 2)

        let md = try XCTUnwrap(model.copyHighlightReelMarkdown(reelID: reel.id))
        XCTAssertTrue(md.contains("Captured live"))

        let json = try XCTUnwrap(model.copyHighlightReelJSON(reelID: reel.id))
        let importedReel = try XCTUnwrap(model.importHighlightReelJSON(json))
        XCTAssertEqual(importedReel.title, "Weekly Best (2)")

        let reloaded = FileLibraryStore(fileURL: storeURL).loadHighlightReelPreferences()
        XCTAssertEqual(reloaded.reels.count, 2)
    }

    func testValidationErrorsAndCorruptStoreGuard() throws {
        let corruptURL = tempDir.appendingPathComponent("corrupt.json")
        try Data("invalid".utf8).write(to: corruptURL)
        let corruptStore = FileLibraryStore(fileURL: corruptURL)
        _ = corruptStore.loadLibrary()
        XCTAssertNotNil(corruptStore.corruptionBackupURL)

        let track = AudioTrack(url: tempDir.appendingPathComponent("ep.mp3"), title: "Ep", duration: 300, kind: .podcast)
        let model = makeModel(tracks: [track], store: corruptStore)

        XCTAssertNil(model.createHighlightReel(title: "   "))
        XCTAssertNotNil(model.highlightReelErrorText)

        let reel = try XCTUnwrap(model.createHighlightReel(title: "Guard Test"))
        XCTAssertNil(model.captureCurrentTrackHighlight(toReelID: reel.id))
        XCTAssertNotNil(model.highlightReelErrorText)

        XCTAssertTrue(corruptStore.loadHighlightReelPreferences().reels.isEmpty)
    }
}
