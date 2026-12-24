import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelFavoriteTrackTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("favorite-vm-\(UUID().uuidString)")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private let song = AudioTrack(url: URL(fileURLWithPath: "/tmp/fav-song.mp3"), title: "Night Drive", artist: "Band", duration: 240)
    private let episode = AudioTrack(url: URL(fileURLWithPath: "/tmp/fav-episode.mp3"), title: "Morning News", duration: 1800, kind: .podcast)
    private let interview = AudioTrack(url: URL(fileURLWithPath: "/tmp/fav-interview.mp3"), title: "Long Interview", duration: 3600, kind: .podcast)

    private func makeModel(store: (any LibraryStore)? = nil, queue: [AudioTrack] = []) -> PlayerViewModel {
        let controller = PlaybackController(
            playlist: Playlist(tracks: queue),
            engine: StubAudioEngine()
        )
        return PlayerViewModel(library: [song, episode, interview], controller: controller, libraryStore: store)
    }

    func testToggleFavoriteMarksAndUnmarksTrack() {
        let model = makeModel()

        XCTAssertTrue(model.toggleFavorite(trackID: episode.id))
        XCTAssertTrue(model.isFavorite(episode.id))
        XCTAssertEqual(model.favoriteTrackIDs, [episode.id])

        XCTAssertTrue(model.toggleFavorite(trackID: episode.id))
        XCTAssertFalse(model.isFavorite(episode.id))
        XCTAssertEqual(model.favoriteTrackIDs, [])
    }

    func testToggleFavoriteForUnknownTrackIsRejected() {
        let model = makeModel()

        XCTAssertFalse(model.toggleFavorite(trackID: UUID()))
        XCTAssertTrue(model.favoriteTrackIDs.isEmpty)
    }

    func testSetFavoriteToCurrentValueReportsNoChange() {
        let model = makeModel()

        XCTAssertFalse(model.setFavorite(false, trackID: song.id))
        XCTAssertTrue(model.setFavorite(true, trackID: song.id))
        XCTAssertFalse(model.setFavorite(true, trackID: song.id))
        XCTAssertEqual(model.favoriteTrackIDs, [song.id])
    }

    func testFavoritesSectionShowsOnlyFavoriteTracksInLibraryOrder() {
        let model = makeModel()
        model.toggleFavorite(trackID: interview.id)
        model.toggleFavorite(trackID: song.id)

        model.select(section: .favorites)

        XCTAssertEqual(model.visibleTracks.map(\.title), ["Night Drive", "Long Interview"])
        XCTAssertEqual(model.favoriteTracks.map(\.id), [song.id, interview.id])
    }

    func testFavoritesSectionSearchNarrowsFavoriteTracks() {
        let model = makeModel()
        model.toggleFavorite(trackID: episode.id)
        model.toggleFavorite(trackID: interview.id)
        model.select(section: .favorites)

        model.searchText = "interview"

        XCTAssertEqual(model.visibleTracks.map(\.title), ["Long Interview"])
    }

    func testFavoritesSectionTitleShowsFavoriteCount() {
        let model = makeModel()
        XCTAssertEqual(model.favoritesSectionTitle, "Favorites")

        model.toggleFavorite(trackID: song.id)
        model.toggleFavorite(trackID: episode.id)

        XCTAssertEqual(model.favoriteTrackCount, 2)
        XCTAssertEqual(model.favoritesSectionTitle, "Favorites (2)")
    }

    func testFavoriteToggleTitleReflectsCurrentState() {
        let model = makeModel()
        XCTAssertEqual(model.favoriteToggleTitle(for: song.id), "Add to Favorites")

        model.toggleFavorite(trackID: song.id)

        XCTAssertEqual(model.favoriteToggleTitle(for: song.id), "Remove from Favorites")
    }

    func testCurrentTrackFavoriteTogglesFromControlBar() {
        let model = makeModel(queue: [song, episode])
        model.selectQueueTrack(id: episode.id)

        XCTAssertFalse(model.isCurrentTrackFavorite)
        XCTAssertEqual(model.currentTrackFavoriteHelp, "Add current track to Favorites")
        XCTAssertTrue(model.toggleCurrentTrackFavorite())
        XCTAssertTrue(model.isCurrentTrackFavorite)
        XCTAssertTrue(model.isFavorite(episode.id))
        XCTAssertEqual(model.currentTrackFavoriteHelp, "Remove current track from Favorites")
    }

    func testCurrentTrackFavoriteToggleWithoutCurrentTrackIsRejected() {
        let model = makeModel()

        XCTAssertNil(model.currentTrack)
        XCTAssertFalse(model.toggleCurrentTrackFavorite())
        XCTAssertFalse(model.isCurrentTrackFavorite)
    }

    func testQueueOnlyTrackCanBeFavoritedAndAppearsInFavoritesSection() {
        let queueOnly = AudioTrack(url: URL(fileURLWithPath: "/tmp/fav-queue-only.mp3"), title: "Bonus Episode", duration: 900, kind: .podcast)
        let model = makeModel(queue: [queueOnly])

        XCTAssertTrue(model.toggleFavorite(trackID: queueOnly.id))
        model.select(section: .favorites)

        XCTAssertEqual(model.visibleTracks.map(\.title), ["Bonus Episode"])
    }

    func testFavoritesSurviveRelaunchThroughLibraryStore() {
        let store = FileLibraryStore(fileURL: directory.appendingPathComponent("library.json"))
        let first = makeModel(store: store)
        first.persistLibrary()
        first.toggleFavorite(trackID: interview.id)
        first.toggleFavorite(trackID: song.id)

        let relaunched = PlayerViewModel(
            controller: PlaybackController(engine: StubAudioEngine()),
            libraryStore: FileLibraryStore(fileURL: directory.appendingPathComponent("library.json"))
        )
        relaunched.select(section: .favorites)

        XCTAssertEqual(relaunched.favoriteTrackIDs, [interview.id, song.id])
        XCTAssertEqual(relaunched.visibleTracks.map(\.title), ["Night Drive", "Long Interview"])
    }

    func testSavingLibraryLaterDoesNotEraseStoredFavorites() {
        let store = InMemoryLibraryStore()
        let model = makeModel(store: store)
        model.toggleFavorite(trackID: episode.id)

        model.addToLibrary(AudioTrack(url: URL(fileURLWithPath: "/tmp/fav-new.mp3"), title: "New"))

        XCTAssertEqual(store.loadFavoriteTrackIDs(), [episode.id])
    }

    func testReloadLibraryFromStoreAlsoReloadsFavorites() {
        let store = InMemoryLibraryStore(tracks: [song, episode], favoriteTrackIDs: [episode.id])
        let model = PlayerViewModel(library: [song], controller: PlaybackController(engine: StubAudioEngine()), libraryStore: store)
        store.saveFavoriteTrackIDs([song.id])

        XCTAssertTrue(model.reloadLibraryFromStore())

        XCTAssertEqual(model.favoriteTrackIDs, [song.id])
    }

    func testRemovingFavoriteTrackFromLibraryDropsItsFavorite() {
        let store = InMemoryLibraryStore()
        let model = makeModel(store: store)
        model.toggleFavorite(trackID: song.id)
        model.toggleFavorite(trackID: episode.id)

        XCTAssertTrue(model.removeFromLibrary(trackID: song.id))

        XCTAssertEqual(model.favoriteTrackIDs, [episode.id])
        XCTAssertEqual(store.loadFavoriteTrackIDs(), [episode.id])
    }

    func testRemovingFavoriteTrackFromLibraryKeepsFavoriteWhileItStaysInQueue() {
        let model = makeModel(queue: [song])
        model.toggleFavorite(trackID: song.id)

        XCTAssertTrue(model.removeFromLibrary(trackID: song.id))

        XCTAssertTrue(model.isFavorite(song.id))
        model.select(section: .favorites)
        XCTAssertEqual(model.visibleTracks.map(\.id), [song.id])
    }

    func testRemovingQueueOnlyFavoriteFromQueueDropsItsFavorite() {
        let queueOnly = AudioTrack(url: URL(fileURLWithPath: "/tmp/fav-queue-only.mp3"), title: "Bonus Episode", duration: 900)
        let model = makeModel(queue: [queueOnly])
        model.toggleFavorite(trackID: queueOnly.id)

        XCTAssertTrue(model.removeFromQueue(trackID: queueOnly.id))

        XCTAssertFalse(model.isFavorite(queueOnly.id))
    }

    func testPruningMissingFavoriteTrackDropsItsFavorite() throws {
        let present = directory.appendingPathComponent("present.mp3")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data([0]).write(to: present)
        let kept = AudioTrack(url: present, title: "Kept", duration: 10)
        let missing = AudioTrack(url: directory.appendingPathComponent("gone.mp3"), title: "Gone", duration: 10)
        let model = PlayerViewModel(library: [kept, missing], controller: PlaybackController(engine: StubAudioEngine()))
        model.toggleFavorite(trackID: kept.id)
        model.toggleFavorite(trackID: missing.id)

        XCTAssertEqual(model.pruneMissingLibraryTracks().map(\.id), [missing.id])

        XCTAssertEqual(model.favoriteTrackIDs, [kept.id])
    }

    func testClearFavoritesRemovesEveryFavoriteAndPersists() {
        let store = InMemoryLibraryStore()
        let model = makeModel(store: store)
        XCTAssertFalse(model.canClearFavorites)
        model.toggleFavorite(trackID: song.id)
        model.toggleFavorite(trackID: episode.id)
        XCTAssertTrue(model.canClearFavorites)

        XCTAssertEqual(model.clearFavorites(), 2)

        XCTAssertTrue(model.favoriteTrackIDs.isEmpty)
        XCTAssertFalse(model.canClearFavorites)
        XCTAssertEqual(store.loadFavoriteTrackIDs(), [])
        XCTAssertEqual(model.clearFavorites(), 0)
    }

    func testEmptyTrackListTextForFavoritesSection() {
        let model = makeModel()
        model.select(section: .favorites)
        XCTAssertEqual(model.emptyTrackListText, "No favorites yet")

        model.searchText = "nothing"
        XCTAssertEqual(model.emptyTrackListText, "No matches")

        model.searchText = ""
        model.select(section: .allTracks)
        XCTAssertEqual(model.emptyTrackListText, "No tracks")
    }

    func testFavoriteViewsBuildForSidebarListQueueAndControlBar() {
        let model = makeModel(queue: [song])
        model.toggleFavorite(trackID: song.id)
        model.select(section: .favorites)
        for view in [
            AnyView(AudioPlayerRootView(model: model)),
            AnyView(LibrarySidebarView(model: model)),
            AnyView(LibraryTrackListView(model: model)),
            AnyView(PlaybackQueueView(model: model)),
            AnyView(PlayerControlBar(model: model))
        ] {
            let hosting = NSHostingView(rootView: view)
            hosting.frame = NSRect(x: 0, y: 0, width: 600, height: 400)
            hosting.layoutSubtreeIfNeeded()
            XCTAssertGreaterThan(hosting.fittingSize.width, 0)
        }
    }
}
