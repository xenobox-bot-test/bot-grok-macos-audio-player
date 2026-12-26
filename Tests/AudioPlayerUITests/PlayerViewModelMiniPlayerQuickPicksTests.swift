import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelMiniPlayerQuickPicksTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var third: AudioTrack!
    private var fourth: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = StubAudioEngine()
        first = AudioTrack(url: URL(fileURLWithPath: "/lib/one.m4a"), title: "Morning Brief", artist: "Host", album: "Daily Show", duration: 600, kind: .podcast)
        second = AudioTrack(url: URL(fileURLWithPath: "/lib/two.m4a"), title: "Night Walk", artist: "Host", album: "Sleep Cast", duration: 1200, kind: .podcast)
        third = AudioTrack(url: URL(fileURLWithPath: "/lib/three.m4a"), title: "Deep Dive", artist: "Host", album: "Daily Show", duration: 1800, kind: .podcast)
        fourth = AudioTrack(url: URL(fileURLWithPath: "/lib/four.m4a"), title: "Quick News", artist: "Host", album: "Daily Show", duration: 300, kind: .podcast)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [first], currentTrackID: first.id),
            engine: engine
        )
        model = PlayerViewModel(library: [first, second, third, fourth], controller: controller)
    }

    private var queueIDs: [UUID] {
        model.controller.queue.map(\.id)
    }

    func testQuickPicksStartOnUnplayedWithEveryLibraryEpisode() {
        XCTAssertEqual(model.miniPlayerQuickPickEffectiveSource, .unplayed)
        XCTAssertEqual(model.miniPlayerQuickPickRows.map(\.trackID), [first.id, second.id, third.id, fourth.id])
        XCTAssertEqual(model.miniPlayerQuickPickBadgeText, "4")
        XCTAssertTrue(model.miniPlayerQuickPickIsHighlighted)
        XCTAssertEqual(model.miniPlayerQuickPickSummaryText, "Unplayed: 4 episodes, 1:05:00 total")
        XCTAssertEqual(model.miniPlayerQuickPickSources.map(\.buttonTitle), [
            "Unplayed (4)", "In Progress (0)", "Short Unplayed (2)", "Favorites (0)", "Listen Later (0)"
        ])
        XCTAssertNil(model.miniPlayerQuickPickStatusText)
    }

    func testPlayedInProgressFavoriteAndHiddenEpisodesShapeThePicks() {
        XCTAssertTrue(model.markPlayed(trackID: third.id))
        XCTAssertTrue(model.playFromLibrary(trackID: second.id))
        XCTAssertTrue(model.setFavorite(true, trackID: fourth.id))
        XCTAssertTrue(model.hideTrack(first.id))
        XCTAssertEqual(model.miniPlayerQuickPickRows.map(\.trackID), [fourth.id])
        XCTAssertTrue(model.selectMiniPlayerQuickPickSource(.inProgress))
        XCTAssertEqual(model.miniPlayerQuickPickRows.map(\.trackID), [second.id])
        XCTAssertTrue(model.selectMiniPlayerQuickPickSource(.shortUnplayed))
        XCTAssertEqual(model.miniPlayerQuickPickRows.map(\.trackID), [fourth.id])
        XCTAssertTrue(model.selectMiniPlayerQuickPickSource(.favorites))
        XCTAssertEqual(model.miniPlayerQuickPickRows.map(\.trackID), [fourth.id])
        XCTAssertFalse(model.selectMiniPlayerQuickPickSource(.favorites))
    }

    func testSearchNarrowsTheVisibleRowsAndSummary() {
        model.miniPlayerQuickPickQuery = "sleep"
        XCTAssertEqual(model.miniPlayerQuickPickVisibleRows.map(\.trackID), [second.id])
        XCTAssertEqual(model.miniPlayerQuickPickSummaryText, "Unplayed: 1 of 4 episodes, 20:00 total")
        model.miniPlayerQuickPickQuery = "nothing here"
        XCTAssertTrue(model.miniPlayerQuickPickVisibleRows.isEmpty)
        XCTAssertEqual(model.miniPlayerQuickPickSummaryText, "No episodes in Unplayed match \"nothing here\"")
        XCTAssertFalse(model.canPlayMiniPlayerQuickPick)
    }

    func testSmartPlaylistAppearsAsAPickAndFallsBackWhenDeleted() {
        let id = model.createSmartPlaylist(
            named: "Daily Show Only",
            matchMode: .all,
            rules: [SmartPlaylistRuleDraft(field: .show, text: "Daily Show")]
        )
        guard let id else { return XCTFail("smart playlist was not created") }
        XCTAssertEqual(model.miniPlayerQuickPickSources.last?.buttonTitle, "Daily Show Only (3)")
        XCTAssertTrue(model.selectMiniPlayerQuickPickSource(.smartPlaylist(id)))
        XCTAssertEqual(model.miniPlayerQuickPickRows.map(\.trackID), [first.id, third.id, fourth.id])
        XCTAssertTrue(model.deleteSmartPlaylist(id: id))
        XCTAssertEqual(model.miniPlayerQuickPickEffectiveSource, .unplayed)
    }

    func testPlayingAPickStartsTheFirstEpisodeAndQueuesTheRestInOrder() {
        XCTAssertTrue(model.playMiniPlayerQuickPick())
        XCTAssertEqual(model.currentTrack?.id, first.id)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.controller.upcomingTrackIDs(), [second.id, third.id, fourth.id])
        XCTAssertEqual(model.miniPlayerQuickPickStatusText, "Continuing Daily Show — Morning Brief, 3 episodes from Unplayed queued after it")
    }

    func testPlayingAPickThatDoesNotContainTheCurrentEpisodeStartsItsFirstEpisode() {
        XCTAssertTrue(model.selectMiniPlayerQuickPickSource(.shortUnplayed))
        XCTAssertTrue(model.markPlayed(trackID: first.id))
        XCTAssertEqual(model.miniPlayerQuickPickRows.map(\.trackID), [fourth.id])
        XCTAssertTrue(model.playFromLibrary(trackID: third.id))
        XCTAssertTrue(model.playMiniPlayerQuickPick())
        XCTAssertEqual(model.currentTrack?.id, fourth.id)
        XCTAssertEqual(model.miniPlayerQuickPickStatusText, "Playing Short Unplayed from Daily Show — Quick News")
    }

    func testAddingAPickToUpNextAppendsMissingEpisodesAndSkipsOnesAlreadyUpcoming() {
        XCTAssertEqual(model.addMiniPlayerQuickPickToUpNext(), 3)
        XCTAssertEqual(queueIDs, [first.id, second.id, third.id, fourth.id])
        XCTAssertEqual(model.miniPlayerQuickPickStatusText, "Added 3 episodes from Unplayed to the end of Up Next")
        XCTAssertFalse(model.canAddMiniPlayerQuickPickToUpNext)
        XCTAssertEqual(model.addMiniPlayerQuickPickToUpNext(), 0)
        XCTAssertEqual(model.miniPlayerQuickPickStatusText, "Every episode in Unplayed is already in Up Next")
    }

    func testAddingAPickMovesAnEpisodeThatWasAlreadyPlayedBackToTheEnd() {
        XCTAssertTrue(model.controller.enqueue(second))
        XCTAssertTrue(model.playFromLibrary(trackID: first.id))
        XCTAssertTrue(model.playFromLibrary(trackID: second.id))
        XCTAssertEqual(model.listeningStatus(for: first.id), .inProgress)
        XCTAssertFalse(model.controller.upcomingTrackIDs().contains(first.id))
        XCTAssertTrue(model.selectMiniPlayerQuickPickSource(.inProgress))
        XCTAssertEqual(model.addMiniPlayerQuickPickToUpNext(), 1)
        XCTAssertEqual(model.controller.upcomingTrackIDs().last, first.id)
        XCTAssertEqual(queueIDs, [second.id, first.id])
    }

    func testRowPlayAndPlayNextReportTheirResults() {
        XCTAssertTrue(model.playNextMiniPlayerQuickPickTrack(third.id))
        XCTAssertEqual(model.controller.upcomingTrackIDs().first, third.id)
        XCTAssertEqual(model.miniPlayerQuickPickStatusText, "Daily Show — Deep Dive plays next")
        XCTAssertFalse(model.playNextMiniPlayerQuickPickTrack(third.id))
        XCTAssertEqual(model.miniPlayerQuickPickStatusText, "Daily Show — Deep Dive already plays next")
        XCTAssertFalse(model.playNextMiniPlayerQuickPickTrack(first.id))
        XCTAssertEqual(model.miniPlayerQuickPickStatusText, "Daily Show — Morning Brief is the current episode")
        XCTAssertTrue(model.playMiniPlayerQuickPickTrack(second.id))
        XCTAssertEqual(model.currentTrack?.id, second.id)
        XCTAssertEqual(model.miniPlayerQuickPickStatusText, "Started Sleep Cast — Night Walk")
        model.dismissMiniPlayerQuickPickStatus()
        XCTAssertNil(model.miniPlayerQuickPickStatusText)
    }
}

