import Foundation

public struct WeeklyListeningTargetPreferences: Codable, Equatable, Hashable, Sendable {
    public static let standard = WeeklyListeningTargetPreferences(targetMinutes: 0)

    public var targetMinutes: Int

    public init(targetMinutes: Int = 0) {
        self.targetMinutes = WeeklyListeningTarget.normalized(targetMinutes)
    }

    private enum CodingKeys: String, CodingKey {
        case targetMinutes
    }

    public init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else {
            targetMinutes = 0
            return
        }
        let raw = ((try? container.decodeIfPresent(Int.self, forKey: .targetMinutes)) ?? nil) ?? 0
        targetMinutes = WeeklyListeningTarget.normalized(raw)
    }
}

public struct WeeklyListeningTargetWeek: Equatable, Hashable, Sendable, Identifiable {
    public var startDayKey: String
    public var endDayKey: String
    public var listenedSeconds: TimeInterval
    public var completedCount: Int
    public var activeDayCount: Int
    public var isCurrentWeek: Bool
    public var targetMinutes: Int

    public var id: String { startDayKey }

    public init(
        startDayKey: String,
        endDayKey: String,
        listenedSeconds: TimeInterval,
        completedCount: Int,
        activeDayCount: Int,
        isCurrentWeek: Bool,
        targetMinutes: Int
    ) {
        self.startDayKey = startDayKey
        self.endDayKey = endDayKey
        self.listenedSeconds = listenedSeconds
        self.completedCount = completedCount
        self.activeDayCount = activeDayCount
        self.isCurrentWeek = isCurrentWeek
        self.targetMinutes = targetMinutes
    }

    public var isTargetMet: Bool {
        WeeklyListeningTarget.isReached(listenedSeconds: listenedSeconds, targetMinutes: targetMinutes)
    }

    public var progressFraction: Double {
        WeeklyListeningTarget.progressFraction(listenedSeconds: listenedSeconds, targetMinutes: targetMinutes)
    }
}

public enum WeeklyListeningTarget {
    public static let off = 0
    public static let minimumMinutes = 10
    public static let maximumMinutes = 4200
    public static let presets = [60, 120, 180, 300, 420, 600, 900]
    public static let historyWeekCount = 8

    public static func normalized(_ minutes: Int?) -> Int {
        guard let minutes, minutes >= minimumMinutes else { return off }
        return min(minutes, maximumMinutes)
    }

    public static func isEnabled(_ minutes: Int) -> Bool {
        normalized(minutes) != off
    }

    public static func targetSeconds(minutes: Int) -> TimeInterval {
        TimeInterval(normalized(minutes) * 60)
    }

    public static func parseCustomMinutes(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.allSatisfy({ $0.isASCII && $0.isNumber }), let value = Int(trimmed) else { return nil }
        guard value >= minimumMinutes, value <= maximumMinutes else { return nil }
        return value
    }

