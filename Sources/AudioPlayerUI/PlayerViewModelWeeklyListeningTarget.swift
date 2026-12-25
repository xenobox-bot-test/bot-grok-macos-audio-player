import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var weeklyListeningTargetMinutes: Int {
        weeklyListeningTargetPreferences.targetMinutes
    }

    public var isWeeklyListeningTargetEnabled: Bool {
        WeeklyListeningTarget.isEnabled(weeklyListeningTargetMinutes)
    }

    public var weeklyListeningTargetPresets: [Int] {
        [WeeklyListeningTarget.off] + WeeklyListeningTarget.presets
    }

    public func weeklyListeningTargetPresetLabel(_ minutes: Int) -> String {
        WeeklyListeningTarget.presetLabel(minutes)
    }

    public func isWeeklyListeningTargetPresetSelected(_ minutes: Int) -> Bool {
        WeeklyListeningTarget.normalized(minutes) == weeklyListeningTargetMinutes
    }

    public var isWeeklyListeningTargetCustom: Bool {
        isWeeklyListeningTargetEnabled && !WeeklyListeningTarget.presets.contains(weeklyListeningTargetMinutes)
    }

    public var weeklyListeningTargetMenuTitle: String {
        isWeeklyListeningTargetEnabled ? WeeklyListeningTarget.targetText(minutes: weeklyListeningTargetMinutes) : "Weekly Target Off"
    }

    public var weeklyListeningTargetWeekStart: ListeningCalendarWeekStart {
        listeningCalendarPreferences.weekStart
    }

    public var weeklyListeningTargetWeekStartText: String {
        "Weeks start on \(weeklyListeningTargetWeekStart.title)"
    }

    public var currentWeeklyListeningTargetWeek: WeeklyListeningTargetWeek {
        WeeklyListeningTarget.currentWeek(
            on: currentDate(),
            weekStart: weeklyListeningTargetWeekStart,
            targetMinutes: weeklyListeningTargetMinutes,
            in: listeningStatistics,
            calendar: statisticsCalendar
        )
    }

    public var recentWeeklyListeningTargetWeeks: [WeeklyListeningTargetWeek] {
        WeeklyListeningTarget.recentWeeks(
            endingOn: currentDate(),
            weekStart: weeklyListeningTargetWeekStart,
            targetMinutes: weeklyListeningTargetMinutes,
            in: listeningStatistics,
            calendar: statisticsCalendar
        )
    }

    public var weeklyListeningTargetDaysLeft: Int {
        WeeklyListeningTarget.daysLeftInWeek(
            on: currentDate(),
            weekStart: weeklyListeningTargetWeekStart,
            calendar: statisticsCalendar
        )
    }

    public var weeklyListeningTargetProgressFraction: Double {
        currentWeeklyListeningTargetWeek.progressFraction
    }

    public var isWeeklyListeningTargetReachedThisWeek: Bool {
        isWeeklyListeningTargetEnabled && currentWeeklyListeningTargetWeek.isTargetMet
    }

    public var weeklyListeningTargetPercentText: String {
        WeeklyListeningTarget.percentText(
            listenedSeconds: currentWeeklyListeningTargetWeek.listenedSeconds,
            targetMinutes: weeklyListeningTargetMinutes
        )
    }

    public var weeklyListeningTargetStatusText: String? {
        WeeklyListeningTarget.statusText(
            week: currentWeeklyListeningTargetWeek,
            targetMinutes: weeklyListeningTargetMinutes,
            daysLeft: weeklyListeningTargetDaysLeft
        )
    }

    public var weeklyListeningTargetCurrentWeekRangeText: String {
        "This week, \(WeeklyListeningTarget.weekRangeText(currentWeeklyListeningTargetWeek, calendar: statisticsCalendar))"
    }

    public var weeklyListeningTargetHistorySummaryText: String? {
        guard isWeeklyListeningTargetEnabled else { return nil }
        let weeks = recentWeeklyListeningTargetWeeks
        return WeeklyListeningTarget.historySummaryText(
            weeksMet: WeeklyListeningTarget.weeksMet(in: weeks, targetMinutes: weeklyListeningTargetMinutes),
            weekCount: weeks.count,
            streak: WeeklyListeningTarget.currentWeekStreak(in: weeks, targetMinutes: weeklyListeningTargetMinutes)
        )
    }

    public var weeklyListeningTargetEmptyText: String? {
        if !isWeeklyListeningTargetEnabled {
            return "Set a weekly target to follow how much you listen each week"
        }
        if currentWeeklyListeningTargetWeek.listenedSeconds <= 0 {
            return "Nothing listened yet this week"
        }
        return nil
    }

    public func weeklyListeningTargetWeekTitle(_ week: WeeklyListeningTargetWeek) -> String {
        let range = WeeklyListeningTarget.weekRangeText(week, calendar: statisticsCalendar)
        return week.isCurrentWeek ? "This week, \(range)" : range
    }

    public func weeklyListeningTargetWeekDetail(_ week: WeeklyListeningTargetWeek) -> String {
        WeeklyListeningTarget.weekDetailText(week)
    }

    public func weeklyListeningTargetWeekResultText(_ week: WeeklyListeningTargetWeek) -> String? {
        guard isWeeklyListeningTargetEnabled else { return nil }
        if week.isTargetMet { return "Met" }
        return week.isCurrentWeek ? "In progress" : "Missed"
    }

    public func weeklyListeningTargetCustomProblem(_ text: String) -> String? {
        WeeklyListeningTarget.customMinutesProblem(text)
    }

    @discardableResult
    public func setWeeklyListeningTarget(minutes: Int) -> Bool {
        let normalized = WeeklyListeningTarget.normalized(minutes)
        guard normalized != weeklyListeningTargetMinutes else {
            weeklyListeningTargetErrorText = nil
            return false
        }
        weeklyListeningTargetPreferences = WeeklyListeningTargetPreferences(targetMinutes: normalized)
        libraryStore?.saveWeeklyListeningTargetPreferences(weeklyListeningTargetPreferences)
        weeklyListeningTargetErrorText = nil
        weeklyListeningTargetStatusMessage = normalized == WeeklyListeningTarget.off
            ? "Weekly target turned off"
            : "Saved \(WeeklyListeningTarget.targetText(minutes: normalized).lowercased())"
        touch()
        return true
    }

    @discardableResult
    public func setWeeklyListeningTarget(customText text: String) -> Bool {
        if let problem = WeeklyListeningTarget.customMinutesProblem(text) {
            weeklyListeningTargetErrorText = problem
            weeklyListeningTargetStatusMessage = nil
            touch()
            return false
        }
        guard let minutes = WeeklyListeningTarget.parseCustomMinutes(text) else { return false }
        if minutes == weeklyListeningTargetMinutes {
            weeklyListeningTargetErrorText = nil
            weeklyListeningTargetStatusMessage = "\(WeeklyListeningTarget.targetText(minutes: minutes)) is already set"
            touch()
            return false
        }
        return setWeeklyListeningTarget(minutes: minutes)
    }

    @discardableResult
    public func turnOffWeeklyListeningTarget() -> Bool {
        guard isWeeklyListeningTargetEnabled else {
            weeklyListeningTargetErrorText = "The weekly target is already off"
            touch()
            return false
        }
        return setWeeklyListeningTarget(minutes: WeeklyListeningTarget.off)
    }

    public func clearWeeklyListeningTargetMessages() {
        weeklyListeningTargetErrorText = nil
        weeklyListeningTargetStatusMessage = nil
    }
}
