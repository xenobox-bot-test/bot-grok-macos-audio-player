import XCTest
@testable import AudioPlayerCore

final class MiniPlayerListeningGoalsTests: XCTestCase {
    private let track = UUID()
    private let other = UUID()

    private func sample(
        trackID: UUID? = nil,
        position: TimeInterval,
        rate: Double = 1,
        isPlaying: Bool = true,
        stopCount: Int = 0
    ) -> MiniPlayerSavingsSample {
        MiniPlayerSavingsSample(trackID: trackID ?? track, position: position, rate: rate, isPlaying: isPlaying, stopCount: stopCount)
    }

    func testStepUpAndDownWalkTheGoalLadderAndStopAtTheEnds() {
        XCTAssertEqual(MiniPlayerListeningGoals.steppedGoal(from: 0, up: true), 15)
        XCTAssertEqual(MiniPlayerListeningGoals.steppedGoal(from: 15, up: true), 30)
        XCTAssertEqual(MiniPlayerListeningGoals.steppedGoal(from: 20, up: true), 30)
        XCTAssertEqual(MiniPlayerListeningGoals.steppedGoal(from: 20, up: false), 15)
        XCTAssertEqual(MiniPlayerListeningGoals.steppedGoal(from: 15, up: false), 0)
        XCTAssertEqual(MiniPlayerListeningGoals.steppedGoal(from: 120, up: true), 135)
        XCTAssertEqual(MiniPlayerListeningGoals.steppedGoal(from: 600, up: true), 600)
        XCTAssertFalse(MiniPlayerListeningGoals.canStepGoal(from: 600, up: true))
        XCTAssertFalse(MiniPlayerListeningGoals.canStepGoal(from: 0, up: false))
        XCTAssertTrue(MiniPlayerListeningGoals.canStepGoal(from: 0, up: true))
    }

    func testBadgeShowsStatsPercentOrDone() {
        XCTAssertEqual(MiniPlayerListeningGoals.badgeText(listenedSeconds: 600, goalMinutes: 0), "Stats")
        XCTAssertEqual(MiniPlayerListeningGoals.badgeText(listenedSeconds: 1170, goalMinutes: 30), "65%")
        XCTAssertEqual(MiniPlayerListeningGoals.badgeText(listenedSeconds: 1800, goalMinutes: 30), "Done")
    }

    func testTodayProgressAndHeadlineDescribeGoalState() {
        XCTAssertEqual(MiniPlayerListeningGoals.todayProgressText(listenedSeconds: 1170, goalMinutes: 30), "19 min of 30 min today")
        XCTAssertEqual(MiniPlayerListeningGoals.todayProgressText(listenedSeconds: 720, goalMinutes: 0), "12 min listened today")
        XCTAssertEqual(MiniPlayerListeningGoals.goalHeadlineText(listenedSeconds: 1170, goalMinutes: 30), "65%, 10 min to go")
        XCTAssertEqual(MiniPlayerListeningGoals.goalHeadlineText(listenedSeconds: 1770, goalMinutes: 30), "98%, less than 1 min to go")
        XCTAssertEqual(MiniPlayerListeningGoals.goalHeadlineText(listenedSeconds: 1900, goalMinutes: 30), "Goal reached!")
        XCTAssertEqual(MiniPlayerListeningGoals.goalHeadlineText(listenedSeconds: 1900, goalMinutes: 0), "No daily goal")
    }

    func testStreakCompletedAndWeekTexts() {
        XCTAssertEqual(MiniPlayerListeningGoals.streakText(current: 1, longest: 4), "Streak 1 day, longest 4 days")
        XCTAssertEqual(MiniPlayerListeningGoals.completedText(today: 1, week: 3, total: 12), "Finished 1 today, 3 this week, 12 total")
        XCTAssertEqual(MiniPlayerListeningGoals.weekText(listenedSeconds: 3600, targetMinutes: 0, daysLeft: 0), "1 hr in the last 7 days")
        XCTAssertEqual(MiniPlayerListeningGoals.weekText(listenedSeconds: 3600, targetMinutes: 120, daysLeft: 3), "1 hr of 2 hr this week, 3 days left")
        XCTAssertEqual(MiniPlayerListeningGoals.weekText(listenedSeconds: 7200, targetMinutes: 120, daysLeft: 1), "2 hr of 2 hr this week, weekly target reached")
    }

    func testSessionSummarySplitsSpeedAndSkippedSavings() {
        let savings = MiniPlayerSessionSavings(listenedSeconds: 1200, speedSavedSeconds: 600, skippedSeconds: 120)
        XCTAssertEqual(savings.totalSavedSeconds, 720)
        XCTAssertEqual(MiniPlayerListeningGoals.sessionSummaryText(savings), "Session 20 min listened, 12 min saved")
        XCTAssertEqual(MiniPlayerListeningGoals.speedSavedDetailText(savings), "Speed 10 min")
        XCTAssertEqual(MiniPlayerListeningGoals.skippedDetailText(savings), "Silence and skips 2 min")
        XCTAssertEqual(MiniPlayerListeningGoals.sessionSummaryText(.empty), "Nothing played in this session yet")
    }

