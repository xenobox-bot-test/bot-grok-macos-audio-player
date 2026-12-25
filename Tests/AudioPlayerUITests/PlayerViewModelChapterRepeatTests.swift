import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelChapterRepeatTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var track: AudioTrack!
    private var nextTrack: AudioTrack!
    private var intro: Chapter!
    private var interview: Chapter!
    private var outro: Chapter!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = StubAudioEngine()
        track = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", duration: 300, kind: .podcast)
        nextTrack = AudioTrack(url: URL(fileURLWithPath: "/lib/next.m4a"), title: "Next", duration: 300, kind: .podcast)
        intro = Chapter(trackID: track.id, title: "Intro", startTime: 0)
        interview = Chapter(trackID: track.id, title: "Interview", startTime: 60)
        outro = Chapter(trackID: track.id, title: "Outro", startTime: 240)
        makeModel(chapters: [intro, interview, outro])
    }

    private func makeModel(chapters: [Chapter]) {
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track, nextTrack], currentTrackID: track.id),
            engine: engine
        )
        model = PlayerViewModel(library: [track, nextTrack], controller: controller, chapters: chapters)
        model.selectQueueTrack(id: track.id)
    }

    private func startPlaying() {
        if !model.isPlaying {
            XCTAssertTrue(model.togglePlayPause())
        }
        XCTAssertTrue(model.isPlaying)
    }

    private func advancePlayback(to time: TimeInterval) {
        engine.currentTime = time
        model.refreshPlaybackProgress(elapsed: 0.25)
    }

    func testRepeatChapterIsOffUntilTheListenerTurnsItOn() {
        XCTAssertFalse(model.isChapterRepeatActive)
        XCTAssertEqual(model.chapterRepeatButtonTitle, "Repeat Chapter")
        XCTAssertNil(model.chapterRepeatStatusText)
        XCTAssertTrue(model.canToggleChapterRepeat)
        startPlaying()
        XCTAssertTrue(model.seek(to: 90))
        advancePlayback(to: 241)
        XCTAssertEqual(engine.currentTime, 241)
    }

    func testTurningOnRepeatChapterLocksTheChapterUnderThePlayhead() {
        startPlaying()
        XCTAssertTrue(model.seek(to: 90))
        XCTAssertTrue(model.toggleChapterRepeat())
        XCTAssertTrue(model.isChapterRepeatActive)
        XCTAssertEqual(model.chapterRepeatButtonTitle, "Repeat Chapter On")
        XCTAssertEqual(model.chapterRepeatRange?.chapterStart, 60)
        XCTAssertEqual(model.chapterRepeatRange?.chapterEnd, 240)
        XCTAssertEqual(model.chapterRepeatStatusText, "Repeating Interview (1:00 to 4:00)")
        XCTAssertTrue(model.isChapterBeingRepeated(interview))
        XCTAssertFalse(model.isChapterBeingRepeated(intro))
        XCTAssertEqual(model.chapterRepeatMenuTitle(interview), "Stop Repeating This Chapter")
        XCTAssertEqual(model.chapterRepeatMenuTitle(intro), "Repeat This Chapter")
    }

    func testPlaybackJumpsBackToTheChapterStartWhenTheChapterEnds() {
        startPlaying()
        XCTAssertTrue(model.seek(to: 90))
        XCTAssertTrue(model.toggleChapterRepeat())
        advancePlayback(to: 239)
        XCTAssertEqual(engine.currentTime, 239)
        advancePlayback(to: 240.5)
        XCTAssertEqual(engine.currentTime, 60)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.chapterRepeatLoopCount, 1)
        XCTAssertEqual(model.chapterRepeatStatusText, "Repeating Interview (1:00 to 4:00), looped once")
        advancePlayback(to: 240)
        XCTAssertEqual(engine.currentTime, 60)
        XCTAssertEqual(model.chapterRepeatStatusText, "Repeating Interview (1:00 to 4:00), looped 2 times")
    }

    func testTurningRepeatChapterOffLetsPlaybackContinueIntoTheNextChapter() {
        startPlaying()
        XCTAssertTrue(model.seek(to: 90))
        XCTAssertTrue(model.toggleChapterRepeat())
        XCTAssertTrue(model.toggleChapterRepeat())
        XCTAssertFalse(model.isChapterRepeatActive)
        XCTAssertEqual(model.chapterRepeatChangeStatus, "Stopped repeating Interview")
        advancePlayback(to: 245)
        XCTAssertEqual(engine.currentTime, 245)
    }

    func testPausedPlaybackDoesNotJumpBackUntilItPlaysAgain() {
        startPlaying()
        XCTAssertTrue(model.seek(to: 90))
        XCTAssertTrue(model.toggleChapterRepeat())
        XCTAssertTrue(model.togglePlayPause())
        advancePlayback(to: 241)
        XCTAssertEqual(engine.currentTime, 241)
        startPlaying()
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(engine.currentTime, 60)
    }

    func testSeekingIntoAnotherChapterMovesTheRepeatToThatChapter() {
        startPlaying()
        XCTAssertTrue(model.seek(to: 90))
        XCTAssertTrue(model.toggleChapterRepeat())
        XCTAssertTrue(model.seek(to: 20))
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(model.chapterRepeatRange?.chapterTitle, "Intro")
        XCTAssertEqual(model.chapterRepeatLoopCount, 0)
        advancePlayback(to: 61)
        XCTAssertEqual(engine.currentTime, 0)
    }

    func testSeekingInsideTheRepeatedChapterKeepsIt() {
        startPlaying()
        XCTAssertTrue(model.seek(to: 90))
        XCTAssertTrue(model.toggleChapterRepeat())
        XCTAssertTrue(model.seek(to: 150))
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(model.chapterRepeatRange?.chapterTitle, "Interview")
    }

    func testChoosingRepeatThisChapterFromAnotherChapterJumpsToItsStart() {
        startPlaying()
        XCTAssertTrue(model.seek(to: 20))
        XCTAssertTrue(model.toggleChapterRepeat(for: outro))
        XCTAssertEqual(engine.currentTime, 240)
        XCTAssertTrue(model.isChapterBeingRepeated(outro))
        XCTAssertEqual(model.chapterRepeatRange?.chapterEnd, 300)
    }

    func testChoosingTheRepeatedChapterAgainStopsRepeating() {
        startPlaying()
        XCTAssertTrue(model.toggleChapterRepeat(for: interview))
        XCTAssertTrue(model.isChapterRepeatActive)
        XCTAssertTrue(model.toggleChapterRepeat(for: interview))
        XCTAssertFalse(model.isChapterRepeatActive)
    }

    func testRepeatChapterIsUnavailableWithoutChapters() {
        makeModel(chapters: [])
        startPlaying()
        XCTAssertFalse(model.canToggleChapterRepeat)
        XCTAssertFalse(model.toggleChapterRepeat())
        XCTAssertEqual(model.chapterRepeatButtonHelp, "Add chapters to repeat one of them")
    }

    func testChangingTrackStopsRepeatingTheChapter() {
        startPlaying()
        XCTAssertTrue(model.seek(to: 90))
        XCTAssertTrue(model.toggleChapterRepeat())
        XCTAssertTrue(model.selectQueueTrack(id: nextTrack.id))
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertFalse(model.isChapterRepeatActive)
    }

    func testStartingAnABLoopStopsRepeatingTheChapter() {
        startPlaying()
        XCTAssertTrue(model.seek(to: 90))
        XCTAssertTrue(model.toggleChapterRepeat())
        XCTAssertTrue(model.markSegmentLoopStart())
        XCTAssertFalse(model.isChapterRepeatActive)
    }

    func testRepeatingAChapterPlaysItEvenWhenItIsMarkedSkipped() {
        startPlaying()
        XCTAssertTrue(model.toggleChapterSkip(interview))
        XCTAssertTrue(model.seek(to: 90))
        XCTAssertTrue(model.toggleChapterRepeat())
        advancePlayback(to: 120)
        XCTAssertEqual(engine.currentTime, 120)
        advancePlayback(to: 240)
        XCTAssertEqual(engine.currentTime, 60)
    }

    func testFinishingTheTrackRestartsTheRepeatedLastChapter() {
        startPlaying()
        XCTAssertTrue(model.seek(to: 250))
        XCTAssertTrue(model.toggleChapterRepeat())
        model.controller.trackDidFinish()
        XCTAssertEqual(engine.currentTime, 240)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.currentTrack?.id, track.id)
        XCTAssertEqual(model.chapterRepeatLoopCount, 1)
    }

    func testFinishingTheTrackMovesOnWhenTheRepeatedChapterIsNotTheLast() {
        startPlaying()
        XCTAssertTrue(model.seek(to: 90))
        XCTAssertTrue(model.toggleChapterRepeat())
        model.controller.trackDidFinish()
        XCTAssertFalse(model.isPlaying)
    }

    func testEndOfChapterSleepStopsInsteadOfRepeatingTheChapter() {
        startPlaying()
        XCTAssertTrue(model.seek(to: 90))
        XCTAssertTrue(model.toggleChapterRepeat())
        XCTAssertTrue(model.startSleepTimerAtEndOfChapter())
        advancePlayback(to: 240)
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.chapterRepeatLoopCount, 0)
    }

    func testAddingAChapterInsideTheRepeatedChapterShortensTheRepeatedRange() {
        startPlaying()
        XCTAssertTrue(model.seek(to: 90))
        XCTAssertTrue(model.toggleChapterRepeat())
        XCTAssertTrue(model.seek(to: 150))
        XCTAssertNotNil(model.addChapterAtCurrentTime(title: "Break"))
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(model.chapterRepeatRange?.chapterEnd, 150)
        startPlaying()
        advancePlayback(to: 150)
        XCTAssertEqual(engine.currentTime, 60)
    }

    func testPlayingAgainAfterStopReturnsToTheRepeatedChapterStart() {
        startPlaying()
        XCTAssertTrue(model.seek(to: 90))
        XCTAssertTrue(model.toggleChapterRepeat())
        XCTAssertTrue(model.stop())
        XCTAssertEqual(engine.currentTime, 0)
        startPlaying()
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(engine.currentTime, 60)
        XCTAssertEqual(model.chapterRepeatRange?.chapterTitle, "Interview")
        XCTAssertEqual(model.chapterRepeatLoopCount, 0)
        advancePlayback(to: 240)
        XCTAssertEqual(engine.currentTime, 60)
        XCTAssertEqual(model.chapterRepeatLoopCount, 1)
    }

    func testStoppedPlayheadBehindTheRepeatedChapterReturnsToItsStartBeforePlaying() {
        startPlaying()
        XCTAssertTrue(model.seek(to: 90))
        XCTAssertTrue(model.toggleChapterRepeat())
        XCTAssertTrue(model.stop())
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(engine.currentTime, 60)
        XCTAssertFalse(model.isPlaying)
        XCTAssertTrue(model.isChapterBeingRepeated(interview))
    }

    func testResumeRewindAcrossTheRepeatedChapterStartReturnsToItsStart() {
        startPlaying()
        XCTAssertTrue(model.setResumeRewind(seconds: 15))
        XCTAssertTrue(model.seek(to: 65))
        XCTAssertTrue(model.toggleChapterRepeat())
        XCTAssertTrue(model.togglePlayPause())
        XCTAssertTrue(model.togglePlayPause())
        XCTAssertEqual(engine.currentTime, 50)
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(engine.currentTime, 60)
        XCTAssertEqual(model.chapterRepeatRange?.chapterTitle, "Interview")
        XCTAssertEqual(model.chapterRepeatLoopCount, 0)
    }

    func testResumeRewindInsideTheRepeatedChapterKeepsTheRewoundPosition() {
        startPlaying()
        XCTAssertTrue(model.setResumeRewind(seconds: 15))
        XCTAssertTrue(model.seek(to: 120))
        XCTAssertTrue(model.toggleChapterRepeat())
        XCTAssertTrue(model.togglePlayPause())
        XCTAssertTrue(model.togglePlayPause())
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(engine.currentTime, 105)
        XCTAssertEqual(model.chapterRepeatRange?.chapterTitle, "Interview")
    }

    func testSeekingBackBeforeTheRepeatedChapterStillMovesTheRepeatInsteadOfReturning() {
        startPlaying()
        XCTAssertTrue(model.seek(to: 90))
        XCTAssertTrue(model.toggleChapterRepeat())
        XCTAssertTrue(model.seek(to: 10))
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(engine.currentTime, 10)
        XCTAssertEqual(model.chapterRepeatRange?.chapterTitle, "Intro")
    }

    func testTimelineProgressMarksTheRepeatedChapterRange() {
        startPlaying()
        XCTAssertTrue(model.seek(to: 90))
        XCTAssertNil(model.chapterRepeatStartProgress)
        XCTAssertTrue(model.toggleChapterRepeat())
        XCTAssertEqual(model.chapterRepeatStartProgress ?? -1, 0.2, accuracy: 0.0001)
        XCTAssertEqual(model.chapterRepeatEndProgress ?? -1, 0.8, accuracy: 0.0001)
        model.stopChapterRepeat()
        XCTAssertNil(model.chapterRepeatEndProgress)
    }
}
