import Foundation

public enum WeeklyReviewError: Error, Equatable, LocalizedError {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        }
    }
}

public struct ReviewWeek: Codable, Hashable, Comparable, Identifiable, Sendable {
    public let start: PodcastActionDay
    public var id: String { start.text }

    public init(_ date: Date, calendar: Calendar = .current) {
        let c = PodcastActionDay.gregorian(calendar)
        let day = PodcastActionDay(date, calendar: c)
        let weekday = c.component(.weekday, from: day.date(calendar: c))
        start = day.adding(days: -((weekday + 5) % 7), calendar: c)
    }

    public var end: PodcastActionDay {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return start.adding(days: 6, calendar: c)
    }

    public var title: String { "\(start.text) to \(end.text)" }

    public func offset(by weeks: Int) -> ReviewWeek {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return ReviewWeek(start.adding(days: weeks * 7, calendar: c).date(calendar: c), calendar: c)
    }

    public func contains(_ day: PodcastActionDay) -> Bool {
        day >= start && day <= end
    }

    public var isValid: Bool {
        guard start.isValid, end.isValid else { return false }
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return c.component(.weekday, from: start.date(calendar: c)) == 2
    }

    public static func < (lhs: ReviewWeek, rhs: ReviewWeek) -> Bool {
        lhs.start < rhs.start
    }
}

public enum WeeklyReviewOutcome: String, Codable, CaseIterable, Identifiable, Sendable {
    case applied = "Applied Successfully"
    case partial = "Partially Applied"
    case blocked = "Blocked"
    case abandoned = "No Longer Relevant"

    public var id: String { rawValue }
}

public struct WeeklyReviewEntry: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var title: String
    public var source: PodcastGlossarySource
    public var priority: PodcastActionPriority
    public var due: PodcastActionDay?
    public var completedAt: Date?
    public var completionNote: String

    public init(_ item: PodcastActionItem, completed: Bool) {
        id = item.id
        title = item.title
        source = item.source
        priority = item.priority
        due = item.due
        completedAt = completed ? item.completedAt : nil
        completionNote = completed ? item.completionNote : ""
    }
}

public struct WeeklyReviewSnapshot: Codable, Equatable, Sendable {
    public var completed: [WeeklyReviewEntry] = []
    public var carriedOver: [WeeklyReviewEntry] = []

    public init() {}

    public var total: Int { completed.count + carriedOver.count }

    public var completionRate: Double {
        total == 0 ? 0 : Double(completed.count) / Double(total)
    }

    public static func make(week: ReviewWeek, actions: [PodcastActionItem], calendar: Calendar = .current) -> WeeklyReviewSnapshot {
        var result = WeeklyReviewSnapshot()
        for item in actions {
            let created = PodcastActionDay(item.createdAt, calendar: calendar)
            if item.status == .completed, let completedAt = item.completedAt {
                let finished = PodcastActionDay(completedAt, calendar: calendar)
                if week.contains(finished) {
                    result.completed.append(WeeklyReviewEntry(item, completed: true))
                } else if created <= week.end && finished > week.end {
                    result.carriedOver.append(WeeklyReviewEntry(item, completed: false))
                }
            } else if created <= week.end {
                if item.status.isOpen {
                    result.carriedOver.append(WeeklyReviewEntry(item, completed: false))
                } else if item.status == .dismissed,
                          PodcastActionDay(item.updatedAt, calendar: calendar) > week.end {
                    result.carriedOver.append(WeeklyReviewEntry(item, completed: false))
                }
            }
        }
        result.completed.sort { a, b in
            let first = a.completedAt ?? .distantPast
            let second = b.completedAt ?? .distantPast
            return first == second ? a.id.uuidString < b.id.uuidString : first < second
        }
        result.carriedOver.sort { a, b in
            if a.priority != b.priority { return a.priority.rank < b.priority.rank }
            if a.due != b.due {
                guard let first = a.due else { return false }
                guard let second = b.due else { return true }
                return first < second
            }
            return a.id.uuidString < b.id.uuidString
        }
        return result
    }
}

