import XCTest
@testable import AudioPlayerCore

final class ListeningStatisticsTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private func date(_ day: Int, hour: Int = 12, month: Int = 12, year: Int = 2026) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func listened(_ days: [(Int, TimeInterval)]) -> ListeningStatistics {
        days.reduce(ListeningStatistics.empty) { partial, entry in
            ListeningStatisticsLog.addingListeningTime(entry.1, on: date(entry.0), showKey: nil, showName: nil, to: partial, calendar: calendar)
        }
    }

    func testDayKeyUsesCalendarDay() {
        XCTAssertEqual(ListeningStatisticsLog.dayKey(for: date(25, hour: 23), calendar: calendar), "2026-12-25")
        XCTAssertEqual(ListeningStatisticsLog.dayKey(for: date(3, month: 1), calendar: calendar), "2026-01-03")
    }

    func testDayKeyRoundTripsAndRejectsInvalidKeys() {
        XCTAssertNotNil(ListeningStatisticsLog.date(forDayKey: "2026-12-25", calendar: calendar))
        XCTAssertNil(ListeningStatisticsLog.date(forDayKey: "2026-02-30", calendar: calendar))
        XCTAssertNil(ListeningStatisticsLog.date(forDayKey: "yesterday", calendar: calendar))
    }

    func testAddingListeningTimeAccumulatesWithinSameDay() {
        var stats = listened([(25, 30), (25, 45)])
        stats = ListeningStatisticsLog.addingListeningTime(0, on: date(25), showKey: nil, showName: nil, to: stats, calendar: calendar)
        stats = ListeningStatisticsLog.addingListeningTime(.nan, on: date(25), showKey: nil, showName: nil, to: stats, calendar: calendar)
        XCTAssertEqual(stats.days.count, 1)
        XCTAssertEqual(stats.days[0].listenedSeconds, 75)
    }

    func testAddingListeningTimeAttributesShowAndKeepsShowName() {
        var stats = ListeningStatisticsLog.addingListeningTime(60, on: date(25), showKey: "album:daily", showName: "Daily", to: .empty, calendar: calendar)
        stats = ListeningStatisticsLog.addingListeningTime(30, on: date(26), showKey: "album:daily", showName: "Daily Show", to: stats, calendar: calendar)
        stats = ListeningStatisticsLog.addingListeningTime(10, on: date(26), showKey: "", showName: "", to: stats, calendar: calendar)
        XCTAssertEqual(stats.shows.count, 1)
        XCTAssertEqual(stats.shows[0].showName, "Daily Show")
        XCTAssertEqual(stats.shows[0].listenedSeconds, 90)
        XCTAssertEqual(ListeningStatisticsLog.totalListenedSeconds(in: stats), 100)
    }

    func testRecordingCompletionCountsRepeatsButUniqueTracksOnce() {
        let track = UUID()
        var stats = ListeningStatisticsLog.recordingCompletion(of: track, on: date(25), showKey: "artist:host", showName: "Host", in: .empty, calendar: calendar)
        stats = ListeningStatisticsLog.recordingCompletion(of: track, on: date(26), showKey: "artist:host", showName: "Host", in: stats, calendar: calendar)
        stats = ListeningStatisticsLog.recordingCompletion(of: UUID(), on: date(26), showKey: nil, showName: nil, in: stats, calendar: calendar)
        XCTAssertEqual(ListeningStatisticsLog.totalCompletedCount(in: stats), 3)
        XCTAssertEqual(stats.completedTrackIDs.count, 2)
        XCTAssertEqual(stats.shows[0].completedCount, 2)
        XCTAssertEqual(stats.days.map(\.completedCount), [1, 2])
    }

    func testTotalsForTodayAndLastSevenDays() {
        let stats = listened([(10, 100), (19, 50), (20, 70), (25, 40)])
        XCTAssertEqual(ListeningStatisticsLog.listenedSeconds(on: date(25), in: stats, calendar: calendar), 40)
        XCTAssertEqual(ListeningStatisticsLog.listenedSeconds(on: date(24), in: stats, calendar: calendar), 0)
        XCTAssertEqual(ListeningStatisticsLog.listenedSeconds(inLast: 7, endingOn: date(25), in: stats, calendar: calendar), 160)
        XCTAssertEqual(ListeningStatisticsLog.listenedSeconds(inLast: 0, endingOn: date(25), in: stats, calendar: calendar), 0)
        XCTAssertEqual(ListeningStatisticsLog.totalListenedSeconds(in: stats), 260)
    }

    func testRecentDaysIncludeDaysWithoutListening() {
        let stats = listened([(23, 30), (25, 90)])
        let recent = ListeningStatisticsLog.recentDays(count: 3, endingOn: date(25), in: stats, calendar: calendar)
        XCTAssertEqual(recent.map(\.day), ["2026-12-23", "2026-12-24", "2026-12-25"])
        XCTAssertEqual(recent.map(\.listenedSeconds), [30, 0, 90])
        XCTAssertTrue(ListeningStatisticsLog.recentDays(count: 0, endingOn: date(25), in: stats, calendar: calendar).isEmpty)
    }

    func testCurrentStreakCountsConsecutiveDaysEndingToday() {
        let stats = listened([(20, 10), (23, 10), (24, 10), (25, 10)])
        XCTAssertEqual(ListeningStatisticsLog.currentStreak(endingOn: date(25), in: stats, calendar: calendar), 3)
    }

    func testCurrentStreakStaysAliveWhenTodayHasNoListeningYet() {
        let stats = listened([(23, 10), (24, 10)])
        XCTAssertEqual(ListeningStatisticsLog.currentStreak(endingOn: date(25), in: stats, calendar: calendar), 2)
        XCTAssertEqual(ListeningStatisticsLog.currentStreak(endingOn: date(26), in: stats, calendar: calendar), 0)
    }

    func testCurrentStreakIsZeroWithoutListening() {
        XCTAssertEqual(ListeningStatisticsLog.currentStreak(endingOn: date(25), in: .empty, calendar: calendar), 0)
    }

    func testCompletionOnlyDayDoesNotExtendStreak() {
        var stats = listened([(24, 10)])
        stats = ListeningStatisticsLog.recordingCompletion(of: UUID(), on: date(25), showKey: nil, showName: nil, in: stats, calendar: calendar)
        XCTAssertEqual(ListeningStatisticsLog.currentStreak(endingOn: date(25), in: stats, calendar: calendar), 1)
    }

    func testLongestStreakFindsBestRunAcrossMonthBoundary() {
        var stats = listened([(5, 10), (6, 10)])
        for day in [29, 30, 31] {
            stats = ListeningStatisticsLog.addingListeningTime(10, on: date(day, month: 11), showKey: nil, showName: nil, to: stats, calendar: calendar)
        }
        stats = ListeningStatisticsLog.addingListeningTime(10, on: date(1), showKey: nil, showName: nil, to: stats, calendar: calendar)
        XCTAssertEqual(ListeningStatisticsLog.longestStreak(in: stats, calendar: calendar), 4)
        XCTAssertEqual(ListeningStatisticsLog.activeDayCount(in: stats), 6)
    }

    func testTopShowsSortByTimeThenCompletionsAndRespectLimit() {
        var stats = ListeningStatisticsLog.addingListeningTime(100, on: date(25), showKey: "a", showName: "Alpha", to: .empty, calendar: calendar)
        stats = ListeningStatisticsLog.addingListeningTime(300, on: date(25), showKey: "b", showName: "Beta", to: stats, calendar: calendar)
        stats = ListeningStatisticsLog.addingListeningTime(100, on: date(25), showKey: "c", showName: "Gamma", to: stats, calendar: calendar)
        stats = ListeningStatisticsLog.recordingCompletion(of: UUID(), on: date(25), showKey: "c", showName: "Gamma", in: stats, calendar: calendar)
        XCTAssertEqual(ListeningStatisticsLog.topShows(limit: 5, in: stats).map(\.showName), ["Beta", "Gamma", "Alpha"])
        XCTAssertEqual(ListeningStatisticsLog.topShows(limit: 2, in: stats).map(\.showName), ["Beta", "Gamma"])
        XCTAssertTrue(ListeningStatisticsLog.topShows(limit: 0, in: stats).isEmpty)
    }

    func testNormalizationMergesDuplicateDaysAndDropsEmptyRecords() {
        let stats = ListeningStatistics(
            days: [
                DailyListeningRecord(day: "2026-12-25", listenedSeconds: 10),
                DailyListeningRecord(day: " 2026-12-25 ", listenedSeconds: 5, completedCount: 1),
                DailyListeningRecord(day: "2026-12-24"),
                DailyListeningRecord(day: "bad", listenedSeconds: 50),
                DailyListeningRecord(day: "2026-12-23", listenedSeconds: -4)
            ],
            shows: [
                ShowListeningRecord(showKey: "a", showName: "Alpha", listenedSeconds: 5),
                ShowListeningRecord(showKey: "a", showName: "Alpha Two", listenedSeconds: 5),
                ShowListeningRecord(showKey: "", showName: "None", listenedSeconds: 5)
            ]
        )
        XCTAssertEqual(stats.days, [DailyListeningRecord(day: "2026-12-25", listenedSeconds: 15, completedCount: 1)])
        XCTAssertEqual(stats.shows, [ShowListeningRecord(showKey: "a", showName: "Alpha Two", listenedSeconds: 10)])
    }

    func testStoredDaysAreCappedToMostRecentDays() {
        let days = (0..<800).map { offset -> DailyListeningRecord in
            let day = calendar.date(byAdding: .day, value: offset, to: date(1, month: 1, year: 2024))!
            return DailyListeningRecord(day: ListeningStatisticsLog.dayKey(for: day, calendar: calendar), listenedSeconds: 1)
        }
        let stats = ListeningStatistics(days: days)
        XCTAssertEqual(stats.days.count, ListeningStatistics.maximumStoredDays)
        XCTAssertEqual(stats.days.first?.day, ListeningStatisticsLog.dayKey(for: calendar.date(byAdding: .day, value: 70, to: date(1, month: 1, year: 2024))!, calendar: calendar))
    }

    func testDecodingToleratesMissingAndMalformedFields() throws {
        let json = #"{"days":[{"day":"2026-12-25","listenedSeconds":"oops"},{"day":"2026-12-24","listenedSeconds":12}],"completedTrackIDs":[]}"#
        let stats = try JSONDecoder().decode(ListeningStatistics.self, from: Data(json.utf8))
        XCTAssertEqual(stats.days, [DailyListeningRecord(day: "2026-12-24", listenedSeconds: 12)])
        let empty = try JSONDecoder().decode(ListeningStatistics.self, from: Data("{}".utf8))
        XCTAssertTrue(empty.isEmpty)
    }

    func testCodableRoundTrip() throws {
        var stats = listened([(25, 42)])
        stats = ListeningStatisticsLog.recordingCompletion(of: UUID(), on: date(25), showKey: "a", showName: "Alpha", in: stats, calendar: calendar)
        let decoded = try JSONDecoder().decode(ListeningStatistics.self, from: JSONEncoder().encode(stats))
        XCTAssertEqual(decoded, stats)
    }

    func testDurationFormatting() {
        XCTAssertEqual(ListeningStatisticsFormatting.durationText(0), "0 min")
        XCTAssertEqual(ListeningStatisticsFormatting.durationText(20), "Less than 1 min")
        XCTAssertEqual(ListeningStatisticsFormatting.durationText(59), "Less than 1 min")
        XCTAssertEqual(ListeningStatisticsFormatting.durationText(60), "1 min")
        XCTAssertEqual(ListeningStatisticsFormatting.durationText(25 * 60), "25 min")
        XCTAssertEqual(ListeningStatisticsFormatting.durationText(3600), "1 hr")
        XCTAssertEqual(ListeningStatisticsFormatting.durationText(2 * 3600 + 5 * 60), "2 hr 5 min")
        XCTAssertEqual(ListeningStatisticsFormatting.durationText(.infinity), "0 min")
    }

    func testCountAndStreakFormatting() {
        XCTAssertEqual(ListeningStatisticsFormatting.completedText(1), "1 episode")
        XCTAssertEqual(ListeningStatisticsFormatting.completedText(0), "0 episodes")
        XCTAssertEqual(ListeningStatisticsFormatting.completedText(4), "4 episodes")
        XCTAssertEqual(ListeningStatisticsFormatting.streakText(1), "1 day")
        XCTAssertEqual(ListeningStatisticsFormatting.streakText(3), "3 days")
    }

    func testWeekdayLabel() {
        XCTAssertEqual(ListeningStatisticsFormatting.weekdayLabel(forDayKey: "2026-12-25", calendar: calendar), "Fri")
        XCTAssertEqual(ListeningStatisticsFormatting.weekdayLabel(forDayKey: "nope", calendar: calendar), "nope")
    }
}

