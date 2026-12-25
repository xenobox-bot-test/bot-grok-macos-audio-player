import XCTest
@testable import AudioPlayerCore

@MainActor
final class UserPlaylistStoreTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("user-playlists-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeTrack(_ name: String) -> AudioTrack {
        AudioTrack(url: directory.appendingPathComponent("\(name).m4a"), title: name, album: "Daily Show", duration: 120, kind: .podcast)
    }

    func testNormalizedNameCollapsesWhitespaceAndRejectsBlankNames() {
        XCTAssertEqual(UserPlaylist.normalizedName("  Morning \n Commute  "), "Morning Commute")
        XCTAssertNil(UserPlaylist.normalizedName(" \t\n "))
        XCTAssertEqual(UserPlaylist(name: "  Evening  Mix ").name, "Evening Mix")
    }

    func testPlaylistDropsRepeatedTrackIDsKeepingFirstOrder() {
        let a = UUID()
        let b = UUID()
        let playlist = UserPlaylist(name: "Mix", trackIDs: [a, b, a])
        XCTAssertEqual(playlist.trackIDs, [a, b])
    }

    func testCollectionNormalizationDropsBlankDuplicateIDsAndDuplicateNamesIgnoringCase() {
        let first = UserPlaylist(name: "Commute", trackIDs: [])
        let sameID = UserPlaylist(id: first.id, name: "Other", trackIDs: [])
        let sameName = UserPlaylist(name: " commute ", trackIDs: [])
        let blank = UserPlaylist(name: "   ", trackIDs: [])
        let kept = UserPlaylist(name: "Weekend", trackIDs: [])
        let result = UserPlaylistCollection.normalized([first, sameID, sameName, blank, kept])
        XCTAssertEqual(result.map(\.name), ["Commute", "Weekend"])
        XCTAssertEqual(result.map(\.id), [first.id, kept.id])
    }

    func testMovingTrackSwapsWithNeighborAndStopsAtEdges() {
        let a = UUID()
        let b = UUID()
        let c = UUID()
        XCTAssertEqual(UserPlaylistCollection.moving(b, .up, in: [a, b, c]), [b, a, c])
        XCTAssertEqual(UserPlaylistCollection.moving(b, .down, in: [a, b, c]), [a, c, b])
        XCTAssertNil(UserPlaylistCollection.moving(a, .up, in: [a, b, c]))
        XCTAssertNil(UserPlaylistCollection.moving(c, .down, in: [a, b, c]))
        XCTAssertNil(UserPlaylistCollection.moving(UUID(), .down, in: [a, b, c]))
    }

    func testFileStoreRoundTripsPlaylistsWithoutLosingLibraryOrFavorites() throws {
        let url = directory.appendingPathComponent("library.json")
        let store = FileLibraryStore(fileURL: url)
        let one = makeTrack("one")
        let two = makeTrack("two")
        store.saveLibrary([one, two])
        store.saveFavoriteTrackIDs([two.id])
        let playlist = UserPlaylist(name: "Commute", trackIDs: [two.id, one.id])
        store.saveUserPlaylists([playlist])

        let reloaded = FileLibraryStore(fileURL: url)
        XCTAssertEqual(reloaded.loadUserPlaylists(), [playlist])
        XCTAssertEqual(reloaded.loadLibrary().map(\.id), [one.id, two.id])
        XCTAssertEqual(reloaded.loadFavoriteTrackIDs(), [two.id])

        reloaded.saveLibrary([one])
        XCTAssertEqual(FileLibraryStore(fileURL: url).loadUserPlaylists(), [playlist])
    }

    func testFileStoreSavedBeforePlaylistsExistedLoadsNoPlaylists() throws {
        let url = directory.appendingPathComponent("library.json")
        let track = makeTrack("legacy")
        let store = FileLibraryStore(fileURL: url)
        store.saveLibrary([track])
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        json.removeValue(forKey: "userPlaylists")
        try JSONSerialization.data(withJSONObject: json).write(to: url)
        XCTAssertEqual(store.loadUserPlaylists(), [])
        XCTAssertEqual(store.loadLibrary().map(\.id), [track.id])
    }

    func testInMemoryStoreNormalizesSavedPlaylists() {
        let store = InMemoryLibraryStore()
        let playlist = UserPlaylist(name: " Focus ", trackIDs: [])
        store.saveUserPlaylists([playlist, UserPlaylist(name: "focus", trackIDs: [])])
        XCTAssertEqual(store.loadUserPlaylists().map(\.name), ["Focus"])
    }
}