public struct WeeklyEpisodeReflection: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID { source.trackID }
    public var source: PodcastGlossarySource
    public var outcome: WeeklyReviewOutcome
    public var impact: Int
    public var reflection: String
    public var nextStep: String
    public var updatedAt: Date
    public var followUpActionID: UUID?

    public init(source: PodcastGlossarySource, updatedAt: Date) {
        self.source = source
        outcome = .applied
        impact = 3
        reflection = ""
        nextStep = ""
        self.updatedAt = updatedAt
        followUpActionID = nil
    }

    public func validate() throws {
        try source.validate()
        guard (1...5).contains(impact) else {
            throw WeeklyReviewError.invalid("Choose an impact rating from 1 to 5")
        }
        guard !PodcastGlossaryText.clean(reflection).isEmpty, reflection.count <= 5_000 else {
            throw WeeklyReviewError.invalid("Write an episode reflection of 1 to 5,000 characters")
        }
        guard nextStep.count <= 300 else {
            throw WeeklyReviewError.invalid("Keep the next step within 300 characters")
        }
        guard updatedAt.timeIntervalSince1970.isFinite else {
            throw WeeklyReviewError.invalid("The reflection contains an invalid date")
        }
    }
}

public struct WeeklyActionReview: Codable, Equatable, Sendable, Identifiable {
    public let week: ReviewWeek
    public var id: String { week.id }
    public var wins = ""
    public var challenges = ""
    public var nextFocus = ""
    public var goal = 3
    public var reflections: [WeeklyEpisodeReflection] = []
    public var plannedCarryOver: [UUID] = []
    public var finalizedAt: Date?
    public var snapshot: WeeklyReviewSnapshot?

    public init(week: ReviewWeek) {
        self.week = week
    }

    public var isFinalized: Bool { finalizedAt != nil }

    public var averageImpact: Double? {
        guard !reflections.isEmpty else { return nil }
        return Double(reflections.reduce(0) { $0 + $1.impact }) / Double(reflections.count)
    }

    public func validate() throws {
        guard week.isValid else {
            throw WeeklyReviewError.invalid("The review week is invalid")
        }
        guard (1...100).contains(goal) else {
            throw WeeklyReviewError.invalid("Choose a weekly goal from 1 to 100 actions")
        }
        guard [wins, challenges, nextFocus].allSatisfy({ $0.count <= 5_000 }) else {
            throw WeeklyReviewError.invalid("Keep each weekly note within 5,000 characters")
        }
        guard reflections.count <= 1_000,
              Set(reflections.map(\.id)).count == reflections.count,
              plannedCarryOver.count <= 10_000,
              Set(plannedCarryOver).count == plannedCarryOver.count else {
            throw WeeklyReviewError.invalid("The weekly review contains duplicate or too many entries")
        }
        for reflection in reflections { try reflection.validate() }
        guard (finalizedAt == nil) == (snapshot == nil) else {
            throw WeeklyReviewError.invalid("The finalized review does not match its saved snapshot")
        }
        if let finalizedAt, !finalizedAt.timeIntervalSince1970.isFinite {
            throw WeeklyReviewError.invalid("The review contains an invalid completion date")
        }
        if let snapshot {
            let entries = snapshot.completed + snapshot.carriedOver
            guard entries.count <= 10_000, Set(entries.map(\.id)).count == entries.count else {
                throw WeeklyReviewError.invalid("The saved weekly snapshot is invalid")
            }
            for entry in entries {
                try entry.source.validate()
                if let date = entry.completedAt, !date.timeIntervalSince1970.isFinite {
                    throw WeeklyReviewError.invalid("The saved snapshot contains an invalid date")
                }
            }
        }
    }
}

public struct WeeklyReviewEpisode: Identifiable, Equatable, Sendable {
    public let id: UUID
    public var source: PodcastGlossarySource
    public var completed: [WeeklyReviewEntry]
    public var carriedOver: [WeeklyReviewEntry]
    public var reflection: WeeklyEpisodeReflection?
}

public struct WeeklyReviewTrend: Identifiable, Equatable, Sendable {
    public var id: String { week.id }
    public let week: ReviewWeek
    public let completed: Int
    public let carriedOver: Int
    public let goal: Int
    public let averageImpact: Double?
    public let finalized: Bool

    public var metGoal: Bool { completed >= goal }
}

public struct WeeklyReviewState: StudyPersistedState {
    public var reviews: [WeeklyActionReview] = []

    public init() {}

