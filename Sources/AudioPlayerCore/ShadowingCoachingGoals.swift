import Foundation

public enum ShadowingCoachingGoalPeriod: String, Codable, CaseIterable, Identifiable, Sendable {
    case weekly
    case monthly

    public var id: String { rawValue }
    public var title: String { self == .weekly ? "Weekly" : "Monthly" }
    public var maximumDays: Int { self == .weekly ? 7 : 31 }
    public var component: Calendar.Component { self == .weekly ? .weekOfYear : .month }
}

public struct ShadowingCoachingGoal: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var period: ShadowingCoachingGoalPeriod
    public var focus: ShadowingCoachingFocus?
    public var targetAttempts: Int
    public var targetSuccesses: Int
    public var targetDays: Int
    public var dailyMinimum: Int
    public var restWeekdays: [Int]
    public var paused: Bool

    public init(
        id: UUID = UUID(),
        name: String = "Weekly coaching",
        period: ShadowingCoachingGoalPeriod = .weekly,
        focus: ShadowingCoachingFocus? = nil,
        targetAttempts: Int = 20,
        targetSuccesses: Int = 10,
        targetDays: Int = 3,
        dailyMinimum: Int = 1,
        restWeekdays: [Int] = [],
        paused: Bool = false
    ) {
        self.id = id
        self.name = name
        self.period = period
        self.focus = focus
        self.targetAttempts = targetAttempts
        self.targetSuccesses = targetSuccesses
        self.targetDays = targetDays
        self.dailyMinimum = dailyMinimum
        self.restWeekdays = restWeekdays
        self.paused = paused
    }

    public func validate() throws {
        guard !name.isEmpty, name == SpeakerToolText.clean(name), name.count <= 80 else {
            throw SpeakerMapError.invalid("Enter a coaching goal name of 1 to 80 characters")
        }
        guard (1...2000).contains(targetAttempts) else {
            throw SpeakerMapError.invalid("Choose between 1 and 2,000 practice attempts for a coaching goal")
        }
        guard (0...targetAttempts).contains(targetSuccesses) else {
            throw SpeakerMapError.invalid("Successful attempts cannot exceed the target number of practice attempts")
        }
        guard (1...period.maximumDays).contains(targetDays) else {
            throw SpeakerMapError.invalid("Choose between 1 and \(period.maximumDays) practice days for this goal")
        }
        guard (1...100).contains(dailyMinimum) else {
            throw SpeakerMapError.invalid("Choose between 1 and 100 attempts for a practice day")
        }
        guard Set(restWeekdays).count == restWeekdays.count,
              restWeekdays.allSatisfy({ (1...7).contains($0) }),
              restWeekdays.count < 7 else {
            throw SpeakerMapError.invalid("Choose valid rest days and leave at least one day for practice")
        }
        if period == .weekly && targetDays > 7 - restWeekdays.count {
            throw SpeakerMapError.invalid("The weekly goal needs more practice days than the days left after your rest days")
        }
    }
}

public struct ShadowingSavedCoachingGoalReport: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var goalID: UUID
    public var title: String
    public var periodStart: Date
    public var savedAt: Date
    public var markdown: String
}

public struct ShadowingCoachingGoalState: Codable, Equatable, Sendable {
    public var goals: [ShadowingCoachingGoal] = []
    public var savedReports: [ShadowingSavedCoachingGoalReport] = []

    public init() {}

    public func validate() throws {
        guard goals.count <= 20,
              Set(goals.map { $0.id }).count == goals.count,
              Set(goals.map { SpeakerToolText.key($0.name) }).count == goals.count else {
            throw SpeakerMapError.invalid("Save up to 20 coaching goals with different names")
        }
        for goal in goals { try goal.validate() }
        guard savedReports.count <= 30,
              Set(savedReports.map { $0.id }).count == savedReports.count,
              savedReports.allSatisfy({
                  !$0.markdown.isEmpty && $0.periodStart.timeIntervalSinceReferenceDate.isFinite
                      && $0.savedAt.timeIntervalSinceReferenceDate.isFinite
              }) else {
            throw SpeakerMapError.invalid("Save up to 30 coaching goal reports. Delete an older report before saving another")
        }
    }

