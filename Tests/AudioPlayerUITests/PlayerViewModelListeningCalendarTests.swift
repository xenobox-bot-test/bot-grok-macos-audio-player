import AppKit
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelListeningCalendarTests: XCTestCase {
    private var store: InMemoryLibraryStore!
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }()

    override func setUp() async throws {
        store = InMemoryLibraryStore(tracks: [])
        store.saveListeningStatistics(ListeningStatistics(days: [
            DailyListeningRecord(day: "2026-11-12", listenedSeconds: 1200, completedCount: 1),
            DailyListeningRecord(day: "2026-12-05", listenedSeconds: 3600, completedCount: 2),
            DailyListeningRecord(day: "2026-12-23", listenedSeconds: 900, completedCount: 1)
        ]))
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        let model = PlayerViewModel(library: [], controller: controller, libraryStore: store)
        model.statisticsCalendar = calendar
        let today = ListeningStatisticsLog.date(forDayKey: "2026-12-23", calendar: calendar)!
        model.currentDate = { today }
        return model
    }

    func testOpeningCalendarSelectsTodayAndSummarizesTheMonth() {
        let model = makeModel()
        XCTAssertEqual(model.listeningCalendarButtonTitle, "Calendar (15 min today)")
        model.presentListeningCalendar()
        XCTAssertTrue(model.isListeningCalendarPresented)
        XCTAssertEqual(model.listeningCalendarMonthTitle, "December 2026")
        XCTAssertEqual(model.listeningCalendarSelectedDayKey, "2026-12-23")
        XCTAssertEqual(model.listeningCalendarSelectedDayTitle, "Wednesday, December 23, 2026")
        XCTAssertEqual(model.listeningCalendarSelectedDayDetailText, "15 min, 1 episode finished")
        XCTAssertEqual(model.listeningCalendarMonthSummaryText, "1 hr 15 min on 2 days, 3 episodes finished")
        XCTAssertEqual(model.listeningCalendarBusiestDayText, "Busiest day Saturday, December 5, 2026, 1 hr, 2 episodes finished")
        XCTAssertFalse(model.canShowNextListeningCalendarMonth)
        XCTAssertTrue(model.isShowingCurrentListeningCalendarMonth)
        XCTAssertEqual(model.listeningCalendarWeeks.count, 5)
    }

    func testMonthNavigationStopsAtTheCurrentMonthAndClearsSelection() {
        let model = makeModel()
        model.presentListeningCalendar()
        XCTAssertTrue(model.showPreviousListeningCalendarMonth())
        XCTAssertEqual(model.displayedListeningCalendarMonth, ListeningCalendarMonth(year: 2026, month: 11))
        XCTAssertNil(model.listeningCalendarSelectedDayKey)
        XCTAssertEqual(model.listeningCalendarSelectedDayTitle, "Select a day to see its listening")
        XCTAssertTrue(model.canShowNextListeningCalendarMonth)
        XCTAssertTrue(model.selectListeningCalendarDay("2026-11-12"))
        XCTAssertEqual(model.listeningCalendarSelectedDayDetailText, "20 min, 1 episode finished")
        XCTAssertFalse(model.selectListeningCalendarDay("2026-12-05"))
        XCTAssertEqual(model.listeningCalendarErrorText, ListeningCalendarError.dayOutsideMonth.message)
        XCTAssertTrue(model.showNextListeningCalendarMonth())
        XCTAssertTrue(model.isShowingCurrentListeningCalendarMonth)
        XCTAssertFalse(model.showNextListeningCalendarMonth())
        XCTAssertEqual(model.listeningCalendarErrorText, ListeningCalendarError.futureMonth.message)
        model.showCurrentListeningCalendarMonth()
        XCTAssertEqual(model.listeningCalendarSelectedDayKey, "2026-12-23")
        XCTAssertNil(model.listeningCalendarErrorText)
    }

    func testSelectingFutureDaysAndJumpingToMonthsReportsErrors() {
        let model = makeModel()
        XCTAssertFalse(model.selectListeningCalendarDay("2026-12-24"))
        XCTAssertEqual(model.listeningCalendarErrorText, ListeningCalendarError.futureDay.message)
        XCTAssertNil(model.listeningCalendarSelectedDayKey)
        XCTAssertFalse(model.selectListeningCalendarDay("2026-12-32"))
        XCTAssertEqual(model.listeningCalendarErrorText, ListeningCalendarError.dayOutsideMonth.message)
        XCTAssertFalse(model.showListeningCalendarMonth(key: "2027-01"))
        XCTAssertEqual(model.listeningCalendarErrorText, ListeningCalendarError.futureMonth.message)
        XCTAssertFalse(model.showListeningCalendarMonth(key: "soon"))
        XCTAssertEqual(model.listeningCalendarErrorText, ListeningCalendarError.invalidMonth.message)
        XCTAssertTrue(model.showListeningCalendarMonth(key: " 2026-11 "))
        XCTAssertEqual(model.listeningCalendarMonthTitle, "November 2026")
        XCTAssertTrue(model.showListeningCalendarMonth(key: "2026-12"))
        XCTAssertNil(model.listeningCalendarViewedMonth)
    }

    func testMetricAndWeekStartChoicesPersistAndReload() {
        let model = makeModel()
        model.setListeningCalendarMetric(.finishedEpisodes)
        model.setListeningCalendarWeekStart(.monday)
        XCTAssertEqual(store.loadListeningCalendarPreferences(), ListeningCalendarPreferences(metric: .finishedEpisodes, weekStart: .monday))
        XCTAssertEqual(model.listeningCalendarStatusText, "Weeks now start on Monday")
        XCTAssertEqual(model.listeningCalendarWeekdaySymbols.first, "Mon")
        XCTAssertNil(model.listeningCalendarWeeks.first?.first ?? nil)
        XCTAssertEqual(model.listeningCalendarWeeks.first?[1]?.dayNumber, 1)
        model.setListeningCalendarMetric(.finishedEpisodes)
        XCTAssertEqual(model.listeningCalendarStatusText, "Weeks now start on Monday")

        let reloaded = makeModel()
        XCTAssertEqual(reloaded.listeningCalendarPreferences.metric, .finishedEpisodes)
        XCTAssertEqual(reloaded.listeningCalendarPreferences.weekStart, .monday)
        XCTAssertTrue(reloaded.reloadLibraryFromStore())
        XCTAssertEqual(reloaded.listeningCalendarPreferences.weekStart, .monday)
    }

    func testCopyMonthWritesTheExportAndEmptyMonthsReportNothingToCopy() {
        let model = makeModel()
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("calendar-test-\(UUID().uuidString)"))
        XCTAssertTrue(model.copyListeningCalendarMonth(to: pasteboard))
        let copied = pasteboard.string(forType: .string) ?? ""
        XCTAssertTrue(copied.hasPrefix("December 2026\n"))
        XCTAssertTrue(copied.contains("2026-12-05: 1 hr, 2 episodes finished"))
        XCTAssertEqual(model.listeningCalendarStatusText, "Copied December 2026")
        XCTAssertTrue(model.showPreviousListeningCalendarMonth())
        XCTAssertTrue(model.showPreviousListeningCalendarMonth())
        XCTAssertEqual(model.listeningCalendarMonthTitle, "October 2026")
        XCTAssertFalse(model.copyListeningCalendarMonth(to: pasteboard))
        XCTAssertEqual(model.listeningCalendarErrorText, ListeningCalendarError.nothingToCopy.message)
        XCTAssertNil(model.listeningCalendarBusiestDayText)
    }

    func testSelectedDayShowsItsJournalEntriesAndOpensTheJournalFiltered() throws {
        let model = makeModel()
        let today = ListeningStatisticsLog.date(forDayKey: "2026-12-23", calendar: calendar)!
        XCTAssertNotNil(model.addListeningJournalEntry(text: "Loved this episode", day: today, trackID: nil))
        model.presentListeningCalendar()
        XCTAssertEqual(model.listeningCalendarSelectedDayJournalEntries.map(\.text), ["Loved this episode"])
        model.openListeningJournalFromCalendar()
        XCTAssertFalse(model.isListeningCalendarPresented)
        XCTAssertTrue(model.isListeningJournalPresented)
        XCTAssertEqual(model.listeningJournalSearchText, "2026-12-23")
        XCTAssertEqual(model.visibleListeningJournalEntries.count, 1)
    }

    func testJournalOpenedFromCalendarShowsOnlyThatDayEvenWhenOtherEntriesMentionTheDate() throws {
        let model = makeModel()
        let selected = ListeningStatisticsLog.date(forDayKey: "2026-12-23", calendar: calendar)!
        let other = ListeningStatisticsLog.date(forDayKey: "2026-12-05", calendar: calendar)!
        XCTAssertNotNil(model.addListeningJournalEntry(text: "Loved this episode", day: selected, trackID: nil))
        XCTAssertNotNil(model.addListeningJournalEntry(text: "Compared with 2026-12-23 notes", day: other, trackID: nil))
        model.presentListeningCalendar()
        model.openListeningJournalFromCalendar()
        XCTAssertEqual(model.visibleListeningJournalEntries.map(\.text), ["Loved this episode"])
        XCTAssertEqual(model.listeningJournalSummaryText, "1 entry across 1 day")
    }

    func testClosingJournalOpenedFromCalendarClearsTheDayFilterForTheNextOpen() throws {
        let model = makeModel()
        let selected = ListeningStatisticsLog.date(forDayKey: "2026-12-23", calendar: calendar)!
        let other = ListeningStatisticsLog.date(forDayKey: "2026-12-05", calendar: calendar)!
        XCTAssertNotNil(model.addListeningJournalEntry(text: "Loved this episode", day: selected, trackID: nil))
        XCTAssertNotNil(model.addListeningJournalEntry(text: "Earlier thought", day: other, trackID: nil))
        model.presentListeningCalendar()
        model.openListeningJournalFromCalendar()
        XCTAssertEqual(model.visibleListeningJournalEntries.count, 1)
        model.isListeningJournalPresented = false
        XCTAssertEqual(model.listeningJournalSearchText, "")
        model.isListeningJournalPresented = true
        XCTAssertEqual(model.visibleListeningJournalEntries.count, 2)
    }

    func testClosingJournalKeepsASearchTheUserTypedAfterTheCalendarFilter() throws {
        let model = makeModel()
        let selected = ListeningStatisticsLog.date(forDayKey: "2026-12-23", calendar: calendar)!
        let other = ListeningStatisticsLog.date(forDayKey: "2026-12-05", calendar: calendar)!
        XCTAssertNotNil(model.addListeningJournalEntry(text: "Loved this episode", day: selected, trackID: nil))
        XCTAssertNotNil(model.addListeningJournalEntry(text: "Earlier thought", day: other, trackID: nil))
        model.presentListeningCalendar()
        model.openListeningJournalFromCalendar()
        model.listeningJournalSearchText = "Earlier"
        XCTAssertEqual(model.visibleListeningJournalEntries.map(\.text), ["Earlier thought"])
        model.isListeningJournalPresented = false
        XCTAssertEqual(model.listeningJournalSearchText, "Earlier")
        XCTAssertEqual(model.visibleListeningJournalEntries.map(\.text), ["Earlier thought"])
    }

    func testReopeningTheSameDayFromCalendarFiltersAgainAfterClosing() throws {
        let model = makeModel()
        let selected = ListeningStatisticsLog.date(forDayKey: "2026-12-23", calendar: calendar)!
        let other = ListeningStatisticsLog.date(forDayKey: "2026-12-05", calendar: calendar)!
        XCTAssertNotNil(model.addListeningJournalEntry(text: "Loved this episode", day: selected, trackID: nil))
        XCTAssertNotNil(model.addListeningJournalEntry(text: "Earlier thought", day: other, trackID: nil))
        model.presentListeningCalendar()
        model.openListeningJournalFromCalendar()
        model.isListeningJournalPresented = false
        model.presentListeningCalendar()
        XCTAssertTrue(model.selectListeningCalendarDay("2026-12-23"))
        model.openListeningJournalFromCalendar()
        XCTAssertEqual(model.listeningJournalSearchText, "2026-12-23")
        XCTAssertEqual(model.visibleListeningJournalEntries.map(\.text), ["Loved this episode"])
    }

}
