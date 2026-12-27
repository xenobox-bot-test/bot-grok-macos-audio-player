import Foundation

public struct ReviewInsightEvent: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let key: ReviewRecallKey
    public let rating: ReviewRecallRating
    public let date: Date
    public let lapse: Bool
    public let focused: Bool
}

public struct ReviewInsightPreferences: Codable, Equatable, Sendable {
    public var dailyGoal = 10
    public var leechThreshold = 2
    public var maximumClips = 5
    public var listeningMinutes = 0
    public var repeatMissed = true

    public init() {}

    public func validate() throws {
        guard (1...200).contains(dailyGoal),
              (1...10).contains(leechThreshold),
              (1...50).contains(maximumClips),
              (0...120).contains(listeningMinutes) else {
            throw ReviewReplayError.invalid("The review insight settings are invalid")
        }
    }
}

public struct ReviewDrillAnswer: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let key: ReviewRecallKey
    public let rating: ReviewRecallRating
    public let date: Date
}

public struct ReviewDrillCheckpoint: Codable, Equatable, Sendable {
    public let key: ReviewRecallKey
    public let previousSchedule: ReviewRecallSchedule
    public let resultingSchedule: ReviewRecallSchedule
    public let queue: [ReviewRecallKey]
    public let eventID: UUID
}

public struct ReviewDrillSession: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let startedAt: Date
    public let playlistID: UUID?
    public let initialKeys: [ReviewRecallKey]
    public let repeatMissed: Bool
    public var queue: [ReviewRecallKey]
    public var answers: [ReviewDrillAnswer] = []
    public var removed: [ReviewRecallKey] = []
    public var checkpoint: ReviewDrillCheckpoint?

    public var rememberedCount: Int {
        answers.filter { $0.rating != .again }.count
    }

    public var finalMissedKeys: [ReviewRecallKey] {
        var latest: [ReviewRecallKey: ReviewRecallRating] = [:]
        for answer in answers { latest[answer.key] = answer.rating }
        return initialKeys.filter { latest[$0] == .again || latest[$0] == .hard }
    }
}

public struct ReviewInsightsState: Codable, Equatable, Sendable {
    public static let maximumEvents = 5_000
    public var events: [ReviewInsightEvent] = []
    public var preferences = ReviewInsightPreferences()
    public var drill: ReviewDrillSession?

    public init() {}

    public func validate() throws {
        try preferences.validate()
        guard events.count <= Self.maximumEvents,
              Set(events.map(\.id)).count == events.count else {
            throw ReviewReplayError.invalid("The saved review insights are invalid")
        }
        for event in events {
            guard Self.valid(event.key), event.date.timeIntervalSince1970.isFinite else {
                throw ReviewReplayError.invalid("The saved review insight history is invalid")
            }
        }
        if let drill {
            guard drill.startedAt.timeIntervalSince1970.isFinite,
                  !drill.initialKeys.isEmpty, drill.initialKeys.count <= 50,
                  Set(drill.initialKeys).count == drill.initialKeys.count,
                  Set(drill.queue).count == drill.queue.count,
                  Set(drill.queue).isSubset(of: Set(drill.initialKeys)),
                  Set(drill.removed).isSubset(of: Set(drill.initialKeys)),
                  drill.answers.count <= drill.initialKeys.count * 2,
                  Set(drill.answers.map(\.id)).count == drill.answers.count else {
                throw ReviewReplayError.invalid("The saved focused drill is invalid")
            }
            for key in drill.initialKeys where !Self.valid(key) {
                throw ReviewReplayError.invalid("The saved focused drill contains an invalid clip")
            }
            for answer in drill.answers {
                guard drill.initialKeys.contains(answer.key),
                      answer.date.timeIntervalSince1970.isFinite else {
                    throw ReviewReplayError.invalid("The saved focused drill answers are invalid")
                }
            }
            if let checkpoint = drill.checkpoint {
                guard drill.answers.last?.id == checkpoint.eventID,
                      drill.answers.last?.key == checkpoint.key,
                      Set(checkpoint.queue).count == checkpoint.queue.count,
                      Set(checkpoint.queue).isSubset(of: Set(drill.initialKeys)) else {
                    throw ReviewReplayError.invalid("The saved focused drill undo data is invalid")
                }
                try checkpoint.previousSchedule.validate()
                try checkpoint.resultingSchedule.validate()
            }
        }
    }

