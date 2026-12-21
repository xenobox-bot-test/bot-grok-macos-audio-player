import XCTest
@testable import AudioPlayerCore

@MainActor
final class LibraryStoreEdgeCaseTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("library-store-edge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private let sampleTracks: [AudioTrack] = [
        AudioTrack(id: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!, url: URL(fileURLWithPath: "/lib/song.mp3"), title: "Song", artist: "Artist", album: "Album", duration: 120),
        AudioTrack(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", duration: 1800, kind: .podcast)
    ]

    func testFileStoreCreatesNestedParentDirectories() {
        let url = directory.appendingPathComponent("level1/level2/level3/library.json")
        let store = FileLibraryStore(fileURL: url)
        store.saveLibrary(sampleTracks)
        XCTAssertNil(store.lastError)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
        XCTAssertEqual(FileLibraryStore(fileURL: url).loadLibrary(), sampleTracks)
    }

    func testFileStoreOverwritesExistingSnapshotAtomically() throws {
        let url = directory.appendingPathComponent("overwrite.json")
        let store = FileLibraryStore(fileURL: url)
        store.saveLibrary(sampleTracks)
        let firstData = try Data(contentsOf: url)
        XCTAssertFalse(firstData.isEmpty)
        store.saveLibrary([sampleTracks[0]])
        let secondData = try Data(contentsOf: url)
        XCTAssertNotEqual(firstData, secondData)
        XCTAssertEqual(FileLibraryStore(fileURL: url).loadLibrary(), [sampleTracks[0]])
        store.saveLibrary(sampleTracks)
        XCTAssertEqual(FileLibraryStore(fileURL: url).loadLibrary(), sampleTracks)
    }

    func testFileStorePersistsLargeLibraryWithoutLosingOrder() {
        let url = directory.appendingPathComponent("large.json")
        let many = (0..<250).map { index in
            AudioTrack(
                id: UUID(uuidString: String(format: "10000000-0000-0000-0000-%012d", index))!,
                url: URL(fileURLWithPath: "/lib/track-\(index).mp3"),
                title: "Track \(index)",
                duration: TimeInterval(index + 1)
            )
        }
        let store = FileLibraryStore(fileURL: url)
        store.saveLibrary(many)
        XCTAssertNil(store.lastError)
        XCTAssertEqual(FileLibraryStore(fileURL: url).loadLibrary(), many)
    }

    func testFileStoreRoundTripsTracksWithSpecialCharactersInPathsAndTitles() {
        let url = directory.appendingPathComponent("special/library.json")
        let special = [
            AudioTrack(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000aa")!, url: URL(fileURLWithPath: "/lib/한국어 제목.mp3"), title: "한국어 제목", artist: "Artist & Co.", album: "Album/Disc 1", duration: 90),
            AudioTrack(id: UUID(uuidString: "00000000-0000-0000-0000-0000000000bb")!, url: URL(fileURLWithPath: "/lib/spaces in name.m4a"), title: "Title with spaces", duration: 45, kind: .podcast)
        ]
        let store = FileLibraryStore(fileURL: url)
        store.saveLibrary(special)
        XCTAssertEqual(FileLibraryStore(fileURL: url).loadLibrary(), special)
    }

    func testFileStoreDropsLaterDuplicatesKeepingFirstOccurrence() {
        let url = directory.appendingPathComponent("dupes/library.json")
        let track = sampleTracks[0]
        let other = sampleTracks[1]
        let store = FileLibraryStore(fileURL: url)
        store.saveLibrary([track, other, track, other])
        XCTAssertEqual(FileLibraryStore(fileURL: url).loadLibrary(), [track, other])
    }

    func testFileStoreWithDirectoryAsFileURLFailsToSaveAndReportsError() {
        let folder = directory.appendingPathComponent("as-folder")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = FileLibraryStore(fileURL: folder)
        store.saveLibrary(sampleTracks)
        XCTAssertNotNil(store.lastError)
    }

    func testFileStoreWithDirectoryAsFileURLLoadsEmptyAndReportsUnreadable() throws {
        let folder = directory.appendingPathComponent("existing-folder")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let store = FileLibraryStore(fileURL: folder)
        XCTAssertTrue(store.loadLibrary().isEmpty)
        XCTAssertFalse(store.recoveredFromCorruption)
        XCTAssertEqual(store.lastError, "unreadable")
    }

    func testFileStoreWithUnreadablePathRecoversSafely() throws {
        let url = directory.appendingPathComponent("unreadable.json")
        try Data("{not json".utf8).write(to: url)
        let store = FileLibraryStore(fileURL: url)
        XCTAssertTrue(store.loadLibrary().isEmpty)
        XCTAssertTrue(store.recoveredFromCorruption)
        XCTAssertNotNil(store.lastError)
        store.saveLibrary(sampleTracks)
        let reloaded = FileLibraryStore(fileURL: url)
        XCTAssertEqual(reloaded.loadLibrary(), sampleTracks)
    }

    func testInMemoryStoreKeepsIndependentState() {
        let first = InMemoryLibraryStore()
        let second = InMemoryLibraryStore(tracks: sampleTracks)
        first.saveLibrary([sampleTracks[0]])
        XCTAssertEqual(first.loadLibrary(), [sampleTracks[0]])
        XCTAssertEqual(second.loadLibrary(), sampleTracks)
        XCTAssertEqual(first.saveCount, 1)
        XCTAssertEqual(second.saveCount, 0)
    }
}
