import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class LibraryGroupingStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1
    var unloadablePaths: Set<String> = []

    func load(url: URL) throws {
        if unloadablePaths.contains(url.path) {
            throw NSError(domain: "LibraryGroupingStubEngine", code: 1)
        }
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
final class PlayerViewModelLibraryGroupingTests: XCTestCase {
    private var zetaOne: AudioTrack!
    private var morningOne: AudioTrack!
    private var morningTwo: AudioTrack!
    private var song: AudioTrack!
    private var loose: AudioTrack!
    private var preferences: InMemoryPlaybackPreferencesStore!
    private var engine: LibraryGroupingStubEngine!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        zetaOne = AudioTrack(url: URL(fileURLWithPath: "/lib/zeta-one.m4a"), title: "Zeta One", album: "Zeta Show", duration: 300, kind: .podcast)
        morningOne = AudioTrack(url: URL(fileURLWithPath: "/lib/morning-one.m4a"), title: "Morning One", album: "Morning Show", duration: 1200, kind: .podcast)
        morningTwo = AudioTrack(url: URL(fileURLWithPath: "/lib/morning-two.m4a"), title: "Morning Two", album: "Morning Show", duration: 900, kind: .podcast)
        song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.mp3"), title: "Delta Song", artist: "Band", duration: 200, kind: .music)
        loose = AudioTrack(url: URL(fileURLWithPath: "/lib/loose.m4a"), title: "Loose Clip", duration: 45, kind: .podcast)
        preferences = InMemoryPlaybackPreferencesStore()
        model = makeModel()
    }

    private var allTracks: [AudioTrack] {
        [zetaOne, morningOne, morningTwo, song, loose]
    }

    private func makeModel() -> PlayerViewModel {
        engine = LibraryGroupingStubEngine()
        let controller = PlaybackController(
            playlist: Playlist(tracks: allTracks, currentTrackID: zetaOne.id),
            engine: engine
        )
        return PlayerViewModel(library: allTracks, controller: controller, preferencesStore: preferences)
    }

    private var groupTitles: [String] {
        model.visibleShowGroups.map(\.title)
    }

    func testLibraryStartsWithoutGrouping() {
        XCTAssertFalse(model.groupsLibraryByShow)
        XCTAssertFalse(model.isLibraryGroupingActive)
        XCTAssertTrue(model.visibleShowGroups.isEmpty)
        XCTAssertEqual(model.visibleTracks.count, 5)
    }

    func testTurningGroupingOnShowsOneSectionPerShowOrArtist() {
        XCTAssertTrue(model.setLibraryGroupingByShow(true))
        XCTAssertTrue(model.isLibraryGroupingActive)
        XCTAssertEqual(groupTitles, ["Zeta Show", "Morning Show", "Band", LibraryShowGrouping.unknownShowTitle])
        XCTAssertEqual(model.visibleShowGroups[1].tracks.map(\.title), ["Morning One", "Morning Two"])
        XCTAssertEqual(model.showGroupSummaryText(model.visibleShowGroups[1]), "2 tracks, 35 min")
    }

    func testSettingTheSameGroupingAgainChangesNothing() {
        model.setLibraryGroupingByShow(true)
        let saves = preferences.saveCount
        XCTAssertFalse(model.setLibraryGroupingByShow(true))
        XCTAssertEqual(preferences.saveCount, saves)
    }

    func testToggleSwitchesGroupingOnAndOff() {
        XCTAssertTrue(model.toggleLibraryGroupingByShow())
        XCTAssertTrue(model.isLibraryGroupingActive)
        XCTAssertTrue(model.toggleLibraryGroupingByShow())
        XCTAssertFalse(model.isLibraryGroupingActive)
    }

    func testGroupsFollowTheChosenSortOrder() {
        model.setLibraryGroupingByShow(true)
        model.setLibrarySortOrder(.titleAscending)
        XCTAssertEqual(model.visibleShowGroups.flatMap { $0.tracks.map(\.title) }.count, 5)
        model.setLibrarySortOrder(.showAscending)
        XCTAssertEqual(groupTitles, ["Band", "Morning Show", "Zeta Show", LibraryShowGrouping.unknownShowTitle])
    }

    func testGroupsOnlyContainTracksThatPassSearchAndStatusFilters() {
        model.setLibraryGroupingByShow(true)
        model.searchText = "Morning"
        XCTAssertEqual(groupTitles, ["Morning Show"])
        model.searchText = ""
        model.markPlayed(trackID: morningOne.id)
        model.listeningStatusFilter = .played
        XCTAssertEqual(groupTitles, ["Morning Show"])
        XCTAssertEqual(model.visibleShowGroups[0].tracks.map(\.title), ["Morning One"])
    }

    func testGroupingIsSavedAndRestoredOnNextLaunch() {
        model.setLibraryGroupingByShow(true)
        XCTAssertTrue(preferences.loadPreferences().groupsLibraryByShow)
        let relaunched = makeModel()
        XCTAssertTrue(relaunched.groupsLibraryByShow)
        XCTAssertEqual(relaunched.visibleShowGroups.count, 4)
    }

    func testTurningGroupingOffIsSavedForTheNextLaunch() {
        model.setLibraryGroupingByShow(true)
        model.setLibraryGroupingByShow(false)
        XCTAssertFalse(preferences.loadPreferences().groupsLibraryByShow)
        XCTAssertFalse(makeModel().groupsLibraryByShow)
    }

    func testUpNextAndPlaylistsStayFlatWhileGroupingIsOn() {
        model.setLibraryGroupingByShow(true)
        model.selectedSection = .queue
        XCTAssertFalse(model.isLibraryGroupingAvailable)
        XCTAssertFalse(model.isLibraryGroupingActive)
        XCTAssertTrue(model.visibleShowGroups.isEmpty)
        XCTAssertEqual(model.libraryGroupingHelp, "Up Next keeps its playback order")
        model.selectedSection = .allTracks
        guard let playlistID = model.createUserPlaylist(named: "Commute", adding: zetaOne.id) else {
            return XCTFail("playlist was not created")
        }
        XCTAssertTrue(model.selectUserPlaylist(id: playlistID))
        XCTAssertFalse(model.isLibraryGroupingActive)
        XCTAssertEqual(model.libraryGroupingHelp, "Playlists keep the order you arranged")
        model.select(section: .allTracks)
        XCTAssertTrue(model.isLibraryGroupingActive)
    }

    func testCollapsingAShowHidesOnlyThatShowUntilItIsExpanded() {
        model.setLibraryGroupingByShow(true)
        let morningID = model.visibleShowGroups[1].id
        model.toggleShowGroupCollapsed(morningID)
        XCTAssertTrue(model.isShowGroupCollapsed(morningID))
        XCTAssertFalse(model.isShowGroupCollapsed(model.visibleShowGroups[0].id))
        XCTAssertEqual(model.collapsedShowGroupCount, 1)
        model.toggleShowGroupCollapsed(morningID)
        XCTAssertFalse(model.isShowGroupCollapsed(morningID))
    }

    func testCollapsingAnUnknownGroupDoesNothing() {
        model.setLibraryGroupingByShow(true)
        model.toggleShowGroupCollapsed("album:missing")
        XCTAssertEqual(model.collapsedShowGroupCount, 0)
    }

    func testCollapseAllAndExpandAllSwitchEveryVisibleShow() {
        model.setLibraryGroupingByShow(true)
        XCTAssertEqual(model.collapseOrExpandAllShowGroupsTitle, "Collapse All")
        XCTAssertTrue(model.canCollapseOrExpandAllShowGroups)
        model.collapseOrExpandAllShowGroups()
        XCTAssertTrue(model.areAllShowGroupsCollapsed)
        XCTAssertEqual(model.collapsedShowGroupCount, 4)
        XCTAssertEqual(model.collapseOrExpandAllShowGroupsTitle, "Expand All")
        model.collapseOrExpandAllShowGroups()
        XCTAssertEqual(model.collapsedShowGroupCount, 0)
        XCTAssertFalse(model.areAllShowGroupsCollapsed)
    }

    func testCollapseAllIsUnavailableWhenOnlyOneShowIsVisible() {
        model.setLibraryGroupingByShow(true)
        model.searchText = "Morning"
        XCTAssertEqual(model.visibleShowGroups.count, 1)
        XCTAssertFalse(model.canCollapseOrExpandAllShowGroups)
    }

    func testTurningGroupingOffClearsCollapsedShows() {
        model.setLibraryGroupingByShow(true)
        model.collapseOrExpandAllShowGroups()
        model.setLibraryGroupingByShow(false)
        model.setLibraryGroupingByShow(true)
        XCTAssertEqual(model.collapsedShowGroupCount, 0)
    }

    func testPlayShowStartsTheFirstEpisodeAndQueuesTheRestOfTheShow() {
        model.setLibraryGroupingByShow(true)
        let morningID = model.visibleShowGroups[1].id
        XCTAssertEqual(model.playShowGroupMenuTitle(morningID), "Play Morning Show")
        XCTAssertTrue(model.canPlayShowGroup(morningID))
        XCTAssertTrue(model.playShowGroup(morningID))
        XCTAssertEqual(model.currentTrack?.id, morningOne.id)
        XCTAssertTrue(model.isPlaying)
        let queueIDs = Set(model.queue.map(\.id))
        XCTAssertTrue(queueIDs.contains(morningTwo.id))
    }

    func testPlayShowSkipsAFailedFirstEpisodeAndStartsTheNextOne() {
        model.setLibraryGroupingByShow(true)
        engine.unloadablePaths = [morningOne.url.path]
        XCTAssertFalse(model.playFromLibrary(trackID: morningOne.id))
        XCTAssertTrue(model.isFailedTrack(morningOne.id))
        let morningID = model.visibleShowGroups[1].id
        XCTAssertTrue(model.playShowGroup(morningID))
        XCTAssertEqual(model.currentTrack?.id, morningTwo.id)
    }

    func testPlayShowIsUnavailableWhenEveryEpisodeOfTheShowFailed() {
        model.setLibraryGroupingByShow(true)
        engine.unloadablePaths = [morningOne.url.path, morningTwo.url.path]
        model.playFromLibrary(trackID: morningOne.id)
        model.playFromLibrary(trackID: morningTwo.id)
        let morningID = model.visibleShowGroups[1].id
        XCTAssertFalse(model.canPlayShowGroup(morningID))
        XCTAssertFalse(model.playShowGroup(morningID))
    }

    func testPlayingAnUnknownShowGroupDoesNothing() {
        model.setLibraryGroupingByShow(true)
        XCTAssertFalse(model.playShowGroup("album:missing"))
        XCTAssertFalse(model.canPlayShowGroup("album:missing"))
        XCTAssertEqual(model.playShowGroupMenuTitle("album:missing"), "Play Show")
    }

    func testAddShowToQueueAddsOnlyEpisodesThatAreNotQueuedYet() {
        model.setLibraryGroupingByShow(true)
        let morningID = model.visibleShowGroups[1].id
        XCTAssertFalse(model.canAddShowGroupToQueue(morningID))
        XCTAssertEqual(model.addShowGroupToQueue(morningID), 0)
        XCTAssertFalse(model.canAddShowGroupToQueue(morningID))
        model.removeFromQueue(trackID: morningTwo.id)
        XCTAssertTrue(model.canAddShowGroupToQueue(morningID))
        XCTAssertEqual(model.addShowGroupToQueue(morningID), 1)
        XCTAssertTrue(model.queue.contains { $0.id == morningTwo.id })
        XCTAssertEqual(model.addShowGroupToQueue("album:missing"), 0)
    }

    func testGroupingDoesNotChangeThePlaybackQueue() {
        let before = model.queue.map(\.id)
        model.setLibraryGroupingByShow(true)
        model.collapseOrExpandAllShowGroups()
        XCTAssertEqual(model.queue.map(\.id), before)
    }

    func testSearchShowsTracksInsideACollapsedShowAndRestoresTheCollapseAfterwards() {
        model.setLibraryGroupingByShow(true)
        let morningID = model.visibleShowGroups[1].id
        model.toggleShowGroupCollapsed(morningID)
        XCTAssertTrue(model.isShowGroupCollapsed(morningID))
        model.searchText = "Morning Two"
        XCTAssertEqual(groupTitles, ["Morning Show"])
        XCTAssertTrue(model.isShowGroupCollapseSuspended)
        XCTAssertFalse(model.isShowGroupCollapsed(morningID))
        model.searchText = ""
        XCTAssertFalse(model.isShowGroupCollapseSuspended)
        XCTAssertTrue(model.isShowGroupCollapsed(morningID))
    }

    func testWhitespaceOnlySearchKeepsCollapsedShowsCollapsed() {
        model.setLibraryGroupingByShow(true)
        let morningID = model.visibleShowGroups[1].id
        model.toggleShowGroupCollapsed(morningID)
        model.searchText = "   "
        XCTAssertFalse(model.isShowGroupCollapseSuspended)
        XCTAssertTrue(model.isShowGroupCollapsed(morningID))
    }

    func testListeningStatusFilterShowsTracksInsideCollapsedShows() {
        model.setLibraryGroupingByShow(true)
        model.collapseOrExpandAllShowGroups()
        XCTAssertEqual(model.collapsedShowGroupCount, 4)
        model.markPlayed(trackID: morningOne.id)
        model.listeningStatusFilter = .played
        XCTAssertEqual(groupTitles, ["Morning Show"])
        XCTAssertFalse(model.isShowGroupCollapsed(model.visibleShowGroups[0].id))
        model.listeningStatusFilter = .all
        XCTAssertEqual(model.collapsedShowGroupCount, 4)
    }

    func testNotesOnlyFilterShowsTracksInsideCollapsedShows() {
        model.setLibraryGroupingByShow(true)
        let morningID = model.visibleShowGroups[1].id
        model.toggleShowGroupCollapsed(morningID)
        model.showsOnlyTracksWithNotes = true
        XCTAssertTrue(model.isShowGroupCollapseSuspended)
        XCTAssertFalse(model.isShowGroupCollapsed(morningID))
        model.showsOnlyTracksWithNotes = false
        XCTAssertTrue(model.isShowGroupCollapsed(morningID))
    }

    func testCollapseControlsDoNotChangeStoredCollapsesWhileSearchIsActive() {
        model.setLibraryGroupingByShow(true)
        let morningID = model.visibleShowGroups[1].id
        model.toggleShowGroupCollapsed(morningID)
        model.searchText = "One"
        XCTAssertGreaterThan(model.visibleShowGroups.count, 1)
        XCTAssertFalse(model.canCollapseOrExpandAllShowGroups)
        model.collapseOrExpandAllShowGroups()
        model.toggleShowGroupCollapsed(morningID)
        model.searchText = ""
        XCTAssertEqual(model.collapsedShowGroupCount, 1)
        XCTAssertTrue(model.isShowGroupCollapsed(morningID))
        XCTAssertTrue(model.canCollapseOrExpandAllShowGroups)
    }
}
