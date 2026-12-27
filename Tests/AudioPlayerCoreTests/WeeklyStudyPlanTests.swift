import Foundation
import XCTest
@testable import AudioPlayerCore

final class WeeklyStudyPlanTests: XCTestCase {
    private var calendar: Calendar {
        var value = Calendar(identifier: .gregorian)
        value.timeZone = TimeZone(secondsFromGMT: 0)!
        return value
    }

    private func date(_ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    private func track(_ show: String = "Science") -> AudioTrack {
        AudioTrack(url: URL(fileURLWithPath: "/tmp/\(show).mp3"), title: show, album: show, duration: 3_600, kind: .podcast)
    }

    private func goal(show: String = "Science") -> WeeklyStudyGoal {
        let track = track(show)
        return WeeklyStudyGoal(
            showKey: WeeklyStudyState.showKey(for: track),
            showName: show,
            dailyListeningMinutes: 20,
            dailyStudyMinutes: 10,
            weeklyListeningMinutes: 100,
            weeklyStudyMinutes: 50,
            weeklyEpisodes: 2,
            weekdays: [2, 3, 4, 5, 6],
            maximumDailyMinutes: 120,
            createdAt: date(21, hour: 0)
        )
    }

    private func entry(_ track: AudioTrack, day: Int, minutes: Double, activity: WeeklyStudyActivity = .listening, completed: Bool = false) -> WeeklyStudyEntry {
        WeeklyStudyEntry(
            date: date(day),
            trackID: track.id,
            trackTitle: track.title,
            showKey: WeeklyStudyState.showKey(for: track),
            activity: activity,
            seconds: minutes * 60,
            completedEpisodes: completed ? 1 : 0
        )
    }

    func testAutomaticPlaybackAggregatesAndSeparatesShows() throws {
        var state = WeeklyStudyState()
        let science = goal()
        try state.saveGoal(science)
        let first = track()
        let other = track("History")
        XCTAssertTrue(try state.recordAutomatic(track: first, seconds: 300, now: date(21), calendar: calendar))
        XCTAssertTrue(try state.recordAutomatic(track: first, seconds: 600, completed: 1, now: date(21, hour: 13), calendar: calendar))
        XCTAssertFalse(try state.recordAutomatic(track: other, seconds: 600, now: date(21), calendar: calendar))
        XCTAssertEqual(state.entries.count, 1)
        XCTAssertEqual(state.entries[0].seconds, 900)

        try state.setPaused(science.id, paused: true)
        XCTAssertFalse(try state.recordAutomatic(track: first, seconds: 60, now: date(22), calendar: calendar))
        try state.setPaused(science.id, paused: false)
        state.recordPlaybackAutomatically = false
        XCTAssertFalse(try state.recordAutomatic(track: first, seconds: 60, now: date(22), calendar: calendar))

        let progress = state.progress(for: science, now: date(22), calendar: calendar)
        XCTAssertEqual(progress.week.listeningSeconds, 900)
        XCTAssertEqual(progress.week.completedEpisodes, 1)
        XCTAssertEqual(progress.today.listeningSeconds, 0)
    }

    func testStreaksSkipRestDaysAndBreakAfterMissedStudyDay() throws {
        var state = WeeklyStudyState()
        let goal = goal()
        try state.saveGoal(goal)
        let track = track()
        for day in [24, 25, 28] {
            try state.saveManualEntry(entry(track, day: day, minutes: 20), goalID: goal.id, now: date(29))
            try state.saveManualEntry(entry(track, day: day, minutes: 10, activity: .study), goalID: goal.id, now: date(29))
        }
        let tuesday = state.progress(for: goal, now: date(29), calendar: calendar)
        XCTAssertEqual(tuesday.currentStreak, 3)
        XCTAssertEqual(tuesday.longestStreak, 3)
        XCTAssertTrue(tuesday.days[0].completed)
        XCTAssertEqual(tuesday.days[0].totals.listeningSeconds, 20 * 60)

        let wednesday = state.progress(for: goal, now: date(30), calendar: calendar)
        XCTAssertEqual(wednesday.currentStreak, 0)
        XCTAssertEqual(wednesday.longestStreak, 3)
    }

    func testCatchUpDistributesRemainingWorkAndReportsOverflow() throws {
        var state = WeeklyStudyState()
        var goal = goal()
        try state.saveGoal(goal)
        let track = track()
        try state.saveManualEntry(entry(track, day: 21, minutes: 20, completed: true), goalID: goal.id, now: date(24))
        try state.saveManualEntry(entry(track, day: 21, minutes: 10, activity: .study), goalID: goal.id, now: date(24))

        let progress = state.progress(for: goal, now: date(24), calendar: calendar)
        XCTAssertEqual(progress.catchUp.allocations.count, 2)
        XCTAssertEqual(progress.catchUp.allocations[0].listeningSeconds, 40 * 60, accuracy: 0.001)
        XCTAssertEqual(progress.catchUp.allocations[1].studySeconds, 20 * 60, accuracy: 0.001)
        XCTAssertEqual(progress.catchUp.allocations.reduce(0) { $0 + $1.episodes }, 1)
        XCTAssertTrue(progress.catchUp.fits)

        goal.maximumDailyMinutes = 30
        try state.saveGoal(goal)
        let limited = state.progress(for: goal, now: date(24), calendar: calendar)
        XCTAssertFalse(limited.catchUp.fits)
        XCTAssertEqual(limited.catchUp.unallocatedListeningSeconds, 40 * 60, accuracy: 0.001)
        XCTAssertEqual(limited.catchUp.unallocatedStudySeconds, 20 * 60, accuracy: 0.001)

        let weekend = state.progress(for: goal, now: date(27), calendar: calendar)
        XCTAssertTrue(weekend.catchUp.allocations.isEmpty)
        XCTAssertEqual(weekend.catchUp.unallocatedEpisodes, 1)
        XCTAssertTrue(state.report(for: goal, now: date(27), calendar: calendar).contains("Does not fit this week"))
    }

    func testWeeklyCompletionAndNewWeekReset() throws {
        var state = WeeklyStudyState()
        let goal = goal()
        try state.saveGoal(goal)
        let track = track()
        try state.saveManualEntry(entry(track, day: 21, minutes: 50, completed: true), goalID: goal.id, now: date(22))
        try state.saveManualEntry(entry(track, day: 22, minutes: 50, completed: true), goalID: goal.id, now: date(22))
        try state.saveManualEntry(entry(track, day: 22, minutes: 50, activity: .study), goalID: goal.id, now: date(22))
        let completed = state.progress(for: goal, now: date(22), calendar: calendar)
        XCTAssertTrue(completed.weeklyCompleted)
        XCTAssertEqual(completed.fraction, 1, accuracy: 0.001)

        let next = state.progress(for: goal, now: date(28), calendar: calendar)
        XCTAssertFalse(next.weeklyCompleted)
        XCTAssertEqual(next.week, WeeklyStudyTotals())
        XCTAssertEqual(WeeklyStudyState.weekStart(for: date(27), calendar: calendar), date(21, hour: 0))
    }

    func testManualValidationEditingAndDeletion() throws {
        var state = WeeklyStudyState()
        let goal = goal()
        try state.saveGoal(goal)
        let track = track()
        var value = entry(track, day: 21, minutes: 15)
        try state.saveManualEntry(value, goalID: goal.id, now: date(22))
        value.seconds = 1_800
        try state.saveManualEntry(value, goalID: goal.id, now: date(22))
        XCTAssertEqual(state.entries.count, 1)
        XCTAssertEqual(state.entries[0].seconds, 1_800)

        let before = state
        XCTAssertThrowsError(try state.saveManualEntry(entry(track, day: 23, minutes: 10), goalID: goal.id, now: date(22)))
        XCTAssertThrowsError(try state.saveManualEntry(entry(self.track("History"), day: 21, minutes: 10), goalID: goal.id, now: date(22)))
        XCTAssertThrowsError(try state.saveManualEntry(entry(track, day: 21, minutes: 0), goalID: goal.id, now: date(22)))
        XCTAssertThrowsError(try state.saveGoal(self.goal()))
        var invalid = goal
        invalid.weekdays = []
        XCTAssertThrowsError(try state.saveGoal(invalid))
        XCTAssertEqual(state, before)

        let all = WeeklyStudyGoal(showKey: nil, showName: "All Shows", createdAt: date(21))
        try state.saveGoal(all)
        try state.deleteGoal(goal.id)
        XCTAssertEqual(state.entries.count, 1)
        try state.deleteGoal(all.id)
        XCTAssertTrue(state.entries.isEmpty)
        XCTAssertNil(state.selectedGoalID)
    }
}
