import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelDailyListeningGoalTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var episode: AudioTrack!
    private var store: InMemoryLibraryStore!
    private var preferences: InMemoryPlaybackPreferencesStore!
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    private var now = Date(timeIntervalSince1970: 0)

    override func setUp() async throws {
        engine = StubAudioEngine()
        episode = AudioTrack(url: URL(fileURLWithPath: "/lib/daily-1.m4a"), title: "Daily 1", album: "Daily Show", duration: 600, kind: .podcast)
        preferences = InMemoryPlaybackPreferencesStore()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 12))!
        store = InMemoryLibraryStore(listeningStatistics: ListeningStatistics(days: [
            DailyListeningRecord(day: "2026-12-25", listenedSeconds: 12 * 60),
            DailyListeningRecord(day: "2026-12-24", listenedSeconds: 45 * 60),
            DailyListeningRecord(day: "2026-12-23", listenedSeconds: 30 * 60),
            DailyListeningRecord(day: "2026-12-21", listenedSeconds: 5 * 60)
        ]))
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: [episode], currentTrackID: episode.id), engine: engine)
        controller.analyzesSilenceOnLoad = false
        let model = PlayerViewModel(library: [episode], controller: controller, libraryStore: store, preferencesStore: preferences)
        model.statisticsCalendar = calendar
        model.currentDate = { [unowned self] in self.now }
        return model
    }

    func testGoalStartsOffWithNoProgressText() {
        let model = makeModel()
        XCTAssertEqual(model.dailyListeningGoalMinutes, 0)
        XCTAssertFalse(model.isDailyListeningGoalEnabled)
        XCTAssertEqual(model.dailyListeningGoalMenuTitle, "Daily Goal Off")
        XCTAssertNil(model.dailyListeningGoalStatusText)
        XCTAssertNil(model.dailyListeningGoalWeekSummaryText)
        XCTAssertNil(model.dailyListeningGoalStreakText)
        XCTAssertEqual(model.dailyListeningGoalProgressFraction, 0)
        XCTAssertTrue(model.isDailyListeningGoalPresetSelected(0))
        XCTAssertEqual(model.listeningStatisticsButtonHelp, model.listeningStatisticsSummaryText)
    }

    func testSettingAPresetShowsTodaysProgressAndSavesTheGoal() {
        let model = makeModel()
        XCTAssertTrue(model.setDailyListeningGoal(minutes: 30))
        XCTAssertFalse(model.setDailyListeningGoal(minutes: 30))
        XCTAssertEqual(model.dailyListeningGoalMenuTitle, "Daily goal 30 min")
        XCTAssertEqual(model.dailyListeningGoalStatusText, "12 min of 30 min today, 18 min to go")
        XCTAssertEqual(model.dailyListeningGoalProgressFraction, 0.4, accuracy: 0.0001)
        XCTAssertEqual(model.dailyListeningGoalPercentText, "40%")
        XCTAssertFalse(model.isDailyListeningGoalReachedToday)
        XCTAssertTrue(model.isDailyListeningGoalPresetSelected(30))
        XCTAssertEqual(preferences.loadPreferences().dailyListeningGoalMinutes, 30)
        XCTAssertTrue(model.listeningStatisticsButtonHelp.hasSuffix("12 min of 30 min today, 18 min to go"))
    }

    func testWeekSummaryMarksDaysThatMetTheGoalAndCountsTheGoalStreak() {
        let model = makeModel()
        model.setDailyListeningGoal(minutes: 30)
        XCTAssertEqual(model.dailyListeningGoalWeekSummaryText, "Goal met on 2 of the last 7 days")
        XCTAssertEqual(model.dailyListeningGoalStreakText, "Goal streak 2 days")
        let week = model.lastSevenDaysListening
        XCTAssertEqual(week.filter { model.didMeetDailyListeningGoal($0) }.map(\.day), ["2026-12-23", "2026-12-24"])
    }

    func testReachingTheGoalTodayExtendsTheGoalStreak() {
        store = InMemoryLibraryStore(listeningStatistics: ListeningStatistics(days: [
            DailyListeningRecord(day: "2026-12-25", listenedSeconds: 31 * 60),
            DailyListeningRecord(day: "2026-12-24", listenedSeconds: 45 * 60)
        ]))
        let model = makeModel()
        model.setDailyListeningGoal(minutes: 30)
        XCTAssertTrue(model.isDailyListeningGoalReachedToday)
        XCTAssertEqual(model.dailyListeningGoalStatusText, "Daily goal reached, 31 min of 30 min")
        XCTAssertEqual(model.dailyListeningGoalPercentText, "100%")
        XCTAssertEqual(model.dailyListeningGoalStreakText, "Goal streak 2 days")
    }

    func testCustomGoalTextSetsAGoalOutsideThePresets() {
        let model = makeModel()
        XCTAssertTrue(model.setDailyListeningGoal(customText: "20"))
        XCTAssertEqual(model.dailyListeningGoalMinutes, 20)
        XCTAssertTrue(model.isDailyListeningGoalCustom)
        XCTAssertFalse(model.isDailyListeningGoalPresetSelected(15))
        XCTAssertEqual(model.dailyListeningGoalStatusText, "12 min of 20 min today, 8 min to go")
    }

    func testInvalidCustomGoalTextLeavesTheGoalUnchanged() {
        let model = makeModel()
        model.setDailyListeningGoal(minutes: 45)
        XCTAssertFalse(model.setDailyListeningGoal(customText: "0"))
        XCTAssertFalse(model.setDailyListeningGoal(customText: "soon"))
        XCTAssertFalse(model.setDailyListeningGoal(customText: "900"))
        XCTAssertEqual(model.dailyListeningGoalMinutes, 45)
    }

    func testTurningTheGoalOffClearsProgressTextAndTheSavedGoal() {
        let model = makeModel()
        model.setDailyListeningGoal(minutes: 60)
        XCTAssertTrue(model.turnOffDailyListeningGoal())
        XCTAssertFalse(model.turnOffDailyListeningGoal())
        XCTAssertEqual(model.dailyListeningGoalMinutes, 0)
        XCTAssertNil(model.dailyListeningGoalStatusText)
        XCTAssertEqual(preferences.loadPreferences().dailyListeningGoalMinutes, 0)
    }

    func testSavedGoalIsRestoredWhenTheModelIsCreatedAgain() {
        let first = makeModel()
        first.setDailyListeningGoal(minutes: 90)
        let restored = makeModel()
        XCTAssertEqual(restored.dailyListeningGoalMinutes, 90)
        XCTAssertEqual(restored.dailyListeningGoalMenuTitle, "Daily goal 1 hr 30 min")
    }

    func testGoalAboveTheMaximumIsCapped() {
        let model = makeModel()
        model.setDailyListeningGoal(minutes: 5000)
        XCTAssertEqual(model.dailyListeningGoalMinutes, 600)
    }
}