@MainActor
final class ListeningStatisticsStoreTests: XCTestCase {
    private func temporaryStoreURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("ListeningStatisticsStoreTests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("library.json")
    }

    func testFileStoreKeepsStatisticsAlongsideLibraryAndHistory() {
        let url = temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode")
        let store = FileLibraryStore(fileURL: url)
        store.saveLibrary([track])
        let stats = ListeningStatistics(days: [DailyListeningRecord(day: "2026-12-25", listenedSeconds: 600, completedCount: 1)])
        store.saveListeningStatistics(stats)
        store.saveListeningHistory([ListeningHistoryEntry(trackID: track.id, lastPlayedAt: Date(timeIntervalSince1970: 100))])
        store.saveLibrary([track])

        let reopened = FileLibraryStore(fileURL: url)
        XCTAssertEqual(reopened.loadListeningStatistics(), stats)
        XCTAssertEqual(reopened.loadLibrary().map(\.id), [track.id])
        XCTAssertEqual(reopened.loadListeningHistory().count, 1)
    }

    func testFileStoreWithoutStatisticsLoadsEmptyStatistics() throws {
        let url = temporaryStoreURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"version":1,"tracks":[]}"#.utf8).write(to: url)
        XCTAssertEqual(FileLibraryStore(fileURL: url).loadListeningStatistics(), .empty)
    }

    func testInMemoryStoreRoundTripsStatistics() {
        let store = InMemoryLibraryStore()
        XCTAssertEqual(store.loadListeningStatistics(), .empty)
        let stats = ListeningStatistics(days: [DailyListeningRecord(day: "2026-12-24", listenedSeconds: 90)])
        store.saveListeningStatistics(stats)
        XCTAssertEqual(store.loadListeningStatistics(), stats)
    }
}
