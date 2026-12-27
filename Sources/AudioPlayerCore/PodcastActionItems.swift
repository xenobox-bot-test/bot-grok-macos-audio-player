import Foundation

public enum PodcastActionError: Error, Equatable, LocalizedError {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        }
    }
}

public struct PodcastActionDay: Codable, Hashable, Comparable, Sendable {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    public init(_ date: Date, calendar: Calendar = .current) {
        let components = Self.gregorian(calendar).dateComponents([.year, .month, .day], from: date)
        self.init(year: components.year ?? 2000, month: components.month ?? 1, day: components.day ?? 1)
    }

    public static func gregorian(_ calendar: Calendar = .current) -> Calendar {
        var result = Calendar(identifier: .gregorian)
        result.timeZone = calendar.timeZone
        return result
    }

    public func date(calendar: Calendar = .current) -> Date {
        let components = DateComponents(year: year, month: month, day: day, hour: 12)
        return Self.gregorian(calendar).date(from: components) ?? Date(timeIntervalSince1970: 0)
    }

    public var isValid: Bool {
        guard (1900...9999).contains(year), (1...12).contains(month), (1...31).contains(day) else { return false }
        return PodcastActionDay(date()) == self
    }

    public func adding(days: Int, calendar: Calendar = .current) -> PodcastActionDay {
        let c = Self.gregorian(calendar)
        return PodcastActionDay(c.date(byAdding: .day, value: days, to: date(calendar: c)) ?? date(calendar: c), calendar: c)
    }

    public func adding(months: Int, anchor: Int, calendar: Calendar = .current) -> PodcastActionDay {
        let c = Self.gregorian(calendar)
        let first = PodcastActionDay(year: year, month: month, day: 1).date(calendar: c)
        let target = c.date(byAdding: .month, value: months, to: first) ?? first
        let value = PodcastActionDay(target, calendar: c)
        let length = c.range(of: .day, in: .month, for: target)?.count ?? 28
        return PodcastActionDay(year: value.year, month: value.month, day: min(anchor, length))
    }

    public func days(until other: PodcastActionDay, calendar: Calendar = .current) -> Int {
        let c = Self.gregorian(calendar)
        return c.dateComponents([.day], from: c.startOfDay(for: date(calendar: c)), to: c.startOfDay(for: other.date(calendar: c))).day ?? 0
    }

    public var text: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    public static func < (lhs: PodcastActionDay, rhs: PodcastActionDay) -> Bool {
        if lhs.year != rhs.year { return lhs.year < rhs.year }
        if lhs.month != rhs.month { return lhs.month < rhs.month }
        return lhs.day < rhs.day
    }
}

public enum PodcastActionPriority: String, Codable, CaseIterable, Sendable, Identifiable {
    case urgent = "Urgent"
    case high = "High"
    case normal = "Normal"
    case low = "Low"

    public var id: String { rawValue }

    public var rank: Int {
        switch self {
        case .urgent: return 0
        case .high: return 1
        case .normal: return 2
        case .low: return 3
        }
    }
}

public enum PodcastActionStatus: String, Codable, CaseIterable, Sendable, Identifiable {
    case todo = "To Do"
    case inProgress = "In Progress"
    case completed = "Completed"
    case dismissed = "Dismissed"

    public var id: String { rawValue }
    public var isOpen: Bool { self == .todo || self == .inProgress }
}

public enum PodcastActionRepeat: String, Codable, CaseIterable, Sendable, Identifiable {
    case never = "Does Not Repeat"
    case daily = "Daily"
    case weekly = "Weekly"
    case monthly = "Monthly"

    public var id: String { rawValue }
}

public struct PodcastActionStep: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var title: String
    public var done: Bool

    public init(id: UUID = UUID(), title: String = "", done: Bool = false) {
        self.id = id
        self.title = title
        self.done = done
    }
}

