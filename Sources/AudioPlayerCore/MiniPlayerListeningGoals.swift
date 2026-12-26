import Foundation

public struct MiniPlayerSavingsSample: Equatable, Sendable {
    public var trackID: UUID?
    public var position: TimeInterval
    public var rate: Double
    public var isPlaying: Bool
    public var stopCount: Int

    public init(trackID: UUID?, position: TimeInterval, rate: Double, isPlaying: Bool, stopCount: Int) {
        self.trackID = trackID
        self.position = position
        self.rate = rate
        self.isPlaying = isPlaying
        self.stopCount = stopCount
    }
}

public struct MiniPlayerSessionSavings: Equatable, Sendable {
    public static let empty = MiniPlayerSessionSavings()

    public var listenedSeconds: TimeInterval = 0
    public var speedSavedSeconds: TimeInterval = 0
    public var skippedSeconds: TimeInterval = 0

    public init(listenedSeconds: TimeInterval = 0, speedSavedSeconds: TimeInterval = 0, skippedSeconds: TimeInterval = 0) {
        self.listenedSeconds = listenedSeconds
        self.speedSavedSeconds = speedSavedSeconds
        self.skippedSeconds = skippedSeconds
    }

    public var totalSavedSeconds: TimeInterval {
        speedSavedSeconds + skippedSeconds
    }

    public var isEmpty: Bool {
        listenedSeconds <= 0 && totalSavedSeconds <= 0
    }
}

public struct MiniPlayerSavingsTracker: Equatable, Sendable {
    public private(set) var savings = MiniPlayerSessionSavings.empty
    public private(set) var anchor: MiniPlayerSavingsSample?

    public init() {}

    public static let jumpTolerance: TimeInterval = 1

    public mutating func rebase(to sample: MiniPlayerSavingsSample) {
        anchor = sample
    }

    public mutating func reset() {
        savings = .empty
        anchor = nil
    }

    public mutating func observeTick(elapsed: TimeInterval, before: MiniPlayerSavingsSample, after: MiniPlayerSavingsSample) {
        defer { anchor = after }
        guard elapsed.isFinite, elapsed > 0, before.isPlaying else { return }
        savings.listenedSeconds += elapsed
        let startRate = before.rate.isFinite && before.rate > 0 ? before.rate : 1
        let endRate = after.rate.isFinite && after.rate > 0 ? after.rate : startRate
        let rate = (startRate + endRate) / 2
        savings.speedSavedSeconds += elapsed * max(rate - 1, 0)
        guard let anchor,
              anchor.isPlaying,
              anchor.stopCount == before.stopCount,
              let trackID = before.trackID,
              anchor.trackID == trackID,
              after.trackID == trackID,
              anchor.position.isFinite,
              after.position.isFinite else { return }
        let advanced = after.position - anchor.position
        let expected = elapsed * rate
        let extra = advanced - expected
        if extra > Self.jumpTolerance {
            savings.skippedSeconds += extra
        }
    }
}

public enum MiniPlayerListeningGoals {
    public static let goalLadder = [0, 15, 30, 45, 60, 90, 120]

    public static func steppedGoal(from minutes: Int, up: Bool) -> Int {
        let current = DailyListeningGoal.normalized(minutes)
        if up {
            if let next = goalLadder.first(where: { $0 > current }) { return next }
            return DailyListeningGoal.normalized(current + 15)
        }
        if let previous = goalLadder.last(where: { $0 < current }) { return previous }
        return DailyListeningGoal.off
    }

    public static func canStepGoal(from minutes: Int, up: Bool) -> Bool {
        steppedGoal(from: minutes, up: up) != DailyListeningGoal.normalized(minutes)
    }

    public static func badgeText(listenedSeconds: TimeInterval, goalMinutes: Int) -> String {
        guard DailyListeningGoal.isEnabled(goalMinutes) else { return "Stats" }
        if DailyListeningGoal.isReached(listenedSeconds: listenedSeconds, goalMinutes: goalMinutes) { return "Done" }
        return DailyListeningGoal.percentText(listenedSeconds: listenedSeconds, goalMinutes: goalMinutes)
    }

    public static func todayProgressText(listenedSeconds: TimeInterval, goalMinutes: Int) -> String {
        let listened = ListeningStatisticsFormatting.durationText(safe(listenedSeconds))
        guard DailyListeningGoal.isEnabled(goalMinutes) else { return "\(listened) listened today" }
        let goal = ListeningStatisticsFormatting.durationText(DailyListeningGoal.goalSeconds(minutes: goalMinutes))
        return "\(listened) of \(goal) today"
    }

    public static func goalHeadlineText(listenedSeconds: TimeInterval, goalMinutes: Int) -> String {
        guard DailyListeningGoal.isEnabled(goalMinutes) else { return "No daily goal" }
        if DailyListeningGoal.isReached(listenedSeconds: listenedSeconds, goalMinutes: goalMinutes) { return "Goal reached!" }
        let remaining = DailyListeningGoal.remainingSeconds(listenedSeconds: listenedSeconds, goalMinutes: goalMinutes)
        let remainingText = remaining < 60 ? "less than 1 min" : ListeningStatisticsFormatting.durationText(remaining)
        return "\(DailyListeningGoal.percentText(listenedSeconds: listenedSeconds, goalMinutes: goalMinutes)), \(remainingText) to go"
    }