    func testSummaryLinesIncludeGoalOnlyWhenEnabled() {
        let withGoal = MiniPlayerListeningGoals.summaryLines(
            listenedToday: 1170, goalMinutes: 30, goalStreak: 2, currentStreak: 3, longestStreak: 5,
            completedToday: 1, completedWeek: 2, completedTotal: 9, weekListened: 3600, weekTargetMinutes: 0, savings: .empty
        )
        XCTAssertEqual(withGoal.first, "Listening Goals and Stats")
        XCTAssertTrue(withGoal.contains("65%, 10 min to go"))
        XCTAssertTrue(withGoal.contains("Goal streak 2 days"))
        let withoutGoal = MiniPlayerListeningGoals.summaryLines(
            listenedToday: 1170, goalMinutes: 0, goalStreak: 0, currentStreak: 3, longestStreak: 5,
            completedToday: 1, completedWeek: 2, completedTotal: 9, weekListened: 3600, weekTargetMinutes: 0, savings: .empty
        )
        XCTAssertFalse(withoutGoal.contains { $0.hasPrefix("Goal streak") })
        XCTAssertTrue(withoutGoal.contains("19 min listened today"))
    }

    func testSignatureChangesWithGoalListeningAndSavings() {
        let base = MiniPlayerListeningGoals.signature(dayKey: "2026-12-27", goalMinutes: 30, listenedToday: 60, completedTotal: 1, savings: .empty)
        XCTAssertNotEqual(base, MiniPlayerListeningGoals.signature(dayKey: "2026-12-27", goalMinutes: 45, listenedToday: 60, completedTotal: 1, savings: .empty))
        XCTAssertNotEqual(base, MiniPlayerListeningGoals.signature(dayKey: "2026-12-27", goalMinutes: 30, listenedToday: 90, completedTotal: 1, savings: .empty))
        XCTAssertNotEqual(base, MiniPlayerListeningGoals.signature(dayKey: "2026-12-28", goalMinutes: 30, listenedToday: 60, completedTotal: 1, savings: .empty))
        XCTAssertEqual(base, MiniPlayerListeningGoals.signature(dayKey: "2026-12-27", goalMinutes: 30, listenedToday: 60.4, completedTotal: 1, savings: .empty))
    }

    func testNormalPlaybackAtDoubleSpeedSavesHalfTheListenedTime() {
        var tracker = MiniPlayerSavingsTracker()
        tracker.observeTick(elapsed: 10, before: sample(position: 0, rate: 2), after: sample(position: 20, rate: 2))
        tracker.observeTick(elapsed: 10, before: sample(position: 20, rate: 2), after: sample(position: 40, rate: 2))
        XCTAssertEqual(tracker.savings.listenedSeconds, 20, accuracy: 0.001)
        XCTAssertEqual(tracker.savings.speedSavedSeconds, 20, accuracy: 0.001)
        XCTAssertEqual(tracker.savings.skippedSeconds, 0, accuracy: 0.001)
    }

    func testPlaybackBelowNormalSpeedSavesNothing() {
        var tracker = MiniPlayerSavingsTracker()
        tracker.observeTick(elapsed: 10, before: sample(position: 0, rate: 0.5), after: sample(position: 5, rate: 0.5))
        XCTAssertEqual(tracker.savings.speedSavedSeconds, 0, accuracy: 0.001)
    }

    func testForwardJumpBeyondPlaybackAdvanceCountsAsSkipped() {
        var tracker = MiniPlayerSavingsTracker()
        tracker.observeTick(elapsed: 1, before: sample(position: 0), after: sample(position: 1))
        tracker.observeTick(elapsed: 1, before: sample(position: 1), after: sample(position: 14))
        XCTAssertEqual(tracker.savings.skippedSeconds, 12, accuracy: 0.001)
    }

    func testRebaseAfterAUserSeekDoesNotCountTheJump() {
        var tracker = MiniPlayerSavingsTracker()
        tracker.observeTick(elapsed: 1, before: sample(position: 0), after: sample(position: 1))
        tracker.rebase(to: sample(position: 100))
        tracker.observeTick(elapsed: 1, before: sample(position: 100), after: sample(position: 101))
        XCTAssertEqual(tracker.savings.skippedSeconds, 0, accuracy: 0.001)
    }

    func testPausedTicksTrackChangesAndStopsAreNotCounted() {
        var tracker = MiniPlayerSavingsTracker()
        tracker.observeTick(elapsed: 5, before: sample(position: 0, isPlaying: false), after: sample(position: 0, isPlaying: false))
        XCTAssertTrue(tracker.savings.isEmpty)
        tracker.observeTick(elapsed: 1, before: sample(position: 0), after: sample(position: 1))
        tracker.observeTick(elapsed: 1, before: sample(trackID: other, position: 50), after: sample(trackID: other, position: 51))
        XCTAssertEqual(tracker.savings.skippedSeconds, 0, accuracy: 0.001)
        tracker.observeTick(elapsed: 1, before: sample(trackID: other, position: 51), after: sample(trackID: other, position: 52, stopCount: 1))
        tracker.rebase(to: sample(trackID: other, position: 0, stopCount: 1))
        tracker.observeTick(elapsed: 1, before: sample(trackID: other, position: 0, stopCount: 1), after: sample(trackID: other, position: 1, stopCount: 1))
        XCTAssertEqual(tracker.savings.skippedSeconds, 0, accuracy: 0.001)
        XCTAssertEqual(tracker.savings.listenedSeconds, 4, accuracy: 0.001)
    }

    func testBackwardLoopDoesNotReduceSkippedTimeAndResetClearsEverything() {
        var tracker = MiniPlayerSavingsTracker()
        tracker.observeTick(elapsed: 1, before: sample(position: 30), after: sample(position: 31))
        tracker.observeTick(elapsed: 1, before: sample(position: 31), after: sample(position: 10))
        XCTAssertEqual(tracker.savings.skippedSeconds, 0, accuracy: 0.001)
        tracker.reset()
        XCTAssertTrue(tracker.savings.isEmpty)
        XCTAssertNil(tracker.anchor)
    }
}