public struct PodcastActionItem: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var title: String
    public var notes: String
    public var quote: String
    public var source: PodcastGlossarySource
    public var priority: PodcastActionPriority
    public internal(set) var status: PodcastActionStatus
    public var due: PodcastActionDay?
    public var repeats: PodcastActionRepeat
    public var repeatAnchor: Int?
    public var tags: [String]
    public var steps: [PodcastActionStep]
    public var completionNote: String
    public let createdAt: Date
    public var updatedAt: Date
    public internal(set) var completedAt: Date?
    public internal(set) var nextOccurrenceID: UUID?

    public init(
        id: UUID = UUID(),
        title: String = "",
        notes: String = "",
        quote: String = "",
        source: PodcastGlossarySource,
        priority: PodcastActionPriority = .normal,
        due: PodcastActionDay? = nil,
        repeats: PodcastActionRepeat = .never,
        tags: [String] = [],
        steps: [PodcastActionStep] = [],
        createdAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.notes = notes
        self.quote = quote
        self.source = source
        self.priority = priority
        self.status = .todo
        self.due = due
        self.repeats = repeats
        self.repeatAnchor = repeats == .monthly ? due?.day : nil
        self.tags = tags
        self.steps = steps
        self.completionNote = ""
        self.createdAt = createdAt
        self.updatedAt = createdAt
        self.completedAt = nil
        self.nextOccurrenceID = nil
    }

    public func cleaned() throws -> PodcastActionItem {
        var value = self
        value.title = PodcastGlossaryText.clean(title)
        value.notes = PodcastGlossaryText.clean(notes)
        value.quote = PodcastGlossaryText.clean(quote)
        value.completionNote = PodcastGlossaryText.clean(completionNote)
        value.tags = PodcastGlossaryText.unique(tags)
        value.steps = steps.map {
            PodcastActionStep(id: $0.id, title: PodcastGlossaryText.clean($0.title), done: $0.done)
        }
        try value.validate()
        return value
    }

    public func validate() throws {
        try source.validate()
        guard !PodcastGlossaryText.clean(title).isEmpty, title.count <= 300 else {
            throw PodcastActionError.invalid("Enter an action title of 1 to 300 characters")
        }
        guard notes.count <= 10_000, quote.count <= 5_000, completionNote.count <= 5_000 else {
            throw PodcastActionError.invalid("Notes or completion notes are too long, or the quote exceeds 5,000 characters")
        }
        guard tags.count <= 20, tags.allSatisfy({ !PodcastGlossaryText.clean($0).isEmpty && $0.count <= 50 }) else {
            throw PodcastActionError.invalid("Use up to 20 tags, each with 1 to 50 characters")
        }
        guard steps.count <= 50, Set(steps.map(\.id)).count == steps.count,
              steps.allSatisfy({ !PodcastGlossaryText.clean($0.title).isEmpty && $0.title.count <= 300 }) else {
            throw PodcastActionError.invalid("Use up to 50 steps, each with a title of 1 to 300 characters")
        }
        if let due, !due.isValid {
            throw PodcastActionError.invalid("Choose a valid due date")
        }
        if repeats != .never && due == nil {
            throw PodcastActionError.invalid("Choose a due date for a repeating action")
        }
        if let repeatAnchor, !(1...31).contains(repeatAnchor) {
            throw PodcastActionError.invalid("The repeating day is invalid")
        }
        let dates = [createdAt, updatedAt] + [completedAt].compactMap { $0 }
        guard dates.allSatisfy({ $0.timeIntervalSince1970.isFinite }) else {
            throw PodcastActionError.invalid("An action contains an invalid date")
        }
        guard (status == .completed) == (completedAt != nil) else {
            throw PodcastActionError.invalid("The completion date does not match the action status")
        }
        guard nextOccurrenceID != id else {
            throw PodcastActionError.invalid("An action cannot repeat into itself")
        }
    }

    public func isOverdue(today: PodcastActionDay) -> Bool {
        guard status.isOpen, let due else { return false }
        return due < today
    }

    public var completedSteps: Int { steps.filter(\.done).count }

    public func nextDue(today: PodcastActionDay, calendar: Calendar = .current) -> PodcastActionDay? {
        guard let due, repeats != .never else { return nil }
        switch repeats {
        case .never:
            return nil
        case .daily, .weekly:
            let interval = repeats == .daily ? 1 : 7
            let elapsed = due.days(until: today, calendar: calendar)
            let periods = elapsed < 0 ? 1 : elapsed / interval + 1
            return due.adding(days: periods * interval, calendar: calendar)
        case .monthly:
            let anchor = repeatAnchor ?? due.day
            let elapsed = (today.year - due.year) * 12 + today.month - due.month
            var periods = max(1, elapsed)
            var result = due.adding(months: periods, anchor: anchor, calendar: calendar)
            while result <= today {
                periods += 1
                result = due.adding(months: periods, anchor: anchor, calendar: calendar)
            }
            return result
        }
    }
}
