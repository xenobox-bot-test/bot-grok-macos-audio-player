import XCTest
@testable import AudioPlayerCore

@MainActor
final class LibrarySourceFolderStoreTests: XCTestCase {
    private var directory: URL!
    private var sampleTracks: [AudioTrack] = []

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("source-folder-store-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        sampleTracks = [
            AudioTrack(url: directory.appendingPathComponent("a.wav"), title: "a", duration: 10),
            AudioTrack(url: directory.appendingPathComponent("b.mp3"), title: "b", artist: "Artist", duration: 20, kind: .podcast)
        ]
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private var storeURL: URL {
        directory.appendingPathComponent("library.json")
    }

    private func folderNames(_ folders: [URL]) -> [String] {
        folders.map { $0.resolvingSymlinksInPath().lastPathComponent }
    }

    func testFileStoreRoundTripsSourceFoldersAlongsideTracks() {
        let folders = [directory.appendingPathComponent("Music"), directory.appendingPathComponent("Podcasts")]
        let store = FileLibraryStore(fileURL: storeURL)
        store.saveLibrary(sampleTracks)
        store.saveSourceFolders(folders)
        let reloaded = FileLibraryStore(fileURL: storeURL)
        XCTAssertEqual(reloaded.loadLibrary(), sampleTracks)
        XCTAssertEqual(folderNames(reloaded.loadSourceFolders()), ["Music", "Podcasts"])
    }

    func testSavingLibraryKeepsPreviouslySavedSourceFolders() {
        let store = FileLibraryStore(fileURL: storeURL)
        store.saveSourceFolders([directory.appendingPathComponent("Music")])
        store.saveLibrary(sampleTracks)
        store.saveLibrary([sampleTracks[0]])
        let reloaded = FileLibraryStore(fileURL: storeURL)
        XCTAssertEqual(reloaded.loadLibrary(), [sampleTracks[0]])
        XCTAssertEqual(folderNames(reloaded.loadSourceFolders()), ["Music"])
    }

    func testSavingSourceFoldersKeepsPreviouslySavedTracks() {
        let store = FileLibraryStore(fileURL: storeURL)
        store.saveLibrary(sampleTracks)
        store.saveSourceFolders([directory.appendingPathComponent("Podcasts")])
        let reloaded = FileLibraryStore(fileURL: storeURL)
        XCTAssertEqual(reloaded.loadLibrary(), sampleTracks)
        XCTAssertEqual(folderNames(reloaded.loadSourceFolders()), ["Podcasts"])
    }

    func testSeparateStoreInstancesDoNotOverwriteEachOthersFields() {
        let writer = FileLibraryStore(fileURL: storeURL)
        writer.saveLibrary(sampleTracks)
        let folderWriter = FileLibraryStore(fileURL: storeURL)
        folderWriter.saveSourceFolders([directory.appendingPathComponent("Music")])
        writer.saveLibrary([sampleTracks[1]])
        let reloaded = FileLibraryStore(fileURL: storeURL)
        XCTAssertEqual(reloaded.loadLibrary(), [sampleTracks[1]])
        XCTAssertEqual(folderNames(reloaded.loadSourceFolders()), ["Music"])
    }

    func testSnapshotWithoutSourceFoldersKeyLoadsTracksAndEmptyFolders() throws {
        let encoder = JSONEncoder()
        let legacy = try encoder.encode(LegacySnapshotV1(version: 1, tracks: sampleTracks.map(StoredTrack.init)))
        try legacy.write(to: storeURL)
        let store = FileLibraryStore(fileURL: storeURL)
        XCTAssertEqual(store.loadLibrary(), sampleTracks)
        XCTAssertTrue(store.loadSourceFolders().isEmpty)
        XCTAssertFalse(store.recoveredFromCorruption)
        XCTAssertNil(store.lastError)
    }

    func testLegacyTrackArrayFileLoadsTracksAndEmptyFolders() throws {
        let legacy = try JSONEncoder().encode(sampleTracks.map(StoredTrack.init))
        try legacy.write(to: storeURL)
        let store = FileLibraryStore(fileURL: storeURL)
        XCTAssertEqual(store.loadLibrary(), sampleTracks)
        XCTAssertTrue(store.loadSourceFolders().isEmpty)
        XCTAssertFalse(store.recoveredFromCorruption)
    }

    func testSavingAfterLoadingLegacyTrackArrayUpgradesFileAndKeepsTracks() throws {
        let legacy = try JSONEncoder().encode(sampleTracks.map(StoredTrack.init))
        try legacy.write(to: storeURL)
        let store = FileLibraryStore(fileURL: storeURL)
        XCTAssertEqual(store.loadLibrary(), sampleTracks)
        store.saveSourceFolders([directory.appendingPathComponent("Music")])
        let reloaded = FileLibraryStore(fileURL: storeURL)
        XCTAssertEqual(reloaded.loadLibrary(), sampleTracks)
        XCTAssertEqual(folderNames(reloaded.loadSourceFolders()), ["Music"])
    }

    func testSourceFoldersAreDeduplicatedBySymlinkResolvedPath() throws {
        let real = directory.appendingPathComponent("real")
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        let link = directory.appendingPathComponent("linked")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        let dotted = real.appendingPathComponent(".")
        let store = FileLibraryStore(fileURL: storeURL)
        store.saveSourceFolders([real, link, dotted, real.appendingPathComponent("../real")])
        XCTAssertEqual(folderNames(FileLibraryStore(fileURL: storeURL).loadSourceFolders()), ["real"])
    }

    func testMissingAndCorruptedFilesLoadNoSourceFolders() throws {
        let missing = FileLibraryStore(fileURL: directory.appendingPathComponent("missing.json"))
        XCTAssertTrue(missing.loadSourceFolders().isEmpty)
        try Data("{not json".utf8).write(to: storeURL)
        let corrupted = FileLibraryStore(fileURL: storeURL)
        XCTAssertTrue(corrupted.loadSourceFolders().isEmpty)
        XCTAssertTrue(corrupted.loadLibrary().isEmpty)
        XCTAssertTrue(corrupted.recoveredFromCorruption)
    }

    func testInMemoryStoreKeepsTracksAndSourceFoldersIndependently() {
        let store = InMemoryLibraryStore(tracks: sampleTracks, sourceFolders: [directory.appendingPathComponent("Music")])
        store.saveLibrary([])
        XCTAssertEqual(folderNames(store.loadSourceFolders()), ["Music"])
        store.saveSourceFolders([directory.appendingPathComponent("Podcasts")])
        XCTAssertTrue(store.loadLibrary().isEmpty)
        XCTAssertEqual(folderNames(store.loadSourceFolders()), ["Podcasts"])
        XCTAssertEqual(store.saveCount, 2)
    }

    func testNormalizedKeyMatchesSymlinkAndRealFolder() throws {
        let real = directory.appendingPathComponent("real")
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        let link = directory.appendingPathComponent("linked")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        XCTAssertEqual(LibrarySourceFolders.normalizedKey(link), LibrarySourceFolders.normalizedKey(real))
        XCTAssertTrue(LibrarySourceFolders.contains([link], real))
        XCTAssertEqual(LibrarySourceFolders.deduplicated([real, link]).count, 1)
    }
}

private struct LegacySnapshotV1: Codable {
    var version: Int
    var tracks: [StoredTrack]
}