@MainActor
final class PlayerViewModelMiniPlayerQuickPicksStoppedResumeTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var resumeStore: InMemoryResumePositionStore!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var third: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = StubAudioEngine()
        resumeStore = InMemoryResumePositionStore()
        first = AudioTrack(url: URL(fileURLWithPath: "/lib/one.m4a"), title: "Morning Brief", artist: "Host", album: "Daily Show", duration: 600, kind: .podcast)
        second = AudioTrack(url: URL(fileURLWithPath: "/lib/two.m4a"), title: "Night Walk", artist: "Host", album: "Sleep Cast", duration: 1200, kind: .podcast)
        third = AudioTrack(url: URL(fileURLWithPath: "/lib/three.m4a"), title: "Deep Dive", artist: "Host", album: "Daily Show", duration: 1800, kind: .podcast)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [first], currentTrackID: first.id),
            engine: engine,
            resumeStore: resumeStore
        )
        model = PlayerViewModel(library: [first, second, third], controller: controller)
        XCTAssertTrue(model.setFavorite(true, trackID: first.id))
        XCTAssertTrue(model.setFavorite(true, trackID: second.id))
        XCTAssertTrue(model.setFavorite(true, trackID: third.id))
        XCTAssertTrue(model.selectMiniPlayerQuickPickSource(.favorites))
    }

    private func listenToFirstThenStop(at time: TimeInterval) {
        XCTAssertTrue(model.playFromLibrary(trackID: first.id))
        XCTAssertTrue(model.seek(to: time))
        XCTAssertTrue(model.stop())
        XCTAssertEqual(model.state, .stopped)
        XCTAssertEqual(model.currentTime, 0)
        XCTAssertEqual(resumeStore.position(for: first.id), time)
    }

    func testPlayPickResumesAStoppedCurrentEpisodeFromItsSavedPosition() {
        listenToFirstThenStop(at: 90)
        XCTAssertTrue(model.playMiniPlayerQuickPick())
        XCTAssertEqual(model.currentTrack?.id, first.id)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.currentTime, 90, accuracy: 0.01)
        XCTAssertEqual(model.controller.upcomingTrackIDs(), [second.id, third.id])
        XCTAssertEqual(model.miniPlayerQuickPickStatusText, "Continuing Daily Show — Morning Brief, 2 episodes from Favorites queued after it")
    }

    func testRowResumeRestartsAStoppedCurrentEpisodeFromItsSavedPosition() {
        listenToFirstThenStop(at: 75)
        XCTAssertTrue(model.playMiniPlayerQuickPickTrack(first.id))
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.currentTime, 75, accuracy: 0.01)
        XCTAssertEqual(model.miniPlayerQuickPickStatusText, "Resumed Daily Show — Morning Brief at 1:15")
    }

    func testPlayPickKeepsThePositionOfAPausedCurrentEpisode() {
        XCTAssertTrue(model.playFromLibrary(trackID: first.id))
        XCTAssertTrue(model.seek(to: 60))
        XCTAssertTrue(model.togglePlayPause())
        XCTAssertFalse(model.isPlaying)
        XCTAssertTrue(model.playMiniPlayerQuickPick())
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.currentTime, 60, accuracy: 0.01)
        XCTAssertEqual(model.controller.upcomingTrackIDs(), [second.id, third.id])
    }
}

