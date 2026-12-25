import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class LibrarySortStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1

    func load(url: URL) throws {
        isLoaded = true
        isPlaying = false
        duration = 600
        currentTime = 0
    }

    func play() -> Bool {
        guard isLoaded else { return false }
        isPlaying = true
        return true
    }

    func pause() { isPlaying = false }

    func stop() {
        isPlaying = false
        currentTime = 0
    }
}

@MainActor
final class PlayerViewModelLibrarySortTests: XCTestCase {
    private var charlie: AudioTrack!
    private var alpha: AudioTrack!
    private var bravo: AudioTrack!
    private var song: AudioTrack!
    private var preferences: InMemoryPlaybackPreferencesStore!
    private var store: InMemoryLibraryStore!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        charlie = AudioTrack(url: URL(fileURLWithPath: "/lib/charlie.m4a"), title: "Charlie Talk", album: "Zeta Show", duration: 300, kind: .podcast)
        alpha = AudioTrack(url: URL(fileURLWithPath: "/lib/alpha.m4a"), title: "Alpha Talk", album: "Morning Show", duration: 1200, kind: .podcast)
        bravo = AudioTrack(url: URL(fileURLWithPath: "/lib/bravo.m4a"), title: "Bravo Talk", album: "Morning Show", duration: 60, kind: .podcast)
        song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.mp3"), title: "Delta Song", artist: "Band", duration: 200, kind: .music)
        preferences = InMemoryPlaybackPreferencesStore()
        store = InMemoryLibraryStore(
            tracks: allTracks,
            listeningHistory: [
                ListeningHistoryEntry(trackID: bravo.id, lastPlayedAt: Date(timeIntervalSince1970: 300)),
                ListeningHistoryEntry(trackID: charlie.id, lastPlayedAt: Date(timeIntervalSince1970: 100))
            ]
        )
        model = makeModel()
    }

    private var allTracks: [AudioTrack] {
        [charlie, alpha, bravo, song]
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(
            playlist: Playlist(tracks: allTracks, currentTrackID: charlie.id),
            engine: LibrarySortStubEngine()
        )
        return PlayerViewModel(library: allTracks, controller: controller, libraryStore: store, preferencesStore: preferences)
    }

    private var visibleTitles: [String] {
        model.visibleTracks.map(\.title)
    }

    func testLibraryStartsInLibraryOrder() {
        XCTAssertEqual(model.librarySortOrder, .libraryOrder)
        XCTAssertEqual(visibleTitles, ["Charlie Talk", "Alpha Talk", "Bravo Talk", "Delta Song"])
        XCTAssertEqual(model.librarySortMenuTitle, "Sort")
    }

    func testChoosingTitleOrderSortsTheVisibleLibrary() {
        XCTAssertTrue(model.setLibrarySortOrder(.titleAscending))
        XCTAssertEqual(visibleTitles, ["Alpha Talk", "Bravo Talk", "Charlie Talk", "Delta Song"])
        XCTAssertEqual(model.librarySortMenuTitle, "Sort: Title A to Z")
        XCTAssertTrue(model.setLibrarySortOrder(.titleDescending))
        XCTAssertEqual(visibleTitles, ["Delta Song", "Charlie Talk", "Bravo Talk", "Alpha Talk"])
    }

    func testChoosingTheCurrentSortAgainChangesNothing() {
        XCTAssertTrue(model.setLibrarySortOrder(.shortestFirst))
        let saves = preferences.saveCount
        XCTAssertFalse(model.setLibrarySortOrder(.shortestFirst))
        XCTAssertEqual(preferences.saveCount, saves)
    }

    func testDurationSortsOrderTheVisibleLibrary() {
        model.setLibrarySortOrder(.shortestFirst)
        XCTAssertEqual(visibleTitles, ["Bravo Talk", "Delta Song", "Charlie Talk", "Alpha Talk"])
        model.setLibrarySortOrder(.longestFirst)
        XCTAssertEqual(visibleTitles, ["Alpha Talk", "Charlie Talk", "Delta Song", "Bravo Talk"])
    }

    func testShowSortGroupsEpisodesOfTheSameShow() {
        model.setLibrarySortOrder(.showAscending)
        XCTAssertEqual(visibleTitles, ["Delta Song", "Alpha Talk", "Bravo Talk", "Charlie Talk"])
    }

    func testRecentlyPlayedFirstUsesListeningHistory() {
        model.setLibrarySortOrder(.recentlyPlayedFirst)
        XCTAssertEqual(visibleTitles, ["Bravo Talk", "Charlie Talk", "Alpha Talk", "Delta Song"])
    }

    func testSortAppliesAfterSearch() {
        model.setLibrarySortOrder(.titleDescending)
        model.searchText = "Talk"
        XCTAssertEqual(visibleTitles, ["Charlie Talk", "Bravo Talk", "Alpha Talk"])
    }

    func testSortAppliesInsidePodcastsAndMusicSections() {
        model.setLibrarySortOrder(.titleAscending)
        model.selectedSection = .podcasts
        XCTAssertEqual(visibleTitles, ["Alpha Talk", "Bravo Talk", "Charlie Talk"])
        model.selectedSection = .music
        XCTAssertEqual(visibleTitles, ["Delta Song"])
    }

    func testSortAppliesInsideFavorites() {
        model.toggleFavorite(trackID: charlie.id)
        model.toggleFavorite(trackID: alpha.id)
        model.selectedSection = .favorites
        model.setLibrarySortOrder(.titleAscending)
        XCTAssertEqual(visibleTitles, ["Alpha Talk", "Charlie Talk"])
    }

    func testSortAppliesAfterListeningStatusFilter() {
        model.markPlayed(trackID: alpha.id)
        model.listeningStatusFilter = .unplayed
        model.setLibrarySortOrder(.titleDescending)
        XCTAssertFalse(visibleTitles.contains("Alpha Talk"))
        XCTAssertEqual(visibleTitles, visibleTitles.sorted { $0.localizedStandardCompare($1) == .orderedDescending })
    }

    func testUpNextKeepsPlaybackOrderWhileSortIsChosen() {
        model.selectedSection = .queue
        let before = model.visibleTracks.map(\.id)
        model.setLibrarySortOrder(.titleAscending)
        XCTAssertFalse(model.isLibrarySortAvailable)
        XCTAssertEqual(model.visibleTracks.map(\.id), before)
        XCTAssertEqual(model.librarySortMenuTitle, "Sort")
        XCTAssertEqual(model.librarySortHelp, "Up Next keeps its playback order")
    }

    func testRecentlyPlayedKeepsLatestPlayFirstWhileSortIsChosen() {
        model.selectedSection = .recentlyPlayed
        model.setLibrarySortOrder(.titleAscending)
        XCTAssertFalse(model.isLibrarySortAvailable)
        XCTAssertEqual(visibleTitles, ["Bravo Talk", "Charlie Talk"])
        XCTAssertEqual(model.librarySortHelp, "Recently Played keeps the latest play first")
    }

    func testUserPlaylistKeepsItsArrangedOrderWhileSortIsChosen() throws {
        let playlistID = try XCTUnwrap(model.createUserPlaylist(named: "Commute", adding: charlie.id))
        XCTAssertTrue(model.addTrack(alpha.id, toUserPlaylist: playlistID))
        XCTAssertTrue(model.selectUserPlaylist(id: playlistID))
        model.setLibrarySortOrder(.titleAscending)
        XCTAssertFalse(model.isLibrarySortAvailable)
        XCTAssertEqual(visibleTitles, ["Charlie Talk", "Alpha Talk"])
        XCTAssertEqual(model.librarySortHelp, "Playlists keep the order you arranged")
    }

    func testLeavingUpNextAppliesTheChosenSortAgain() {
        model.setLibrarySortOrder(.titleAscending)
        model.selectedSection = .queue
        XCTAssertEqual(model.librarySortOrder, .titleAscending)
        model.selectedSection = .allTracks
        XCTAssertTrue(model.isLibrarySortAvailable)
        XCTAssertEqual(visibleTitles, ["Alpha Talk", "Bravo Talk", "Charlie Talk", "Delta Song"])
        XCTAssertEqual(model.librarySortHelp, "Sorts the tracks shown in this list")
    }

    func testSortOrderIsSavedAndRestoredOnNextLaunch() {
        model.setLibrarySortOrder(.longestFirst)
        XCTAssertEqual(preferences.loadPreferences().librarySortOrder, "longestFirst")
        let relaunched = makeModel()
        XCTAssertEqual(relaunched.librarySortOrder, .longestFirst)
        XCTAssertEqual(relaunched.visibleTracks.map(\.title), ["Alpha Talk", "Charlie Talk", "Delta Song", "Bravo Talk"])
    }

    func testReturningToLibraryOrderRestoresTheOriginalOrderAndSavesIt() {
        model.setLibrarySortOrder(.titleAscending)
        XCTAssertTrue(model.setLibrarySortOrder(.libraryOrder))
        XCTAssertEqual(visibleTitles, ["Charlie Talk", "Alpha Talk", "Bravo Talk", "Delta Song"])
        XCTAssertEqual(preferences.loadPreferences().librarySortOrder, "libraryOrder")
    }

    func testUnknownStoredSortOrderOpensInLibraryOrder() {
        preferences.savePreferences(PlaybackPreferences(librarySortOrder: "byColor"))
        let relaunched = makeModel()
        XCTAssertEqual(relaunched.librarySortOrder, .libraryOrder)
        XCTAssertEqual(relaunched.visibleTracks.map(\.title), ["Charlie Talk", "Alpha Talk", "Bravo Talk", "Delta Song"])
    }

    func testSortingDoesNotChangeThePlaybackQueue() {
        let queueBefore = model.queue.map(\.id)
        model.setLibrarySortOrder(.titleDescending)
        XCTAssertEqual(model.queue.map(\.id), queueBefore)
    }
}