    public mutating func save(_ goal: ShadowingCoachingGoal, expected: ShadowingCoachingGoal?) throws {
        var value = goal
        value.name = SpeakerToolText.clean(value.name)
        value.restWeekdays.sort()
        try value.validate()
        var next = self
        if let expected {
            guard expected.id == value.id,
                  let index = next.goals.firstIndex(where: { $0.id == expected.id }),
                  next.goals[index] == expected else {
                throw SpeakerMapError.invalid("This coaching goal changed. Open it again before saving")
            }
            next.goals[index] = value
        } else {
            guard !next.goals.contains(where: { $0.id == value.id }) else {
                throw SpeakerMapError.invalid("This coaching goal already exists")
            }
            next.goals.append(value)
        }
        try next.validate()
        self = next
    }

    public mutating func remove(_ goal: ShadowingCoachingGoal) throws {
        guard let index = goals.firstIndex(where: { $0.id == goal.id }), goals[index] == goal else {
            throw SpeakerMapError.invalid("This coaching goal changed. Review it before deleting")
        }
        goals.remove(at: index)
    }

    public mutating func saveReport(_ report: ShadowingCoachingGoalReport, calendar: Calendar, at date: Date) throws {
        guard date.timeIntervalSinceReferenceDate.isFinite else {
            throw SpeakerMapError.invalid("The coaching report date is invalid")
        }
        guard goals.contains(report.goal) else {
            throw SpeakerMapError.invalid("This coaching goal changed. Review the current report before saving")
        }
        var next = self
        let existing = next.savedReports.firstIndex {
            $0.goalID == report.goal.id && $0.periodStart == report.start
        }
        let saved = ShadowingSavedCoachingGoalReport(
            id: existing.map { next.savedReports[$0].id } ?? UUID(),
            goalID: report.goal.id,
            title: report.goal.name,
            periodStart: report.start,
            savedAt: date,
            markdown: report.markdown(calendar: calendar)
        )
        if let existing {
            next.savedReports[existing] = saved
        } else {
            next.savedReports.insert(saved, at: 0)
        }
        try next.validate()
        self = next
    }
}

public struct ShadowingCoachingGoalDay: Identifiable, Equatable, Sendable {
    public var id: Date { date }
    public var date: Date
    public var score = ShadowingCoachingScore()
    public var rest = false
    public var future = false
    public var qualified = false
}

public struct ShadowingCoachingGoalReport: Equatable, Sendable {
    public var goal: ShadowingCoachingGoal
    public var start: Date
    public var end: Date
    public var days: [ShadowingCoachingGoalDay]
    public var score = ShadowingCoachingScore()
    public var previousScore = ShadowingCoachingScore()
    public var currentStreak = 0
    public var longestStreak = 0
    public var remainingDays = 0
    public var unknownFocusAttempts = 0

    public var practiceDays: Int { days.filter { $0.qualified }.count }
    public var remainingAttempts: Int { max(0, goal.targetAttempts - score.attempts) }
    public var remainingSuccesses: Int { max(0, goal.targetSuccesses - score.successes) }
    public var remainingPracticeDays: Int { max(0, goal.targetDays - practiceDays) }

    public var isComplete: Bool {
        remainingAttempts == 0 && remainingSuccesses == 0 && remainingPracticeDays == 0
    }

    public var progress: Double {
        let attempts = min(1, Double(score.attempts) / Double(max(1, goal.targetAttempts)))
        let successes = goal.targetSuccesses == 0
            ? 1
            : min(1, Double(score.successes) / Double(goal.targetSuccesses))
        let practice = min(1, Double(practiceDays) / Double(max(1, goal.targetDays)))
        return (attempts + successes + practice) / 3
    }