    public static func streakText(current: Int, longest: Int) -> String {
        "Streak \(ListeningStatisticsFormatting.streakText(current)), longest \(ListeningStatisticsFormatting.streakText(longest))"
    }

    public static func completedText(today: Int, week: Int, total: Int) -> String {
        "Finished \(max(today, 0)) today, \(max(week, 0)) this week, \(max(total, 0)) total"
    }

    public static func weekText(listenedSeconds: TimeInterval, targetMinutes: Int, daysLeft: Int) -> String {
        let listened = ListeningStatisticsFormatting.durationText(safe(listenedSeconds))
        guard WeeklyListeningTarget.isEnabled(targetMinutes) else { return "\(listened) in the last 7 days" }
        let target = ListeningStatisticsFormatting.durationText(WeeklyListeningTarget.targetSeconds(minutes: targetMinutes))
        let left = daysLeft == 1 ? "1 day left" : "\(max(daysLeft, 0)) days left"
        if WeeklyListeningTarget.isReached(listenedSeconds: listenedSeconds, targetMinutes: targetMinutes) {
            return "\(listened) of \(target) this week, weekly target reached"
        }
        return "\(listened) of \(target) this week, \(left)"
    }

    public static func savedText(_ seconds: TimeInterval) -> String {
        let value = safe(seconds)
        return value > 0 ? ListeningStatisticsFormatting.durationText(value) : "0 min"
    }

    public static func sessionSummaryText(_ savings: MiniPlayerSessionSavings) -> String {
        guard !savings.isEmpty else { return "Nothing played in this session yet" }
        return "Session \(ListeningStatisticsFormatting.durationText(savings.listenedSeconds)) listened, \(savedText(savings.totalSavedSeconds)) saved"
    }

    public static func speedSavedDetailText(_ savings: MiniPlayerSessionSavings) -> String {
        "Speed \(savedText(savings.speedSavedSeconds))"
    }

    public static func skippedDetailText(_ savings: MiniPlayerSessionSavings) -> String {
        "Silence and skips \(savedText(savings.skippedSeconds))"
    }

    public static func summaryLines(
        listenedToday: TimeInterval,
        goalMinutes: Int,
        goalStreak: Int,
        currentStreak: Int,
        longestStreak: Int,
        completedToday: Int,
        completedWeek: Int,
        completedTotal: Int,
        weekListened: TimeInterval,
        weekTargetMinutes: Int,
        savings: MiniPlayerSessionSavings
    ) -> [String] {
        var lines = ["Listening Goals and Stats"]
        lines.append(todayProgressText(listenedSeconds: listenedToday, goalMinutes: goalMinutes))
        if DailyListeningGoal.isEnabled(goalMinutes) {
            lines.append(goalHeadlineText(listenedSeconds: listenedToday, goalMinutes: goalMinutes))
            lines.append("Goal streak \(ListeningStatisticsFormatting.streakText(goalStreak))")
        }
        lines.append(streakText(current: currentStreak, longest: longestStreak))
        lines.append(completedText(today: completedToday, week: completedWeek, total: completedTotal))
        if WeeklyListeningTarget.isEnabled(weekTargetMinutes) {
            let week = ListeningStatisticsFormatting.durationText(safe(weekListened))
            let target = ListeningStatisticsFormatting.durationText(WeeklyListeningTarget.targetSeconds(minutes: weekTargetMinutes))
            lines.append("\(week) of \(target) this week")
        } else {
            lines.append("\(ListeningStatisticsFormatting.durationText(safe(weekListened))) in the last 7 days")
        }
        lines.append("Session saved \(savedText(savings.totalSavedSeconds)) (\(speedSavedDetailText(savings)), \(skippedDetailText(savings)))")
        return lines
    }

    public static func signature(
        dayKey: String,
        goalMinutes: Int,
        listenedToday: TimeInterval,
        completedTotal: Int,
        savings: MiniPlayerSessionSavings
    ) -> String {
        [
            dayKey,
            "\(DailyListeningGoal.normalized(goalMinutes))",
            "\(Int(safe(listenedToday)))",
            "\(completedTotal)",
            "\(Int(savings.listenedSeconds))",
            "\(Int(savings.totalSavedSeconds))"
        ].joined(separator: "|")
    }

    private static func safe(_ seconds: TimeInterval) -> TimeInterval {
        seconds.isFinite ? max(seconds, 0) : 0
    }
}

public enum MiniPlayerListeningGoalsText {
    public static let title = "Goals and Stats"
    public static let copyTitle = "Copy Summary"
    public static let resetSessionTitle = "Reset Session"
    public static let stepDownTitle = "−"
    public static let stepUpTitle = "+"
    public static let copied = "Copied today's listening summary"
    public static let copyFailed = "Could not copy the listening summary"
    public static let sessionReset = "Reset this session's listening and time saved"

    public static func goalSet(_ minutes: Int) -> String {
        let goal = DailyListeningGoal.normalized(minutes)
        guard goal != DailyListeningGoal.off else { return "Turned the daily goal off" }
        return "Daily goal set to \(ListeningStatisticsFormatting.durationText(DailyListeningGoal.goalSeconds(minutes: goal)))"
    }
}
