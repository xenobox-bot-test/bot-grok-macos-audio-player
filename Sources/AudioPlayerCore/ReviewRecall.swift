import Foundation

public enum ReviewRecallRating: String, Codable, CaseIterable, Identifiable, Sendable {
    case again = "Again"
    case hard = "Hard"
    case good = "Good"
    case easy = "Easy"

    public var id: String { rawValue }
}

public struct ReviewRecallKey: Codable, Hashable, Sendable {
    public let trackID: UUID
    public let start: TimeInterval
    public let end: TimeInterval

    public init(_ clip: ReviewReplayClip) {
        trackID = clip.source.trackID
        start = clip.start
        end = clip.end
    }
}

public struct ReviewRecallAttempt: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let rating: ReviewRecallRating
    public let date: Date
    public let nextReview: Date
}

public struct ReviewRecallSchedule: Codable, Equatable, Sendable {
    public private(set) var intervalDays = 0
    public private(set) var ease = 2.5
    public private(set) var successes = 0
    public private(set) var lapses = 0
    public private(set) var reviewCount = 0
    public private(set) var dueAt: Date?
    public private(set) var suspended = false
    public private(set) var history: [ReviewRecallAttempt] = []

    public init() {}

    public static let maximumIntervalDays = 365

    public func rated(_ rating: ReviewRecallRating, at date: Date) throws -> ReviewRecallSchedule {
        try Self.requireDate(date)
        var result = self
        guard reviewCount < Int.max, successes < Int.max, lapses < Int.max else {
            throw ReviewReplayError.invalid("This clip has reached its review limit")
        }
        guard (1.3...3.5).contains(ease), (0...Self.maximumIntervalDays).contains(intervalDays) else {
            throw ReviewReplayError.invalid("The saved recall schedule is invalid")
        }
        let hard = intervalDays == 0 ? 1 : max(intervalDays + 1, Int((Double(intervalDays) * 1.2).rounded()))
        let good = intervalDays == 0 ? 3 : max(hard + 1, Int((Double(intervalDays) * ease).rounded()))
        let easy = intervalDays == 0 ? 7 : max(good + 1, Int((Double(intervalDays) * ease * 1.3).rounded()))
        switch rating {
        case .again:
            if intervalDays > 0 { result.lapses += 1 }
            result.intervalDays = 0
            result.successes = 0
            result.ease = max(1.3, ease - 0.2)
        case .hard:
            result.intervalDays = min(Self.maximumIntervalDays, hard)
            result.successes += 1
            result.ease = max(1.3, ease - 0.15)
        case .good:
            result.intervalDays = min(Self.maximumIntervalDays, good)
            result.successes += 1
        case .easy:
            result.intervalDays = min(Self.maximumIntervalDays, easy)
            result.successes += 1
            result.ease = min(3.5, ease + 0.15)
        }
        let delay = rating == .again ? 600 : Double(result.intervalDays) * 86_400
        let next = date.addingTimeInterval(delay)
        result.dueAt = next
        result.reviewCount += 1
        result.history.append(ReviewRecallAttempt(id: UUID(), rating: rating, date: date, nextReview: next))
        if result.history.count > 20 {
            result.history.removeFirst(result.history.count - 20)
        }
        return result
    }

    public func snoozed(days: Int, at date: Date) throws -> ReviewRecallSchedule {
        try Self.requireDate(date)
        guard (1...30).contains(days) else {
            throw ReviewReplayError.invalid("Snooze a review for 1 to 30 days")
        }
        guard !suspended else {
            throw ReviewReplayError.invalid("Resume this clip before snoozing it")
        }
        var result = self
        result.dueAt = max(date, dueAt ?? date).addingTimeInterval(Double(days) * 86_400)
        return result
    }

    public func withSuspended(_ value: Bool) -> ReviewRecallSchedule {
        var result = self
        result.suspended = value
        return result
    }

    public func dueNow(at date: Date) throws -> ReviewRecallSchedule {
        try Self.requireDate(date)
        var result = self
        result.suspended = false
        result.dueAt = date
        return result
    }

