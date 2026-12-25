import XCTest
@testable import AudioPlayerCore

@MainActor
final class ListeningCalendarTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }()

    private func date(_ key: String) -> Date {
        ListeningStatisticsLog.date(forDayKey: key, calendar: calendar)!
    }

    private var statistics: ListeningStatistics {
        ListeningStatistics(days: [
            DailyListeningRecord(day: "2026-12-01", listenedSeconds: 600, completedCount: 1),
            DailyListeningRecord(day: "2026-12-05", listenedSeconds: 3600, completedCount: 0),
            DailyListeningRecord(day: "2026-12-10", listenedSeconds: 1800, completedCount: 3),
            DailyListeningRecord(day: "2026-12-23", listenedSeconds: 900, completedCount: 1),
            DailyListeningRecord(day: "2026-11-30", listenedSeconds: 7200, completedCount: 2),
            DailyListeningRecord(day: "2027-01-02", listenedSeconds: 300, completedCount: 0)
        ])
    }

    private func makeDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("calendar-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func testMonthKeysParseValidateAndMoveAcrossYearBoundaries() {
        XCTAssertEqual(ListeningCalendarMonth.parse("2026-12"), ListeningCalendarMonth(year: 2026, month: 12))
        XCTAssertNil(ListeningCalendarMonth.parse("2026-13"))
        XCTAssertNil(ListeningCalendarMonth.parse("2026-00"))
        XCTAssertNil(ListeningCalendarMonth.parse("26-12"))
        XCTAssertNil(ListeningCalendarMonth.parse("2026-1a"))
        XCTAssertNil(ListeningCalendarMonth.parse("2026/12"))
        XCTAssertEqual(ListeningCalendarMonth(year: 2026, month: 12).adding(months: 1), ListeningCalendarMonth(year: 2027, month: 1))
        XCTAssertEqual(ListeningCalendarMonth(year: 2026, month: 1).adding(months: -1), ListeningCalendarMonth(year: 2025, month: 12))
        XCTAssertEqual(ListeningCalendarMonth(year: 2026, month: 3).adding(months: -15), ListeningCalendarMonth(year: 2024, month: 12))
        XCTAssertLessThan(ListeningCalendarMonth(year: 2025, month: 12), ListeningCalendarMonth(year: 2026, month: 1))
        XCTAssertEqual(ListeningCalendarMonth(containing: date("2026-12-23"), calendar: calendar).key, "2026-12")
        XCTAssertTrue(ListeningCalendarMonth(year: 2026, month: 12).contains(dayKey: "2026-12-31"))
        XCTAssertFalse(ListeningCalendarMonth(year: 2026, month: 1).contains(dayKey: "2026-12-01"))
    }

    func testMonthDayCountsRespectLeapYears() {
        XCTAssertEqual(ListeningCalendarMonth(year: 2026, month: 12).dayCount(calendar: calendar), 31)
        XCTAssertEqual(ListeningCalendarMonth(year: 2024, month: 2).dayCount(calendar: calendar), 29)
        XCTAssertEqual(ListeningCalendarMonth(year: 2025, month: 2).dayCount(calendar: calendar), 28)
        XCTAssertEqual(ListeningCalendarMonth(year: 2026, month: 13).dayCount(calendar: calendar), 0)
    }

    func testLeadingBlanksFollowTheChosenWeekStart() {
        let december = ListeningCalendarMonth(year: 2026, month: 12)
        XCTAssertEqual(ListeningCalendarLog.leadingBlankCount(for: december, weekStart: .sunday, calendar: calendar), 2)
        XCTAssertEqual(ListeningCalendarLog.leadingBlankCount(for: december, weekStart: .monday, calendar: calendar), 1)
        let november = ListeningCalendarMonth(year: 2026, month: 11)
        XCTAssertEqual(ListeningCalendarLog.leadingBlankCount(for: november, weekStart: .sunday, calendar: calendar), 0)
        XCTAssertEqual(ListeningCalendarLog.leadingBlankCount(for: november, weekStart: .monday, calendar: calendar), 6)
        XCTAssertEqual(ListeningCalendarLog.weekdaySymbols(weekStart: .monday, calendar: calendar).first, "Mon")
        XCTAssertEqual(ListeningCalendarLog.weekdaySymbols(weekStart: .sunday, calendar: calendar).first, "Sun")
        XCTAssertEqual(ListeningCalendarLog.weekdaySymbols(weekStart: .monday, calendar: calendar).last, "Sun")
    }

    func testCellsCarryListeningTodayAndFutureFlags() {
        let cells = ListeningCalendarLog.cells(
            for: ListeningCalendarMonth(year: 2026, month: 12),
            in: statistics,
            metric: .listenedTime,
            goalMinutes: 15,
            today: date("2026-12-23"),
            calendar: calendar
        )
        XCTAssertEqual(cells.count, 31)
        XCTAssertEqual(cells.first?.dayKey, "2026-12-01")
        XCTAssertEqual(cells[0].listenedSeconds, 600)
        XCTAssertFalse(cells[0].metGoal)
        XCTAssertTrue(cells[22].metGoal)
        XCTAssertTrue(cells[4].metGoal)
        XCTAssertEqual(cells[4].intensity, ListeningCalendarLog.maximumIntensity)
        XCTAssertEqual(cells[0].intensity, 1)
        XCTAssertEqual(cells[1].intensity, 0)
        XCTAssertTrue(cells[22].isToday)
        XCTAssertFalse(cells[22].isFuture)
        XCTAssertTrue(cells[23].isFuture)
        XCTAssertFalse(cells.contains { $0.dayKey == "2026-11-30" })
    }

    func testIntensityFollowsFinishedEpisodesWhenThatMetricIsChosen() {
        let cells = ListeningCalendarLog.cells(
            for: ListeningCalendarMonth(year: 2026, month: 12),
            in: statistics,
            metric: .finishedEpisodes,
            goalMinutes: 0,
            today: date("2026-12-23"),
            calendar: calendar
        )
        XCTAssertEqual(cells[9].intensity, 4)
        XCTAssertEqual(cells[4].intensity, 0)
        XCTAssertEqual(cells[4].listenedSeconds, 3600)
        XCTAssertFalse(cells[0].metGoal)
        XCTAssertEqual(ListeningCalendarLog.intensity(value: 0, peak: 10), 0)
        XCTAssertEqual(ListeningCalendarLog.intensity(value: 5, peak: 0), 0)
        XCTAssertEqual(ListeningCalendarLog.intensity(value: 2.5, peak: 10), 1)
        XCTAssertEqual(ListeningCalendarLog.intensity(value: 5, peak: 10), 2)
        XCTAssertEqual(ListeningCalendarLog.intensity(value: 7.5, peak: 10), 3)
        XCTAssertEqual(ListeningCalendarLog.intensity(value: 20, peak: 10), 4)
    }

    func testWeeksPadToSevenColumns() {
        let cells = ListeningCalendarLog.cells(
            for: ListeningCalendarMonth(year: 2026, month: 12),
            in: statistics,
            metric: .listenedTime,
            goalMinutes: 0,
            today: date("2026-12-23"),
            calendar: calendar
        )
        let weeks = ListeningCalendarLog.weeks(cells: cells, leadingBlanks: 2)
        XCTAssertEqual(weeks.count, 5)
        XCTAssertTrue(weeks.allSatisfy { $0.count == 7 })
        XCTAssertNil(weeks[0][0])
        XCTAssertNil(weeks[0][1])
        XCTAssertEqual(weeks[0][2]?.dayNumber, 1)
        XCTAssertEqual(weeks[4][4]?.dayNumber, 31)
        XCTAssertNil(weeks[4][5])
        XCTAssertTrue(ListeningCalendarLog.weeks(cells: [], leadingBlanks: 0).isEmpty)
    }

    func testMonthSummaryBusiestDayAndExportUseOnlyThatMonth() {
        let december = ListeningCalendarMonth(year: 2026, month: 12)
        XCTAssertEqual(
            ListeningCalendarLog.monthSummaryText(december, in: statistics, goalMinutes: 15),
            "1 hr 55 min on 4 days, 5 episodes finished, goal met on 2 days"
        )
        XCTAssertEqual(ListeningCalendarLog.monthSummaryText(ListeningCalendarMonth(year: 2026, month: 10), in: statistics, goalMinutes: 15), "No listening recorded this month")
        XCTAssertEqual(ListeningCalendarLog.busiestDay(december, in: statistics, metric: .listenedTime)?.day, "2026-12-05")
        XCTAssertEqual(ListeningCalendarLog.busiestDay(december, in: statistics, metric: .finishedEpisodes)?.day, "2026-12-10")
        XCTAssertNil(ListeningCalendarLog.busiestDay(ListeningCalendarMonth(year: 2026, month: 10), in: statistics, metric: .listenedTime))
        let export = ListeningCalendarLog.exportText(december, in: statistics, goalMinutes: 0, calendar: calendar)
        let lines = export.split(separator: "\n").map(String.init)
        XCTAssertEqual(lines.first, "December 2026")
        XCTAssertEqual(lines.count, 6)
        XCTAssertEqual(lines[2], "2026-12-01: 10 min, 1 episode finished")
        XCTAssertFalse(export.contains("2026-11-30"))
        XCTAssertEqual(ListeningCalendarLog.exportText(ListeningCalendarMonth(year: 2026, month: 10), in: statistics, goalMinutes: 0, calendar: calendar), "")
        XCTAssertEqual(ListeningCalendarLog.monthTitle(december, calendar: calendar), "December 2026")
        XCTAssertEqual(ListeningCalendarLog.dayTitle("2026-12-23", calendar: calendar), "Wednesday, December 23, 2026")
    }

    func testDayDetailTextDescribesFutureEmptyAndGoalDays() {
        let cells = ListeningCalendarLog.cells(
            for: ListeningCalendarMonth(year: 2026, month: 12),
            in: statistics,
            metric: .listenedTime,
            goalMinutes: 15,
            today: date("2026-12-23"),
            calendar: calendar
        )
        XCTAssertEqual(ListeningCalendarLog.dayDetailText(cells[0], goalMinutes: 15), "10 min, 1 episode finished, daily goal not met")
        XCTAssertEqual(ListeningCalendarLog.dayDetailText(cells[4], goalMinutes: 15), "1 hr, 0 episodes finished, daily goal not met")
        XCTAssertEqual(ListeningCalendarLog.dayDetailText(cells[1], goalMinutes: 15), "No listening recorded")
        XCTAssertEqual(ListeningCalendarLog.dayDetailText(cells[30], goalMinutes: 15), "This day has not happened yet")
        XCTAssertEqual(ListeningCalendarError.futureMonth.message, "The calendar stops at the current month")
    }

    func testPreferencesDecodeFallsBackForUnknownValues() throws {
        let decoded = try JSONDecoder().decode(ListeningCalendarPreferences.self, from: Data("{\"metric\":\"finishedEpisodes\",\"weekStart\":\"monday\"}".utf8))
        XCTAssertEqual(decoded, ListeningCalendarPreferences(metric: .finishedEpisodes, weekStart: .monday))
        let unknown = try JSONDecoder().decode(ListeningCalendarPreferences.self, from: Data("{\"metric\":\"steps\",\"weekStart\":7}".utf8))
        XCTAssertEqual(unknown, .standard)
        let empty = try JSONDecoder().decode(ListeningCalendarPreferences.self, from: Data("{}".utf8))
        XCTAssertEqual(empty, .standard)
    }

    func testFileStoreRoundTripKeepsJournalAndRecoversFromCorruptPreferences() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("library.json")
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/a.mp3"), title: "A", album: "Show")
        let store = FileLibraryStore(fileURL: fileURL)
        store.saveLibrary([track])
        let journal = ListeningJournalEntry(dayKey: "2026-12-20", text: "Saved note")
        store.saveListeningJournal([journal])
        let preferences = ListeningCalendarPreferences(metric: .finishedEpisodes, weekStart: .monday)
        store.saveListeningCalendarPreferences(preferences)

        let reloaded = FileLibraryStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.loadListeningCalendarPreferences(), preferences)
        XCTAssertEqual(reloaded.loadListeningJournal(), [journal])

        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fileURL)) as? [String: Any])
        object["listeningCalendarPreferences"] = "broken"
        try JSONSerialization.data(withJSONObject: object).write(to: fileURL)
        let recovered = FileLibraryStore(fileURL: fileURL)
        XCTAssertEqual(recovered.loadListeningCalendarPreferences(), .standard)
        XCTAssertEqual(recovered.loadListeningJournal(), [journal])
        XCTAssertEqual(recovered.loadLibrary().map(\.id), [track.id])

        object.removeValue(forKey: "listeningCalendarPreferences")
        try JSONSerialization.data(withJSONObject: object).write(to: fileURL)
        XCTAssertEqual(FileLibraryStore(fileURL: fileURL).loadListeningCalendarPreferences(), .standard)

        let memory = InMemoryLibraryStore(tracks: [track])
        memory.saveListeningCalendarPreferences(preferences)
        XCTAssertEqual(memory.loadListeningCalendarPreferences(), preferences)
        let generic: any LibraryStore = memory
        XCTAssertEqual(generic.loadListeningCalendarPreferences(), preferences)
    }
}
