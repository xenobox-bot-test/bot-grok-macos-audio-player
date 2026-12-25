import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelWeeklyListeningTargetTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    private var store: InMemoryLibraryStore!

    override func setUp() async throws {
        store = InMemoryLibraryStore(tracks: [])
    }

    private func date(_ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    private func makeModel(day: Int = 23, minutesByDay: [String: Double] = [:]) -> PlayerViewModel {
        store.saveListeningStatistics(ListeningStatistics(days: minutesByDay.map { DailyListeningRecord(day: $0.key, listenedSeconds: $0.value * 60) }))
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        let model = PlayerViewModel(library: [], controller: controller, libraryStore: store)
        model.statisticsCalendar = calendar
        let now = date(day)
        model.currentDate = { now }
        return model
    }

    func testSettingTargetFromMenuPersistsAndReloads() {
        let model = makeModel(minutesByDay: ["2026-12-21": 30, "2026-12-23": 30])
        XCTAssertFalse(model.isWeeklyListeningTargetEnabled)
        XCTAssertEqual(model.weeklyListeningTargetMenuTitle, "Weekly Target Off")
        XCTAssertEqual(model.weeklyListeningTargetEmptyText, "Set a weekly target to follow how much you listen each week")

        XCTAssertTrue(model.setWeeklyListeningTarget(minutes: 120))
        XCTAssertFalse(model.setWeeklyListeningTarget(minutes: 120))
        XCTAssertEqual(store.loadWeeklyListeningTargetPreferences().targetMinutes, 120)
        XCTAssertEqual(model.weeklyListeningTargetMenuTitle, "Weekly target 2 hr")
        XCTAssertTrue(model.isWeeklyListeningTargetPresetSelected(120))
        XCTAssertEqual(model.weeklyListeningTargetStatusMessage, "Saved weekly target 2 hr")
        XCTAssertEqual(model.weeklyListeningTargetStatusText, "1 hr of 2 hr this week, 1 hr to go with 4 days left")
        XCTAssertEqual(model.weeklyListeningTargetPercentText, "50%")
        XCTAssertEqual(model.weeklyListeningTargetProgressFraction, 0.5, accuracy: 0.0001)
        XCTAssertNil(model.weeklyListeningTargetEmptyText)
        XCTAssertEqual(model.weeklyListeningTargetWeekStartText, "Weeks start on Sunday")

        let relaunched = makeModel(minutesByDay: ["2026-12-21": 30, "2026-12-23": 30])
        XCTAssertEqual(relaunched.weeklyListeningTargetMinutes, 120)
    }

    func testCustomTargetRejectsBadInputWithMessages() {
        let model = makeModel()
        XCTAssertFalse(model.setWeeklyListeningTarget(customText: "soon"))
        XCTAssertEqual(model.weeklyListeningTargetErrorText, "Use whole minutes for the weekly target")
        XCTAssertFalse(model.setWeeklyListeningTarget(customText: "4"))
        XCTAssertEqual(model.weeklyListeningTargetErrorText, "Weekly targets can be 10 to 4200 minutes")
        XCTAssertEqual(model.weeklyListeningTargetMinutes, 0)

        XCTAssertTrue(model.setWeeklyListeningTarget(customText: " 150 "))
        XCTAssertNil(model.weeklyListeningTargetErrorText)
        XCTAssertEqual(model.weeklyListeningTargetMinutes, 150)
        XCTAssertTrue(model.isWeeklyListeningTargetCustom)
        XCTAssertEqual(model.weeklyListeningTargetEmptyText, "Nothing listened yet this week")

        XCTAssertFalse(model.setWeeklyListeningTarget(customText: "150"))
        XCTAssertEqual(model.weeklyListeningTargetStatusMessage, "Weekly target 2 hr 30 min is already set")
    }

    func testTurningTargetOffReportsWhenAlreadyOff() {
        let model = makeModel()
        XCTAssertFalse(model.turnOffWeeklyListeningTarget())
        XCTAssertEqual(model.weeklyListeningTargetErrorText, "The weekly target is already off")
        XCTAssertTrue(model.setWeeklyListeningTarget(minutes: 60))
        XCTAssertTrue(model.turnOffWeeklyListeningTarget())
        XCTAssertEqual(model.weeklyListeningTargetStatusMessage, "Weekly target turned off")
        XCTAssertEqual(store.loadWeeklyListeningTargetPreferences().targetMinutes, 0)
        XCTAssertNil(model.weeklyListeningTargetStatusText)
        XCTAssertNil(model.weeklyListeningTargetHistorySummaryText)
    }

    func testWeekHistoryUsesCalendarWeekStartAndMarksResults() {
        let model = makeModel(minutesByDay: [
            "2026-12-13": 70,
            "2026-12-15": 60,
            "2026-12-20": 20,
            "2026-12-22": 80
        ])
        XCTAssertTrue(model.setWeeklyListeningTarget(minutes: 120))
        var weeks = model.recentWeeklyListeningTargetWeeks
        XCTAssertEqual(weeks.count, 8)
        XCTAssertEqual(weeks[0].startDayKey, "2026-12-20")
        XCTAssertEqual(weeks[0].listenedSeconds, 100 * 60)
        XCTAssertEqual(model.weeklyListeningTargetWeekTitle(weeks[0]), "This week, Dec 20 to Dec 26")
        XCTAssertEqual(model.weeklyListeningTargetWeekResultText(weeks[0]), "In progress")
        XCTAssertEqual(model.weeklyListeningTargetWeekResultText(weeks[1]), "Met")
        XCTAssertEqual(model.weeklyListeningTargetWeekResultText(weeks[2]), "Missed")
        XCTAssertEqual(model.weeklyListeningTargetHistorySummaryText, "Target met in 1 of the last 8 weeks, streak 1 week")

        model.setListeningCalendarWeekStart(.monday)
        weeks = model.recentWeeklyListeningTargetWeeks
        XCTAssertEqual(weeks[0].startDayKey, "2026-12-21")
        XCTAssertEqual(weeks[0].listenedSeconds, 80 * 60)
        XCTAssertEqual(model.weeklyListeningTargetWeekStartText, "Weeks start on Monday")
        XCTAssertEqual(model.weeklyListeningTargetDaysLeft, 5)
    }

    func testReachedTargetShowsReachedStatus() {
        let model = makeModel(minutesByDay: ["2026-12-22": 130])
        XCTAssertTrue(model.setWeeklyListeningTarget(minutes: 120))
        XCTAssertTrue(model.isWeeklyListeningTargetReachedThisWeek)
        XCTAssertEqual(model.weeklyListeningTargetStatusText, "Weekly target reached, 2 hr 10 min of 2 hr")
        XCTAssertEqual(model.weeklyListeningTargetPercentText, "100%")
        XCTAssertEqual(model.weeklyListeningTargetWeekResultText(model.currentWeeklyListeningTargetWeek), "Met")
        model.clearWeeklyListeningTargetMessages()
        XCTAssertNil(model.weeklyListeningTargetStatusMessage)
    }
}
