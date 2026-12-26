import AppKit
import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    var miniPlayerSavingsSample: MiniPlayerSavingsSample {
        MiniPlayerSavingsSample(
            trackID: currentTrack?.id,
            position: controller.currentTime,
            rate: Double(controller.rate.value),
            isPlaying: controller.isPlaying,
            stopCount: controller.playbackStopCount
        )
    }

    func observeMiniPlayerSavingsTick(elapsed: TimeInterval, before: MiniPlayerSavingsSample) {
        miniPlayerSavingsTracker.observeTick(elapsed: elapsed, before: before, after: miniPlayerSavingsSample)
    }

    func rebaseMiniPlayerSavings() {
        miniPlayerSavingsTracker.rebase(to: miniPlayerSavingsSample)
    }

    public var miniPlayerSessionSavings: MiniPlayerSessionSavings {
        miniPlayerSavingsTracker.savings
    }

    public var miniPlayerGoalsTodayCompletedCount: Int {
        let key = ListeningStatisticsLog.dayKey(for: currentDate(), calendar: statisticsCalendar)
        return ListeningStatisticsLog.record(forDayKey: key, in: listeningStatistics)?.completedCount ?? 0
    }

    public var miniPlayerGoalsWeekCompletedCount: Int {
        currentWeeklyListeningTargetWeek.completedCount
    }

    public var miniPlayerGoalsProgressFraction: Double {
        dailyListeningGoalProgressFraction
    }

    public var miniPlayerGoalsIsReached: Bool {
        isDailyListeningGoalReachedToday
    }

    public var miniPlayerGoalsTodayProgressText: String {
        MiniPlayerListeningGoals.todayProgressText(listenedSeconds: listenedTodaySeconds, goalMinutes: dailyListeningGoalMinutes)
    }

    public var miniPlayerGoalsHeadlineText: String {
        MiniPlayerListeningGoals.goalHeadlineText(listenedSeconds: listenedTodaySeconds, goalMinutes: dailyListeningGoalMinutes)
    }

    public var miniPlayerGoalsStreakText: String {
        MiniPlayerListeningGoals.streakText(current: currentListeningStreak, longest: longestListeningStreak)
    }

    public var miniPlayerGoalsGoalStreakText: String? {
        dailyListeningGoalStreakText
    }

    public var miniPlayerGoalsWeekMetText: String? {
        dailyListeningGoalWeekSummaryText
    }

    public var miniPlayerGoalsCompletedText: String {
        MiniPlayerListeningGoals.completedText(
            today: miniPlayerGoalsTodayCompletedCount,
            week: miniPlayerGoalsWeekCompletedCount,
            total: completedEpisodeCount
        )
    }

    public var miniPlayerGoalsWeekText: String {
        if isWeeklyListeningTargetEnabled {
            return MiniPlayerListeningGoals.weekText(
                listenedSeconds: currentWeeklyListeningTargetWeek.listenedSeconds,
                targetMinutes: weeklyListeningTargetMinutes,
                daysLeft: weeklyListeningTargetDaysLeft
            )
        }
        return MiniPlayerListeningGoals.weekText(listenedSeconds: listenedLastSevenDaysSeconds, targetMinutes: 0, daysLeft: 0)
    }

    public var miniPlayerGoalsSessionSummaryText: String {
        MiniPlayerListeningGoals.sessionSummaryText(miniPlayerSessionSavings)
    }

    public var miniPlayerGoalsSpeedSavedText: String {
        MiniPlayerListeningGoals.speedSavedDetailText(miniPlayerSessionSavings)
    }

    public var miniPlayerGoalsSkippedText: String {
        MiniPlayerListeningGoals.skippedDetailText(miniPlayerSessionSavings)
    }

    public var miniPlayerGoalsTotalSavedText: String {
        MiniPlayerListeningGoals.savedText(miniPlayerSessionSavings.totalSavedSeconds)
    }

    public var miniPlayerGoalsPresets: [Int] {
        [DailyListeningGoal.off] + DailyListeningGoal.presets
    }

    public func miniPlayerGoalsPresetLabel(_ minutes: Int) -> String {
        DailyListeningGoal.presetLabel(minutes)
    }

    public func isMiniPlayerGoalsPresetSelected(_ minutes: Int) -> Bool {
        DailyListeningGoal.normalized(minutes) == dailyListeningGoalMinutes
    }

    public var miniPlayerGoalsCanStepUp: Bool {
        MiniPlayerListeningGoals.canStepGoal(from: dailyListeningGoalMinutes, up: true)
    }

    public var miniPlayerGoalsCanStepDown: Bool {
        MiniPlayerListeningGoals.canStepGoal(from: dailyListeningGoalMinutes, up: false)
    }

    public var miniPlayerGoalsBadgeText: String {
        MiniPlayerListeningGoals.badgeText(listenedSeconds: listenedTodaySeconds, goalMinutes: dailyListeningGoalMinutes)
    }

    public var miniPlayerGoalsIsHighlighted: Bool {
        isDailyListeningGoalEnabled
    }

    public var miniPlayerGoalsButtonHelp: String {
        "\(MiniPlayerListeningGoalsText.title), \(miniPlayerGoalsTodayProgressText)"
    }

    public var miniPlayerGoalsCanResetSession: Bool {
        !miniPlayerSessionSavings.isEmpty
    }

    public var miniPlayerGoalsSummaryText: String {
        MiniPlayerListeningGoals.summaryLines(
            listenedToday: listenedTodaySeconds,
            goalMinutes: dailyListeningGoalMinutes,
            goalStreak: currentDailyListeningGoalStreak,
            currentStreak: currentListeningStreak,
            longestStreak: longestListeningStreak,
            completedToday: miniPlayerGoalsTodayCompletedCount,
            completedWeek: miniPlayerGoalsWeekCompletedCount,
            completedTotal: completedEpisodeCount,
            weekListened: isWeeklyListeningTargetEnabled ? currentWeeklyListeningTargetWeek.listenedSeconds : listenedLastSevenDaysSeconds,
            weekTargetMinutes: weeklyListeningTargetMinutes,
            savings: miniPlayerSessionSavings
        ).joined(separator: "\n")
    }

    var miniPlayerGoalsSignature: String {
        MiniPlayerListeningGoals.signature(
            dayKey: ListeningStatisticsLog.dayKey(for: currentDate(), calendar: statisticsCalendar),
            goalMinutes: dailyListeningGoalMinutes,
            listenedToday: listenedTodaySeconds,
            completedTotal: completedEpisodeCount,
            savings: miniPlayerSessionSavings
        )
    }

    public var miniPlayerGoalsStatusText: String? {
        guard let status = storedMiniPlayerGoalsStatus else { return nil }
        guard status.signature == miniPlayerGoalsSignature else { return nil }
        return status.text
    }

    func recordMiniPlayerGoalsStatus(_ text: String) {
        storedMiniPlayerGoalsStatus = (miniPlayerGoalsSignature, text)
    }

    public func dismissMiniPlayerGoalsStatus() {
        guard storedMiniPlayerGoalsStatus != nil else { return }
        storedMiniPlayerGoalsStatus = nil
        touch()
    }

    @discardableResult
    public func selectMiniPlayerGoalsPreset(_ minutes: Int) -> Bool {
        defer { touch() }
        guard setDailyListeningGoal(minutes: minutes) else { return false }
        recordMiniPlayerGoalsStatus(MiniPlayerListeningGoalsText.goalSet(dailyListeningGoalMinutes))
        return true
    }

    @discardableResult
    public func stepMiniPlayerGoalsGoal(up: Bool) -> Bool {
        defer { touch() }
        let next = MiniPlayerListeningGoals.steppedGoal(from: dailyListeningGoalMinutes, up: up)
        guard setDailyListeningGoal(minutes: next) else { return false }
        recordMiniPlayerGoalsStatus(MiniPlayerListeningGoalsText.goalSet(dailyListeningGoalMinutes))
        return true
    }

    @discardableResult
    public func resetMiniPlayerGoalsSession() -> Bool {
        defer { touch() }
        guard miniPlayerGoalsCanResetSession else { return false }
        miniPlayerSavingsTracker.reset()
        rebaseMiniPlayerSavings()
        recordMiniPlayerGoalsStatus(MiniPlayerListeningGoalsText.sessionReset)
        return true
    }

    @discardableResult
    public func copyMiniPlayerGoalsSummary(to pasteboard: NSPasteboard = .general) -> Bool {
        defer { touch() }
        pasteboard.clearContents()
        guard pasteboard.setString(miniPlayerGoalsSummaryText, forType: .string) else {
            recordMiniPlayerGoalsStatus(MiniPlayerListeningGoalsText.copyFailed)
            return false
        }
        recordMiniPlayerGoalsStatus(MiniPlayerListeningGoalsText.copied)
        return true
    }
}