    private static func valid(_ key: ReviewRecallKey) -> Bool {
        key.start.isFinite && key.end.isFinite && key.start >= 0 &&
            key.end > key.start && key.end <= 1_000_000
    }
}

public struct ReviewInsightDay: Identifiable, Equatable, Sendable {
    public let id: Int
    public let date: Date
    public var again = 0
    public var hard = 0
    public var good = 0
    public var easy = 0
    public var lapses = 0
    public var focused = 0

    public var total: Int { again + hard + good + easy }
    public var remembered: Int { hard + good + easy }

    public func count(_ rating: ReviewRecallRating) -> Int {
        switch rating {
        case .again: return again
        case .hard: return hard
        case .good: return good
        case .easy: return easy
        }
    }

    mutating func add(_ event: ReviewInsightEvent) {
        switch event.rating {
        case .again: again += 1
        case .hard: hard += 1
        case .good: good += 1
        case .easy: easy += 1
        }
        if event.lapse { lapses += 1 }
        if event.focused { focused += 1 }
    }
}

public struct ReviewDifficultClip: Identifiable, Equatable, Sendable {
    public var id: ReviewRecallKey { item.id }
    public let item: ReviewRecallItem
    public let reviews: Int
    public let forgotten: Int
    public let hard: Int
    public let lapses: Int
    public let consecutiveSuccesses: Int
    public let score: Int
    public let isLeech: Bool
    public let lastReviewed: Date?
    public let recentRatings: [ReviewRecallRating]

    public var recovered: Bool { consecutiveSuccesses >= 3 }
}

public struct ReviewInsightReport: Equatable, Sendable {
    public var days: [ReviewInsightDay] = []
    public var total = 0
    public var remembered = 0
    public var lapses = 0
    public var focused = 0
    public var uniqueClips = 0
    public var previousTotal = 0
    public var previousRemembered = 0
    public var currentStreak = 0
    public var longestStreak = 0
    public var todayCount = 0
    public var goalDays = 0
    public var difficult: [ReviewDifficultClip] = []
    public var recovered: [ReviewDifficultClip] = []

    public var retention: Double? {
        total == 0 ? nil : Double(remembered) / Double(total)
    }

    public var previousRetention: Double? {
        previousTotal == 0 ? nil : Double(previousRemembered) / Double(previousTotal)
    }

    public var retentionChange: Double? {
        guard let retention, let previousRetention else { return nil }
        return retention - previousRetention
    }

    public func count(_ rating: ReviewRecallRating) -> Int {
        days.reduce(0) { $0 + $1.count(rating) }
    }
}

public struct ReviewDrillPlan: Equatable, Sendable {
    public var items: [ReviewRecallItem] = []
    public var listeningTime: TimeInterval = 0
    public var unavailable = 0
    public var suspended = 0
    public var excludedByLimit = 0

    public init() {}
}

public extension ReviewReplayState {
    func insightData() -> ReviewInsightsState {
        if let insights { return insights }
        var result = ReviewInsightsState()
        var seen = Set<UUID>()
        var events: [ReviewInsightEvent] = []
        for record in recallRecords ?? [] {
            let history = record.schedule.history
            for (index, attempt) in history.enumerated() {
                guard seen.insert(attempt.id).inserted else { continue }
                var lapse = false
                if attempt.rating == .again {
                    if index > 0 {
                        lapse = history[index - 1].rating != .again
                    } else if record.schedule.reviewCount > history.count {
                        lapse = record.schedule.lapses > 0
                    }
                }
                events.append(ReviewInsightEvent(
                    id: attempt.id,
                    key: record.key,
                    rating: attempt.rating,
                    date: attempt.date,
                    lapse: lapse,
                    focused: false
                ))
            }
        }
        events = events.enumerated().sorted { left, right in
            if left.element.date != right.element.date {
                return left.element.date < right.element.date
            }
            return left.offset < right.offset
        }.map(\.element)
        if events.count > ReviewInsightsState.maximumEvents {
            events.removeFirst(events.count - ReviewInsightsState.maximumEvents)
        }
        result.events = events
        return result
    }

