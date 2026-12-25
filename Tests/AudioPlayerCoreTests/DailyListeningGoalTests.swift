import XCTest
@testable import AudioPlayerCore

final class DailyListeningGoalTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func date(_ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    private func statistics(_ minutesByDay: [Int: Double]) -> ListeningStatistics {
        ListeningStatistics(days: minutesByDay.map { DailyListeningRecord(day: String(format: "2026-12-%02d", $0.key), listenedSeconds: $0.value * 60) })
    }

    func testNormalizeTurnsMissingZeroAndNegativeGoalsOffAndCapsLargeGoals() {
        XCTAssertEqual(DailyListeningGoal.normalized(nil), 0)
        XCTAssertEqual(DailyListeningGoal.normalized(0), 0)
        XCTAssertEqual(DailyListeningGoal.normalized(-15), 0)
        XCTAssertEqual(DailyListeningGoal.normalized(45), 45)
        XCTAssertEqual(DailyListeningGoal.normalized(5000), 600)
    }

    func testProgressFractionGrowsWithListeningAndStopsAtOne() {
        XCTAssertEqual(DailyListeningGoal.progressFraction(listenedSeconds: 0, goalMinutes: 30), 0)
        XCTAssertEqual(DailyListeningGoal.progressFraction(listenedSeconds: 15 * 60, goalMinutes: 30), 0.5, accuracy: 0.0001)
        XCTAssertEqual(DailyListeningGoal.progressFraction(listenedSeconds: 90 * 60, goalMinutes: 30), 1)
        XCTAssertEqual(DailyListeningGoal.progressFraction(listenedSeconds: 600, goalMinutes: 0), 0)
        XCTAssertEqual(DailyListeningGoal.progressFraction(listenedSeconds: .nan, goalMinutes: 30), 0)
    }

    func testGoalIsReachedOnlyWhenListenedTimeMeetsTheGoal() {
        XCTAssertFalse(DailyListeningGoal.isReached(listenedSeconds: 30 * 60 - 1, goalMinutes: 30))
        XCTAssertTrue(DailyListeningGoal.isReached(listenedSeconds: 30 * 60, goalMinutes: 30))
        XCTAssertFalse(DailyListeningGoal.isReached(listenedSeconds: 10_000, goalMinutes: 0))
    }

    func testRemainingSecondsCountsDownToZero() {
        XCTAssertEqual(DailyListeningGoal.remainingSeconds(listenedSeconds: 10 * 60, goalMinutes: 30), 20 * 60)
        XCTAssertEqual(DailyListeningGoal.remainingSeconds(listenedSeconds: 40 * 60, goalMinutes: 30), 0)
        XCTAssertEqual(DailyListeningGoal.remainingSeconds(listenedSeconds: 40 * 60, goalMinutes: 0), 0)
    }

    func testPercentTextNeverShowsOneHundredBeforeTheGoalIsReached() {
        XCTAssertEqual(DailyListeningGoal.percentText(listenedSeconds: 30 * 60 - 1, goalMinutes: 30), "99%")
        XCTAssertEqual(DailyListeningGoal.percentText(listenedSeconds: 30 * 60, goalMinutes: 30), "100%")
        XCTAssertEqual(DailyListeningGoal.percentText(listenedSeconds: 0, goalMinutes: 30), "0%")
    }

    func testStatusTextShowsProgressRemainingAndReachedStates() {
        XCTAssertNil(DailyListeningGoal.statusText(listenedSeconds: 600, goalMinutes: 0))
        XCTAssertEqual(DailyListeningGoal.statusText(listenedSeconds: 12 * 60, goalMinutes: 30), "12 min of 30 min today, 18 min to go")
        XCTAssertEqual(DailyListeningGoal.statusText(listenedSeconds: 30 * 60 - 20, goalMinutes: 30), "29 min of 30 min today, less than 1 min to go")
        XCTAssertEqual(DailyListeningGoal.statusText(listenedSeconds: 75 * 60, goalMinutes: 60), "Daily goal reached, 1 hr 15 min of 1 hr")
    }

    func testGoalAndPresetLabels() {
        XCTAssertEqual(DailyListeningGoal.goalText(minutes: 0), "No daily goal")
        XCTAssertEqual(DailyListeningGoal.goalText(minutes: 90), "Daily goal 1 hr 30 min")
        XCTAssertEqual(DailyListeningGoal.presetLabel(0), "Off")
        XCTAssertEqual(DailyListeningGoal.presetLabel(45), "45 min")
    }

    func testCustomMinutesAcceptOnlyWholeMinutesInRange() {
        XCTAssertEqual(DailyListeningGoal.parseCustomMinutes(" 25 "), 25)
        XCTAssertEqual(DailyListeningGoal.parseCustomMinutes("600"), 600)
        XCTAssertNil(DailyListeningGoal.parseCustomMinutes("601"))
        XCTAssertNil(DailyListeningGoal.parseCustomMinutes("0"))
        XCTAssertNil(DailyListeningGoal.parseCustomMinutes("-5"))
        XCTAssertNil(DailyListeningGoal.parseCustomMinutes("12.5"))
        XCTAssertNil(DailyListeningGoal.parseCustomMinutes("abc"))
        XCTAssertNil(DailyListeningGoal.parseCustomMinutes(""))
    }

    func testDaysMetCountsOnlyRecentDaysThatReachedTheGoal() {
        let stats = statistics([25: 40, 24: 10, 23: 30, 22: 31, 17: 90])
        XCTAssertEqual(DailyListeningGoal.daysMet(inLast: 7, goalMinutes: 30, endingOn: date(25), in: stats, calendar: calendar), 3)
        XCTAssertEqual(DailyListeningGoal.daysMet(inLast: 7, goalMinutes: 0, endingOn: date(25), in: stats, calendar: calendar), 0)
    }

    func testGoalStreakCountsBackFromTodayWhenTodayMetTheGoal() {
        let stats = statistics([25: 30, 24: 45, 23: 5, 22: 60])
        XCTAssertEqual(DailyListeningGoal.currentGoalStreak(goalMinutes: 30, endingOn: date(25), in: stats, calendar: calendar), 2)
    }

    func testGoalStreakKeepsYesterdaysStreakWhileTodayIsStillInProgress() {
        let stats = statistics([25: 5, 24: 45, 23: 35])
        XCTAssertEqual(DailyListeningGoal.currentGoalStreak(goalMinutes: 30, endingOn: date(25), in: stats, calendar: calendar), 2)
        XCTAssertEqual(DailyListeningGoal.currentGoalStreak(goalMinutes: 0, endingOn: date(25), in: stats, calendar: calendar), 0)
    }

    func testWeekSummaryText() {
        XCTAssertEqual(DailyListeningGoal.weekSummaryText(daysMet: 3, dayCount: 7), "Goal met on 3 of the last 7 days")
    }

    func testPreferencesSaveAndRestoreTheDailyGoal() throws {
        let preferences = PlaybackPreferences(dailyListeningGoalMinutes: 45)
        let data = try JSONEncoder().encode(preferences)
        XCTAssertEqual(try JSONDecoder().decode(PlaybackPreferences.self, from: data).dailyListeningGoalMinutes, 45)
        let legacy = try JSONDecoder().decode(PlaybackPreferences.self, from: Data("{}".utf8))
        XCTAssertEqual(legacy.dailyListeningGoalMinutes, 0)
        XCTAssertEqual(PlaybackPreferences(dailyListeningGoalMinutes: -3).dailyListeningGoalMinutes, 0)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(PlaybackPreferences()), as: UTF8.self).contains("dailyListeningGoalMinutes"))
    }
}