    public var suggestedDailyAttempts: Int {
        guard remainingAttempts > 0, remainingDays > 0 else { return 0 }
        return (remainingAttempts + remainingDays - 1) / remainingDays
    }

    public static func dayText(_ date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    public func periodText(calendar: Calendar) -> String {
        let last = calendar.date(byAdding: .day, value: -1, to: end) ?? end
        return Self.dayText(start, calendar: calendar) + " to " + Self.dayText(last, calendar: calendar)
    }

    public func markdown(calendar: Calendar) -> String {
        var lines = [
            "# Coaching Goal: " + SpeakerToolText.clean(goal.name),
            "",
            "- Period: \(goal.period.title), \(periodText(calendar: calendar))",
            "- Focus: \(goal.focus?.title ?? "All coaching focuses")",
            "- Status: \(isComplete ? "Completed" : (goal.paused ? "Paused" : "In progress"))",
            "- Practice attempts: \(score.attempts) of \(goal.targetAttempts)",
            "- Successful attempts: \(score.successes) of \(goal.targetSuccesses)",
            "- Practice days: \(practiceDays) of \(goal.targetDays)",
            "- Success rate: \(score.description)",
            "- Previous period: \(previousScore.description)",
            "- Current streak: \(currentStreak) days",
            "- Longest streak: \(longestStreak) days",
            ""
        ]
        if unknownFocusAttempts > 0 {
            lines.append("Coached attempts whose focus is no longer available: \(unknownFocusAttempts)")
            lines.append("")
        }
        lines.append("| Day | Attempts | Successful | Status |")
        lines.append("| --- | --- | --- | --- |")
        for day in days {
            let status: String
            if day.future {
                status = "Upcoming"
            } else if day.qualified {
                status = "Practiced"
            } else if day.rest {
                status = "Rest day"
            } else {
                status = "Below daily minimum"
            }
            lines.append("| \(Self.dayText(day.date, calendar: calendar)) | \(day.score.attempts) | \(day.score.successes) | \(status) |")
        }
        lines.append("")
        lines.append("Success means a Good or Easy rating. This report uses retained coaching practice.")
        return lines.joined(separator: "\n") + "\n"
    }
}

public enum ShadowingCoachingGoalAnalyzer {
    private struct Match {
        var coached: Bool
        var focus: ShadowingCoachingFocus?
    }

    private static func match(_ record: ShadowingReviewRecord, card: ShadowingCard?) -> Match {
        var versions: [(note: ShadowingCoachingNote, revision: ShadowingCoachingRevision?)] = []
        if let card {
            versions = (card.coachingRevisions ?? []).map { (note: $0.note, revision: Optional($0)) }
            if let note = card.coachingNote {
                versions.append((note: note, revision: nil))
            }
        }
        if let context = record.coachingContext {
            guard context.hasNote else { return Match(coached: false, focus: nil) }
            let found = versions.reversed().first { context.follows($0.note, basis: .latestEdit) }
            if let found {
                let same = record.turn.map { $0 == found.note.turn } ?? (record.text == found.note.turn.text)
                return Match(coached: same, focus: same ? found.note.focus : nil)
            }
            return Match(coached: true, focus: nil)
        }
        for version in versions.reversed() {
            guard record.date > version.note.updatedAt else { continue }
            if let revision = version.revision, record.date > revision.endedAt {
                return Match(coached: false, focus: nil)
            }
            let same = record.turn.map { $0 == version.note.turn } ?? (record.text == version.note.turn.text)
            return Match(coached: same, focus: same ? version.note.focus : nil)
        }
        return Match(coached: false, focus: nil)
    }