    public func validate() throws {
        guard reviews.count <= 5_000, Set(reviews.map(\.week)).count == reviews.count else {
            throw WeeklyReviewError.invalid("The saved weekly reviews are invalid or contain too many weeks")
        }
        for review in reviews { try review.validate() }
    }

    public func review(for week: ReviewWeek) -> WeeklyActionReview {
        reviews.first(where: { $0.week == week }) ?? WeeklyActionReview(week: week)
    }

    public mutating func put(_ review: WeeklyActionReview) throws {
        try review.validate()
        if let index = reviews.firstIndex(where: { $0.week == review.week }) {
            reviews[index] = review
        } else {
            reviews.append(review)
        }
        reviews.sort { $0.week > $1.week }
    }

    public func snapshot(for week: ReviewWeek, actions: [PodcastActionItem], calendar: Calendar = .current) -> WeeklyReviewSnapshot {
        review(for: week).snapshot ?? WeeklyReviewSnapshot.make(week: week, actions: actions, calendar: calendar)
    }

    public func episodes(for week: ReviewWeek, actions: [PodcastActionItem], calendar: Calendar = .current) -> [WeeklyReviewEpisode] {
        let data = snapshot(for: week, actions: actions, calendar: calendar)
        var result: [WeeklyReviewEpisode] = []
        var indices: [UUID: Int] = [:]

        func index(for source: PodcastGlossarySource) -> Int {
            if let existing = indices[source.trackID] { return existing }
            let next = result.count
            indices[source.trackID] = next
            result.append(WeeklyReviewEpisode(id: source.trackID, source: source, completed: [], carriedOver: [], reflection: nil))
            return next
        }

        for entry in data.completed {
            let i = index(for: entry.source)
            result[i].completed.append(entry)
        }
        for entry in data.carriedOver {
            let i = index(for: entry.source)
            result[i].carriedOver.append(entry)
        }
        for reflection in review(for: week).reflections {
            let i = index(for: reflection.source)
            result[i].reflection = reflection
            result[i].source = reflection.source
        }
        return result.sorted {
            let order = $0.source.episodeTitle.localizedCaseInsensitiveCompare($1.source.episodeTitle)
            return order == .orderedSame ? $0.id.uuidString < $1.id.uuidString : order == .orderedAscending
        }
    }

    public func trend(endingAt week: ReviewWeek, count: Int = 8, actions: [PodcastActionItem], calendar: Calendar = .current) -> [WeeklyReviewTrend] {
        guard count > 0 else { return [] }
        return (0..<count).reversed().map { offset in
            let current = week.offset(by: -offset)
            let data = snapshot(for: current, actions: actions, calendar: calendar)
            let saved = review(for: current)
            return WeeklyReviewTrend(
                week: current,
                completed: data.completed.count,
                carriedOver: data.carriedOver.count,
                goal: saved.goal,
                averageImpact: saved.averageImpact,
                finalized: saved.isFinalized
            )
        }
    }

    public func completionStreak(through week: ReviewWeek, current: ReviewWeek, actions: [PodcastActionItem], calendar: Calendar = .current) -> Int {
        var counts: [ReviewWeek: Int] = [:]
        for item in actions where item.status == .completed {
            if let date = item.completedAt {
                counts[ReviewWeek(date, calendar: calendar), default: 0] += 1
            }
        }
        var byWeek: [ReviewWeek: WeeklyActionReview] = [:]
        for review in reviews { byWeek[review.week] = review }

        func completed(_ value: ReviewWeek) -> Int {
            byWeek[value]?.snapshot?.completed.count ?? counts[value, default: 0]
        }

        var cursor = week
        if cursor == current && completed(cursor) == 0 {
            cursor = cursor.offset(by: -1)
        }
        var streak = 0
        while cursor.isValid && completed(cursor) > 0 {
            streak += 1
            cursor = cursor.offset(by: -1)
        }
        return streak
    }

    public func reviewStreak(through week: ReviewWeek, current: ReviewWeek) -> Int {
        let finalized = Set(reviews.filter(\.isFinalized).map(\.week))
        var cursor = week
        if cursor == current && !finalized.contains(cursor) {
            cursor = cursor.offset(by: -1)
        }
        var streak = 0
        while cursor.isValid && finalized.contains(cursor) {
            streak += 1
            cursor = cursor.offset(by: -1)
        }
        return streak
    }