    public func validate() throws {
        guard (0...Self.maximumIntervalDays).contains(intervalDays),
              ease.isFinite, (1.3...3.5).contains(ease),
              successes >= 0, lapses >= 0, reviewCount >= 0,
              successes <= reviewCount, lapses <= reviewCount,
              history.count <= 20, history.count <= reviewCount,
              Set(history.map(\.id)).count == history.count else {
            throw ReviewReplayError.invalid("The saved recall schedule is invalid")
        }
        if let dueAt { try Self.requireDate(dueAt) }
        for attempt in history {
            try Self.requireDate(attempt.date)
            try Self.requireDate(attempt.nextReview)
        }
    }

    private static func requireDate(_ date: Date) throws {
        guard date.timeIntervalSince1970.isFinite else {
            throw ReviewReplayError.invalid("The review date is invalid")
        }
    }

    public static func describe(seconds: TimeInterval) -> String {
        guard seconds.isFinite else { return "Unknown" }
        if seconds <= 0 { return "Now" }
        if seconds < 3_600 {
            let minutes = max(1, Int((seconds / 60).rounded(.up)))
            return minutes == 1 ? "1 minute" : "\(minutes) minutes"
        }
        if seconds < 86_400 {
            let hours = Int((seconds / 3_600).rounded(.up))
            return hours == 1 ? "1 hour" : "\(hours) hours"
        }
        let days = Int((seconds / 86_400).rounded(.up))
        return days == 1 ? "1 day" : "\(days) days"
    }
}

public struct ReviewRecallRecord: Codable, Equatable, Sendable {
    public var key: ReviewRecallKey
    public var schedule: ReviewRecallSchedule
}

public struct ReviewRecallItem: Identifiable, Equatable, Sendable {
    public var id: ReviewRecallKey { ReviewRecallKey(clip) }
    public let playlistID: UUID
    public let playlistTitle: String
    public let clip: ReviewReplayClip
    public let schedule: ReviewRecallSchedule?
    public let speed: Double

    public var isSuspended: Bool { schedule?.suspended == true }
    public var isNew: Bool { (schedule?.reviewCount ?? 0) == 0 }
    public var listeningTime: TimeInterval { clip.duration / speed }

    public func isDue(at date: Date) -> Bool {
        guard !isSuspended else { return false }
        guard let due = schedule?.dueAt else { return true }
        return due <= date
    }

    public func status(at date: Date) -> String {
        if isSuspended { return "Suspended" }
        guard let due = schedule?.dueAt else { return "New" }
        if due <= date { return "Due now" }
        return "Due in " + ReviewRecallSchedule.describe(seconds: due.timeIntervalSince(date))
    }
}

public struct ReviewRecallSession: Equatable, Sendable {
    public var items: [ReviewRecallItem] = []
    public var listeningTime: TimeInterval = 0
    public var unavailable = 0
    public var excludedByLimit = 0

    public init() {}
}

public struct ReviewRecallForecastDay: Identifiable, Equatable, Sendable {
    public let id: Int
    public let date: Date
    public var count = 0
    public var listeningTime: TimeInterval = 0
}

public extension ReviewReplayState {
    func recallSchedule(for clip: ReviewReplayClip) -> ReviewRecallSchedule? {
        let key = ReviewRecallKey(clip)
        return recallRecords?.first(where: { $0.key == key })?.schedule
    }

    func recallItems(defaultSpeed: Double = 1) -> [ReviewRecallItem] {
        var schedules: [ReviewRecallKey: ReviewRecallSchedule] = [:]
        for record in recallRecords ?? [] {
            schedules[record.key] = record.schedule
        }
        var ordered = playlists
        if let index = selectedIndex {
            let selected = ordered.remove(at: index)
            ordered.insert(selected, at: 0)
        }
        let fallback = ReviewReplayOptions.validSpeed(defaultSpeed) ? defaultSpeed : 1
        var seen = Set<ReviewRecallKey>()
        var result: [ReviewRecallItem] = []
        for playlist in ordered {
            for clip in playlist.clips {
                let key = ReviewRecallKey(clip)
                if seen.insert(key).inserted {
                    result.append(ReviewRecallItem(
                        playlistID: playlist.id,
                        playlistTitle: playlist.title,
                        clip: clip,
                        schedule: schedules[key],
                        speed: playlist.effectiveSpeed(for: clip, defaultSpeed: fallback)
                    ))
                }
            }
        }
        return result
    }

