import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelSourceFolderPersistenceTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("source-folder-ui-\(UUID().uuidString)")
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

    func testImportFolderPersistsSourceFolder() async throws {
        _ = try wav("music/one.wav")
        let model = makeModel(store: FileLibraryStore(fileURL: storeURL))
        await model.importFolder(directory.appendingPathComponent("music"))
        XCTAssertEqual(folderNames(FileLibraryStore(fileURL: storeURL).loadSourceFolders()), ["music"])
        XCTAssertEqual(FileLibraryStore(fileURL: storeURL).loadLibrary().map(\.title), ["one"])
    }

    func testRestartedModelRestoresSourceFoldersAndRescansThemOnRefresh() async throws {
        _ = try wav("music/one.wav")
        let first = makeModel(store: FileLibraryStore(fileURL: storeURL))
        await first.importFolder(directory.appendingPathComponent("music"))
        _ = try wav("music/two.wav")

        let restarted = makeModel(store: FileLibraryStore(fileURL: storeURL))
        XCTAssertEqual(folderNames(restarted.librarySourceFolders), ["music"])
        XCTAssertEqual(restarted.library.map(\.title), ["one"])
        let result = await restarted.refreshLibrary()
        XCTAssertEqual(result.added.map(\.title), ["two"])
        XCTAssertEqual(Set(restarted.library.map(\.title)), ["one", "two"])
        XCTAssertEqual(Set(FileLibraryStore(fileURL: storeURL).loadLibrary().map(\.title)), ["one", "two"])
    }

    func testRestartedModelRestoresFoldersWhenLibraryIsEmpty() async throws {
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("empty"), withIntermediateDirectories: true)
        let store = FileLibraryStore(fileURL: storeURL)
        store.saveSourceFolders([directory.appendingPathComponent("empty")])
        let model = makeModel(store: FileLibraryStore(fileURL: storeURL))
        XCTAssertTrue(model.library.isEmpty)
        XCTAssertEqual(folderNames(model.librarySourceFolders), ["empty"])
        _ = try wav("empty/later.wav")
        let result = await model.refreshLibrary()
        XCTAssertEqual(result.added.map(\.title), ["later"])
    }

    func testRemovingSourceFolderPersistsAndStopsRescanningIt() async throws {
        _ = try wav("music/one.wav")
        _ = try wav("podcasts/episode.wav")
        let model = makeModel(store: FileLibraryStore(fileURL: storeURL))
        await model.importFolder(directory.appendingPathComponent("music"))
        await model.importFolder(directory.appendingPathComponent("podcasts"))
        XCTAssertTrue(model.removeLibrarySourceFolder(directory.appendingPathComponent("music")))
        XCTAssertFalse(model.removeLibrarySourceFolder(directory.appendingPathComponent("music")))
        XCTAssertEqual(folderNames(model.librarySourceFolders), ["podcasts"])
        XCTAssertEqual(folderNames(FileLibraryStore(fileURL: storeURL).loadSourceFolders()), ["podcasts"])

        _ = try wav("music/two.wav")
        _ = try wav("podcasts/bonus.wav")
        let result = await model.refreshLibrary()
        XCTAssertEqual(result.added.map(\.title), ["bonus"])
    }

    func testRemovingSourceFolderThroughSymlinkPathRemovesStoredFolder() async throws {
        _ = try wav("real/one.wav")
        let link = directory.appendingPathComponent("linked")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: directory.appendingPathComponent("real"))
        let model = makeModel(store: FileLibraryStore(fileURL: storeURL))
        await model.importFolder(directory.appendingPathComponent("real"))
        XCTAssertTrue(model.removeLibrarySourceFolder(link))
        XCTAssertTrue(model.librarySourceFolders.isEmpty)
        XCTAssertTrue(FileLibraryStore(fileURL: storeURL).loadSourceFolders().isEmpty)
    }

    func testImportingSymlinkAndRealFolderRemembersOneSourceFolder() async throws {
        _ = try wav("real/one.wav")
        let link = directory.appendingPathComponent("linked")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: directory.appendingPathComponent("real"))
        let model = makeModel(store: FileLibraryStore(fileURL: storeURL))
        await model.importFolder(directory.appendingPathComponent("real"))
        await model.importFolder(link)
        XCTAssertEqual(model.librarySourceFolders.count, 1)
        XCTAssertEqual(FileLibraryStore(fileURL: storeURL).loadSourceFolders().count, 1)
        XCTAssertEqual(model.library.count, 1)
    }

    func testAddLibrarySourceFolderPersistsWithoutImporting() throws {
        _ = try wav("music/one.wav")
        let model = makeModel(store: FileLibraryStore(fileURL: storeURL))
        XCTAssertTrue(model.addLibrarySourceFolder(directory.appendingPathComponent("music")))
        XCTAssertFalse(model.addLibrarySourceFolder(directory.appendingPathComponent("music/")))
        XCTAssertTrue(model.library.isEmpty)
        XCTAssertEqual(folderNames(FileLibraryStore(fileURL: storeURL).loadSourceFolders()), ["music"])
    }

    func testPruneAndLibraryEditsKeepStoredSourceFolders() async throws {
        let one = try wav("music/one.wav")
        _ = try wav("music/two.wav")
        let model = makeModel(store: FileLibraryStore(fileURL: storeURL))
        await model.importFolder(directory.appendingPathComponent("music"))
        try FileManager.default.removeItem(at: one)
        XCTAssertEqual(model.pruneMissingLibraryTracks().count, 1)
        let remaining = try XCTUnwrap(model.library.first)
        XCTAssertTrue(model.removeFromLibrary(trackID: remaining.id))
        XCTAssertEqual(folderNames(FileLibraryStore(fileURL: storeURL).loadSourceFolders()), ["music"])
        XCTAssertEqual(folderNames(makeModel(store: FileLibraryStore(fileURL: storeURL)).librarySourceFolders), ["music"])
    }

    func testRefreshPersistsSourceFoldersForInMemoryStore() async throws {
        _ = try wav("music/one.wav")
        let store = InMemoryLibraryStore()
        let model = makeModel(store: store)
        await model.importFolder(directory.appendingPathComponent("music"))
        await model.refreshLibrary()
        XCTAssertEqual(folderNames(store.loadSourceFolders()), ["music"])
    }

    func testModelWithoutStoreKeepsSourceFoldersInMemory() async throws {
        _ = try wav("music/one.wav")
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()))
        await model.importFolder(directory.appendingPathComponent("music"))
        XCTAssertTrue(model.addLibrarySourceFolder(directory.appendingPathComponent("other")) || model.librarySourceFolders.count == 2)
        XCTAssertTrue(model.removeLibrarySourceFolder(directory.appendingPathComponent("other")))
        XCTAssertEqual(folderNames(model.librarySourceFolders), ["music"])
    }
}
