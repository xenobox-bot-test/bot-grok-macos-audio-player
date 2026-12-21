import XCTest
@testable import AudioPlayerCore

@MainActor
private final class TracksOnlyLibraryStore: LibraryStore {
    private var tracks: [AudioTrack] = []

    func loadLibrary() -> [AudioTrack] {
        tracks
    }

    func saveLibrary(_ tracks: [AudioTrack]) {
        self.tracks = tracks
    }
}

@MainActor
final class LibrarySourceFolderEdgeCaseTests: XCTestCase {
    private var directory: URL!
    private var sampleTracks: [AudioTrack] = []

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("source-folder-edge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        sampleTracks = [
            AudioTrack(url: directory.appendingPathComponent("a.wav"), title: "a", duration: 10),
            AudioTrack(url: directory.appendingPathComponent("b.mp3"), title: "b", artist: "Artist", duration: 20, kind: .podcast)
        ]
    }

    override func tearDown() async throws {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: directory.appendingPathComponent("locked").path)
        try? FileManager.default.removeItem(at: directory)
    }

    private var storeURL: URL {
        directory.appendingPathComponent("library.json")
    }

    private func folderNames(_ folders: [URL]) -> [String] {
        folders.map { $0.resolvingSymlinksInPath().lastPathComponent }
    }

    func testSavingEmptySourceFoldersClearsThemAndKeepsTracks() {
        let store = FileLibraryStore(fileURL: storeURL)
        store.saveLibrary(sampleTracks)
        store.saveSourceFolders([directory.appendingPathComponent("Music")])
        store.saveSourceFolders([])
        let reloaded = FileLibraryStore(fileURL: storeURL)
        XCTAssertEqual(reloaded.loadLibrary(), sampleTracks)
        XCTAssertTrue(reloaded.loadSourceFolders().isEmpty)
    }

    func testSavingEmptyLibraryKeepsSourceFolders() {
        let store = FileLibraryStore(fileURL: storeURL)
        store.saveLibrary(sampleTracks)
        store.saveSourceFolders([directory.appendingPathComponent("Music"), directory.appendingPathComponent("Podcasts")])
        store.saveLibrary([])
        let reloaded = FileLibraryStore(fileURL: storeURL)
        XCTAssertTrue(reloaded.loadLibrary().isEmpty)
        XCTAssertEqual(folderNames(reloaded.loadSourceFolders()), ["Music", "Podcasts"])
    }

    func testSourceFolderOrderIsPreservedAfterDeduplication() {
        let store = FileLibraryStore(fileURL: storeURL)
        let folders = ["c", "a", "b", "a", "c"].map { directory.appendingPathComponent($0) }
        store.saveSourceFolders(folders)
        XCTAssertEqual(folderNames(FileLibraryStore(fileURL: storeURL).loadSourceFolders()), ["c", "a", "b"])
    }

    func testUnicodeAndSpaceFolderNamesRoundTrip() {
        let folders = [directory.appendingPathComponent("밤 산책"), directory.appendingPathComponent("My Podcasts")]
        FileLibraryStore(fileURL: storeURL).saveSourceFolders(folders)
        XCTAssertEqual(folderNames(FileLibraryStore(fileURL: storeURL).loadSourceFolders()), ["밤 산책", "My Podcasts"])
    }

    func testFoldersDeletedFromDiskAreStillLoadedFromStore() throws {
        let gone = directory.appendingPathComponent("gone")
        try FileManager.default.createDirectory(at: gone, withIntermediateDirectories: true)
        FileLibraryStore(fileURL: storeURL).saveSourceFolders([gone])
        try FileManager.default.removeItem(at: gone)
        XCTAssertEqual(folderNames(FileLibraryStore(fileURL: storeURL).loadSourceFolders()), ["gone"])
    }

    func testCorruptedFileLoadsNoSourceFoldersAndNextSaveStartsFresh() throws {
        let store = FileLibraryStore(fileURL: storeURL)
        store.saveLibrary(sampleTracks)
        store.saveSourceFolders([directory.appendingPathComponent("Music")])
        try Data("{broken".utf8).write(to: storeURL)
        XCTAssertTrue(store.loadSourceFolders().isEmpty)
        XCTAssertTrue(store.loadLibrary().isEmpty)
        XCTAssertTrue(store.recoveredFromCorruption)

        store.saveLibrary([sampleTracks[0]])
        let reloaded = FileLibraryStore(fileURL: storeURL)
        XCTAssertEqual(reloaded.loadLibrary(), [sampleTracks[0]])
        XCTAssertTrue(reloaded.loadSourceFolders().isEmpty)
        XCTAssertFalse(reloaded.recoveredFromCorruption)
    }

    func testDirectoryUsedAsStoreURLLoadsNoSourceFoldersAndReportsUnreadable() throws {
        let folder = directory.appendingPathComponent("asDirectory")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = FileLibraryStore(fileURL: folder)
        XCTAssertTrue(store.loadSourceFolders().isEmpty)
        XCTAssertTrue(store.loadLibrary().isEmpty)
        XCTAssertEqual(store.lastError, "unreadable")
        XCTAssertFalse(store.recoveredFromCorruption)
    }

    func testSavingSourceFoldersToDirectoryPathReportsError() throws {
        let folder = directory.appendingPathComponent("asDirectory")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = FileLibraryStore(fileURL: folder)
        store.saveSourceFolders([directory.appendingPathComponent("Music")])
        XCTAssertNotNil(store.lastError)
        var isDirectory: ObjCBool = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory))
        XCTAssertTrue(isDirectory.boolValue)
    }

    func testSavingSourceFoldersCreatesMissingParentDirectory() {
        let nested = directory.appendingPathComponent("deep/nested/library.json")
        let store = FileLibraryStore(fileURL: nested)
        store.saveSourceFolders([directory.appendingPathComponent("Music")])
        XCTAssertNil(store.lastError)
        XCTAssertEqual(folderNames(FileLibraryStore(fileURL: nested).loadSourceFolders()), ["Music"])
    }

    func testSnapshotWithSourceFoldersButMissingTracksIsTreatedAsCorrupted() throws {
        try Data(#"{"version":1,"sourceFolders":["file:///tmp/Music/"]}"#.utf8).write(to: storeURL)
        let store = FileLibraryStore(fileURL: storeURL)
        XCTAssertTrue(store.loadLibrary().isEmpty)
        XCTAssertTrue(store.recoveredFromCorruption)
        XCTAssertTrue(store.loadSourceFolders().isEmpty)
    }

    func testSnapshotWithInvalidSourceFolderEntryIsTreatedAsCorrupted() throws {
        try Data(#"{"version":1,"tracks":[],"sourceFolders":[42]}"#.utf8).write(to: storeURL)
        let store = FileLibraryStore(fileURL: storeURL)
        XCTAssertTrue(store.loadLibrary().isEmpty)
        XCTAssertTrue(store.recoveredFromCorruption)
        XCTAssertTrue(store.loadSourceFolders().isEmpty)
    }

    func testInMemoryStoreDeduplicatesInitialAndSavedSourceFolders() throws {
        let real = directory.appendingPathComponent("real")
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        let link = directory.appendingPathComponent("linked")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        let store = InMemoryLibraryStore(sourceFolders: [real, link])
        XCTAssertEqual(store.loadSourceFolders().count, 1)
        store.saveSourceFolders([link, real, real.appendingPathComponent(".")])
        XCTAssertEqual(store.loadSourceFolders().count, 1)
    }

    func testStoreWithoutSourceFolderSupportUsesEmptyDefaults() {
        let store = TracksOnlyLibraryStore()
        store.saveLibrary(sampleTracks)
        store.saveSourceFolders([directory.appendingPathComponent("Music")])
        XCTAssertEqual(store.loadLibrary(), sampleTracks)
        XCTAssertTrue(store.loadSourceFolders().isEmpty)
    }

    func testDeduplicatedKeepsFirstOccurrenceAndEmptyInput() {
        let a = directory.appendingPathComponent("a")
        let b = directory.appendingPathComponent("b")
        XCTAssertEqual(folderNames(LibrarySourceFolders.deduplicated([a, b, a])), ["a", "b"])
        XCTAssertTrue(LibrarySourceFolders.deduplicated([]).isEmpty)
        XCTAssertFalse(LibrarySourceFolders.contains([], a))
    }
}
