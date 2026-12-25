import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelChapterSleepTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var track: AudioTrack!
    private var nextTrack: AudioTrack!
    private var model: PlayerViewModel!

    private func makeModel(withChapters: Bool = true) {
        engine = StubAudioEngine()
        track = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", duration: 300, kind: .podcast)
        nextTrack = AudioTrack(url: URL(fileURLWithPath: "/lib/next.m4a"), title: "Next", duration: 300, kind: .podcast)
        let chapters = withChapters ? [
            Chapter(trackID: track.id, title: "Intro", startTime: 0),
            Chapter(trackID: track.id, title: "Main Topic", startTime: 60),
            Chapter(trackID: track.id, title: "Wrap Up", startTime: 240)
        ] : []
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track, nextTrack], currentTrackID: track.id),
            engine: engine
        )
        model = PlayerViewModel(library: [track, nextTrack], controller: controller, chapters: chapters)
        model.selectQueueTrack(id: track.id)
    }

    override func setUp() async throws {
        makeModel()
    }

    private func startPlaying() {
        if !model.isPlaying {
            XCTAssertTrue(model.togglePlayPause())
        }
        XCTAssertTrue(model.isPlaying)
    }

    func testEndOfChapterIsUnavailableWithoutChapters() {
        makeModel(withChapters: false)
        XCTAssertFalse(model.canStartSleepTimerAtEndOfChapter)
        XCTAssertFalse(model.startSleepTimerAtEndOfChapter())
        XCTAssertFalse(model.sleepTimer.isActive)
    }

    func testEndOfChapterIsAvailableWhenTheTrackHasChapters() {
        XCTAssertTrue(model.canStartSleepTimerAtEndOfChapter)
    }

    func testStartingEndOfChapterShowsTheChapterAndTimeLeft() {
        XCTAssertTrue(model.seek(to: 20))
        XCTAssertTrue(model.startSleepTimerAtEndOfChapter())
        XCTAssertEqual(model.sleepTimer.mode, .endOfChapter)
        XCTAssertTrue(model.isSleepTimerWaitingForChapterEnd)
        XCTAssertEqual(model.sleepTimerRemainingText, "End of chapter, 0:40 left in Intro")
    }

    func testTimeLeftInChapterFollowsPlaybackSpeed() {
        XCTAssertTrue(model.seek(to: 20))
        model.setRate(2)
        XCTAssertTrue(model.startSleepTimerAtEndOfChapter())
        XCTAssertEqual(model.sleepTimerRemainingText, "End of chapter, 0:20 left in Intro")
    }

    func testPlaybackPausesWhenTheCurrentChapterEnds() {
        XCTAssertTrue(model.seek(to: 20))
        startPlaying()
        XCTAssertTrue(model.startSleepTimerAtEndOfChapter())
        engine.currentTime = 45
        XCTAssertFalse(model.refreshPlaybackProgress(elapsed: 0.25))
        XCTAssertTrue(model.isPlaying)
        engine.currentTime = 60.1
        XCTAssertTrue(model.refreshPlaybackProgress(elapsed: 0.25))
        XCTAssertFalse(model.isPlaying)
        XCTAssertFalse(model.sleepTimer.isActive)
        XCTAssertNil(model.sleepTimerRemainingText)
        XCTAssertEqual(model.currentTrack?.id, track.id)
    }

    func testPausedPlaybackDoesNotExpireAtTheChapterEnd() {
        XCTAssertTrue(model.seek(to: 20))
        XCTAssertTrue(model.startSleepTimerAtEndOfChapter())
        engine.currentTime = 61
        XCTAssertFalse(model.refreshPlaybackProgress(elapsed: 0.25))
        XCTAssertTrue(model.sleepTimer.isActive)
    }

    func testSeekingIntoALaterChapterMovesTheStopToThatChapterEnd() {
        XCTAssertTrue(model.seek(to: 20))
        startPlaying()
        XCTAssertTrue(model.startSleepTimerAtEndOfChapter())
        XCTAssertTrue(model.seek(to: 100))
        engine.currentTime = 100.2
        XCTAssertFalse(model.refreshPlaybackProgress(elapsed: 0.25))
        XCTAssertTrue(model.isPlaying)
        XCTAssertTrue(model.sleepTimer.isActive)
        XCTAssertEqual(model.sleepTimerRemainingText, "End of chapter, 2:20 left in Main Topic")
        engine.currentTime = 240
        XCTAssertTrue(model.refreshPlaybackProgress(elapsed: 0.25))
        XCTAssertFalse(model.isPlaying)
    }

    func testSeekingBackToAnEarlierChapterMovesTheStopBack() {
        XCTAssertTrue(model.seek(to: 250))
        startPlaying()
        XCTAssertTrue(model.startSleepTimerAtEndOfChapter())
        XCTAssertTrue(model.seek(to: 70))
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(model.sleepTimerRemainingText, "End of chapter, 2:50 left in Main Topic")
        engine.currentTime = 240
        XCTAssertTrue(model.refreshPlaybackProgress(elapsed: 0.25))
        XCTAssertFalse(model.isPlaying)
    }

    func testJumpingToTheNextChapterWithTheChapterButtonRetargetsTheStop() {
        XCTAssertTrue(model.seek(to: 20))
        startPlaying()
        XCTAssertTrue(model.startSleepTimerAtEndOfChapter())
        XCTAssertTrue(model.jumpToNextChapter())
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.sleepTimerRemainingText, "End of chapter, 3:00 left in Main Topic")
    }

    func testCountdownDoesNotExpireEndOfChapterSleep() {
        XCTAssertTrue(model.seek(to: 20))
        startPlaying()
        XCTAssertTrue(model.startSleepTimerAtEndOfChapter())
        for _ in 0..<40 {
            engine.currentTime += 0.25
            model.refreshPlaybackProgress(elapsed: 0.25)
        }
        XCTAssertTrue(model.sleepTimer.isActive)
        XCTAssertTrue(model.isPlaying)
    }

    func testChoosingFifteenMinutesReplacesEndOfChapterSleep() {
        XCTAssertTrue(model.startSleepTimerAtEndOfChapter())
        model.startSleepTimer(minutes: 15)
        XCTAssertEqual(model.sleepTimer.mode, .countdown)
        XCTAssertFalse(model.isSleepTimerWaitingForChapterEnd)
        engine.currentTime = 61
        startPlaying()
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertTrue(model.isPlaying)
    }

    func testCancelStopsWaitingForTheChapterEnd() {
        XCTAssertTrue(model.seek(to: 20))
        startPlaying()
        XCTAssertTrue(model.startSleepTimerAtEndOfChapter())
        model.cancelSleepTimer()
        XCTAssertNil(model.sleepTimerRemainingText)
        engine.currentTime = 61
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertTrue(model.isPlaying)
    }

    func testSwitchingToAnotherTrackCancelsEndOfChapterSleep() {
        XCTAssertTrue(model.startSleepTimerAtEndOfChapter())
        model.selectQueueTrack(id: nextTrack.id)
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertFalse(model.sleepTimer.isActive)
        XCTAssertFalse(model.isSleepTimerWaitingForChapterEnd)
    }

    func testLastChapterEndAtTheTrackEndDoesNotStartTheNextTrack() {
        XCTAssertTrue(model.seek(to: 250))
        startPlaying()
        XCTAssertTrue(model.startSleepTimerAtEndOfChapter())
        XCTAssertEqual(model.sleepTimerRemainingText, "End of chapter, 0:50 left in Wrap Up")
        model.controller.trackDidFinish()
        XCTAssertEqual(model.currentTrack?.id, track.id)
        XCTAssertFalse(model.isPlaying)
        XCTAssertFalse(model.sleepTimer.isActive)
    }

    func testAddingAChapterInsideTheCurrentChapterShortensTheWait() {
        XCTAssertTrue(model.seek(to: 70))
        startPlaying()
        XCTAssertTrue(model.startSleepTimerAtEndOfChapter())
        XCTAssertTrue(model.seek(to: 150))
        XCTAssertNotNil(model.addChapterAtCurrentTime(title: "Interview"))
        XCTAssertTrue(model.seek(to: 80))
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(model.sleepTimerRemainingText, "End of chapter, 1:10 left in Main Topic")
        engine.currentTime = 150
        XCTAssertTrue(model.refreshPlaybackProgress(elapsed: 0.25))
        XCTAssertFalse(model.isPlaying)
    }

    func testSynchronizePlaybackAlsoStopsAtTheChapterEnd() {
        XCTAssertTrue(model.seek(to: 20))
        startPlaying()
        XCTAssertTrue(model.startSleepTimerAtEndOfChapter())
        engine.currentTime = 60
        XCTAssertTrue(model.synchronizePlayback(elapsed: 0.25))
        XCTAssertFalse(model.isPlaying)
    }
}