    mutating func updateRecall(
        _ key: ReviewRecallKey,
        _ transform: (ReviewRecallSchedule) throws -> ReviewRecallSchedule
    ) throws {
        var existing = Set<ReviewRecallKey>()
        for playlist in playlists {
            for clip in playlist.clips { existing.insert(ReviewRecallKey(clip)) }
        }
        guard existing.contains(key) else {
            throw ReviewReplayError.invalid("This clip is no longer in your review playlists")
        }
        var records = (recallRecords ?? []).filter { existing.contains($0.key) }
        if let index = records.firstIndex(where: { $0.key == key }) {
            records[index].schedule = try transform(records[index].schedule)
        } else {
            records.append(ReviewRecallRecord(key: key, schedule: try transform(ReviewRecallSchedule())))
        }
        recallRecords = records
    }

    func validateRecall() throws {
        let records = recallRecords ?? []
        guard Set(records.map(\.key)).count == records.count else {
            throw ReviewReplayError.invalid("The saved recall schedules contain duplicate clips")
        }
        for record in records {
            guard record.key.start.isFinite, record.key.end.isFinite,
                  record.key.start >= 0, record.key.end > record.key.start,
                  record.key.end <= 1_000_000 else {
                throw ReviewReplayError.invalid("The saved recall clip range is invalid")
            }
            try record.schedule.validate()
        }
    }
}

public enum ReviewRecallPlanner {
    public static func due(_ items: [ReviewRecallItem], at date: Date) -> [ReviewRecallItem] {
        let candidates = items.enumerated().filter { $0.element.isDue(at: date) }
        return candidates.sorted { left, right in
            let a = left.element
            let b = right.element
            switch (a.schedule?.dueAt, b.schedule?.dueAt) {
            case let (first?, second?):
                if first != second { return first < second }
            case (.some, .none):
                return true
            case (.none, .some):
                return false
            case (.none, .none):
                break
            }
            if (a.clip.impact ?? 0) != (b.clip.impact ?? 0) {
                return (a.clip.impact ?? 0) > (b.clip.impact ?? 0)
            }
            return left.offset < right.offset
        }.map(\.element)
    }

    public static func upcoming(_ items: [ReviewRecallItem], at date: Date) -> [ReviewRecallItem] {
        items.enumerated().filter {
            !$0.element.isSuspended && !$0.element.isDue(at: date)
        }.sorted { left, right in
            let a = left.element.schedule?.dueAt ?? date
            let b = right.element.schedule?.dueAt ?? date
            return a == b ? left.offset < right.offset : a < b
        }.map(\.element)
    }

    public static func session(
        _ items: [ReviewRecallItem],
        at date: Date,
        minutes: Int,
        available: (ReviewReplayClip) -> Bool
    ) -> ReviewRecallSession {
        var result = ReviewRecallSession()
        let limit = Double(max(0, minutes)) * 60
        for item in due(items, at: date) {
            guard available(item.clip) else {
                result.unavailable += 1
                continue
            }
            if minutes > 0 && result.listeningTime + item.listeningTime > limit {
                result.excludedByLimit += 1
                continue
            }
            result.items.append(item)
            result.listeningTime += item.listeningTime
        }
        return result
    }

    public static func forecast(
        _ items: [ReviewRecallItem],
        at date: Date,
        calendar: Calendar = .current
    ) -> [ReviewRecallForecastDay] {
        let today = calendar.startOfDay(for: date)
        var days: [ReviewRecallForecastDay] = []
        for offset in 0..<7 {
            let day = calendar.date(byAdding: .day, value: offset, to: today) ?? today.addingTimeInterval(Double(offset) * 86_400)
            days.append(ReviewRecallForecastDay(id: offset, date: day))
        }
        let end = calendar.date(byAdding: .day, value: 7, to: today) ?? today.addingTimeInterval(7 * 86_400)
        for item in items where !item.isSuspended {
            let due = item.schedule?.dueAt ?? date
            guard due < end else { continue }
            var index = 0
            if due > date {
                for offset in 1..<7 where due >= days[offset].date {
                    index = offset
                }
            }
            days[index].count += 1
            days[index].listeningTime += item.listeningTime
        }
        return days
    }
}
