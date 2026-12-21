import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelLibraryRefreshEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("library-refresh-ui-edge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func wav(_ relative: String) throws -> URL {
        let url = directory.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try SilentWAV.data(duration: 1).write(to: url)
        return url
    }

    private func names(_ tracks: [AudioTrack]) -> [String] {
        tracks.map { $0.url.resolvingSymlinksInPath().lastPathComponent }.sorted()
    }

    func testPruneWithNothingMissingReturnsEmptyAndKeepsLibrary() async throws {
        _ = try wav("one.wav")
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()))
        await model.importFolder(directory)
        XCTAssertTrue(model.pruneMissingLibraryTracks().isEmpty)
        XCTAssertEqual(model.library.count, 1)
        XCTAssertEqual(model.missingLibraryTrackCount, 0)
    }

    func testRefreshSummaryTextIsNilBeforeRefreshAndDescribesChangesAfter() async throws {
        let one = try wav("one.wav")
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()))
        XCTAssertNil(model.refreshSummaryText)
        await model.importFolder(directory)
        _ = try wav("two.wav")
        try FileManager.default.removeItem(at: one)
        await model.refreshLibrary()
        XCTAssertEqual(model.refreshSummaryText, "Removed 1, added 1")
        XCTAssertEqual(names(model.library), ["two.wav"])
    }

    func testRefreshWithoutRememberedSourceFoldersOnlyPrunesMissingTracks() async throws {
        let kept = try wav("kept.wav")
        let gone = directory.appendingPathComponent("gone.wav")
        let store = InMemoryLibraryStore(tracks: [
            AudioTrack(url: kept, title: "kept"),
            AudioTrack(url: gone, title: "gone")
        ])
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()), libraryStore: store)
        XCTAssertEqual(model.library.count, 2)
        XCTAssertTrue(model.librarySourceFolders.isEmpty)
        _ = try wav("unseen.wav")
        let result = await model.refreshLibrary()
        XCTAssertEqual(result.removed.map(\.title), ["gone"])
        XCTAssertTrue(result.added.isEmpty)
        XCTAssertEqual(model.library.map(\.title), ["kept"])
        XCTAssertEqual(store.loadLibrary().map(\.title), ["kept"])
    }

    func testRefreshWithDeletedSourceFolderKeepsTracksOutsideIt() async throws {
        _ = try wav("outside.wav")
        _ = try wav("source/inside.wav")
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()))
        await model.importFolder(directory)
        XCTAssertEqual(model.library.count, 2)
        try FileManager.default.removeItem(at: directory.appendingPathComponent("source"))
        let result = await model.refreshLibrary()
        XCTAssertEqual(result.removed.map(\.title), ["inside"])
        XCTAssertEqual(names(model.library), ["outside.wav"])
    }

    func testNonRecursiveRefreshDoesNotAddNestedFiles() async throws {
        _ = try wav("top.wav")
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()))
        await model.importFolder(directory)
        _ = try wav("nested/deep.wav")
        let shallow = await model.refreshLibrary(recursive: false)
        XCTAssertTrue(shallow.added.isEmpty)
        XCTAssertEqual(names(model.library), ["top.wav"])
        let deep = await model.refreshLibrary()
        XCTAssertEqual(deep.added.map(\.title), ["deep"])
        XCTAssertEqual(names(model.library), ["deep.wav", "top.wav"])
    }

    func testFolderImportedThroughSymlinkAndRealPathIsRememberedSeparatelyButAddsNoDuplicates() async throws {
        _ = try wav("real/one.wav")
        let real = directory.appendingPathComponent("real")
        let link = directory.appendingPathComponent("linked")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()))
        await model.importFolder(real)
        await model.importFolder(link)
        XCTAssertEqual(model.library.count, 1)
        _ = try wav("real/two.wav")
        let result = await model.refreshLibrary()
        XCTAssertEqual(result.added.map(\.title), ["two"])
        XCTAssertEqual(names(model.library), ["one.wav", "two.wav"])
    }

    func testPruningCurrentlyPlayingMissingTrackRemovesItFromLibraryOnly() async throws {
        let playing = try wav("playing.wav")
        _ = try wav("other.wav")
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()))
        await model.importFolder(directory)
        let track = try XCTUnwrap(model.library.first { $0.url.lastPathComponent == "playing.wav" })
        XCTAssertTrue(model.playFromLibrary(trackID: track.id))
        try FileManager.default.removeItem(at: playing)
        let removed = model.pruneMissingLibraryTracks()
        XCTAssertEqual(removed.map(\.id), [track.id])
        XCTAssertFalse(model.library.contains { $0.id == track.id })
        XCTAssertTrue(model.queue.contains { $0.id == track.id })
        XCTAssertEqual(model.currentTrack?.id, track.id)
        XCTAssertTrue(model.isPlaying)
    }

    func testRefreshRemovesQueuedMissingTrackFromLibraryAndKeepsQueueEntry() async throws {
        let queued = try wav("queued.wav")
        _ = try wav("other.wav")
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()))
        await model.importFolder(directory)
        let track = try XCTUnwrap(model.library.first { $0.url.lastPathComponent == "queued.wav" })
        XCTAssertTrue(model.enqueueFromLibrary(trackID: track.id))
        try FileManager.default.removeItem(at: queued)
        let result = await model.refreshLibrary()
        XCTAssertEqual(result.removed.map(\.id), [track.id])
        XCTAssertEqual(names(model.library), ["other.wav"])
        XCTAssertEqual(model.queue.map(\.id), [track.id])
    }
}