@MainActor
final class PlayerViewModelChapterSleepSplitTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var track: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = StubAudioEngine()
        track = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", duration: 300, kind: .podcast)
        let chapters = [
            Chapter(trackID: track.id, title: "Intro", startTime: 0),
            Chapter(trackID: track.id, title: "Main Topic", startTime: 60),
            Chapter(trackID: track.id, title: "Wrap Up", startTime: 240)
        ]
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track], currentTrackID: track.id),
            engine: engine
        )
        model = PlayerViewModel(library: [track], controller: controller, chapters: chapters)
        model.selectQueueTrack(id: track.id)
        XCTAssertTrue(model.togglePlayPause())
    }

    func testChapterAddedEarlierInTheFirstChapterKeepsPlayingUntilTheNewChapterEnds() {
        XCTAssertTrue(model.seek(to: 20))
        XCTAssertTrue(model.startSleepTimerAtEndOfChapter())
        engine.currentTime = 40
        XCTAssertNotNil(model.addChapterAtCurrentTime(title: "Sponsor", at: 30))
        XCTAssertFalse(model.refreshPlaybackProgress(elapsed: 0.25))
        XCTAssertTrue(model.isPlaying)
        XCTAssertTrue(model.sleepTimer.isActive)
        XCTAssertEqual(model.sleepTimerRemainingText, "End of chapter, 0:20 left in Sponsor")
        engine.currentTime = 60
        XCTAssertTrue(model.refreshPlaybackProgress(elapsed: 0.25))
        XCTAssertFalse(model.isPlaying)
    }

    func testChapterAddedEarlierInALaterChapterKeepsPlayingUntilTheNewChapterEnds() {
        XCTAssertTrue(model.seek(to: 70))
        XCTAssertTrue(model.startSleepTimerAtEndOfChapter())
        engine.currentTime = 120
        XCTAssertNotNil(model.addChapterAtCurrentTime(title: "Interview", at: 90))
        XCTAssertFalse(model.refreshPlaybackProgress(elapsed: 0.25))
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.sleepTimerRemainingText, "End of chapter, 2:00 left in Interview")
        engine.currentTime = 240
        XCTAssertTrue(model.refreshPlaybackProgress(elapsed: 0.25))
        XCTAssertFalse(model.isPlaying)
    }

    func testChapterAddedAheadOfThePlayheadStillEndsTheWaitAtThatChapter() {
        XCTAssertTrue(model.seek(to: 70))
        XCTAssertTrue(model.startSleepTimerAtEndOfChapter())
        engine.currentTime = 80
        XCTAssertNotNil(model.addChapterAtCurrentTime(title: "Interview", at: 150))
        XCTAssertFalse(model.refreshPlaybackProgress(elapsed: 0.25))
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.sleepTimerRemainingText, "End of chapter, 1:10 left in Main Topic")
        engine.currentTime = 150
        XCTAssertTrue(model.refreshPlaybackProgress(elapsed: 0.25))
        XCTAssertFalse(model.isPlaying)
    }

    func testCrossingIntoTheNextChapterStillPausesWhenNoChapterWasAdded() {
        XCTAssertTrue(model.seek(to: 20))
        XCTAssertTrue(model.startSleepTimerAtEndOfChapter())
        engine.currentTime = 75
        XCTAssertTrue(model.refreshPlaybackProgress(elapsed: 0.25))
        XCTAssertFalse(model.isPlaying)
        XCTAssertFalse(model.sleepTimer.isActive)
    }
}
