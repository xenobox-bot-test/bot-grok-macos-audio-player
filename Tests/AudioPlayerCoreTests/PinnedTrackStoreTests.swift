import XCTest
@testable import AudioPlayerCore

@MainActor
final class PinnedTrackStoreTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("pinned-store-\(UUID().uuidString)")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private let first = AudioTrack(url: URL(fileURLWithPath: "/lib/first.mp3"), title: "First", duration: 100)
    private let second = AudioTrack(url: URL(fileURLWithPath: "/lib/second.mp3"), title: "Second", duration: 200)
    private let third = AudioTrack(url: URL(fileURLWithPath: "/lib/third.mp3"), title: "Third", duration: 300)

    private func storeURL(_ name: String = "library.json") -> URL {
        directory.appendingPathComponent(name)
    }

    func testPinningPutsTheNewestPinFirst() {
        let once = PinnedTrackIDs.pinning(second.id, in: [])
        let twice = PinnedTrackIDs.pinning(third.id, in: once)
        XCTAssertEqual(twice, [third.id, second.id])
        XCTAssertEqual(PinnedTrackIDs.pinning(second.id, in: twice), [second.id, third.id])
    }

    func testUnpinningRemovesOnlyThatTrack() {
        XCTAssertEqual(PinnedTrackIDs.unpinning(second.id, in: [third.id, second.id, first.id]), [third.id, first.id])
        XCTAssertEqual(PinnedTrackIDs.unpinning(first.id, in: [third.id]), [third.id])
    }

    func testPinnedFirstKeepsPinOrderThenTheRestInListOrder() {
        let ordered = PinnedTrackIDs.pinnedFirst([first, second, third], pinnedIDs: [third.id, first.id])
        XCTAssertEqual(ordered, [third, first, second])
    }

    func testPinnedFirstIgnoresPinsThatAreNotInTheList() {
        let missing = UUID()
        XCTAssertEqual(PinnedTrackIDs.pinnedFirst([first, second], pinnedIDs: [missing, second.id]), [second, first])
        XCTAssertEqual(PinnedTrackIDs.pinnedFirst([first, second], pinnedIDs: []), [first, second])
    }

    func testFileStorePersistsPinnedIDsAcrossInstances() {
        let store = FileLibraryStore(fileURL: storeURL())
        store.saveLibrary([first, second])
        store.savePinnedTrackIDs([second.id, first.id])

        let reloaded = FileLibraryStore(fileURL: storeURL())
        XCTAssertEqual(reloaded.loadPinnedTrackIDs(), [second.id, first.id])
        XCTAssertEqual(reloaded.loadLibrary(), [first, second])
    }

    func testSavingLibraryAndFavoritesKeepsStoredPinnedIDs() {
        let store = FileLibraryStore(fileURL: storeURL())
        store.savePinnedTrackIDs([third.id])
        store.saveLibrary([first, second, third])
        store.saveFavoriteTrackIDs([first.id])

        XCTAssertEqual(FileLibraryStore(fileURL: storeURL()).loadPinnedTrackIDs(), [third.id])
    }

    func testSavingPinnedIDsKeepsFavorites() {
        let store = FileLibraryStore(fileURL: storeURL())
        store.saveLibrary([first, second])
        store.saveFavoriteTrackIDs([first.id])
        store.savePinnedTrackIDs([second.id])

        let reloaded = FileLibraryStore(fileURL: storeURL())
        XCTAssertEqual(reloaded.loadFavoriteTrackIDs(), [first.id])
        XCTAssertEqual(reloaded.loadPinnedTrackIDs(), [second.id])
    }

    func testSnapshotSavedBeforePinsExistedLoadsNoPinnedIDs() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let json = #"{"version":1,"tracks":[],"sourceFolders":[],"favoriteTrackIDs":[]}"#
        try Data(json.utf8).write(to: storeURL())

        XCTAssertEqual(FileLibraryStore(fileURL: storeURL()).loadPinnedTrackIDs(), [])
    }

    func testSnapshotWithUnreadablePinsStillLoadsTracks() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = FileLibraryStore(fileURL: storeURL())
        store.saveLibrary([first])
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: storeURL())) as? [String: Any])
        json["pinnedTrackIDs"] = "oops"
        try JSONSerialization.data(withJSONObject: json).write(to: storeURL())

        let reloaded = FileLibraryStore(fileURL: storeURL())
        XCTAssertEqual(reloaded.loadLibrary(), [first])
        XCTAssertEqual(reloaded.loadPinnedTrackIDs(), [])
    }

    func testInMemoryStoreDeduplicatesPinnedIDs() {
        let store = InMemoryLibraryStore(pinnedTrackIDs: [first.id, first.id, second.id])
        XCTAssertEqual(store.loadPinnedTrackIDs(), [first.id, second.id])
        store.savePinnedTrackIDs([second.id, second.id])
        XCTAssertEqual(store.loadPinnedTrackIDs(), [second.id])
    }
}
