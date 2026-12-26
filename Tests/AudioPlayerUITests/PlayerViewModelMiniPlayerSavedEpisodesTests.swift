import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelMiniPlayerSavedEpisodesTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var third: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = StubAudioEngine()
        first = AudioTrack(url: URL(fileURLWithPath: "/lib/one.m4a"), title: "Morning Brief", artist: "Host", album: "Daily Show", duration: 600, kind: .podcast)
        second = AudioTrack(url: URL(fileURLWithPath: "/lib/two.m4a"), title: "Night Walk", artist: "Host", album: "Sleep Cast", duration: 1200, kind: .podcast)
        third = AudioTrack(url: URL(fileURLWithPath: "/lib/three.m4a"), title: "Deep Dive", artist: "Host", album: "Daily Show", duration: 1800, kind: .podcast)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [first], currentTrackID: first.id),
            engine: engine
        )
        model = PlayerViewModel(library: [first, second, third], controller: controller)
    }

    func testSavedPopoverStartsOnListenLaterWithSavedBadge() {
        XCTAssertEqual(model.currentTrack?.id, first.id)
        XCTAssertEqual(model.miniPlayerSavedFilter, .listenLater)
        XCTAssertEqual(model.miniPlayerSavedBadgeText, "Saved")
        XCTAssertFalse(model.miniPlayerSavedIsHighlighted)
        XCTAssertTrue(model.miniPlayerSavedRows.isEmpty)
        XCTAssertEqual(model.miniPlayerSavedSummaryText, "Listen Later is empty")
        XCTAssertEqual(model.miniPlayerSavedFilterTitle(.listenLater), "Listen Later (0)")
        XCTAssertNil(model.miniPlayerSavedStatusText)
        XCTAssertEqual(model.miniPlayerSavedCurrentFavoriteTitle, "Add Favorite")
        XCTAssertEqual(model.miniPlayerSavedCurrentListenLaterTitle, "Add to Listen Later")
    }

    func testTogglingFavoriteAndListenLaterForTheCurrentEpisodeUpdatesTheBadge() {
        XCTAssertTrue(model.toggleMiniPlayerSavedCurrentListenLater())
        XCTAssertTrue(model.isInListenLater(first.id))
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Added this episode to Listen Later")
        XCTAssertEqual(model.miniPlayerSavedBadgeText, "1")
        XCTAssertEqual(model.miniPlayerSavedCurrentListenLaterTitle, "Remove from Listen Later")
        XCTAssertTrue(model.toggleMiniPlayerSavedCurrentFavorite())
        XCTAssertTrue(model.isFavorite(first.id))
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Added this episode to Favorites")
        XCTAssertEqual(model.miniPlayerSavedBadgeText, "♥ 1")
        XCTAssertTrue(model.miniPlayerSavedCurrentIsFavorite)
        XCTAssertEqual(model.miniPlayerSavedCurrentFavoriteTitle, "Remove Favorite")
        XCTAssertTrue(model.toggleMiniPlayerSavedCurrentFavorite())
        XCTAssertFalse(model.isFavorite(first.id))
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Removed this episode from Favorites")
        XCTAssertTrue(model.toggleMiniPlayerSavedCurrentListenLater())
        XCTAssertFalse(model.isInListenLater(first.id))
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Removed this episode from Listen Later")
        XCTAssertEqual(model.miniPlayerSavedBadgeText, "Saved")
    }

    func testFiltersSwitchBetweenListenLaterFavoritesAndAllSaved() {
        XCTAssertTrue(model.addToListenLater(second.id))
        XCTAssertTrue(model.setFavorite(true, trackID: third.id))
        XCTAssertTrue(model.setFavorite(true, trackID: second.id))
        XCTAssertEqual(model.miniPlayerSavedRows.map(\.trackID), [second.id])
        XCTAssertEqual(model.miniPlayerSavedFilterTitle(.allSaved), "All Saved (2)")
        XCTAssertTrue(model.selectMiniPlayerSavedFilter(.favorites))
        XCTAssertEqual(model.miniPlayerSavedRows.map(\.trackID), [second.id, third.id])
        XCTAssertFalse(model.selectMiniPlayerSavedFilter(.favorites))
        XCTAssertTrue(model.selectMiniPlayerSavedFilter(.allSaved))
        XCTAssertEqual(model.miniPlayerSavedRows.map(\.trackID), [second.id, third.id])
        XCTAssertEqual(model.miniPlayerSavedSummaryText, "2 episodes in All Saved, 50 min")
        XCTAssertTrue(model.isMiniPlayerSavedFilterSelected(.allSaved))
    }

    func testSearchFiltersSavedRowsByEpisodeOrShowTitle() {
        XCTAssertTrue(model.addToListenLater(second.id))
        XCTAssertTrue(model.addToListenLater(third.id))
        model.miniPlayerSavedQuery = "sleep"
        XCTAssertEqual(model.miniPlayerSavedVisibleRows.map(\.trackID), [second.id])
        XCTAssertEqual(model.miniPlayerSavedSummaryText, "1 of 2 episodes in Listen Later")
        model.miniPlayerSavedQuery = "deep"
        XCTAssertEqual(model.miniPlayerSavedVisibleRows.map(\.trackID), [third.id])
        model.miniPlayerSavedQuery = "nothing here"
        XCTAssertTrue(model.miniPlayerSavedVisibleRows.isEmpty)
    }

    func testPlayingASavedEpisodeLoadsItAndPlayNextPlacesItAfterTheCurrentEpisode() {
        XCTAssertTrue(model.addToListenLater(second.id))
        XCTAssertTrue(model.addToListenLater(third.id))
        XCTAssertTrue(model.playNextMiniPlayerSavedTrack(third.id))
        XCTAssertEqual(model.queue.map(\.id), [first.id, third.id])
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Daily Show — Deep Dive plays next")
        XCTAssertFalse(model.playNextMiniPlayerSavedTrack(first.id))
        XCTAssertTrue(model.playMiniPlayerSavedTrack(second.id))
        XCTAssertEqual(model.currentTrack?.id, second.id)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Playing Sleep Cast — Night Walk")
        let row = model.miniPlayerSavedRows.first { $0.trackID == second.id }
        XCTAssertEqual(row?.isCurrent, true)
        XCTAssertEqual(row.map { model.miniPlayerSavedPlayTitle($0) }, "Playing")
        XCTAssertTrue(model.playMiniPlayerSavedTrack(second.id))
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Sleep Cast — Night Walk is already playing")
    }

    func testRemovingARowUsesTheActiveFilterAndAllSavedRemovesFromBothLists() {
        XCTAssertTrue(model.addToListenLater(second.id))
        XCTAssertTrue(model.setFavorite(true, trackID: second.id))
        XCTAssertTrue(model.setFavorite(true, trackID: third.id))
        XCTAssertTrue(model.selectMiniPlayerSavedFilter(.favorites))
        XCTAssertTrue(model.removeMiniPlayerSavedTrack(third.id))
        XCTAssertFalse(model.isFavorite(third.id))
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Removed Daily Show — Deep Dive from Favorites")
        XCTAssertTrue(model.selectMiniPlayerSavedFilter(.allSaved))
        XCTAssertTrue(model.removeMiniPlayerSavedTrack(second.id))
        XCTAssertFalse(model.isInListenLater(second.id))
        XCTAssertFalse(model.isFavorite(second.id))
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Removed Sleep Cast — Night Walk from saved episodes")
        XCTAssertFalse(model.removeMiniPlayerSavedTrack(first.id))
    }

    func testQueueAllAndClearListenLaterReportTheirResults() {
        XCTAssertEqual(model.clearMiniPlayerSavedListenLater(), 0)
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Listen Later is already empty")
        XCTAssertTrue(model.addToListenLater(second.id))
        XCTAssertTrue(model.addToListenLater(third.id))
        XCTAssertTrue(model.canQueueAllMiniPlayerSavedListenLater)
        XCTAssertEqual(model.queueAllMiniPlayerSavedListenLater(), 2)
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Added 2 Listen Later episodes to Up Next")
        XCTAssertFalse(model.canQueueAllMiniPlayerSavedListenLater)
        XCTAssertEqual(model.queueAllMiniPlayerSavedListenLater(), 0)
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Every Listen Later episode is already in Up Next")
        XCTAssertEqual(model.clearMiniPlayerSavedListenLater(), 2)
        XCTAssertEqual(model.listenLaterCount, 0)
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Cleared Listen Later")
    }

    func testStatusClearsWhenTheTrackChangesOrSavedListsChangeElsewhere() {
        XCTAssertTrue(model.toggleMiniPlayerSavedCurrentFavorite())
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Added this episode to Favorites")
        XCTAssertTrue(model.setFavorite(true, trackID: second.id))
        XCTAssertNil(model.miniPlayerSavedStatusText)
        XCTAssertTrue(model.toggleMiniPlayerSavedCurrentListenLater())
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Added this episode to Listen Later")
        XCTAssertTrue(model.playFromLibrary(trackID: third.id))
        XCTAssertNil(model.miniPlayerSavedStatusText)
        XCTAssertTrue(model.toggleMiniPlayerSavedCurrentListenLater())
        XCTAssertNotNil(model.miniPlayerSavedStatusText)
        model.dismissMiniPlayerSavedStatus()
        XCTAssertNil(model.miniPlayerSavedStatusText)
    }

    func testQueueAllMovesAListenLaterEpisodeThatAlreadyPlayedPastTheCurrentEpisode() {
        let controller = PlaybackController(
            playlist: Playlist(tracks: [second, first], currentTrackID: first.id),
            engine: engine
        )
        model = PlayerViewModel(library: [first, second, third], controller: controller)
        XCTAssertEqual(model.queue.map(\.id), [second.id, first.id])
        XCTAssertTrue(model.addToListenLater(second.id))
        XCTAssertTrue(model.canQueueAllMiniPlayerSavedListenLater)
        XCTAssertEqual(model.queueAllMiniPlayerSavedListenLater(), 1)
        XCTAssertEqual(model.queue.map(\.id), [first.id, second.id])
        XCTAssertEqual(model.currentTrack?.id, first.id)
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Added 1 Listen Later episode to Up Next")
        XCTAssertFalse(model.canQueueAllMiniPlayerSavedListenLater)
        XCTAssertEqual(model.queueAllMiniPlayerSavedListenLater(), 0)
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Every Listen Later episode is already in Up Next")
    }

    func testQueueAllLeavesUpcomingListenLaterEpisodesAndTheCurrentEpisodeInPlace() {
        XCTAssertTrue(model.addToListenLater(first.id))
        XCTAssertTrue(model.addToListenLater(second.id))
        XCTAssertTrue(model.playNextMiniPlayerSavedTrack(second.id))
        XCTAssertEqual(model.queue.map(\.id), [first.id, second.id])
        XCTAssertFalse(model.canQueueAllMiniPlayerSavedListenLater)
        XCTAssertEqual(model.queueAllMiniPlayerSavedListenLater(), 0)
        XCTAssertEqual(model.queue.map(\.id), [first.id, second.id])
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Every Listen Later episode is already in Up Next")
        XCTAssertTrue(model.addToListenLater(third.id))
        XCTAssertTrue(model.canQueueAllMiniPlayerSavedListenLater)
        XCTAssertEqual(model.queueAllMiniPlayerSavedListenLater(), 1)
        XCTAssertEqual(model.queue.map(\.id), [first.id, second.id, third.id])
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Added 1 Listen Later episode to Up Next")
    }

    private func fillListenLaterInOrder() {
        XCTAssertTrue(model.addToListenLater(first.id))
        XCTAssertTrue(model.addToListenLater(second.id))
        XCTAssertTrue(model.addToListenLater(third.id))
    }

    func testMovingListenLaterRowsUpDownAndToTopReordersTheSavedList() {
        fillListenLaterInOrder()
        XCTAssertEqual(model.miniPlayerSavedRows.map(\.trackID), [first.id, second.id, third.id])
        XCTAssertEqual(model.miniPlayerSavedRows.compactMap { model.miniPlayerSavedListenLaterPositionText($0) }, ["1", "2", "3"])
        XCTAssertTrue(model.moveMiniPlayerSavedListenLaterRow(third.id, .up))
        XCTAssertEqual(model.listenLaterTracks.map(\.id), [first.id, third.id, second.id])
        XCTAssertEqual(model.miniPlayerSavedRows.map(\.trackID), [first.id, third.id, second.id])
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Moved Daily Show — Deep Dive to 2 of 3 in Listen Later")
        XCTAssertTrue(model.moveMiniPlayerSavedListenLaterRow(second.id, .top))
        XCTAssertEqual(model.miniPlayerSavedRows.map(\.trackID), [second.id, first.id, third.id])
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Moved Sleep Cast — Night Walk to the top of Listen Later")
        XCTAssertTrue(model.moveMiniPlayerSavedListenLaterRow(second.id, .down))
        XCTAssertEqual(model.miniPlayerSavedRows.map(\.trackID), [first.id, second.id, third.id])
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Moved Sleep Cast — Night Walk to 2 of 3 in Listen Later")
        XCTAssertTrue(model.moveMiniPlayerSavedListenLaterRow(first.id, .bottom))
        XCTAssertEqual(model.miniPlayerSavedRows.map(\.trackID), [second.id, third.id, first.id])
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Moved Daily Show — Morning Brief to the bottom of Listen Later")
    }

    func testMovingPastTheEndsOfListenLaterIsRefusedWithAStatus() {
        fillListenLaterInOrder()
        let rows = model.miniPlayerSavedRows
        XCTAssertFalse(model.canMoveMiniPlayerSavedListenLaterRow(rows[0], .up))
        XCTAssertFalse(model.canMoveMiniPlayerSavedListenLaterRow(rows[0], .top))
        XCTAssertTrue(model.canMoveMiniPlayerSavedListenLaterRow(rows[0], .down))
        XCTAssertFalse(model.canMoveMiniPlayerSavedListenLaterRow(rows[2], .down))
        XCTAssertFalse(model.moveMiniPlayerSavedListenLaterRow(first.id, .up))
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Daily Show — Morning Brief is already at the top of Listen Later")
        XCTAssertFalse(model.moveMiniPlayerSavedListenLaterRow(third.id, .down))
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Daily Show — Deep Dive is already at the bottom of Listen Later")
        XCTAssertEqual(model.listenLaterTracks.map(\.id), [first.id, second.id, third.id])
        XCTAssertFalse(model.moveMiniPlayerSavedListenLaterRow(UUID(), .up))
    }

    func testReorderIsUnavailableWhileSearchingOrOutsideTheListenLaterFilter() {
        fillListenLaterInOrder()
        XCTAssertTrue(model.showsMiniPlayerSavedReorderControls)
        model.miniPlayerSavedQuery = "night"
        XCTAssertFalse(model.showsMiniPlayerSavedReorderControls)
        XCTAssertNil(model.miniPlayerSavedListenLaterPositionText(model.miniPlayerSavedRows[1]))
        XCTAssertFalse(model.canMoveMiniPlayerSavedListenLaterRow(model.miniPlayerSavedRows[1], .up))
        XCTAssertFalse(model.moveMiniPlayerSavedListenLaterRow(second.id, .up))
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Clear the search to change the Listen Later order")
        model.miniPlayerSavedQuery = ""
        XCTAssertTrue(model.selectMiniPlayerSavedFilter(.allSaved))
        XCTAssertFalse(model.showsMiniPlayerSavedReorderControls)
        XCTAssertFalse(model.moveMiniPlayerSavedListenLaterRow(second.id, .up))
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Switch to Listen Later to change the order")
        XCTAssertEqual(model.listenLaterTracks.map(\.id), [first.id, second.id, third.id])
    }

    func testRowFavoriteToggleAddsAndRemovesFavoritesWithoutLeavingTheList() {
        fillListenLaterInOrder()
        XCTAssertEqual(model.miniPlayerSavedRowFavoriteHelp(model.miniPlayerSavedRows[1]), "Add Sleep Cast — Night Walk to Favorites")
        XCTAssertTrue(model.toggleMiniPlayerSavedRowFavorite(second.id))
        XCTAssertTrue(model.isFavorite(second.id))
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Added Sleep Cast — Night Walk to Favorites")
        XCTAssertEqual(model.miniPlayerSavedRowFavoriteHelp(model.miniPlayerSavedRows[1]), "Remove Sleep Cast — Night Walk from Favorites")
        XCTAssertEqual(model.miniPlayerSavedRows.map(\.isFavorite), [false, true, false])
        XCTAssertTrue(model.toggleMiniPlayerSavedRowFavorite(second.id))
        XCTAssertFalse(model.isFavorite(second.id))
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Removed Sleep Cast — Night Walk from Favorites")
        XCTAssertFalse(model.toggleMiniPlayerSavedRowFavorite(UUID()))
    }

    func testRowListenLaterToggleFromFavoritesAddsAndRemovesListenLater() {
        XCTAssertTrue(model.setFavorite(true, trackID: second.id))
        XCTAssertTrue(model.setFavorite(true, trackID: third.id))
        XCTAssertTrue(model.selectMiniPlayerSavedFilter(.favorites))
        XCTAssertEqual(model.miniPlayerSavedRowListenLaterHelp(model.miniPlayerSavedRows[0]), "Add Sleep Cast — Night Walk to Listen Later")
        XCTAssertTrue(model.toggleMiniPlayerSavedRowListenLater(second.id))
        XCTAssertTrue(model.isInListenLater(second.id))
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Added Sleep Cast — Night Walk to Listen Later")
        XCTAssertEqual(model.miniPlayerSavedRows.map(\.trackID), [second.id, third.id])
        XCTAssertEqual(model.miniPlayerSavedRowListenLaterHelp(model.miniPlayerSavedRows[0]), "Remove Sleep Cast — Night Walk from Listen Later")
        XCTAssertTrue(model.toggleMiniPlayerSavedRowListenLater(second.id))
        XCTAssertFalse(model.isInListenLater(second.id))
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Removed Sleep Cast — Night Walk from Listen Later")
        XCTAssertFalse(model.toggleMiniPlayerSavedRowListenLater(UUID()))
    }

    func testRemovingListenLaterFromARowOnTheListenLaterFilterDropsThatRow() {
        fillListenLaterInOrder()
        XCTAssertTrue(model.toggleMiniPlayerSavedRowListenLater(second.id))
        XCTAssertEqual(model.miniPlayerSavedRows.map(\.trackID), [first.id, third.id])
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Removed Sleep Cast — Night Walk from Listen Later")
        XCTAssertTrue(model.setFavorite(true, trackID: third.id))
        XCTAssertTrue(model.toggleMiniPlayerSavedRowFavorite(third.id))
        XCTAssertEqual(model.miniPlayerSavedRows.map(\.trackID), [first.id, third.id])
        XCTAssertEqual(model.miniPlayerSavedStatusText, "Removed Daily Show — Deep Dive from Favorites")
    }
}
