import XCTest
@testable import AudioPlayerCore

@MainActor
final class WeeklyListeningTargetTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func date(_ day: Int, month: Int = 12, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour))!
    }

    private func statistics(_ entries: [(String, Double, Int)]) -> ListeningStatistics {
        ListeningStatistics(days: entries.map { DailyListeningRecord(day: $0.0, listenedSeconds: $0.1 * 60, completedCount: $0.2) })
    }

    func testNormalizeTurnsSmallTargetsOffAndCapsLargeTargets() {
        XCTAssertEqual(WeeklyListeningTarget.normalized(nil), 0)
        XCTAssertEqual(WeeklyListeningTarget.normalized(9), 0)
        XCTAssertEqual(WeeklyListeningTarget.normalized(10), 10)
        XCTAssertEqual(WeeklyListeningTarget.normalized(300), 300)
        XCTAssertEqual(WeeklyListeningTarget.normalized(9000), 4200)
        XCTAssertFalse(WeeklyListeningTarget.isEnabled(0))
        XCTAssertTrue(WeeklyListeningTarget.isEnabled(60))
    }

    func testCustomMinutesParsingExplainsEachProblem() {
        XCTAssertEqual(WeeklyListeningTarget.parseCustomMinutes(" 240 "), 240)
        XCTAssertNil(WeeklyListeningTarget.parseCustomMinutes("2.5"))
        XCTAssertNil(WeeklyListeningTarget.parseCustomMinutes("-30"))
        XCTAssertNil(WeeklyListeningTarget.parseCustomMinutes("5"))
        XCTAssertNil(WeeklyListeningTarget.parseCustomMinutes("4201"))
        XCTAssertEqual(WeeklyListeningTarget.customMinutesProblem("   "), "Type a weekly target in minutes")
        XCTAssertEqual(WeeklyListeningTarget.customMinutesProblem("abc"), "Use whole minutes for the weekly target")
        XCTAssertEqual(WeeklyListeningTarget.customMinutesProblem("5"), "Weekly targets can be 10 to 4200 minutes")
        XCTAssertNil(WeeklyListeningTarget.customMinutesProblem("90"))
    }

    func testWeekStartFollowsSundayOrMondayChoice() {
        let sunday = WeeklyListeningTarget.startOfWeek(containing: date(23), weekStart: .sunday, calendar: calendar)
        let monday = WeeklyListeningTarget.startOfWeek(containing: date(23), weekStart: .monday, calendar: calendar)
        XCTAssertEqual(ListeningStatisticsLog.dayKey(for: sunday, calendar: calendar), "2026-12-20")
        XCTAssertEqual(ListeningStatisticsLog.dayKey(for: monday, calendar: calendar), "2026-12-21")
        let sundayOnSunday = WeeklyListeningTarget.startOfWeek(containing: date(20), weekStart: .sunday, calendar: calendar)
        XCTAssertEqual(ListeningStatisticsLog.dayKey(for: sundayOnSunday, calendar: calendar), "2026-12-20")
        let mondayOnSunday = WeeklyListeningTarget.startOfWeek(containing: date(20), weekStart: .monday, calendar: calendar)
        XCTAssertEqual(ListeningStatisticsLog.dayKey(for: mondayOnSunday, calendar: calendar), "2026-12-14")
    }

    func testCurrentWeekSumsOnlyDaysInsideTheWeek() {
        let stats = statistics([
            ("2026-12-19", 50, 1),
            ("2026-12-20", 30, 1),
            ("2026-12-23", 45, 2),
            ("2026-12-26", 15, 0),
            ("2026-12-27", 90, 3)
        ])
        let week = WeeklyListeningTarget.currentWeek(on: date(23), weekStart: .sunday, targetMinutes: 120, in: stats, calendar: calendar)
        XCTAssertEqual(week.startDayKey, "2026-12-20")
        XCTAssertEqual(week.endDayKey, "2026-12-26")
        XCTAssertEqual(week.listenedSeconds, 90 * 60)
        XCTAssertEqual(week.completedCount, 3)
        XCTAssertEqual(week.activeDayCount, 3)
        XCTAssertTrue(week.isCurrentWeek)
        XCTAssertFalse(week.isTargetMet)
        XCTAssertEqual(week.progressFraction, 0.75, accuracy: 0.0001)

        let mondayWeek = WeeklyListeningTarget.currentWeek(on: date(23), weekStart: .monday, targetMinutes: 120, in: stats, calendar: calendar)
        XCTAssertEqual(mondayWeek.startDayKey, "2026-12-21")
        XCTAssertEqual(mondayWeek.endDayKey, "2026-12-27")
        XCTAssertEqual(mondayWeek.listenedSeconds, 150 * 60)
        XCTAssertTrue(mondayWeek.isTargetMet)
    }

    func testRecentWeeksAreNewestFirstAndCrossMonthBoundaries() {
        let stats = statistics([
            ("2026-11-30", 60, 1),
            ("2026-12-08", 130, 2),
            ("2026-12-22", 20, 0)
        ])
        let weeks = WeeklyListeningTarget.recentWeeks(count: 4, endingOn: date(23), weekStart: .sunday, targetMinutes: 120, in: stats, calendar: calendar)
        XCTAssertEqual(weeks.map(\.startDayKey), ["2026-12-20", "2026-12-13", "2026-12-06", "2026-11-29"])
        XCTAssertEqual(weeks.map(\.listenedSeconds), [20 * 60, 0, 130 * 60, 60 * 60])
        XCTAssertEqual(weeks.map(\.isCurrentWeek), [true, false, false, false])
        XCTAssertEqual(WeeklyListeningTarget.weeksMet(in: weeks, targetMinutes: 120), 1)
        XCTAssertEqual(WeeklyListeningTarget.weeksMet(in: weeks, targetMinutes: 0), 0)
        XCTAssertTrue(WeeklyListeningTarget.recentWeeks(count: 0, endingOn: date(23), weekStart: .sunday, targetMinutes: 120, in: stats, calendar: calendar).isEmpty)
    }

    func testWeekStreakSkipsAnUnfinishedCurrentWeekAndStopsAtAMiss() {
        let stats = statistics([
            ("2026-12-01", 200, 0),
            ("2026-12-08", 150, 0),
            ("2026-12-15", 130, 0),
            ("2026-12-22", 10, 0)
        ])
        let weeks = WeeklyListeningTarget.recentWeeks(count: 4, endingOn: date(23), weekStart: .sunday, targetMinutes: 120, in: stats, calendar: calendar)
        XCTAssertEqual(WeeklyListeningTarget.currentWeekStreak(in: weeks, targetMinutes: 120), 3)
        XCTAssertEqual(WeeklyListeningTarget.currentWeekStreak(in: weeks, targetMinutes: 0), 0)

        let metNow = statistics([("2026-12-15", 130, 0), ("2026-12-22", 125, 0)])
        let metWeeks = WeeklyListeningTarget.recentWeeks(count: 4, endingOn: date(23), weekStart: .sunday, targetMinutes: 120, in: metNow, calendar: calendar)
        XCTAssertEqual(WeeklyListeningTarget.currentWeekStreak(in: metWeeks, targetMinutes: 120), 2)
        XCTAssertEqual(WeeklyListeningTarget.currentWeekStreak(in: [], targetMinutes: 120), 0)
    }

    func testDaysLeftCountsTodayAndNeverDropsBelowOne() {
        XCTAssertEqual(WeeklyListeningTarget.daysLeftInWeek(on: date(20), weekStart: .sunday, calendar: calendar), 7)
        XCTAssertEqual(WeeklyListeningTarget.daysLeftInWeek(on: date(23), weekStart: .sunday, calendar: calendar), 4)
        XCTAssertEqual(WeeklyListeningTarget.daysLeftInWeek(on: date(26), weekStart: .sunday, calendar: calendar), 1)
        XCTAssertEqual(WeeklyListeningTarget.daysLeftInWeek(on: date(20), weekStart: .monday, calendar: calendar), 1)
    }

    func testStatusPercentAndHistoryTexts() {
        let stats = statistics([("2026-12-21", 30, 1), ("2026-12-22", 30, 0)])
        let week = WeeklyListeningTarget.currentWeek(on: date(23), weekStart: .sunday, targetMinutes: 120, in: stats, calendar: calendar)
        XCTAssertNil(WeeklyListeningTarget.statusText(week: week, targetMinutes: 0, daysLeft: 4))
        XCTAssertEqual(
            WeeklyListeningTarget.statusText(week: week, targetMinutes: 120, daysLeft: 4),
            "1 hr of 2 hr this week, 1 hr to go with 4 days left"
        )
        XCTAssertEqual(WeeklyListeningTarget.percentText(listenedSeconds: week.listenedSeconds, targetMinutes: 120), "50%")
        let reached = statistics([("2026-12-21", 150, 1)])
        let reachedWeek = WeeklyListeningTarget.currentWeek(on: date(23), weekStart: .sunday, targetMinutes: 120, in: reached, calendar: calendar)
        XCTAssertEqual(
            WeeklyListeningTarget.statusText(week: reachedWeek, targetMinutes: 120, daysLeft: 4),
            "Weekly target reached, 2 hr 30 min of 2 hr"
        )
        XCTAssertEqual(WeeklyListeningTarget.percentText(listenedSeconds: 120 * 60 - 1, targetMinutes: 120), "99%")
        XCTAssertEqual(WeeklyListeningTarget.targetText(minutes: 0), "No weekly target")
        XCTAssertEqual(WeeklyListeningTarget.targetText(minutes: 90), "Weekly target 1 hr 30 min")
        XCTAssertEqual(WeeklyListeningTarget.presetLabel(0), "Off")
        XCTAssertEqual(WeeklyListeningTarget.historySummaryText(weeksMet: 2, weekCount: 8, streak: 0), "Target met in 2 of the last 8 weeks")
        XCTAssertEqual(WeeklyListeningTarget.historySummaryText(weeksMet: 3, weekCount: 8, streak: 1), "Target met in 3 of the last 8 weeks, streak 1 week")
        XCTAssertEqual(WeeklyListeningTarget.weekRangeText(week, calendar: calendar), "Dec 20 to Dec 26")
        XCTAssertEqual(WeeklyListeningTarget.weekDetailText(week), "1 hr, 1 episode finished, listened on 2 days")
    }

    func testPreferencesDecodeMissingAndBrokenValuesAsOff() throws {
        let missing = try JSONDecoder().decode(WeeklyListeningTargetPreferences.self, from: Data("{}".utf8))
        XCTAssertEqual(missing, .standard)
        let broken = try JSONDecoder().decode(WeeklyListeningTargetPreferences.self, from: Data("{\"targetMinutes\": \"lots\"}".utf8))
        XCTAssertEqual(broken.targetMinutes, 0)
        let small = try JSONDecoder().decode(WeeklyListeningTargetPreferences.self, from: Data("{\"targetMinutes\": 3}".utf8))
        XCTAssertEqual(small.targetMinutes, 0)
        let array = try JSONDecoder().decode(WeeklyListeningTargetPreferences.self, from: Data("[1]".utf8))
        XCTAssertEqual(array, .standard)
    }

    func testStoresKeepTheWeeklyTargetAlongsideOtherData() throws {
        let memory = InMemoryLibraryStore(tracks: [])
        XCTAssertEqual(memory.loadWeeklyListeningTargetPreferences(), .standard)
        memory.saveWeeklyListeningTargetPreferences(WeeklyListeningTargetPreferences(targetMinutes: 300))
        memory.saveBingeBuilderPreferences(.standard)
        XCTAssertEqual(memory.loadWeeklyListeningTargetPreferences().targetMinutes, 300)

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("weekly-target-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        let file = FileLibraryStore(fileURL: url)
        XCTAssertEqual(file.loadWeeklyListeningTargetPreferences(), .standard)
        file.saveLibrary([AudioTrack(url: directory.appendingPathComponent("a.mp3"), title: "A", duration: 60)])
        file.saveWeeklyListeningTargetPreferences(WeeklyListeningTargetPreferences(targetMinutes: 180))
        file.saveFavoriteTrackIDs([])
        let reloaded = FileLibraryStore(fileURL: url)
        XCTAssertEqual(reloaded.loadWeeklyListeningTargetPreferences().targetMinutes, 180)
        XCTAssertEqual(reloaded.loadLibrary().map(\.title), ["A"])

        try Data("{\"version\": 1, \"tracks\": []}".utf8).write(to: url)
        XCTAssertEqual(FileLibraryStore(fileURL: url).loadWeeklyListeningTargetPreferences(), .standard)
    }
}