    func insightItems(playlistID: UUID?, defaultSpeed: Double = 1) -> [ReviewRecallItem] {
        guard let playlistID else { return recallItems(defaultSpeed: defaultSpeed) }
        guard let playlist = playlists.first(where: { $0.id == playlistID }) else { return [] }
        var scoped = self
        scoped.playlists = [playlist]
        scoped.selectedID = playlist.id
        return scoped.recallItems(defaultSpeed: defaultSpeed)
    }

    mutating func preserveLegacyInsights() {
        if insights == nil {
            insights = insightData()
        }
    }

    @discardableResult
    mutating func recordInsightRating(
        _ key: ReviewRecallKey,
        rating: ReviewRecallRating,
        at date: Date,
        focused: Bool = false
    ) throws -> ReviewInsightEvent {
        var next = self
        next.preserveLegacyInsights()
        var recorded: ReviewInsightEvent?
        try next.updateRecall(key) { schedule in
            guard !schedule.suspended else {
                throw ReviewReplayError.invalid("Resume this clip before rating it")
            }
            let updated = try schedule.rated(rating, at: date)
            guard let attempt = updated.history.last else {
                throw ReviewReplayError.invalid("The review rating could not be recorded")
            }
            recorded = ReviewInsightEvent(
                id: attempt.id,
                key: key,
                rating: rating,
                date: date,
                lapse: updated.lapses > schedule.lapses,
                focused: focused
            )
            return updated
        }
        guard let event = recorded else {
            throw ReviewReplayError.invalid("The review rating could not be recorded")
        }
        next.insights?.events.append(event)
        if let count = next.insights?.events.count, count > ReviewInsightsState.maximumEvents {
            next.insights?.events.removeFirst(count - ReviewInsightsState.maximumEvents)
        }
        self = next
        return event
    }

    func insightReport(
        at date: Date,
        playlistID: UUID? = nil,
        weeksAgo: Int = 0,
        defaultSpeed: Double = 1,
        calendar: Calendar = .current
    ) -> ReviewInsightReport {
        let data = insightData()
        let items = insightItems(playlistID: playlistID, defaultSpeed: defaultSpeed)
        let scope = playlistID.map { _ in Set(items.map(\.id)) }
        let events = data.events.filter { event in
            event.date <= date && (scope?.contains(event.key) ?? true)
        }
        let offset = min(52, max(0, weeksAgo))
        let today = calendar.startOfDay(for: date)
        func day(_ value: Int) -> Date {
            calendar.date(byAdding: .day, value: value, to: today)
                ?? today.addingTimeInterval(Double(value) * 86_400)
        }
        let startIndex = -6 - 7 * offset
        let previousStart = day(startIndex - 7)
        let start = day(startIndex)
        let end = day(startIndex + 7)
        var report = ReviewInsightReport()
        report.days = (0..<7).map { ReviewInsightDay(id: $0, date: day(startIndex + $0)) }
        var unique = Set<ReviewRecallKey>()
        var activeDays = Set<Date>()

        for event in events {
            let eventDay = calendar.startOfDay(for: event.date)
            activeDays.insert(eventDay)
            if eventDay == today { report.todayCount += 1 }
            if event.date >= start && event.date < end {
                var index = 0
                for candidate in 1..<7 where event.date >= report.days[candidate].date {
                    index = candidate
                }
                report.days[index].add(event)
                report.total += 1
                if event.rating != .again { report.remembered += 1 }
                if event.lapse { report.lapses += 1 }
                if event.focused { report.focused += 1 }
                unique.insert(event.key)
            } else if event.date >= previousStart && event.date < start {
                report.previousTotal += 1
                if event.rating != .again { report.previousRemembered += 1 }
            }
        }
        report.uniqueClips = unique.count
        report.goalDays = report.days.filter { $0.total >= data.preferences.dailyGoal }.count

        var cursor = activeDays.contains(today) ? today : day(-1)
        while activeDays.contains(cursor) {
            report.currentStreak += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor),
                  previous < cursor else { break }
            cursor = calendar.startOfDay(for: previous)
        }
        var running = 0
        var last: Date?
        for active in activeDays.sorted() {
            if let last,
               let following = calendar.date(byAdding: .day, value: 1, to: last),
               calendar.isDate(following, inSameDayAs: active) {
                running += 1
            } else {
                running = 1
            }
            report.longestStreak = max(report.longestStreak, running)
            last = active
        }

