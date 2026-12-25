import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelHiddenTrackTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var store: InMemoryLibraryStore!
    private var model: PlayerViewModel!
    private var episodeOne: AudioTrack!
    private var episodeTwo: AudioTrack!
    private var song: AudioTrack!
    private var clock = Date(timeIntervalSince1970: 100)

    override func setUp() async throws {
        engine = StubAudioEngine()
        episodeOne = AudioTrack(url: URL(fileURLWithPath: "/lib/one.mp3"), title: "Episode One", album: "Daily Build", duration: 300, kind: .podcast)
        episodeTwo = AudioTrack(url: URL(fileURLWithPath: "/lib/two.mp3"), title: "Episode Two", album: "Daily Build", duration: 300, kind: .podcast)
        song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.mp3"), title: "Song", artist: "Band", duration: 200, kind: .music)
        store = InMemoryLibraryStore(tracks: [episodeOne!, episodeTwo!, song!])
        model = makeModel()
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: engine)
        controller.analyzesSilenceOnLoad = false
        let model = PlayerViewModel(library: [episodeOne, episodeTwo, song], controller: controller, libraryStore: store)
        model.currentDate = { [unowned self] in self.clock }
        return model
    }

    func testHidingATrackRemovesItFromLibraryListsButKeepsItInTheLibrary() {
        XCTAssertEqual(model.visibleTracks.count, 3)
        XCTAssertFalse(model.hideTrack(UUID()))
        XCTAssertEqual(model.hiddenTrackStatusText, "That track is no longer in the library")

        XCTAssertTrue(model.hideTrack(episodeOne.id))
        XCTAssertTrue(model.isTrackHidden(episodeOne.id))
        XCTAssertEqual(model.hiddenTrackToggleTitle(for: episodeOne.id), "Unhide Track")
        XCTAssertEqual(model.hiddenTrackStatusText, "Hid Episode One")
        XCTAssertEqual(model.library.count, 3)
        XCTAssertEqual(Set(model.visibleTracks.map(\.title)), ["Episode Two", "Song"])
        XCTAssertEqual(store.loadHiddenTracks().map(\.trackID), [episodeOne.id])
        XCTAssertEqual(store.loadHiddenTracks().first?.hiddenAt, clock)
        XCTAssertFalse(model.hideTrack(episodeOne.id))
        XCTAssertEqual(model.hiddenTracksSidebarTitle, "Hidden Tracks (1)")

        model.select(section: .podcasts)
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Episode Two"])
        model.searchText = "Episode One"
        XCTAssertTrue(model.visibleTracks.isEmpty)
    }

    func testHiddenTracksListShowsOnlyHiddenTracksAndUnhideRestoresThem() {
        model.hideTrack(song.id)
        clock = Date(timeIntervalSince1970: 200)
        model.hideTrack(episodeTwo.id)
        model.selectHiddenTracks()
        XCTAssertTrue(model.isHiddenTracksSelected)
        XCTAssertEqual(model.trackListNavigationTitle, "Hidden Tracks")
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Episode Two", "Song"])
        XCTAssertEqual(model.hiddenTracksSummaryText, "2 hidden tracks")

        model.setHiddenTrackSortOrder(.title)
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Episode Two", "Song"])
        model.searchText = "song"
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Song"])
        XCTAssertEqual(model.hiddenTracksSummaryText, "1 of 2 hidden tracks")
        XCTAssertEqual(model.unhideVisibleHiddenTracks(), 1)
        XCTAssertFalse(model.isTrackHidden(song.id))
        XCTAssertEqual(model.hiddenTrackStatusText, "Unhid 1 track")
        model.searchText = "nothing"
        XCTAssertEqual(model.emptyTrackListText, "No hidden tracks match the current search")

        XCTAssertTrue(model.unhideTrack(episodeTwo.id))
        XCTAssertFalse(model.unhideTrack(episodeTwo.id))
        XCTAssertEqual(model.hiddenTrackCount, 0)
        XCTAssertEqual(model.emptyTrackListText, "No hidden tracks. Use Hide Track in a track menu to keep a track out of the library lists")
        model.searchText = ""
        model.select(section: .allTracks)
        XCTAssertEqual(model.visibleTracks.count, 3)
    }

    func testToggleHideShownAndHidePlayedTracks() {
        XCTAssertTrue(model.toggleTrackHidden(song.id))
        XCTAssertTrue(model.isTrackHidden(song.id))
        XCTAssertTrue(model.toggleTrackHidden(song.id))
        XCTAssertFalse(model.isTrackHidden(song.id))

        model.select(section: .music)
        XCTAssertTrue(model.canHideVisibleTracks)
        XCTAssertEqual(model.hideVisibleTracks(), 1)
        XCTAssertTrue(model.isTrackHidden(song.id))
        XCTAssertEqual(model.hideVisibleTracks(), 0)
        model.unhideAllTracks()

        XCTAssertFalse(model.canHidePlayedTracks)
        XCTAssertEqual(model.hidePlayedTracks(), 0)
        XCTAssertEqual(model.hiddenTrackStatusText, "There are no played tracks to hide")
        model.markPlayed(trackID: episodeOne.id)
        model.markPlayed(trackID: episodeTwo.id)
        XCTAssertTrue(model.canHidePlayedTracks)
        XCTAssertEqual(model.hidePlayedTracks(), 2)
        XCTAssertEqual(model.hiddenTrackStatusText, "Hid 2 played tracks")
        XCTAssertEqual(Set(model.visibleTracks.map(\.title)), ["Song"])
    }

    func testUnhideShownAndUnhideAll() {
        model.hideTrack(episodeOne.id)
        model.hideTrack(episodeTwo.id)
        model.hideTrack(song.id)
        XCTAssertEqual(model.unhideVisibleHiddenTracks(), 0)
        model.selectHiddenTracks()
        model.searchText = "episode"
        XCTAssertEqual(model.unhideVisibleHiddenTracks(), 2)
        XCTAssertEqual(model.hiddenTrackCount, 1)
        XCTAssertEqual(model.unhideTracks([UUID()]), 0)
        XCTAssertEqual(model.unhideAllTracks(), 1)
        XCTAssertEqual(model.hiddenTrackStatusText, "Unhid 1 track")
        XCTAssertEqual(model.unhideAllTracks(), 0)
        XCTAssertTrue(store.loadHiddenTracks().isEmpty)
        model.clearHiddenTrackStatus()
        XCTAssertNil(model.hiddenTrackStatusText)
    }

    func testHiddenTracksStayOutOfPlaylistsTagsAndSmartPlaylists() {
        model.hideTrack(episodeOne.id)
        let playlistID = model.createUserPlaylist(named: "Mix", adding: episodeOne.id)!
        model.selectUserPlaylist(id: playlistID)
        XCTAssertFalse(model.isHiddenTracksSelected)
        XCTAssertTrue(model.visibleTracks.isEmpty)

        model.addTrackTag("Focus", to: episodeOne.id)
        XCTAssertTrue(model.selectTrackTag("focus"))
        XCTAssertTrue(model.visibleTracks.isEmpty)

        model.selectHiddenTracks()
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Episode One"])
        model.select(section: .allTracks)
        XCTAssertFalse(model.isHiddenTracksSelected)
    }

    func testHiddenSelectionIsClearedByOtherSidebarSelections() {
        model.selectHiddenTracks()
        model.selectAudioClipLibrary()
        XCTAssertFalse(model.isHiddenTracksSelected)
        model.selectHiddenTracks()
        XCTAssertTrue(model.selectPodcastInbox())
        XCTAssertFalse(model.isHiddenTracksSelected)
        model.selectHiddenTracks()
        model.searchText = "song"
        XCTAssertNotNil(model.saveCurrentLibrarySearch(named: "Songs"))
        XCTAssertFalse(model.isHiddenTracksSelected)
    }

    func testHiddenTracksReloadAndDropWhenTrackLeavesTheLibrary() {
        model.hideTrack(song.id)
        let reloaded = makeModel()
        XCTAssertTrue(reloaded.isTrackHidden(song.id))
        XCTAssertEqual(reloaded.visibleTracks.count, 2)

        XCTAssertTrue(model.removeFromLibrary(trackID: song.id))
        XCTAssertEqual(model.hiddenTrackCount, 0)
        XCTAssertTrue(store.loadHiddenTracks().isEmpty)
    }

    func testHiddenPlayingTrackKeepsPlaying() {
        model.playFromLibrary(trackID: song.id)
        XCTAssertTrue(model.isPlaying)
        XCTAssertTrue(model.hideTrack(song.id))
        XCTAssertEqual(model.currentTrack?.id, song.id)
        XCTAssertTrue(model.isPlaying)
        XCTAssertNotNil(model.hiddenTrackDateText(for: song.id))
        XCTAssertNil(model.hiddenTrackDateText(for: episodeOne.id))
    }
}