@MainActor
final class PlayerViewModelMiniPlayerQuickPicksReplaceQueueTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var resumeStore: InMemoryResumePositionStore!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var third: AudioTrack!
    private var fourth: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = StubAudioEngine()
        resumeStore = InMemoryResumePositionStore()
        first = AudioTrack(url: URL(fileURLWithPath: "/lib/one.m4a"), title: "Morning Brief", artist: "Host", album: "Daily Show", duration: 600, kind: .podcast)
        second = AudioTrack(url: URL(fileURLWithPath: "/lib/two.m4a"), title: "Night Walk", artist: "Host", album: "Sleep Cast", duration: 1200, kind: .podcast)
        third = AudioTrack(url: URL(fileURLWithPath: "/lib/three.m4a"), title: "Deep Dive", artist: "Host", album: "Daily Show", duration: 1800, kind: .podcast)
        fourth = AudioTrack(url: URL(fileURLWithPath: "/lib/four.m4a"), title: "Quick News", artist: "Host", album: "Daily Show", duration: 300, kind: .podcast)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [first, second], currentTrackID: first.id),
            engine: engine,
            resumeStore: resumeStore
        )
        model = PlayerViewModel(library: [first, second, third, fourth], controller: controller)
        XCTAssertTrue(model.playFromLibrary(trackID: second.id))
        XCTAssertTrue(model.setFavorite(true, trackID: third.id))
        XCTAssertTrue(model.setFavorite(true, trackID: fourth.id))
        XCTAssertTrue(model.selectMiniPlayerQuickPickSource(.favorites))
        XCTAssertEqual(model.miniPlayerQuickPickRows.map(\.trackID), [third.id, fourth.id])
        XCTAssertEqual(queueIDs, [first.id, second.id])
    }

    private var queueIDs: [UUID] {
        model.controller.queue.map(\.id)
    }

    func testReplaceQueueSwapsTheQueueForThePickAndStartsItsFirstEpisode() {
        XCTAssertTrue(model.canReplaceQueueWithMiniPlayerQuickPick)
        XCTAssertFalse(model.canUndoMiniPlayerQuickPickReplaceQueue)
        XCTAssertTrue(model.replaceQueueWithMiniPlayerQuickPick())
        XCTAssertEqual(queueIDs, [third.id, fourth.id])
        XCTAssertEqual(model.currentTrack?.id, third.id)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.controller.upcomingTrackIDs(), [fourth.id])
        XCTAssertEqual(
            model.miniPlayerQuickPickStatusText,
            "Replaced the queue with Favorites. Playing Daily Show — Deep Dive, 1 episode from Favorites after it"
        )
        XCTAssertTrue(model.canUndoMiniPlayerQuickPickReplaceQueue)
    }

    func testUndoReplaceQueueBringsBackThePreviousQueueAndEpisode() {
        XCTAssertTrue(model.seek(to: 45))
        XCTAssertTrue(model.replaceQueueWithMiniPlayerQuickPick())
        XCTAssertTrue(model.undoMiniPlayerQuickPickReplaceQueue())
        XCTAssertEqual(queueIDs, [first.id, second.id])
        XCTAssertEqual(model.currentTrack?.id, second.id)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.currentTime, 45, accuracy: 0.01)
        XCTAssertEqual(model.miniPlayerQuickPickStatusText, "Restored the queue from before replacing it with Favorites")
        XCTAssertFalse(model.canUndoMiniPlayerQuickPickReplaceQueue)
        XCTAssertFalse(model.undoMiniPlayerQuickPickReplaceQueue())
    }

    func testUndoReplaceQueueKeepsAPausedPreviousEpisodePaused() {
        XCTAssertTrue(model.togglePlayPause())
        XCTAssertFalse(model.isPlaying)
        XCTAssertTrue(model.replaceQueueWithMiniPlayerQuickPick())
        XCTAssertTrue(model.isPlaying)
        XCTAssertTrue(model.undoMiniPlayerQuickPickReplaceQueue())
        XCTAssertEqual(model.currentTrack?.id, second.id)
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.state, .paused)
    }

    func testUndoReplaceQueueDisappearsAfterTheQueueChangesAgain() {
        XCTAssertTrue(model.replaceQueueWithMiniPlayerQuickPick())
        XCTAssertTrue(model.controller.enqueue(first))
        XCTAssertFalse(model.canUndoMiniPlayerQuickPickReplaceQueue)
        XCTAssertFalse(model.undoMiniPlayerQuickPickReplaceQueue())
        XCTAssertEqual(queueIDs, [third.id, fourth.id, first.id])
    }

    func testReplaceQueueUsesOnlyTheEpisodesThatMatchTheSearch() {
        model.miniPlayerQuickPickQuery = "quick"
        XCTAssertEqual(model.miniPlayerQuickPickVisibleRows.map(\.trackID), [fourth.id])
        XCTAssertTrue(model.replaceQueueWithMiniPlayerQuickPick())
        XCTAssertEqual(queueIDs, [fourth.id])
        XCTAssertEqual(model.currentTrack?.id, fourth.id)
        XCTAssertEqual(model.miniPlayerQuickPickStatusText, "Replaced the queue with Favorites. Playing Daily Show — Quick News")
    }

    func testReplaceQueueStartsAtTheFirstEpisodeEvenWhenALaterPickEpisodeIsCurrent() {
        XCTAssertTrue(model.playFromLibrary(trackID: fourth.id))
        XCTAssertTrue(model.replaceQueueWithMiniPlayerQuickPick())
        XCTAssertEqual(model.currentTrack?.id, third.id)
        XCTAssertEqual(queueIDs, [third.id, fourth.id])
        XCTAssertTrue(model.undoMiniPlayerQuickPickReplaceQueue())
        XCTAssertEqual(model.currentTrack?.id, fourth.id)
        XCTAssertTrue(model.isPlaying)
    }

    func testReplacingWithTheQueueThatIsAlreadyThePickReportsItAndOffersNoUndo() {
        XCTAssertTrue(model.replaceQueueWithMiniPlayerQuickPick())
        XCTAssertFalse(model.replaceQueueWithMiniPlayerQuickPick())
        XCTAssertEqual(model.miniPlayerQuickPickStatusText, "The queue is already Favorites")
        XCTAssertEqual(queueIDs, [third.id, fourth.id])
    }

    func testReplaceQueueResumesAStoppedFirstEpisodeFromItsSavedPosition() {
        XCTAssertTrue(model.playFromLibrary(trackID: third.id))
        XCTAssertTrue(model.seek(to: 120))
        XCTAssertTrue(model.stop())
        XCTAssertEqual(model.state, .stopped)
        XCTAssertTrue(model.replaceQueueWithMiniPlayerQuickPick())
        XCTAssertEqual(model.currentTrack?.id, third.id)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.currentTime, 120, accuracy: 0.01)
        XCTAssertEqual(queueIDs, [third.id, fourth.id])
        XCTAssertEqual(
            model.miniPlayerQuickPickStatusText,
            "Replaced the queue with Favorites. Resumed Daily Show — Deep Dive at 2:00, 1 episode from Favorites after it"
        )
    }

    func testReplaceQueueIsUnavailableWhenTheSearchMatchesNothing() {
        model.miniPlayerQuickPickQuery = "nothing here"
        XCTAssertFalse(model.canReplaceQueueWithMiniPlayerQuickPick)
        XCTAssertFalse(model.replaceQueueWithMiniPlayerQuickPick())
        XCTAssertEqual(queueIDs, [first.id, second.id])
        XCTAssertEqual(model.currentTrack?.id, second.id)
    }
}
