import AppKit
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelMiniPlayerListeningGoalsTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var episode: AudioTrack!
    private var model: PlayerViewModel!
    private var clock = Date(timeIntervalSince1970: 1_798_000_000)

    override func setUp() async throws {
        engine = StubAudioEngine()
        episode = AudioTrack(url: URL(fileURLWithPath: "/lib/ep.m4a"), title: "Episode 1", artist: "Host", album: "Daily Show", duration: 300, kind: .podcast)
        let controller = PlaybackController(playlist: Playlist(tracks: [episode]), engine: engine)
        controller.analyzesSilenceOnLoad = false
        model = PlayerViewModel(library: [episode], controller: controller)
        model.currentDate = { [unowned self] in self.clock }
    }

    private func play() {
        XCTAssertTrue(model.playFromLibrary(trackID: episode.id))
        XCTAssertTrue(model.isPlaying)
    }

    private func advance(_ seconds: TimeInterval, movingPlayhead: Bool = true, step: TimeInterval = 0.5) {
        var remaining = seconds
        while remaining > 0.0001 {
            let chunk = min(step, remaining)
            if movingPlayhead {
                engine.currentTime += chunk * Double(engine.rate)
            }
            model.refreshPlaybackProgress(elapsed: chunk)
            remaining -= chunk
        }
    }

    func testGoalsStartWithStatsBadgeAndNoGoal() {
        XCTAssertEqual(model.miniPlayerGoalsBadgeText, "Stats")
        XCTAssertFalse(model.miniPlayerGoalsIsHighlighted)
        XCTAssertEqual(model.miniPlayerGoalsHeadlineText, "No daily goal")
        XCTAssertEqual(model.miniPlayerGoalsTodayProgressText, "0 min listened today")
        XCTAssertNil(model.miniPlayerGoalsStatusText)
        XCTAssertFalse(model.miniPlayerGoalsCanResetSession)
        XCTAssertFalse(model.miniPlayerGoalsCanStepDown)
    }

    func testChoosingAPresetShowsPercentBadgeAndStatus() {
        play()
        advance(1170)
        XCTAssertTrue(model.selectMiniPlayerGoalsPreset(30))
        XCTAssertEqual(model.miniPlayerGoalsBadgeText, "65%")
        XCTAssertTrue(model.miniPlayerGoalsIsHighlighted)
        XCTAssertEqual(model.miniPlayerGoalsTodayProgressText, "19 min of 30 min today")
        XCTAssertEqual(model.miniPlayerGoalsHeadlineText, "65%, 10 min to go")
        XCTAssertEqual(model.dailyListeningGoalMinutes, 30)
        XCTAssertEqual(model.miniPlayerGoalsStatusText, "Daily goal set to 30 min")
        XCTAssertTrue(model.isMiniPlayerGoalsPresetSelected(30))
    }

    func testReachingTheGoalShowsDoneAndGoalReached() {
        model.selectMiniPlayerGoalsPreset(15)
        play()
        advance(900)
        XCTAssertEqual(model.miniPlayerGoalsBadgeText, "Done")
        XCTAssertEqual(model.miniPlayerGoalsHeadlineText, "Goal reached!")
        XCTAssertEqual(model.miniPlayerGoalsProgressFraction, 1, accuracy: 0.001)
    }

    func testSteppingTheGoalMovesThroughPresetsAndCanTurnItOff() {
        XCTAssertTrue(model.stepMiniPlayerGoalsGoal(up: true))
        XCTAssertEqual(model.dailyListeningGoalMinutes, 15)
        XCTAssertTrue(model.stepMiniPlayerGoalsGoal(up: true))
        XCTAssertEqual(model.dailyListeningGoalMinutes, 30)
        XCTAssertTrue(model.stepMiniPlayerGoalsGoal(up: false))
        XCTAssertEqual(model.dailyListeningGoalMinutes, 15)
        XCTAssertTrue(model.stepMiniPlayerGoalsGoal(up: false))
        XCTAssertEqual(model.dailyListeningGoalMinutes, 0)
        XCTAssertFalse(model.stepMiniPlayerGoalsGoal(up: false))
        XCTAssertEqual(model.miniPlayerGoalsStatusText, "Turned the daily goal off")
    }

    func testStatusClearsWhenListeningContinuesOrGoalChangesElsewhere() {
        model.selectMiniPlayerGoalsPreset(30)
        XCTAssertNotNil(model.miniPlayerGoalsStatusText)
        play()
        advance(5)
        XCTAssertNil(model.miniPlayerGoalsStatusText)
        model.selectMiniPlayerGoalsPreset(45)
        XCTAssertNotNil(model.miniPlayerGoalsStatusText)
        model.setDailyListeningGoal(minutes: 60)
        XCTAssertNil(model.miniPlayerGoalsStatusText)
    }

    func testDismissingStatusHidesIt() {
        model.selectMiniPlayerGoalsPreset(30)
        model.dismissMiniPlayerGoalsStatus()
        XCTAssertNil(model.miniPlayerGoalsStatusText)
    }

    func testFasterPlaybackAccumulatesSpeedSavingsForTheSession() {
        play()
        model.setRate(2)
        advance(60)
        XCTAssertEqual(model.miniPlayerSessionSavings.listenedSeconds, 60, accuracy: 0.01)
        XCTAssertEqual(model.miniPlayerSessionSavings.speedSavedSeconds, 60, accuracy: 0.01)
        XCTAssertEqual(model.miniPlayerGoalsSpeedSavedText, "Speed 1 min")
        XCTAssertEqual(model.miniPlayerGoalsSessionSummaryText, "Session 1 min listened, 1 min saved")
    }

    func testPausedTimeIsNotCountedInTheSession() {
        play()
        advance(10)
        model.togglePlayPause()
        XCTAssertFalse(model.isPlaying)
        advance(10, movingPlayhead: false)
        XCTAssertEqual(model.miniPlayerSessionSavings.listenedSeconds, 10, accuracy: 0.01)
    }

    func testForwardJumpDuringPlaybackCountsAsSkippedTime() {
        play()
        advance(5)
        engine.currentTime += 20
        advance(0.5)
        XCTAssertEqual(model.miniPlayerSessionSavings.skippedSeconds, 20, accuracy: 0.6)
        XCTAssertEqual(model.miniPlayerGoalsSkippedText, "Silence and skips Less than 1 min")
    }

    func testUserSeekForwardIsNotCountedAsSkippedTime() {
        play()
        advance(5)
        XCTAssertTrue(model.seek(to: 100))
        advance(5)
        XCTAssertTrue(model.skip(by: 30))
        advance(5)
        XCTAssertEqual(model.miniPlayerSessionSavings.skippedSeconds, 0, accuracy: 0.01)
    }

    func testResetSessionClearsSavingsAndReportsStatus() {
        play()
        model.setRate(1.5)
        advance(60)
        XCTAssertTrue(model.miniPlayerGoalsCanResetSession)
        XCTAssertTrue(model.resetMiniPlayerGoalsSession())
        XCTAssertTrue(model.miniPlayerSessionSavings.isEmpty)
        XCTAssertEqual(model.miniPlayerGoalsStatusText, "Reset this session's listening and time saved")
        XCTAssertFalse(model.resetMiniPlayerGoalsSession())
    }

    func testCopySummaryPutsTodaysStatsOnThePasteboard() {
        model.selectMiniPlayerGoalsPreset(30)
        play()
        advance(600)
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("miniPlayerGoalsTests"))
        XCTAssertTrue(model.copyMiniPlayerGoalsSummary(to: pasteboard))
        let text = pasteboard.string(forType: .string) ?? ""
        XCTAssertTrue(text.hasPrefix("Listening Goals and Stats"))
        XCTAssertTrue(text.contains("10 min of 30 min today"))
        XCTAssertTrue(text.contains("Session saved"))
        XCTAssertEqual(model.miniPlayerGoalsStatusText, "Copied today's listening summary")
    }

    func testStreakAndCompletedTextsUseListeningStatistics() {
        XCTAssertEqual(model.miniPlayerGoalsStreakText, "Streak 0 days, longest 0 days")
        XCTAssertEqual(model.miniPlayerGoalsCompletedText, "Finished 0 today, 0 this week, 0 total")
        play()
        advance(60)
        XCTAssertEqual(model.miniPlayerGoalsStreakText, "Streak 1 day, longest 1 day")
        XCTAssertTrue(model.miniPlayerGoalsWeekText.hasSuffix("in the last 7 days"))
    }
}