    public func longestCompletionStreak(actions: [PodcastActionItem], calendar: Calendar = .current) -> Int {
        var counts: [ReviewWeek: Int] = [:]
        for item in actions where item.status == .completed {
            if let date = item.completedAt {
                counts[ReviewWeek(date, calendar: calendar), default: 0] += 1
            }
        }
        for review in reviews {
            if let snapshot = review.snapshot {
                counts[review.week] = snapshot.completed.count
            }
        }
        let weeks = counts.filter { $0.value > 0 }.map(\.key).sorted()
        var longest = 0
        var running = 0
        var previous: ReviewWeek?
        for week in weeks {
            if let previous, previous.offset(by: 1) == week {
                running += 1
            } else {
                running = 1
            }
            longest = max(longest, running)
            previous = week
        }
        return longest
    }

    public func markdown(for week: ReviewWeek, actions: [PodcastActionItem], calendar: Calendar = .current) -> String {
        func single(_ value: String) -> String {
            PodcastGlossaryText.markdown(value.components(separatedBy: .newlines).joined(separator: " "))
        }
        let saved = review(for: week)
        let data = snapshot(for: week, actions: actions, calendar: calendar)
        var lines = [
            "# Weekly Action Review: \(week.title)",
            "",
            "Status: \(saved.isFinalized ? "Finalized" : "Draft")",
            "",
            "- Completed: \(data.completed.count) (goal: \(saved.goal))",
            "- Carried over: \(data.carriedOver.count)",
            "- Completion rate: \(Int((data.completionRate * 100).rounded()))%"
        ]
        if let average = saved.averageImpact {
            lines.append("- Average impact: \(String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), average))/5")
        }
        lines.append("")
        for (title, value) in [("Wins", saved.wins), ("Challenges", saved.challenges), ("Focus for Next Week", saved.nextFocus)] where !value.isEmpty {
            lines.append("## \(title)")
            lines.append("")
            lines.append(single(value))
            lines.append("")
        }
        let groups = episodes(for: week, actions: actions, calendar: calendar)
        if groups.isEmpty {
            lines.append("No actions or reflections for this week.")
            lines.append("")
        }
        for group in groups {
            lines.append("## \(single(group.source.episodeTitle))")
            lines.append("")
            for entry in group.completed + group.carriedOver {
                let check = entry.completedAt == nil ? " " : "x"
                lines.append("- [\(check)] **\(single(entry.title))** at \(PodcastGlossaryText.timestamp(entry.source.timestamp))")
                if !entry.completionNote.isEmpty {
                    lines.append("  - Result: \(single(entry.completionNote))")
                }
                if entry.completedAt == nil {
                    var detail = "Carried over; priority: \(entry.priority.rawValue)"
                    if let due = entry.due { detail += "; due: \(due.text)" }
                    if saved.plannedCarryOver.contains(entry.id) { detail += "; planned for next week" }
                    lines.append("  - \(detail)")
                }
            }
            if let reflection = group.reflection {
                lines.append("")
                lines.append("Outcome: \(reflection.outcome.rawValue)")
                lines.append("")
                lines.append("Impact: \(reflection.impact)/5")
                lines.append("")
                lines.append("Reflection (\(PodcastGlossaryText.timestamp(reflection.source.timestamp))): \(single(reflection.reflection))")
                if !reflection.nextStep.isEmpty {
                    lines.append("")
                    lines.append("Next step: \(single(reflection.nextStep))")
                }
            }
            lines.append("")
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

extension PodcastActionState {
    public mutating func scheduleCarryOver(_ ids: Set<UUID>, from week: ReviewWeek, now: Date, calendar: Calendar = .current) throws {
        guard !ids.isEmpty else {
            throw WeeklyReviewError.invalid("Select at least one carried-over action")
        }
        let today = PodcastActionDay(now, calendar: calendar)
        let due = max(week.offset(by: 1).start, today)
        guard due.isValid else {
            throw WeeklyReviewError.invalid("Choose a valid due date")
        }
        for id in ids {
            let i = try index(of: id)
            guard items[i].status.isOpen else {
                throw WeeklyReviewError.invalid("Only actions that are still open can be carried forward")
            }
        }
        for i in items.indices where ids.contains(items[i].id) {
            items[i].due = due
            items[i].repeatAnchor = items[i].repeats == .monthly ? due.day : nil
            items[i].updatedAt = now
        }
    }
}
