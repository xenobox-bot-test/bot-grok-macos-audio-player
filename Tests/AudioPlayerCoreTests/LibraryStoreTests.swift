import XCTest
@testable import AudioPlayerCore

@MainActor
final class LibraryStoreTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("library-store-\(UUID().uuidString)")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private let sampleTracks: [AudioTrack] = [
        [
            AudioTrack(url: URL(fileURLWithPath: "/lib/song.mp3"), title: "Song", artist: "Artist", album: "Album", duration: 120),
            AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", duration: 1800, kind: .podcast)
        ]


    func testInMemoryStoreSavesAndLoads() {
        let store = InMemoryLibraryStore()
        XCTAssertTrue(store.loadLibrary().isEmpty)
        store.saveLibrary(sampleTracks)
        XCTAssertEqual(store.loadLibrary(), sampleTracks)
        XCTAssertEqual(store.saveCount, 1)
    }

    func testStoredTrackRoundTripsEveryField() {
        for track in sampleTracks {
            XCTAssertEqual(StoredTrack(track).track, track)
        }
    }

    func testStoredTrackWithUnknownKindFallsBackToMusic() {
        var stored = StoredTrack(sampleTracks[1])
        stored.kind = "video"
        XCTAssertEqual(stored.track.kind, .music)
    }

    func testFileStorePersistsAcrossInstancesAndCreatesDirectories() {
        let url = directory.appendingPathComponent("nested/library.json")
        let store = FileLibraryStore(fileURL: url)
        store.saveLibrary(sampleTracks)
        XCTAssertNil(store.lastError)
        XCTAssertEqual(FileLibraryStore(fileURL: url).loadLibrary(), sampleTracks)
    }

    func testFileStoreWithMissingFileLoadsEmpty() {
        let store = FileLibraryStore(fileURL: directory.appendingPathComponent("missing.json"))
        XCTAssertTrue(store.loadLibrary().isEmpty)
        XCTAssertFalse(store.recoveredFromCorruption)
    }

    func testFileStoreRecoversFromCorruptJSONAndCanSaveAgain() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("broken.json")
        try Data("{not json".utf8).write(to: url)
        let store = FileLibraryStore(fileURL: url)
        XCTAssertTrue(store.loadLibrary().isEmpty)
        XCTAssertTrue(store.recoveredFromCorruption)
        XCTAssertNotNil(store.lastError)
        store.saveLibrary(sampleTracks)
        let reloaded = FileLibraryStore(fileURL: url)
        XCTAssertEqual(reloaded.loadLibrary(), sampleTracks)
        XCTAssertFalse(reloaded.recoveredFromCorruption)
    }

    func testFileStoreDropsDuplicateIDsOnLoad() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("dupes.json")
        let track = sampleTracks[0]
        let encoder = JSONEncoder()
        try encoder.encode(LibrarySnapshot(tracks: [track, track])).write(to: url)
        XCTAssertEqual(FileLibraryStore(fileURL: url).loadLibrary(), [track])
    }

    func testSavingEmptyLibraryClearsStoredTracks() {
        let url = directory.appendingPathComponent("library.json")
        let store = FileLibraryStore(fileURL: url)
        store.saveLibrary(sampleTracks)
        store.saveLibrary([])
        XCTAssertTrue(FileLibraryStore(fileURL: url).loadLibrary().isEmpty)
    }
}
