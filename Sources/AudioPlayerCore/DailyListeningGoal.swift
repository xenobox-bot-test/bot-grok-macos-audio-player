import Foundation

public enum DailyListeningGoal {
    public static let off = 0
    public static let minimumMinutes = 1
    public static let maximumMinutes = 600
    public static let presets = [15, 30, 45, 60, 90, 120]

    public static func normalized(_ minutes: Int?) -> Int {
        guard let minutes, minutes >= minimumMinutes else { return off }
        return min(minutes, maximumMinutes)
    }

    public static func isEnabled(_ minutes: Int) -> Bool {
        normalized(minutes) != off
    }

    public static func goalSeconds(minutes: Int) -> TimeInterval {
        TimeInterval(normalized(minutes) * 60)
    }

    public static func progressFraction(listenedSeconds: TimeInterval, goalMinutes: Int) -> Double {
        let goal = goalSeconds(minutes: goalMinutes)
        guard goal > 0, listenedSeconds.isFinite else { return 0 }
        return min(max(listenedSeconds, 0) / goal, 1)
    }

    public static func isReached(listenedSeconds: TimeInterval, goalMinutes: Int) -> Bool {
        let goal = goalSeconds(minutes: goalMinutes)
        guard goal > 0, listenedSeconds.isFinite else { return false }
        return listenedSeconds >= goal
    }

    public static func remainingSeconds(listenedSeconds: TimeInterval, goalMinutes: Int) -> TimeInterval {
        let goal = goalSeconds(minutes: goalMinutes)
        guard goal > 0 else { return 0 }
        let listened = listenedSeconds.isFinite ? max(listenedSeconds, 0) : 0
        return max(goal - listened, 0)
    }

    public static func percentText(listenedSeconds: TimeInterval, goalMinutes: Int) -> String {
        let fraction = progressFraction(listenedSeconds: listenedSeconds, goalMinutes: goalMinutes)
        let percent = isReached(listenedSeconds: listenedSeconds, goalMinutes: goalMinutes) ? 100 : min(Int(fraction * 100), 99)
        return "\(percent)%"
    }

    public static func goalText(minutes: Int) -> String {
        let goal = normalized(minutes)
        guard goal != off else { return "No daily goal" }
        return "Daily goal \(ListeningStatisticsFormatting.durationText(goalSeconds(minutes: goal)))"
    }

    public static func statusText(listenedSeconds: TimeInterval, goalMinutes: Int) -> String? {
        let goal = normalized(goalMinutes)
        guard goal != off else { return nil }
        let listened = ListeningStatisticsFormatting.durationText(max(listenedSeconds.isFinite ? listenedSeconds : 0, 0))
        let goalDuration = ListeningStatisticsFormatting.durationText(goalSeconds(minutes: goal))
        if isReached(listenedSeconds: listenedSeconds, goalMinutes: goal) {
            return "Daily goal reached, \(listened) of \(goalDuration)"
        }
        let remaining = remainingSeconds(listenedSeconds: listenedSeconds, goalMinutes: goal)
        let remainingText = remaining < 60 ? "less than 1 min" : ListeningStatisticsFormatting.durationText(remaining)
        return "\(listened) of \(goalDuration) today, \(remainingText) to go"
    }

    public static func presetLabel(_ minutes: Int) -> String {
        let goal = normalized(minutes)
        return goal == off ? "Off" : ListeningStatisticsFormatting.durationText(goalSeconds(minutes: goal))
    }

    public static func parseCustomMinutes(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.allSatisfy({ $0.isASCII && $0.isNumber }), let value = Int(trimmed) else { return nil }
        guard value >= minimumMinutes, value <= maximumMinutes else { return nil }
        return value
    }

    public static func metGoal(on date: Date, goalMinutes: Int, in statistics: ListeningStatistics, calendar: Calendar = .current) -> Bool {
        isReached(
            listenedSeconds: ListeningStatisticsLog.listenedSeconds(on: date, in: statistics, calendar: calendar),
            goalMinutes: goalMinutes
        )
    }

    public static func daysMet(
        inLast dayCount: Int,
        goalMinutes: Int,
        endingOn date: Date,
        in statistics: ListeningStatistics,
        calendar: Calendar = .current
    ) -> Int {
        guard isEnabled(goalMinutes), dayCount > 0 else { return 0 }
        return ListeningStatisticsLog.recentDays(count: dayCount, endingOn: date, in: statistics, calendar: calendar)
            .filter { isReached(listenedSeconds: $0.listenedSeconds, goalMinutes: goalMinutes) }
            .count
    }

    public static func currentGoalStreak(
        goalMinutes: Int,
        endingOn date: Date,
        in statistics: ListeningStatistics,
        calendar: Calendar = .current
    ) -> Int {
        guard isEnabled(goalMinutes) else { return 0 }
        var cursor = calendar.startOfDay(for: date)
        if !metGoal(on: cursor, goalMinutes: goalMinutes, in: statistics, calendar: calendar) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: cursor) else { return 0 }
            cursor = yesterday
        }
        var streak = 0
        while metGoal(on: cursor, goalMinutes: goalMinutes, in: statistics, calendar: calendar) {
            streak += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return streak
    }

    public static func weekSummaryText(daysMet: Int, dayCount: Int) -> String {
        "Goal met on \(daysMet) of the last \(dayCount) days"
    }
}