        var grouped: [ReviewRecallKey: [ReviewInsightEvent]] = [:]
        for event in events {
            grouped[event.key, default: []].append(event)
        }
        var difficult: [ReviewDifficultClip] = []
        for item in items {
            let history = grouped[item.id] ?? []
            guard !history.isEmpty else { continue }
            let forgotten = history.filter { $0.rating == .again }.count
            let hard = history.filter { $0.rating == .hard }.count
            guard forgotten > 0 || hard >= 2 else { continue }
            let lapses = history.filter(\.lapse).count
            var consecutive = 0
            for event in history.reversed() {
                guard event.rating == .good || event.rating == .easy else { break }
                consecutive += 1
            }
            let recent = Array(history.suffix(5))
            let recentFailures = recent.filter { $0.rating == .again }.count
            let recentHard = recent.filter { $0.rating == .hard }.count
            let score = max(0, forgotten * 3 + hard + lapses * 2 + recentFailures * 2 + recentHard - consecutive * 3)
            let clip = ReviewDifficultClip(
                item: item,
                reviews: history.count,
                forgotten: forgotten,
                hard: hard,
                lapses: lapses,
                consecutiveSuccesses: consecutive,
                score: score,
                isLeech: forgotten >= data.preferences.leechThreshold,
                lastReviewed: history.last?.date,
                recentRatings: recent.map(\.rating)
            )
            if clip.recovered {
                report.recovered.append(clip)
            } else {
                difficult.append(clip)
            }
        }
        report.difficult = difficult.enumerated().sorted { left, right in
            let a = left.element
            let b = right.element
            if a.isLeech != b.isLeech { return a.isLeech }
            if a.score != b.score { return a.score > b.score }
            if a.forgotten != b.forgotten { return a.forgotten > b.forgotten }
            return left.offset < right.offset
        }.map(\.element)
        return report
    }

    func drillPlan(
        at date: Date,
        playlistID: UUID? = nil,
        only: ReviewRecallKey? = nil,
        defaultSpeed: Double = 1,
        available: (ReviewReplayClip) -> Bool
    ) -> ReviewDrillPlan {
        let report = insightReport(at: date, playlistID: playlistID, defaultSpeed: defaultSpeed)
        let preferences = insightData().preferences
        let limit = Double(preferences.listeningMinutes) * 60
        var plan = ReviewDrillPlan()
        for difficult in report.difficult {
            let item = difficult.item
            if let only, item.id != only { continue }
            if item.isSuspended {
                plan.suspended += 1
                continue
            }
            guard available(item.clip) else {
                plan.unavailable += 1
                continue
            }
            if plan.items.count >= preferences.maximumClips ||
                (preferences.listeningMinutes > 0 && plan.listeningTime + item.listeningTime > limit) {
                plan.excludedByLimit += 1
                continue
            }
            plan.items.append(item)
            plan.listeningTime += item.listeningTime
        }
        return plan
    }

    mutating func startFocusedDrill(
        at date: Date,
        playlistID: UUID? = nil,
        only: ReviewRecallKey? = nil,
        defaultSpeed: Double = 1,
        available: (ReviewReplayClip) -> Bool
    ) throws {
        guard date.timeIntervalSince1970.isFinite else {
            throw ReviewReplayError.invalid("The review date is invalid")
        }
        let plan = drillPlan(
            at: date,
            playlistID: playlistID,
            only: only,
            defaultSpeed: defaultSpeed,
            available: available
        )
        guard !plan.items.isEmpty else {
            throw ReviewReplayError.invalid("No available difficult clips fit this focused drill")
        }
        var data = insightData()
        let keys = plan.items.map(\.id)
        data.drill = ReviewDrillSession(
            id: UUID(),
            startedAt: date,
            playlistID: playlistID,
            initialKeys: keys,
            repeatMissed: data.preferences.repeatMissed,
            queue: keys
        )
        insights = data
    }

    func drillItem(for key: ReviewRecallKey, defaultSpeed: Double = 1) -> ReviewRecallItem? {
        if let playlistID = insights?.drill?.playlistID,
           let item = insightItems(playlistID: playlistID, defaultSpeed: defaultSpeed).first(where: { $0.id == key }) {
            return item
        }
        return recallItems(defaultSpeed: defaultSpeed).first(where: { $0.id == key })
    }

    func currentDrillItem(defaultSpeed: Double = 1) -> ReviewRecallItem? {
        guard let drill = insights?.drill else { return nil }
        for key in drill.queue {
            if let item = drillItem(for: key, defaultSpeed: defaultSpeed), !item.isSuspended {
                return item
            }
        }
        return nil
    }

    private mutating func reconcileFocusedDrill() {
        guard var drill = insights?.drill else { return }
        var kept: [ReviewRecallKey] = []
        for key in drill.queue {
            if let item = drillItem(for: key), !item.isSuspended {
                kept.append(key)
            } else if !drill.removed.contains(key) {
                drill.removed.append(key)
            }
        }
        drill.queue = kept
        insights?.drill = drill
    }

    mutating func rateFocusedDrill(_ key: ReviewRecallKey, rating: ReviewRecallRating, at date: Date) throws {
        var next = self
        next.reconcileFocusedDrill()
        guard var drill = next.insights?.drill, drill.queue.first == key else {
            throw ReviewReplayError.invalid("This clip is not the current clip in your focused drill")
        }
        let previous = next.recallRecords?.first(where: { $0.key == key })?.schedule ?? ReviewRecallSchedule()
        let event = try next.recordInsightRating(key, rating: rating, at: date, focused: true)
        guard let resulting = next.recallRecords?.first(where: { $0.key == key })?.schedule else {
            throw ReviewReplayError.invalid("The review rating could not be recorded")
        }
        let oldQueue = drill.queue
        drill.queue.removeFirst()
        drill.answers.append(ReviewDrillAnswer(id: event.id, key: key, rating: rating, date: date))
        let attempts = drill.answers.filter { $0.key == key }.count
        if drill.repeatMissed && (rating == .again || rating == .hard) && attempts < 2 {
            drill.queue.append(key)
        }
        drill.checkpoint = ReviewDrillCheckpoint(
            key: key,
            previousSchedule: previous,
            resultingSchedule: resulting,
            queue: oldQueue,
            eventID: event.id
        )
        next.insights?.drill = drill
        self = next
    }

    mutating func skipFocusedDrill(_ key: ReviewRecallKey, remove: Bool = false, suspend: Bool = false) throws {
        var next = self
        next.reconcileFocusedDrill()
        guard var drill = next.insights?.drill, drill.queue.first == key else {
            throw ReviewReplayError.invalid("This clip is not the current clip in your focused drill")
        }
        if !remove && !suspend {
            guard drill.queue.count > 1 else {
                throw ReviewReplayError.invalid("There are no other clips to move to in this drill")
            }
            drill.queue.removeFirst()
            drill.queue.append(key)
        } else {
            drill.queue.removeFirst()
            if !drill.removed.contains(key) { drill.removed.append(key) }
            if suspend {
                try next.updateRecall(key) { $0.withSuspended(true) }
            }
        }
        drill.checkpoint = nil
        next.insights?.drill = drill
        self = next
    }

    func canUndoFocusedDrill() -> Bool {
        guard let drill = insights?.drill, let checkpoint = drill.checkpoint else { return false }
        guard let item = drillItem(for: checkpoint.key),
              item.schedule == checkpoint.resultingSchedule,
              drill.answers.last?.id == checkpoint.eventID else { return false }
        return true
    }

    mutating func undoFocusedDrill() throws {
        guard canUndoFocusedDrill(), var drill = insights?.drill,
              let checkpoint = drill.checkpoint else {
            throw ReviewReplayError.invalid("The last focused drill rating can no longer be undone here")
        }
        var next = self
        try next.updateRecall(checkpoint.key) { _ in checkpoint.previousSchedule }
        next.insights?.events.removeAll { $0.id == checkpoint.eventID }
        drill.answers.removeLast()
        drill.queue = checkpoint.queue
        drill.checkpoint = nil
        next.insights?.drill = drill
        next.reconcileFocusedDrill()
        self = next
    }
}