    public static func report(
        goal: ShadowingCoachingGoal,
        state: SpeakerShadowingState,
        at date: Date,
        calendar: Calendar,
        periodsAgo: Int = 0
    ) throws -> ShadowingCoachingGoalReport {
        try goal.validate()
        guard date.timeIntervalSinceReferenceDate.isFinite, (0...24).contains(periodsAgo) else {
            throw SpeakerMapError.invalid("Choose a valid date and a coaching period within the last 24 periods")
        }
        guard let current = calendar.dateInterval(of: goal.period.component, for: date),
              let shifted = calendar.date(byAdding: goal.period.component, value: -periodsAgo, to: current.start),
              let interval = calendar.dateInterval(of: goal.period.component, for: shifted),
              let previousShifted = calendar.date(byAdding: goal.period.component, value: -1, to: interval.start),
              let previous = calendar.dateInterval(of: goal.period.component, for: previousShifted) else {
            throw SpeakerMapError.invalid("Could not calculate the coaching goal period")
        }

        let today = calendar.startOfDay(for: date)
        var days: [ShadowingCoachingGoalDay] = []
        var cursor = interval.start
        while cursor < interval.end {
            guard days.count < 32,
                  let next = calendar.date(byAdding: .day, value: 1, to: cursor), next > cursor else {
                throw SpeakerMapError.invalid("Could not calculate the days in this coaching period")
            }
            days.append(ShadowingCoachingGoalDay(
                date: cursor,
                rest: goal.restWeekdays.contains(calendar.component(.weekday, from: cursor)),
                future: cursor > today
            ))
            cursor = next
        }

        var cards: [ShadowingReviewKey: ShadowingCard] = [:]
        for deck in state.decks {
            for card in deck.cards {
                cards[ShadowingReviewKey(deckID: deck.id, cardID: card.id)] = card
            }
        }
        let cutoff = periodsAgo == 0 ? date : interval.end
        var daily: [Date: ShadowingCoachingScore] = [:]
        var report = ShadowingCoachingGoalReport(goal: goal, start: interval.start, end: interval.end, days: days)
        let records = state.review.history.enumerated().filter { item in
            periodsAgo == 0 ? item.element.date <= cutoff : item.element.date < cutoff
        }.sorted { lhs, rhs in
            if lhs.element.date != rhs.element.date { return lhs.element.date < rhs.element.date }
            return lhs.offset < rhs.offset
        }
        for item in records {
            let record = item.element
            let matched = match(record, card: cards[record.key])
            guard matched.coached else { continue }
            if let focus = goal.focus, matched.focus != focus {
                if matched.focus == nil && record.date >= interval.start && record.date < interval.end {
                    report.unknownFocusAttempts += 1
                }
                continue
            }
            daily[calendar.startOfDay(for: record.date), default: ShadowingCoachingScore()].add(record.rating)
            if record.date >= interval.start && record.date < interval.end {
                report.score.add(record.rating)
            } else if record.date >= previous.start && record.date < previous.end {
                report.previousScore.add(record.rating)
            }
        }

        for index in report.days.indices {
            let day = report.days[index].date
            report.days[index].score = daily[day] ?? ShadowingCoachingScore()
            report.days[index].qualified = report.days[index].score.attempts >= goal.dailyMinimum
        }
        if periodsAgo == 0 {
            report.remainingDays = report.days.filter { day in
                guard day.date >= today else { return false }
                if day.date == today && day.qualified { return true }
                return !day.rest
            }.count
        }

        let lastDay: Date
        if periodsAgo == 0 {
            lastDay = today
        } else {
            lastDay = report.days.last?.date ?? today
        }
        if let firstDay = daily.keys.min() {
            var day = firstDay
            var streak = 0
            var longest = 0
            while day <= lastDay {
                let count = daily[day]?.attempts ?? 0
                if count >= goal.dailyMinimum {
                    streak += 1
                } else if !goal.restWeekdays.contains(calendar.component(.weekday, from: day))
                            && !(periodsAgo == 0 && day == today) {
                    streak = 0
                }
                longest = max(longest, streak)
                guard let next = calendar.date(byAdding: .day, value: 1, to: day), next > day else {
                    throw SpeakerMapError.invalid("Could not calculate the coaching practice streak")
                }
                day = calendar.startOfDay(for: next)
            }
            report.currentStreak = streak
            report.longestStreak = longest
        }
        return report
    }
}
