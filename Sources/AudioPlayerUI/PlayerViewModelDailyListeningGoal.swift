import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var isDailyListeningGoalEnabled: Bool {
        DailyListeningGoal.isEnabled(dailyListeningGoalMinutes)
    }

    public var dailyListeningGoalPresets: [Int] {
        [DailyListeningGoal.off] + DailyListeningGoal.presets
    }

    public func dailyListeningGoalPresetLabel(_ minutes: Int) -> String {
        DailyListeningGoal.presetLabel(minutes)
    }

    public func isDailyListeningGoalPresetSelected(_ minutes: Int) -> Bool {
        DailyListeningGoal.normalized(minutes) == dailyListeningGoalMinutes
    }

    public var isDailyListeningGoalCustom: Bool {
        isDailyListeningGoalEnabled && !DailyListeningGoal.presets.contains(dailyListeningGoalMinutes)
    }

    public var dailyListeningGoalMenuTitle: String {
        isDailyListeningGoalEnabled ? DailyListeningGoal.goalText(minutes: dailyListeningGoalMinutes) : "Daily Goal Off"
    }

    @discardableResult
    public func setDailyListeningGoal(minutes: Int) -> Bool {
        let normalized = DailyListeningGoal.normalized(minutes)
        guard normalized != dailyListeningGoalMinutes else { return false }
        dailyListeningGoalMinutes = normalized
        persistPlaybackPreferences()
        touch()
        return true
    }

    @discardableResult
    public func setDailyListeningGoal(customText text: String) -> Bool {
        guard let minutes = DailyListeningGoal.parseCustomMinutes(text) else { return false }
        setDailyListeningGoal(minutes: minutes)
        return true
    }

    @discardableResult
    public func turnOffDailyListeningGoal() -> Bool {
        setDailyListeningGoal(minutes: DailyListeningGoal.off)
    }

    public var dailyListeningGoalProgressFraction: Double {
        DailyListeningGoal.progressFraction(listenedSeconds: listenedTodaySeconds, goalMinutes: dailyListeningGoalMinutes)
    }

    public var isDailyListeningGoalReachedToday: Bool {
        DailyListeningGoal.isReached(listenedSeconds: listenedTodaySeconds, goalMinutes: dailyListeningGoalMinutes)
    }

    public var dailyListeningGoalPercentText: String {
        DailyListeningGoal.percentText(listenedSeconds: listenedTodaySeconds, goalMinutes: dailyListeningGoalMinutes)
    }

    public var dailyListeningGoalStatusText: String? {
        DailyListeningGoal.statusText(listenedSeconds: listenedTodaySeconds, goalMinutes: dailyListeningGoalMinutes)
    }

    public var dailyListeningGoalDaysMetLastSevenDays: Int {
        DailyListeningGoal.daysMet(
            inLast: 7,
            goalMinutes: dailyListeningGoalMinutes,
            endingOn: currentDate(),
            in: listeningStatistics,
            calendar: statisticsCalendar
        )
    }

    public var dailyListeningGoalWeekSummaryText: String? {
        guard isDailyListeningGoalEnabled else { return nil }
        return DailyListeningGoal.weekSummaryText(daysMet: dailyListeningGoalDaysMetLastSevenDays, dayCount: 7)
    }

    public var currentDailyListeningGoalStreak: Int {
        DailyListeningGoal.currentGoalStreak(
            goalMinutes: dailyListeningGoalMinutes,
            endingOn: currentDate(),
            in: listeningStatistics,
            calendar: statisticsCalendar
        )
    }

    public var dailyListeningGoalStreakText: String? {
        guard isDailyListeningGoalEnabled else { return nil }
        return "Goal streak \(ListeningStatisticsFormatting.streakText(currentDailyListeningGoalStreak))"
    }

    public func didMeetDailyListeningGoal(_ record: DailyListeningRecord) -> Bool {
        DailyListeningGoal.isReached(listenedSeconds: record.listenedSeconds, goalMinutes: dailyListeningGoalMinutes)
    }

    public var listeningStatisticsButtonHelp: String {
        guard let status = dailyListeningGoalStatusText else { return listeningStatisticsSummaryText }
        return "\(listeningStatisticsSummaryText). \(status)"
    }
}
