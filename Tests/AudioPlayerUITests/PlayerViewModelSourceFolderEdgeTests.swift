import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelSourceFolderEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("source-folder-ui-edge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private var storeURL: URL {
        directory.appendingPathComponent("store/library.json")
    }

    private func wav(_ relative: String) throws -> URL {
        let url = directory.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try SilentWAV.data(duration: 1).write(to: url)
        return url
    }

    private func folderNames(_ folders: [URL]) -> [String] {
        folders.map { $0.resolvingSymlinksInPath().lastPathComponent }.sorted()
    }

    private func makeModel(store: any LibraryStore) -> PlayerViewModel {
        PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()), libraryStore: store)
    }

    func testRestartedModelKeepsDeletedSourceFolderAndReportsItOnRefresh() async throws {
        _ = try wav("music/one.wav")
        let first = makeModel(store: FileLibraryStore(fileURL: storeURL))
        await first.importFolder(directory.appendingPathComponent("music"))
        try FileManager.default.removeItem(at: directory.appendingPathComponent("music"))

        let restarted = makeModel(store: FileLibraryStore(fileURL: storeURL))
        XCTAssertEqual(folderNames(restarted.librarySourceFolders), ["music"])
        XCTAssertEqual(restarted.library.map(\.title), ["one"])
        XCTAssertEqual(restarted.missingLibraryTrackCount, 1)
        let result = await restarted.refreshLibrary()
        XCTAssertEqual(result.rejections.map(\.reason), [.missingFile])
        XCTAssertEqual(result.removed.map(\.title), ["one"])
        XCTAssertTrue(result.added.isEmpty)
        XCTAssertTrue(restarted.library.isEmpty)
        XCTAssertEqual(folderNames(FileLibraryStore(fileURL: storeURL).loadSourceFolders()), ["music"])
    }

    func testRemovingDeletedSourceFolderPersistsRemoval() async throws {
        let store = FileLibraryStore(fileURL: storeURL)
        store.saveSourceFolders([directory.appendingPathComponent("gone")])
        let model = makeModel(store: FileLibraryStore(fileURL: storeURL))
        XCTAssertEqual(folderNames(model.librarySourceFolders), ["gone"])
        XCTAssertTrue(model.removeLibrarySourceFolder(directory.appendingPathComponent("gone")))
        XCTAssertTrue(makeModel(store: FileLibraryStore(fileURL: storeURL)).librarySourceFolders.isEmpty)
    }

    func testRemovingUnknownSourceFolderReturnsFalseAndKeepsStoredFolders() async throws {
        _ = try wav("music/one.wav")
        let model = makeModel(store: FileLibraryStore(fileURL: storeURL))
        await model.importFolder(directory.appendingPathComponent("music"))
        XCTAssertFalse(model.removeLibrarySourceFolder(directory.appendingPathComponent("unknown")))
        XCTAssertEqual(folderNames(model.librarySourceFolders), ["music"])
        XCTAssertEqual(folderNames(FileLibraryStore(fileURL: storeURL).loadSourceFolders()), ["music"])
    }

    func testRestoredDuplicateSourceFoldersAreDeduplicatedOnStart() throws {
        let real = directory.appendingPathComponent("real")
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        let link = directory.appendingPathComponent("linked")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        let json = #"{"version":1,"tracks":[],"sourceFolders":["\#(real.absoluteString)","\#(link.absoluteString)"]}"#
        try FileManager.default.createDirectory(at: storeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(json.utf8).write(to: storeURL)
        let model = makeModel(store: FileLibraryStore(fileURL: storeURL))
        XCTAssertEqual(model.librarySourceFolders.count, 1)
    }

    func testCorruptedStoreStartsModelWithEmptyLibraryAndNoSourceFolders() throws {
        try FileManager.default.createDirectory(at: storeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{broken".utf8).write(to: storeURL)
        let store = FileLibraryStore(fileURL: storeURL)
        let model = makeModel(store: store)
        XCTAssertTrue(model.library.isEmpty)
        XCTAssertTrue(model.librarySourceFolders.isEmpty)
        XCTAssertTrue(store.recoveredFromCorruption)
    }

    func testImportAfterCorruptedStorePersistsNewFoldersAndTracks() async throws {
        _ = try wav("music/one.wav")
        try FileManager.default.createDirectory(at: storeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{broken".utf8).write(to: storeURL)
        let model = makeModel(store: FileLibraryStore(fileURL: storeURL))
        await model.importFolder(directory.appendingPathComponent("music"))
        let reloaded = FileLibraryStore(fileURL: storeURL)
        XCTAssertEqual(reloaded.loadLibrary().map(\.title), ["one"])
        XCTAssertEqual(folderNames(reloaded.loadSourceFolders()), ["music"])
    }

    func testLegacyTrackArrayStoreRestoresTracksWithoutSourceFolders() throws {
        let track = AudioTrack(url: try wav("legacy.wav"), title: "legacy")
        try FileManager.default.createDirectory(at: storeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode([StoredTrack(track)]).write(to: storeURL)
        let model = makeModel(store: FileLibraryStore(fileURL: storeURL))
        XCTAssertEqual(model.library, [track])
        XCTAssertTrue(model.librarySourceFolders.isEmpty)
    }

    func testExplicitLibraryArgumentStillRestoresStoredSourceFolders() async throws {
        _ = try wav("music/one.wav")
        let store = FileLibraryStore(fileURL: storeURL)
        store.saveSourceFolders([directory.appendingPathComponent("music")])
        let explicit = AudioTrack(url: try wav("explicit.wav"), title: "explicit")
        let model = PlayerViewModel(
            library: [explicit],
            controller: PlaybackController(engine: StubAudioEngine()),
            libraryStore: FileLibraryStore(fileURL: storeURL)
        )
        XCTAssertEqual(model.library, [explicit])
        XCTAssertEqual(folderNames(model.librarySourceFolders), ["music"])
    }

    func testRemovingAllSourceFoldersMakesRefreshOnlyPruneMissingTracks() async throws {
        let one = try wav("music/one.wav")
        let model = makeModel(store: FileLibraryStore(fileURL: storeURL))
        await model.importFolder(directory.appendingPathComponent("music"))
        XCTAssertTrue(model.removeLibrarySourceFolder(directory.appendingPathComponent("music")))
        _ = try wav("music/two.wav")
        try FileManager.default.removeItem(at: one)
        let result = await model.refreshLibrary()
        XCTAssertEqual(result.removed.map(\.title), ["one"])
        XCTAssertTrue(result.added.isEmpty)
        XCTAssertTrue(model.library.isEmpty)
        XCTAssertTrue(FileLibraryStore(fileURL: storeURL).loadSourceFolders().isEmpty)
    }

    func testRefreshAfterRemovingOneFolderKeepsRemainingFoldersStored() async throws {
        _ = try wav("music/one.wav")
        _ = try wav("podcasts/episode.wav")
        let model = makeModel(store: FileLibraryStore(fileURL: storeURL))
        await model.importFolder(directory.appendingPathComponent("music"))
        await model.importFolder(directory.appendingPathComponent("podcasts"))
        XCTAssertTrue(model.removeLibrarySourceFolder(directory.appendingPathComponent("podcasts")))
        await model.refreshLibrary()
        XCTAssertEqual(folderNames(FileLibraryStore(fileURL: storeURL).loadSourceFolders()), ["music"])
        XCTAssertEqual(folderNames(makeModel(store: FileLibraryStore(fileURL: storeURL)).librarySourceFolders), ["music"])
    }
}