    public static func customMinutesProblem(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "Type a weekly target in minutes" }
        guard trimmed.allSatisfy({ $0.isASCII && $0.isNumber }), Int(trimmed) != nil else {
            return "Use whole minutes for the weekly target"
        }
        if parseCustomMinutes(trimmed) == nil {
            return "Weekly targets can be \(minimumMinutes) to \(maximumMinutes) minutes"
        }
        return nil
    }

    public static func startOfWeek(
        containing date: Date,
        weekStart: ListeningCalendarWeekStart,
        calendar: Calendar = .current
    ) -> Date {
        let day = calendar.startOfDay(for: date)
        let weekday = calendar.component(.weekday, from: day)
        let offset = ((weekday - weekStart.calendarWeekday) % 7 + 7) % 7
        return calendar.date(byAdding: .day, value: -offset, to: day) ?? day
    }

    public static func dayKeys(
        ofWeekStarting start: Date,
        calendar: Calendar = .current
    ) -> [String] {
        (0..<7).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: start).map { ListeningStatisticsLog.dayKey(for: $0, calendar: calendar) }
        }
    }

    public static func week(
        startingAt start: Date,
        isCurrentWeek: Bool,
        targetMinutes: Int,
        in statistics: ListeningStatistics,
        calendar: Calendar = .current
    ) -> WeeklyListeningTargetWeek {
        let keys = dayKeys(ofWeekStarting: start, calendar: calendar)
        let keySet = Set(keys)
        let records = statistics.days.filter { keySet.contains($0.day) }
        let listened = records.reduce(0.0) { $0 + max($1.listenedSeconds.isFinite ? $1.listenedSeconds : 0, 0) }
        let completed = records.reduce(0) { $0 + max($1.completedCount, 0) }
        let active = records.filter { $0.listenedSeconds > 0 }.count
        return WeeklyListeningTargetWeek(
            startDayKey: keys.first ?? ListeningStatisticsLog.dayKey(for: start, calendar: calendar),
            endDayKey: keys.last ?? ListeningStatisticsLog.dayKey(for: start, calendar: calendar),
            listenedSeconds: listened,
            completedCount: completed,
            activeDayCount: active,
            isCurrentWeek: isCurrentWeek,
            targetMinutes: normalized(targetMinutes)
        )
    }

    public static func currentWeek(
        on date: Date,
        weekStart: ListeningCalendarWeekStart,
        targetMinutes: Int,
        in statistics: ListeningStatistics,
        calendar: Calendar = .current
    ) -> WeeklyListeningTargetWeek {
        week(
            startingAt: startOfWeek(containing: date, weekStart: weekStart, calendar: calendar),
            isCurrentWeek: true,
            targetMinutes: targetMinutes,
            in: statistics,
            calendar: calendar
        )
    }

    public static func recentWeeks(
        count: Int = historyWeekCount,
        endingOn date: Date,
        weekStart: ListeningCalendarWeekStart,
        targetMinutes: Int,
        in statistics: ListeningStatistics,
        calendar: Calendar = .current
    ) -> [WeeklyListeningTargetWeek] {
        guard count > 0 else { return [] }
        let currentStart = startOfWeek(containing: date, weekStart: weekStart, calendar: calendar)
        return (0..<count).compactMap { offset -> WeeklyListeningTargetWeek? in
            guard let start = calendar.date(byAdding: .day, value: -7 * offset, to: currentStart) else { return nil }
            return week(
                startingAt: start,
                isCurrentWeek: offset == 0,
                targetMinutes: targetMinutes,
                in: statistics,
                calendar: calendar
            )
        }
    }

    public static func progressFraction(listenedSeconds: TimeInterval, targetMinutes: Int) -> Double {
        let target = targetSeconds(minutes: targetMinutes)
        guard target > 0, listenedSeconds.isFinite else { return 0 }
        return min(max(listenedSeconds, 0) / target, 1)
    }

    public static func isReached(listenedSeconds: TimeInterval, targetMinutes: Int) -> Bool {
        let target = targetSeconds(minutes: targetMinutes)
        guard target > 0, listenedSeconds.isFinite else { return false }
        return listenedSeconds >= target
    }

    public static func remainingSeconds(listenedSeconds: TimeInterval, targetMinutes: Int) -> TimeInterval {
        let target = targetSeconds(minutes: targetMinutes)
        guard target > 0 else { return 0 }
        let listened = listenedSeconds.isFinite ? max(listenedSeconds, 0) : 0
        return max(target - listened, 0)
    }

    public static func daysLeftInWeek(
        on date: Date,
        weekStart: ListeningCalendarWeekStart,
        calendar: Calendar = .current
    ) -> Int {
        let start = startOfWeek(containing: date, weekStart: weekStart, calendar: calendar)
        let today = calendar.startOfDay(for: date)
        let elapsed = calendar.dateComponents([.day], from: start, to: today).day ?? 0
        return max(7 - elapsed, 1)
    }

    public static func percentText(listenedSeconds: TimeInterval, targetMinutes: Int) -> String {
        let fraction = progressFraction(listenedSeconds: listenedSeconds, targetMinutes: targetMinutes)
        let percent = isReached(listenedSeconds: listenedSeconds, targetMinutes: targetMinutes) ? 100 : min(Int(fraction * 100), 99)
        return "\(percent)%"
    }

    public static func targetText(minutes: Int) -> String {
        let target = normalized(minutes)
        guard target != off else { return "No weekly target" }
        return "Weekly target \(ListeningStatisticsFormatting.durationText(targetSeconds(minutes: target)))"
    }

    public static func presetLabel(_ minutes: Int) -> String {
        let target = normalized(minutes)
        return target == off ? "Off" : ListeningStatisticsFormatting.durationText(targetSeconds(minutes: target))
    }

    public static func statusText(
        week: WeeklyListeningTargetWeek,
        targetMinutes: Int,
        daysLeft: Int
    ) -> String? {
        let target = normalized(targetMinutes)
        guard target != off else { return nil }
        let listened = ListeningStatisticsFormatting.durationText(week.listenedSeconds)
        let targetDuration = ListeningStatisticsFormatting.durationText(targetSeconds(minutes: target))
        if isReached(listenedSeconds: week.listenedSeconds, targetMinutes: target) {
            return "Weekly target reached, \(listened) of \(targetDuration)"
        }
        let remaining = remainingSeconds(listenedSeconds: week.listenedSeconds, targetMinutes: target)
        let remainingText = remaining < 60 ? "less than 1 min" : ListeningStatisticsFormatting.durationText(remaining)
        let dayText = daysLeft == 1 ? "1 day" : "\(daysLeft) days"
        return "\(listened) of \(targetDuration) this week, \(remainingText) to go with \(dayText) left"
    }

    public static func weeksMet(in weeks: [WeeklyListeningTargetWeek], targetMinutes: Int) -> Int {
        guard isEnabled(targetMinutes) else { return 0 }
        return weeks.filter { isReached(listenedSeconds: $0.listenedSeconds, targetMinutes: targetMinutes) }.count
    }

    public static func currentWeekStreak(in weeks: [WeeklyListeningTargetWeek], targetMinutes: Int) -> Int {
        guard isEnabled(targetMinutes), let first = weeks.first else { return 0 }
        var index = 0
        if !isReached(listenedSeconds: first.listenedSeconds, targetMinutes: targetMinutes) {
            index = 1
        }
        var streak = 0
        while index < weeks.count, isReached(listenedSeconds: weeks[index].listenedSeconds, targetMinutes: targetMinutes) {
            streak += 1
            index += 1
        }
        return streak
    }

    public static func historySummaryText(weeksMet: Int, weekCount: Int, streak: Int) -> String {
        let met = "Target met in \(weeksMet) of the last \(weekCount) weeks"
        guard streak > 0 else { return met }
        let streakText = streak == 1 ? "1 week" : "\(streak) weeks"
        return "\(met), streak \(streakText)"
    }

    public static func weekRangeText(_ week: WeeklyListeningTargetWeek, calendar: Calendar = .current) -> String {
        guard let start = ListeningStatisticsLog.date(forDayKey: week.startDayKey, calendar: calendar),
              let end = ListeningStatisticsLog.date(forDayKey: week.endDayKey, calendar: calendar) else {
            return "\(week.startDayKey) to \(week.endDayKey)"
        }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "MMM d"
        return "\(formatter.string(from: start)) to \(formatter.string(from: end))"
    }

    public static func weekDetailText(_ week: WeeklyListeningTargetWeek) -> String {
        let listened = ListeningStatisticsFormatting.durationText(week.listenedSeconds)
        let finished = ListeningStatisticsFormatting.completedText(week.completedCount)
        let days = week.activeDayCount == 1 ? "1 day" : "\(week.activeDayCount) days"
        return "\(listened), \(finished) finished, listened on \(days)"
    }
}
