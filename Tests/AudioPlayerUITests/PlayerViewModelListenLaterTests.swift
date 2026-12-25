import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelListenLaterTests: XCTestCase {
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
        song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.mp3"), title: "Song", artist: "Band", duration: 1800, kind: .music)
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

    func testAddingAndRemovingTracksKeepsListenLaterSaved() {
        XCTAssertFalse(model.addToListenLater(UUID()))
        XCTAssertEqual(model.listenLaterErrorText, "That track is no longer in the library")
        XCTAssertTrue(model.addToListenLater(song.id))
        XCTAssertEqual(model.listenLaterStatusText, "Added Song to Listen Later")
        XCTAssertNil(model.listenLaterErrorText)
        clock = Date(timeIntervalSince1970: 200)
        XCTAssertTrue(model.addToListenLater(episodeOne.id))
        XCTAssertFalse(model.addToListenLater(song.id))
        XCTAssertEqual(model.listenLaterErrorText, "That track is already in Listen Later")
        XCTAssertEqual(model.listenLaterTracks.map(\.title), ["Song", "Episode One"])
        XCTAssertEqual(store.loadListenLater().map(\.trackID), [song.id, episodeOne.id])
        XCTAssertEqual(store.loadListenLater().last?.addedAt, clock)
        XCTAssertEqual(model.listenLaterSidebarTitle, "Listen Later (2)")
        XCTAssertEqual(model.listenLaterToggleTitle(for: song.id), "Remove from Listen Later")
        XCTAssertEqual(model.listenLaterToggleTitle(for: episodeTwo.id), "Add to Listen Later")
        XCTAssertEqual(model.visibleTracks.count, 3)

        XCTAssertTrue(model.toggleListenLater(song.id))
        XCTAssertFalse(model.isInListenLater(song.id))
        XCTAssertEqual(model.listenLaterStatusText, "Removed Song from Listen Later")
        XCTAssertFalse(model.removeFromListenLater(episodeTwo.id))
        XCTAssertEqual(model.listenLaterErrorText, "That track is not in Listen Later")
        model.clearListenLaterStatus()
        XCTAssertNil(model.listenLaterErrorText)
        XCTAssertNil(model.listenLaterStatusText)
    }

    func testListenLaterListKeepsItsOrderAndSupportsSearch() {
        model.addToListenLater(song.id)
        model.addToListenLater(episodeTwo.id)
        model.addToListenLater(episodeOne.id)
        model.setLibrarySortOrder(.titleAscending)
        model.selectListenLater()
        XCTAssertTrue(model.isListenLaterSelected)
        XCTAssertEqual(model.trackListNavigationTitle, "Listen Later")
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Song", "Episode Two", "Episode One"])
        XCTAssertFalse(model.isLibrarySortAvailable)
        XCTAssertFalse(model.isPinningAvailable)
        XCTAssertFalse(model.isLibraryGroupingAvailable)
        XCTAssertEqual(model.librarySortHelp, "Listen Later keeps the order you arranged")
        XCTAssertEqual(model.listenLaterPositionText(for: episodeTwo.id), "2")
        XCTAssertEqual(model.listenLaterSummaryText, "3 tracks, 40 min")
        XCTAssertTrue(model.canReorderListenLaterByDragging)
        XCTAssertNotNil(model.listenLaterAddedText(for: song.id))
        XCTAssertNil(model.listenLaterAddedText(for: UUID()))

        model.searchText = "episode"
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Episode Two", "Episode One"])
        XCTAssertEqual(model.listenLaterSummaryText, "2 of 3 tracks, 40 min")
        XCTAssertFalse(model.canReorderListenLaterByDragging)
        model.searchText = "nothing"
        XCTAssertTrue(model.visibleTracks.isEmpty)
        XCTAssertEqual(model.emptyTrackListText, "No Listen Later tracks match the current search or filters")
    }

    func testMovingTracksChangesTheSavedOrder() {
        model.addToListenLater(episodeOne.id)
        model.addToListenLater(episodeTwo.id)
        model.addToListenLater(song.id)
        model.selectListenLater()
        XCTAssertFalse(model.canMoveInListenLater(trackID: episodeOne.id, .top))
        XCTAssertTrue(model.moveInListenLater(trackID: song.id, .top))
        XCTAssertEqual(model.listenLaterTracks.map(\.title), ["Song", "Episode One", "Episode Two"])
        XCTAssertTrue(model.moveInListenLater(trackID: song.id, .down))
        XCTAssertEqual(model.listenLaterTracks.map(\.title), ["Episode One", "Song", "Episode Two"])
        XCTAssertTrue(model.moveInListenLater(trackID: episodeOne.id, .bottom))
        XCTAssertEqual(model.listenLaterTracks.map(\.title), ["Song", "Episode Two", "Episode One"])
        XCTAssertTrue(model.moveInListenLater(trackID: episodeOne.id, .up))
        XCTAssertEqual(model.listenLaterTracks.map(\.title), ["Song", "Episode One", "Episode Two"])
        XCTAssertFalse(model.moveInListenLater(trackID: song.id, .up))
        XCTAssertEqual(model.listenLaterErrorText, "That track cannot move any further")
        XCTAssertFalse(model.moveInListenLater(trackID: UUID(), .up))

        model.moveListenLater(fromOffsets: IndexSet(integer: 2), toOffset: 0)
        XCTAssertEqual(model.listenLaterTracks.map(\.title), ["Episode Two", "Song", "Episode One"])
        XCTAssertEqual(store.loadListenLater().map(\.trackID), [episodeTwo.id, song.id, episodeOne.id])
        model.searchText = "song"
        model.moveListenLater(fromOffsets: IndexSet(integer: 0), toOffset: 2)
        XCTAssertEqual(model.listenLaterTracks.map(\.title), ["Episode Two", "Song", "Episode One"])
    }

    func testShownPlayedAndAllTracksCanBeRemovedOrAddedInBulk() {
        model.select(section: .podcasts)
        XCTAssertTrue(model.canAddVisibleTracksToListenLater)
        XCTAssertEqual(model.addVisibleTracksToListenLater(), 2)
        XCTAssertEqual(model.listenLaterStatusText, "Added 2 tracks to Listen Later")
        XCTAssertEqual(model.addVisibleTracksToListenLater(), 0)
        XCTAssertFalse(model.canAddVisibleTracksToListenLater)
        model.selectListenLater()
        XCTAssertEqual(model.addVisibleTracksToListenLater(), 0)
        XCTAssertTrue(model.addToListenLater(song.id))

        model.markPlayed(trackID: episodeOne.id)
        XCTAssertTrue(model.canRemovePlayedTracksFromListenLater)
        XCTAssertEqual(model.removePlayedTracksFromListenLater(), 1)
        XCTAssertEqual(model.listenLaterStatusText, "Removed 1 played track from Listen Later")
        XCTAssertEqual(model.removePlayedTracksFromListenLater(), 0)
        XCTAssertEqual(model.listenLaterStatusText, "There are no played tracks in Listen Later")

        model.searchText = "song"
        XCTAssertEqual(model.removeVisibleTracksFromListenLater(), 1)
        XCTAssertEqual(model.listenLaterTracks.map(\.title), ["Episode Two"])
        model.searchText = ""
        XCTAssertEqual(model.clearListenLater(), 1)
        XCTAssertEqual(model.listenLaterStatusText, "Cleared Listen Later")
        XCTAssertEqual(model.clearListenLater(), 0)
        XCTAssertTrue(store.loadListenLater().isEmpty)
        XCTAssertEqual(model.emptyTrackListText, "Listen Later is empty. Use Add to Listen Later in a track menu to save tracks for later")
        model.select(section: .allTracks)
        XCTAssertEqual(model.removeVisibleTracksFromListenLater(), 0)
    }

    func testPlayingAndQueueingListenLater() {
        XCTAssertFalse(model.playListenLater())
        XCTAssertEqual(model.listenLaterStatusText, "Listen Later is empty")
        XCTAssertEqual(model.addListenLaterToQueue(), 0)
        model.addToListenLater(episodeTwo.id)
        model.addToListenLater(song.id)
        XCTAssertEqual(model.addListenLaterToQueue(), 2)
        XCTAssertEqual(model.listenLaterStatusText, "Added 2 tracks to Up Next")
        XCTAssertEqual(model.addListenLaterToQueue(), 0)
        XCTAssertEqual(model.listenLaterStatusText, "Every Listen Later track is already in Up Next")
        XCTAssertTrue(model.playListenLater())
        XCTAssertEqual(model.currentTrack?.id, episodeTwo.id)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.listenLaterCount, 2)
    }

    func testListenLaterSelectionIsClearedByOtherSidebarSelections() {
        model.selectListenLater()
        model.selectHiddenTracks()
        XCTAssertFalse(model.isListenLaterSelected)
        model.selectListenLater()
        model.selectAudioClipLibrary()
        XCTAssertFalse(model.isListenLaterSelected)
        model.selectListenLater()
        XCTAssertTrue(model.selectPodcastInbox())
        XCTAssertFalse(model.isListenLaterSelected)
        model.selectListenLater()
        model.select(section: .allTracks)
        XCTAssertFalse(model.isListenLaterSelected)
        model.selectListenLater()
        model.searchText = "song"
        XCTAssertNotNil(model.saveCurrentLibrarySearch(named: "Songs"))
        XCTAssertFalse(model.isListenLaterSelected)
        model.selectListenLater()
        model.selectHiddenTracks()
        model.selectListenLater()
        XCTAssertFalse(model.isHiddenTracksSelected)
    }

    func testListenLaterReloadsAndDropsTracksThatLeaveTheLibrary() {
        model.addToListenLater(song.id)
        model.addToListenLater(episodeOne.id)
        let reloaded = makeModel()
        XCTAssertEqual(reloaded.listenLaterTracks.map(\.title), ["Song", "Episode One"])

        XCTAssertTrue(model.removeFromLibrary(trackID: song.id))
        XCTAssertEqual(model.listenLaterTracks.map(\.title), ["Episode One"])
        XCTAssertEqual(store.loadListenLater().map(\.trackID), [episodeOne.id])
    }

    func testHiddenTracksStayInListenLaterWhenAddedThere() {
        model.addToListenLater(song.id)
        XCTAssertTrue(model.hideTrack(song.id))
        model.select(section: .allTracks)
        XCTAssertFalse(model.visibleTracks.contains { $0.id == song.id })
        model.selectListenLater()
        XCTAssertEqual(model.visibleTracks.map(\.title), ["Song"])
    }
}
