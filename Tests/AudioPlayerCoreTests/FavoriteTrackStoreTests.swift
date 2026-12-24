import XCTest
@testable import AudioPlayerCore

@MainActor
final class FavoriteTrackStoreTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("favorite-store-\(UUID().uuidString)")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private let song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.mp3"), title: "Song", duration: 120)
    private let episode = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", duration: 1800, kind: .podcast)

    private func storeURL(_ name: String = "library.json") -> URL {
        directory.appendingPathComponent(name)
    }

    func testFileStoreWithoutFavoritesLoadsNoFavoriteIDs() {
        let store = FileLibraryStore(fileURL: storeURL("missing.json"))
        XCTAssertEqual(store.loadFavoriteTrackIDs(), [])
    }

    func testFileStorePersistsFavoriteIDsAcrossInstances() {
        let store = FileLibraryStore(fileURL: storeURL())
        store.saveLibrary([song, episode])
        store.saveFavoriteTrackIDs([episode.id, song.id])

        XCTAssertEqual(FileLibraryStore(fileURL: storeURL()).loadFavoriteTrackIDs(), [episode.id, song.id])
        XCTAssertEqual(FileLibraryStore(fileURL: storeURL()).loadLibrary(), [song, episode])
    }

    func testSavingLibraryKeepsStoredFavoriteIDs() {
        let store = FileLibraryStore(fileURL: storeURL())
        store.saveFavoriteTrackIDs([song.id])
        store.saveLibrary([song, episode])

        XCTAssertEqual(FileLibraryStore(fileURL: storeURL()).loadFavoriteTrackIDs(), [song.id])
    }

    func testSavingSourceFoldersKeepsStoredFavoriteIDs() {
        let store = FileLibraryStore(fileURL: storeURL())
        store.saveLibrary([song])
        store.saveFavoriteTrackIDs([song.id])
        store.saveSourceFolders([URL(fileURLWithPath: "/lib")])

        let reloaded = FileLibraryStore(fileURL: storeURL())
        XCTAssertEqual(reloaded.loadFavoriteTrackIDs(), [song.id])
        XCTAssertEqual(reloaded.loadSourceFolders().map(\.lastPathComponent), ["lib"])
    }

    func testSavingFavoriteIDsKeepsTracksAndSourceFolders() {
        let store = FileLibraryStore(fileURL: storeURL())
        store.saveLibrary([song, episode])
        store.saveSourceFolders([URL(fileURLWithPath: "/lib")])
        store.saveFavoriteTrackIDs([episode.id])

        let reloaded = FileLibraryStore(fileURL: storeURL())
        XCTAssertEqual(reloaded.loadLibrary(), [song, episode])
        XCTAssertEqual(reloaded.loadSourceFolders().map(\.lastPathComponent), ["lib"])
        XCTAssertEqual(reloaded.loadFavoriteTrackIDs(), [episode.id])
    }

    func testSavingFavoriteIDsDropsDuplicatesAndKeepsFirstOrder() {
        let store = FileLibraryStore(fileURL: storeURL())
        store.saveFavoriteTrackIDs([episode.id, song.id, episode.id])

        XCTAssertEqual(store.loadFavoriteTrackIDs(), [episode.id, song.id])
    }

    func testSnapshotSavedBeforeFavoritesExistedLoadsEmptyFavoriteIDs() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let json = #"{"version":1,"tracks":[],"sourceFolders":["file:///lib/"]}"#
        try Data(json.utf8).write(to: storeURL())

        let store = FileLibraryStore(fileURL: storeURL())
        XCTAssertEqual(store.loadFavoriteTrackIDs(), [])
        XCTAssertEqual(store.loadSourceFolders().count, 1)
        XCTAssertFalse(store.recoveredFromCorruption)
    }

    func testLegacyArraySnapshotLoadsEmptyFavoriteIDs() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode([StoredTrack(song)])
        try data.write(to: storeURL())

        let store = FileLibraryStore(fileURL: storeURL())
        XCTAssertEqual(store.loadLibrary(), [song])
        XCTAssertEqual(store.loadFavoriteTrackIDs(), [])
    }

    func testCorruptLibraryLoadsNoFavoriteIDsAndRecovers() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("{broken".utf8).write(to: storeURL())
        let store = FileLibraryStore(fileURL: storeURL())

        XCTAssertTrue(store.loadLibrary().isEmpty)
        XCTAssertTrue(store.recoveredFromCorruption)
        XCTAssertEqual(store.loadFavoriteTrackIDs(), [])
    }

    func testInMemoryStoreKeepsFavoriteIDsSeparatelyFromTracks() {
        let store = InMemoryLibraryStore(tracks: [song], favoriteTrackIDs: [song.id, song.id])
        XCTAssertEqual(store.loadFavoriteTrackIDs(), [song.id])

        store.saveLibrary([episode])
        XCTAssertEqual(store.loadFavoriteTrackIDs(), [song.id])

        store.saveFavoriteTrackIDs([])
        XCTAssertEqual(store.loadFavoriteTrackIDs(), [])
        XCTAssertEqual(store.loadLibrary(), [episode])
    }

    func testFavoritesSectionListsFavoriteLibraryAndQueueOnlyTracksOnce() {
        let queueOnly = AudioTrack(url: URL(fileURLWithPath: "/queue/bonus.mp3"), title: "Bonus", duration: 60)
        let favorites = LibrarySection.favorites.tracks(
            library: [song, episode],
            queue: [episode, queueOnly],
            search: "",
            favoriteIDs: [episode.id, queueOnly.id]
        )

        XCTAssertEqual(favorites.map(\.title), ["Episode", "Bonus"])
    }

    func testFavoritesSectionAppliesSearchToFavoriteTracksOnly() {
        let favorites = LibrarySection.favorites.tracks(
            library: [song, episode],
            queue: [],
            search: "song",
            favoriteIDs: [episode.id]
        )

        XCTAssertTrue(favorites.isEmpty)
        XCTAssertEqual(
            LibrarySection.favorites.tracks(library: [song, episode], queue: [], search: "EPISODE", favoriteIDs: [episode.id]).map(\.id),
            [episode.id]
        )
    }

    func testFavoritesSectionMetadata() {
        XCTAssertEqual(LibrarySection.favorites.title, "Favorites")
        XCTAssertEqual(LibrarySection.favorites.systemImage, "star")
        XCTAssertEqual(LibrarySection.favorites.id, "favorites")
    }
}
