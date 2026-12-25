import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class DurationFilterStubEngine: AudioEngine {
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
final class PlayerViewModelDurationFilterTests: XCTestCase {
    private var shortA: AudioTrack!
    private var medium: AudioTrack!
    private var longA: AudioTrack!
    private var shortB: AudioTrack!
    private var song: AudioTrack!
    private var preferences: InMemoryPlaybackPreferencesStore!
    private var store: InMemoryLibraryStore!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        shortA = AudioTrack(url: URL(fileURLWithPath: "/lib/short-a.m4a"), title: "Short A", album: "Morning Show", duration: 300, kind: .podcast)
        medium = AudioTrack(url: URL(fileURLWithPath: "/lib/medium.m4a"), title: "Medium", album: "Morning Show", duration: 1500, kind: .podcast)
        longA = AudioTrack(url: URL(fileURLWithPath: "/lib/long-a.m4a"), title: "Long A", album: "Evening Show", duration: 3600, kind: .podcast)
        shortB = AudioTrack(url: URL(fileURLWithPath: "/lib/short-b.m4a"), title: "Short B", album: "Evening Show", duration: 899, kind: .podcast)
        song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.mp3"), title: "Song", artist: "Band", duration: 2700, kind: .music)
        preferences = InMemoryPlaybackPreferencesStore()
        store = InMemoryLibraryStore(tracks: allTracks)
        model = makeModel()
    }

    private var allTracks: [AudioTrack] {
        [shortA, medium, longA, shortB, song]
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(
            playlist: Playlist(tracks: allTracks, currentTrackID: shortA.id),
            engine: DurationFilterStubEngine()
        )
        return PlayerViewModel(library: allTracks, controller: controller, libraryStore: store, preferencesStore: preferences)
    }

    private var visibleTitles: [String] {
        model.visibleTracks.map(\.title)
    }

    func testLibraryStartsWithAnyLength() {
        XCTAssertEqual(model.libraryDurationFilter, .anyLength)
        XCTAssertEqual(visibleTitles, ["Short A", "Medium", "Long A", "Short B", "Song"])
        XCTAssertEqual(model.libraryDurationFilterMenuTitle, "Length")
        XCTAssertFalse(model.isLibraryDurationFilterActive)
    }

    func testEachRangeShowsOnlyTracksOfThatLength() {
        XCTAssertTrue(model.setLibraryDurationFilter(.under15Minutes))
        XCTAssertEqual(visibleTitles, ["Short A", "Short B"])
        XCTAssertTrue(model.setLibraryDurationFilter(.from15To45Minutes))
        XCTAssertEqual(visibleTitles, ["Medium"])
        XCTAssertTrue(model.setLibraryDurationFilter(.over45Minutes))
        XCTAssertEqual(visibleTitles, ["Long A", "Song"])
        XCTAssertEqual(model.libraryDurationFilterMenuTitle, "Length: 45 min or Longer")
        XCTAssertTrue(model.isLibraryDurationFilterActive)
    }

    func testChoosingTheCurrentRangeAgainChangesNothing() {
        XCTAssertTrue(model.setLibraryDurationFilter(.under15Minutes))
        let saves = preferences.saveCount
        XCTAssertFalse(model.setLibraryDurationFilter(.under15Minutes))
        XCTAssertEqual(preferences.saveCount, saves)
    }

    func testDurationFilterCombinesWithSearchAndSort() {
        model.setLibraryDurationFilter(.under15Minutes)
        model.searchText = "short"
        XCTAssertEqual(visibleTitles, ["Short A", "Short B"])
        model.searchText = "b"
        XCTAssertEqual(visibleTitles, ["Short B"])
        model.searchText = ""
        model.setLibrarySortOrder(.titleDescending)
        XCTAssertEqual(visibleTitles, ["Short B", "Short A"])
    }

    func testDurationFilterCombinesWithListeningStatusFilter() {
        model.markPlayed(trackID: shortA.id)
        model.listeningStatusFilter = .played
        model.setLibraryDurationFilter(.under15Minutes)
        XCTAssertEqual(visibleTitles, ["Short A"])
        model.setLibraryDurationFilter(.over45Minutes)
        XCTAssertTrue(visibleTitles.isEmpty)
        XCTAssertEqual(model.emptyTrackListText, "No tracks in this length range")
    }

    func testDurationFilterAppliesInsideSectionsAndPlaylists() {
        model.selectedSection = .podcasts
        model.setLibraryDurationFilter(.over45Minutes)
        XCTAssertEqual(visibleTitles, ["Long A"])
        model.selectedSection = .music
        XCTAssertEqual(visibleTitles, ["Song"])
    }

    func testOptionTitlesShowHowManyTracksEachRangeKeeps() {
        XCTAssertEqual(model.libraryDurationFilterOptionTitle(.anyLength), "Any Length (5)")
        XCTAssertEqual(model.libraryDurationFilterOptionTitle(.under15Minutes), "Under 15 min (2)")
        XCTAssertEqual(model.libraryDurationFilterOptionTitle(.from15To45Minutes), "15-45 min (1)")
        XCTAssertEqual(model.libraryDurationFilterOptionTitle(.over45Minutes), "45 min or Longer (2)")
        model.setLibraryDurationFilter(.under15Minutes)
        XCTAssertEqual(model.libraryDurationFilterOptionTitle(.over45Minutes), "45 min or Longer (2)")
        model.searchText = "Medium"
        XCTAssertEqual(model.libraryDurationFilterOptionTitle(.under15Minutes), "Under 15 min (0)")
        XCTAssertEqual(model.libraryDurationFilterOptionTitle(.from15To45Minutes), "15-45 min (1)")
    }

    func testResetReturnsToAnyLength() {
        model.setLibraryDurationFilter(.from15To45Minutes)
        XCTAssertTrue(model.resetLibraryDurationFilter())
        XCTAssertEqual(model.libraryDurationFilter, .anyLength)
        XCTAssertEqual(visibleTitles.count, 5)
        XCTAssertFalse(model.resetLibraryDurationFilter())
    }

    func testEmptyListExplainsWhenTheLengthRangeHidesEverything() {
        model.selectedSection = .music
        model.setLibraryDurationFilter(.under15Minutes)
        XCTAssertTrue(visibleTitles.isEmpty)
        XCTAssertEqual(model.emptyTrackListText, "No tracks in this length range")
        model.searchText = "nothing here"
        XCTAssertEqual(model.emptyTrackListText, "No matches")
    }

    func testDurationFilterIsSavedAndRestoredOnRelaunch() {
        model.setLibraryDurationFilter(.over45Minutes)
        XCTAssertEqual(preferences.loadPreferences().libraryDurationFilter, "over45Minutes")
        let relaunched = makeModel()
        XCTAssertEqual(relaunched.libraryDurationFilter, .over45Minutes)
        XCTAssertEqual(relaunched.visibleTracks.map(\.title), ["Long A", "Song"])
        relaunched.resetLibraryDurationFilter()
        XCTAssertEqual(preferences.loadPreferences().libraryDurationFilter, "anyLength")
    }

    func testUnknownSavedDurationFilterFallsBackToAnyLength() {
        preferences.savePreferences(PlaybackPreferences(libraryDurationFilter: "byMood"))
        let relaunched = makeModel()
        XCTAssertEqual(relaunched.libraryDurationFilter, .anyLength)
    }

    func testDurationFilterKeepsCollapsedShowGroupsOpenWhileItNarrowsTheList() {
        model.setLibraryGroupingByShow(true)
        let morningID = model.visibleShowGroups.first { $0.title == "Morning Show" }!.id
        model.toggleShowGroupCollapsed(morningID)
        XCTAssertTrue(model.isShowGroupCollapsed(morningID))
        model.setLibraryDurationFilter(.under15Minutes)
        XCTAssertTrue(model.isShowGroupCollapseSuspended)
        XCTAssertFalse(model.isShowGroupCollapsed(morningID))
        model.toggleShowGroupCollapsed(morningID)
        model.resetLibraryDurationFilter()
        XCTAssertFalse(model.isShowGroupCollapseSuspended)
        XCTAssertTrue(model.isShowGroupCollapsed(morningID))
    }

    func testPinnedTracksStayOnTopInsideADurationRange() {
        model.setPinned(true, trackID: longA.id)
        model.setLibrarySortOrder(.shortestFirst)
        XCTAssertEqual(visibleTitles.first, "Long A")
        model.setLibraryDurationFilter(.under15Minutes)
        XCTAssertEqual(visibleTitles, ["Short A", "Short B"])
        model.setLibraryDurationFilter(.over45Minutes)
        XCTAssertEqual(visibleTitles.first, "Long A")
    }
}
