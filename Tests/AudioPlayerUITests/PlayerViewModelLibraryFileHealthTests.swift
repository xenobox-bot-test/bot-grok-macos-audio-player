import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelLibraryFileHealthTests: XCTestCase {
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
        try Data(repeating: 7, count: bytes).write(to: url)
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

    func testScanRelinkIgnoreAndBulkRemoveWorkEndToEnd() throws {
        let healthyURL = try createFile("healthy.mp3", bytes: 4096)
        let replacementURL = try createFile("replacement.mp3", bytes: 2048)
        let emptyURL = try createFile("empty.mp3", bytes: 0)
        let missingURL = tempDir.appendingPathComponent("missing.mp3")

        let healthy = AudioTrack(url: healthyURL, title: "Healthy", album: "Daily", duration: 600, kind: .podcast)
        let empty = AudioTrack(url: emptyURL, title: "Empty", album: "Daily", duration: 600, kind: .podcast)
        let missing = AudioTrack(url: missingURL, title: "Missing", album: "Daily", duration: 600, kind: .podcast)

        let store = InMemoryLibraryStore(tracks: [healthy, empty, missing])
        let model = makeModel(tracks: [healthy, empty, missing], store: store)

        model.presentLibraryFileHealth()
        XCTAssertTrue(model.isLibraryFileHealthPresented)
        XCTAssertEqual(model.libraryFileHealthReport.issueCount, 2)
        XCTAssertEqual(model.libraryFileHealthButtonTitle, "File Health (2)")

        XCTAssertTrue(model.setLibraryFileHealthIgnored(true, for: empty.id))
        XCTAssertEqual(model.libraryFileHealthReport.issueCount, 1)
        XCTAssertEqual(model.libraryFileHealthReport.ignoredIssueCount, 1)
        XCTAssertEqual(store.loadFileHealthSettings().ignoredTrackIDs, [empty.id])

        XCTAssertFalse(model.relinkLibraryTrack(trackID: missing.id, to: tempDir.appendingPathComponent("still-gone.mp3")))
        XCTAssertEqual(model.libraryFileHealthErrorText, LibraryFileHealthRelinkError.replacementMissing.message)

        XCTAssertTrue(model.relinkLibraryTrack(trackID: missing.id, to: replacementURL))
        XCTAssertEqual(model.libraryFileHealthReport.issueCount, 0)
        XCTAssertEqual(model.libraryFileHealthReport.healthyCount, 2)
        XCTAssertEqual(model.library.first(where: { $0.id == missing.id })?.url.lastPathComponent, "replacement.mp3")

        let restored = model.resetIgnoredLibraryFileHealthWarnings()
        XCTAssertEqual(restored, 1)
        XCTAssertEqual(model.libraryFileHealthReport.issueCount, 1)

        let removed = model.removeAllBrokenLibraryTracks()
        XCTAssertEqual(removed, 1)
        XCTAssertEqual(model.library.count, 2)
        XCTAssertEqual(model.libraryFileHealthReport.issueCount, 0)
    }

    func testCorruptedFileStoreIsNotOverwrittenWhenSavingFileHealthSettings() throws {
        let missingURL = tempDir.appendingPathComponent("missing.mp3")
        let track = AudioTrack(url: missingURL, title: "Missing", album: "Daily", duration: 600, kind: .podcast)

        let storeURL = tempDir.appendingPathComponent("library.json")
        let corrupted = Data("{broken".utf8)
        try corrupted.write(to: storeURL)

        let fileStore = FileLibraryStore(fileURL: storeURL)
        _ = fileStore.loadLibrary()
        XCTAssertNotNil(fileStore.corruptionBackupURL)

        let model = makeModel(tracks: [track], store: fileStore)
        XCTAssertTrue(model.setLibraryFileHealthIgnored(true, for: track.id))
        XCTAssertEqual(try Data(contentsOf: storeURL), corrupted)
    }
}
