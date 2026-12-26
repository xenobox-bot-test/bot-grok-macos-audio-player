import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelEpisodeDigestTests: XCTestCase {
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
        chapters: [Chapter] = [],
        bookmarks: [Bookmark] = [],
        store: (any LibraryStore)? = nil
    ) -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(
            library: tracks,
            controller: controller,
            chapters: chapters,
            bookmarks: bookmarks,
            libraryStore: store ?? InMemoryLibraryStore(tracks: tracks)
        )
    }

    func testPresentPresetExportFileAndCopyWorkEndToEnd() throws {
        let u1 = tempDir.appendingPathComponent("ep1.mp3")
        try Data(repeating: 1, count: 64).write(to: u1)
        let track = AudioTrack(url: u1, title: "Design Systems Ep 4", album: "UI Craft", duration: 1500, kind: .podcast)
        let chapter = Chapter(trackID: track.id, title: "Typography", startTime: 120)
        let bookmark = Bookmark(trackID: track.id, title: "Grid Tip", time: 300, note: "Use 8pt spacing")

        let store = InMemoryLibraryStore(tracks: [track])
        let model = makeModel(tracks: [track], chapters: [chapter], bookmarks: [bookmark], store: store)
        model.presentEpisodeDigest()

        XCTAssertTrue(model.isEpisodeDigestPresented)
        XCTAssertEqual(model.episodeDigestOutput.includedEpisodeCount, 1)
        XCTAssertEqual(model.episodeDigestOutput.totalBookmarkCount, 1)

        let preset = try XCTUnwrap(model.saveEpisodeDigestPreset(name: "Study Markdown"))
        XCTAssertEqual(model.episodeDigestPreferences.presets.count, 1)

        model.setEpisodeDigestFormat(.json)
        XCTAssertEqual(model.episodeDigestOutput.format, .json)

        XCTAssertTrue(model.applyEpisodeDigestPreset(id: preset.id))
        XCTAssertEqual(model.episodeDigestOutput.format, .markdown)

        let copied = try XCTUnwrap(model.copyEpisodeDigestToClipboard())
        XCTAssertTrue(copied.contains("Design Systems Ep 4"))
        XCTAssertTrue(copied.contains("Grid Tip"))

        let exportURL = tempDir.appendingPathComponent("digest.md")
        let exportResult = model.exportEpisodeDigest(to: exportURL)
        guard case .success(let writtenURL) = exportResult else {
            return XCTFail("Expected file export success")
        }
        let diskText = try String(contentsOf: writtenURL, encoding: .utf8)
        XCTAssertTrue(diskText.contains("Design Systems Ep 4"))
        XCTAssertEqual(store.loadEpisodeDigestPreferences().presets.count, 1)
    }

    func testEmptyScopeErrorAndCorruptStoreGuard() throws {
        let storeURL = tempDir.appendingPathComponent("library.json")
        let u1 = tempDir.appendingPathComponent("ep2.mp3")
        try Data(repeating: 2, count: 64).write(to: u1)
        let track = AudioTrack(url: u1, title: "Plain Ep", duration: 600, kind: .podcast)

        let fileStore = FileLibraryStore(fileURL: storeURL)
        let model = makeModel(tracks: [track], store: fileStore)
        model.presentEpisodeDigest()
        XCTAssertNil(model.copyEpisodeDigestToClipboard())
        XCTAssertNotNil(model.episodeDigestErrorText)

        model.setEpisodeDigestScope(.customSelection)
        model.toggleEpisodeDigestCustomTrack(track.id)
        XCTAssertEqual(model.episodeDigestOutput.includedEpisodeCount, 1)
        XCTAssertNotNil(model.saveEpisodeDigestPreset(name: "Custom Export"))

        let reloaded = FileLibraryStore(fileURL: storeURL).loadEpisodeDigestPreferences()
        XCTAssertEqual(reloaded.presets.count, 1)

        let corruptURL = tempDir.appendingPathComponent("corrupt.json")
        try Data("bad-json".utf8).write(to: corruptURL)
        let corruptStore = FileLibraryStore(fileURL: corruptURL)
        _ = corruptStore.loadLibrary()
        XCTAssertNotNil(corruptStore.corruptionBackupURL)

        let corruptModel = makeModel(tracks: [track], store: corruptStore)
        _ = corruptModel.saveEpisodeDigestPreset(name: "Blocked")
        XCTAssertTrue(corruptStore.loadEpisodeDigestPreferences().presets.isEmpty)
    }
}
