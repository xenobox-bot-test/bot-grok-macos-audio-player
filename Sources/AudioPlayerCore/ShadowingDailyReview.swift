import Foundation

public struct ShadowingReviewKey: Codable, Hashable, Identifiable, Sendable {
    public var deckID: UUID
    public var cardID: UUID
    public var id: String { deckID.uuidString + ":" + cardID.uuidString }

    public init(deckID: UUID, cardID: UUID) {
        self.deckID = deckID
        self.cardID = cardID
    }
}

public struct ShadowingProgress: Codable, Equatable, Sendable {
    public var attempts: Int
    public var streak: Int
    public var lastRating: ShadowingRating?
    public var dueAt: Date?
    public var scheduledBeforePractice: Bool?

    public init(_ card: ShadowingCard) {
        attempts = card.attempts
        streak = card.streak
        lastRating = card.lastRating
        dueAt = card.dueAt
        scheduledBeforePractice = card.scheduledBeforePractice
    }

    public func apply(to card: inout ShadowingCard) {
        card.attempts = attempts
        card.streak = streak
        card.lastRating = lastRating
        card.dueAt = dueAt
        card.scheduledBeforePractice = scheduledBeforePractice
    }
}

public struct ShadowingReviewSettings: Codable, Equatable, Sendable {
    public var dailyReviews = 30
    public var dailyNewCards = 5
    public var sessionMinutes = 10
    public var repetitions = 1
    public var hideTranscript = true
    public var retryForgottenCards = true
    public var excludedDeckIDs: [UUID] = []

    public init() {}

    public func validate() throws {
        guard (1...200).contains(dailyReviews), (0...50).contains(dailyNewCards) else {
            throw SpeakerMapError.invalid("Choose 1 to 200 daily reviews and 0 to 50 new cards")
        }
        guard (1...120).contains(sessionMinutes), (1...5).contains(repetitions) else {
            throw SpeakerMapError.invalid("Choose a session of 1 to 120 minutes and 1 to 5 repetitions")
        }
        guard Set(excludedDeckIDs).count == excludedDeckIDs.count else {
            throw SpeakerMapError.invalid("A practice deck is excluded more than once")
        }
    }

    public var practiceSettings: ShadowingSettings {
        var settings = ShadowingSettings()
        settings.repetitions = repetitions
        settings.hideTranscript = hideTranscript
        settings.automaticAdvance = false
        return settings
    }

    public func estimatedTime(for turn: SpeakerTurn) -> TimeInterval {
        (turn.duration + practiceSettings.speakingTime(for: turn)) * Double(repetitions)
    }
}

public struct ShadowingReviewItem: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var key: ShadowingReviewKey
    public var turn: SpeakerTurn
    public var isNew: Bool
    public var retry: Bool
    public var expectedProgress: ShadowingProgress?

    public init(id: UUID = UUID(), key: ShadowingReviewKey, turn: SpeakerTurn, isNew: Bool, retry: Bool = false) {
        self.id = id
        self.key = key
        self.turn = turn
        self.isNew = isNew
        self.retry = retry
    }
}

public struct ShadowingReviewSession: Codable, Equatable, Sendable {
    public var items: [ShadowingReviewItem]
    public var position = 0
    public var startedAt: Date
    public var reviewed = 0
    public var skipped = 0
    public var postponed = 0
    public var settings: ShadowingReviewSettings
    public var focusedTitle: String?
    public var focusedID: UUID?
    public var focusedBaseTitle: String?
    public var focusedRound: Int?
    public var focusedResults: [ShadowingFocusedResult]?
    public var focusedReconstructed: Bool?
    public var focusedPostponed: [ShadowingReviewKey]?
    public var focusedStoppedAt: Int?
    public var focusedFollowUpExcluded: [ShadowingReviewKey]?
    public var focusedFollowUpRepetitions: Int?

    public init(items: [ShadowingReviewItem], startedAt: Date, settings: ShadowingReviewSettings) {
        self.items = items
        self.startedAt = startedAt
        self.settings = settings
    }

    public var current: ShadowingReviewItem? {
        items.indices.contains(position) ? items[position] : nil
    }

    public var remaining: Int { max(0, items.count - position) }
    public var isFinished: Bool { position >= items.count }
}

public struct ShadowingReviewRecord: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var key: ShadowingReviewKey
    public var deckName: String
    public var text: String
    public var date: Date
    public var rating: ShadowingRating
    public var previousDue: Date?
    public var nextDue: Date?
    public var isNew: Bool
    public var retry: Bool
    public var turn: SpeakerTurn?
    public var focused: Bool?
    public var coachingContext: ShadowingCoachingContext? = nil
    public init(id: UUID, key: ShadowingReviewKey, deckName: String, text: String, date: Date, rating: ShadowingRating, previousDue: Date?, nextDue: Date?, isNew: Bool, retry: Bool) {
        self.id = id
        self.key = key
        self.deckName = deckName
        self.text = text
        self.date = date
        self.rating = rating
        self.previousDue = previousDue
        self.nextDue = nextDue
        self.isNew = isNew
        self.retry = retry
    }
}

public struct ShadowingReviewChange: Codable, Equatable, Sendable {
    public var key: ShadowingReviewKey
    public var turn: SpeakerTurn
    public var generation: Int
    public var before: ShadowingProgress
    public var after: ShadowingProgress
}

public struct ShadowingReviewUndo: Codable, Equatable, Sendable {
    public var action: String
    public var changes: [ShadowingReviewChange]
    public var previousSession: ShadowingReviewSession?
    public var recordID: UUID?
    public init(action: String, changes: [ShadowingReviewChange], previousSession: ShadowingReviewSession?, recordID: UUID?) {
        self.action = action
        self.changes = changes
        self.previousSession = previousSession
        self.recordID = recordID
    }
}

public struct ShadowingDailyReviewState: Codable, Equatable, Sendable {
    public var settings = ShadowingReviewSettings()
    public var session: ShadowingReviewSession?
    public var history: [ShadowingReviewRecord] = []
    public var lastUndo: ShadowingReviewUndo?
    public var focusedArchive: [ShadowingReviewSession]?
    public var coachingImpact: ShadowingCoachingImpactPreferences? = nil
    public var coachingRecoveryDismissals: [ShadowingCoachingRecoveryDismissal]? = nil
    public var restorationPreferences: ShadowingRestorationPreferences? = nil
    public var coachingGoals: ShadowingCoachingGoalState? = nil

    public init() {}

    public func validate() throws {
        guard history.count <= 2000 else {
            throw SpeakerMapError.invalid("The review history contains too many entries")
        }
        try settings.validate()
        try coachingImpact?.validate()
        try restorationPreferences?.validate()
        try coachingGoals?.validate()
        let archive = focusedArchive ?? []
        guard archive.count <= 10,
              Set(archive.map { $0.focusedIdentifier }).count == archive.count,
              archive.allSatisfy({ $0.focusedTitle != nil && $0.isFinished }) else {
            throw SpeakerMapError.invalid("The saved focused practice history is invalid")
        }
        var sessions = archive
        if let session { sessions.append(session) }
        for session in sessions {
            try session.settings.validate()
            guard session.position >= 0, session.position <= session.items.count,
                  session.items.count <= 500,
                  Set(session.items.map { $0.id }).count == session.items.count,
                  session.reviewed >= 0, session.skipped >= 0, session.postponed >= 0,
                  session.startedAt.timeIntervalSinceReferenceDate.isFinite else {
                throw SpeakerMapError.invalid("The saved review session is invalid")
            }
            for item in session.items {
                try item.turn.validate()
                guard item.turn.id == item.key.cardID else {
                    throw SpeakerMapError.invalid("The saved review session contains a mismatched card")
                }
            }
            let keys = Set(session.items.map { $0.key })
            guard (session.focusedResults ?? []).count <= 500,
                  (session.focusedResults ?? []).allSatisfy({ keys.contains($0.key) }),
                  (session.focusedPostponed ?? []).allSatisfy({ keys.contains($0) }),
                  (session.focusedFollowUpExcluded ?? []).allSatisfy({ keys.contains($0) }),
                  (1...5).contains(session.focusedFollowUpRepetitions ?? 1),
                  (session.focusedRound ?? 1) >= 1,
                  session.focusedStoppedAt.map({ $0 >= 0 && $0 <= session.items.count && session.isFinished }) ?? true else {
                throw SpeakerMapError.invalid("The saved focused practice results are invalid")
            }
        }
        guard Set(history.map { $0.id }).count == history.count else {
            throw SpeakerMapError.invalid("The review history contains duplicate entries")
        }
        for record in history {
            guard record.date.timeIntervalSinceReferenceDate.isFinite,
                  record.previousDue?.timeIntervalSinceReferenceDate.isFinite ?? true,
                  record.nextDue?.timeIntervalSinceReferenceDate.isFinite ?? true else {
                throw SpeakerMapError.invalid("The review history contains an invalid date")
            }
        }
    }

    public func records(on date: Date, calendar: Calendar) -> [ShadowingReviewRecord] {
        history.filter { calendar.isDate($0.date, inSameDayAs: date) }
    }

    public func remainingReviews(at date: Date, calendar: Calendar) -> Int {
        let used = records(on: date, calendar: calendar).filter { !$0.isNew && !$0.retry && $0.focused != true }.count
        return max(0, settings.dailyReviews - used)
    }

    public func remainingNewCards(at date: Date, calendar: Calendar) -> Int {
        let used = records(on: date, calendar: calendar).filter { $0.isNew && !$0.retry && $0.focused != true }.count
        return max(0, settings.dailyNewCards - used)
    }

    public mutating func append(_ record: ShadowingReviewRecord) {
        history.append(record)
        if history.count > 2000 {
            history.removeFirst(history.count - 2000)
        }
    }
}

public struct ShadowingReviewEntry: Identifiable, Equatable, Sendable {
    public var id: ShadowingReviewKey { key }
    public var key: ShadowingReviewKey
    public var deckName: String
    public var card: ShadowingCard
    public var problem: String?

    public var isNew: Bool { card.lastRating == nil && card.scheduledBeforePractice != true }
    public init(key: ShadowingReviewKey, deckName: String, card: ShadowingCard, problem: String?) {
        self.key = key
        self.deckName = deckName
        self.card = card
        self.problem = problem
    }
}

public struct ShadowingForecastDay: Identifiable, Equatable, Sendable {
    public var id: Date { date }
    public var date: Date
    public var entries: [ShadowingReviewEntry]
}

public struct ShadowingReviewPlan: Equatable, Sendable {
    public init() {}

    public var items: [ShadowingReviewItem] = []
    public var dueCount = 0
    public var newCount = 0
    public var unavailable: [ShadowingReviewEntry] = []
    public var estimatedTime: TimeInterval = 0
}

public enum ShadowingReviewPlanner {
    public static func entries(
        state: SpeakerShadowingState,
        map: SpeakerMapState,
        tracks: [AudioTrack]
    ) -> [ShadowingReviewEntry] {
        let excluded = Set(state.review.settings.excludedDeckIDs)
        let current = Dictionary(map.turns.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let available = Dictionary(tracks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var result: [ShadowingReviewEntry] = []
        for deck in state.decks where !excluded.contains(deck.id) {
            for card in deck.cards where !card.suspended {
                var problem: String?
                if current[card.id] != card.turn {
                    problem = "This turn changed or was removed in Speaker Map. Update the practice deck"
                } else if let track = available[card.turn.trackID] {
                    if track.duration > 0, card.turn.end > track.duration {
                        problem = "This turn is beyond the end of the episode"
                    }
                } else {
                    problem = "Episode is no longer in the library"
                }
                result.append(ShadowingReviewEntry(
                    key: ShadowingReviewKey(deckID: deck.id, cardID: card.id),
                    deckName: deck.name,
                    card: card,
                    problem: problem
                ))
            }
        }
        return result
    }

    public static func unique(_ entries: [ShadowingReviewEntry]) -> [ShadowingReviewEntry] {
        var chosen: [UUID: Int] = [:]
        for (index, entry) in entries.enumerated() {
            guard let previous = chosen[entry.card.id] else {
                chosen[entry.card.id] = index
                continue
            }
            let old = entries[previous]
            if old.problem != nil && entry.problem == nil {
                chosen[entry.card.id] = index
            } else if (old.problem == nil) == (entry.problem == nil) {
                if old.card.attempts < entry.card.attempts {
                    chosen[entry.card.id] = index
                }
            }
        }
        let indices = Set(chosen.values)
        return entries.enumerated().compactMap { indices.contains($0.offset) ? $0.element : nil }
    }

    public static func plan(
        state: SpeakerShadowingState,
        map: SpeakerMapState,
        tracks: [AudioTrack],
        at date: Date,
        calendar: Calendar
    ) -> ShadowingReviewPlan {
        let review = state.review
        let all = unique(entries(state: state, map: map, tracks: tracks))
        var plan = ShadowingReviewPlan()
        plan.unavailable = all.filter { $0.problem != nil && ($0.isNew || $0.card.isDue(at: date)) }
        let eligible = all.filter { $0.problem == nil && $0.card.isDue(at: date) }
        let due = eligible.enumerated()
            .filter { !$0.element.isNew }
            .sorted { lhs, rhs in
                let left = lhs.element.card.dueAt ?? .distantPast
                let right = rhs.element.card.dueAt ?? .distantPast
                if left != right { return left < right }
                return lhs.offset < rhs.offset
            }
            .map { $0.element }
        let fresh = eligible.filter { $0.isNew }
        plan.dueCount = due.count
        plan.newCount = fresh.count
        let selected = Array(due.prefix(review.remainingReviews(at: date, calendar: calendar)))
            + Array(fresh.prefix(review.remainingNewCards(at: date, calendar: calendar)))
        let budget = Double(review.settings.sessionMinutes) * 60
        for entry in selected {
            let time = review.settings.estimatedTime(for: entry.card.turn)
            if !plan.items.isEmpty && plan.estimatedTime + time > budget { break }
            plan.items.append(ShadowingReviewItem(key: entry.key, turn: entry.card.turn, isNew: entry.isNew))
            plan.estimatedTime += time
        }
        return plan
    }

    public static func forecast(
        state: SpeakerShadowingState,
        map: SpeakerMapState,
        tracks: [AudioTrack],
        at date: Date,
        calendar: Calendar,
        days: Int = 7
    ) -> [ShadowingForecastDay] {
        let start = calendar.startOfDay(for: date)
        let all = unique(entries(state: state, map: map, tracks: tracks))
        return (0..<max(0, days)).compactMap { offset -> ShadowingForecastDay? in
            guard let day = calendar.date(byAdding: .day, value: offset, to: start),
                  let next = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
            let entries = all.filter { entry in
                guard !entry.isNew, let due = entry.card.dueAt else { return false }
                return due < next && (offset == 0 || due >= day)
            }.sorted { lhs, rhs in
                let left = lhs.card.dueAt ?? .distantPast
                let right = rhs.card.dueAt ?? .distantPast
                if left != right { return left < right }
                return lhs.key.id < rhs.key.id
            }
            return ShadowingForecastDay(date: day, entries: entries)
        }
    }

    public static func day(_ offset: Int, from date: Date, calendar: Calendar) throws -> Date {
        guard let result = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: date)) else {
            throw SpeakerMapError.invalid("Could not calculate the review date")
        }
        return result
    }

    public static func intervalDescription(_ rating: ShadowingRating, card: ShadowingCard, at date: Date) -> String {
        var next = card
        next.rate(rating, at: date)
        let seconds = (next.dueAt ?? date).timeIntervalSince(date)
        if seconds < 3600 { return "10 min" }
        let days = Int((seconds / 86_400).rounded())
        return days == 1 ? "1 day" : "\(days) days"
    }
}

public extension SpeakerShadowingState {
    func coachingContext(for key: ShadowingReviewKey) -> ShadowingCoachingContext {
        ShadowingCoachingContext(
            note: reviewCard(key)?.coachingNote,
            generation: decks.first(where: { $0.id == key.deckID })?.progressGeneration ?? 0
        )
    }

    var review: ShadowingDailyReviewState {
        get { dailyReview ?? ShadowingDailyReviewState() }
        set { dailyReview = newValue }
    }

    func reviewCard(_ key: ShadowingReviewKey) -> ShadowingCard? {
        decks.first(where: { $0.id == key.deckID })?.cards.first(where: { $0.id == key.cardID })
    }

    mutating func changeReviewCard(
        _ key: ShadowingReviewKey,
        _ body: (inout ShadowingCard) throws -> Void
    ) throws -> ShadowingReviewChange {
        guard let deckIndex = decks.firstIndex(where: { $0.id == key.deckID }),
              let cardIndex = decks[deckIndex].cards.firstIndex(where: { $0.id == key.cardID }) else {
            throw SpeakerMapError.invalid("This review card or its practice deck no longer exists")
        }
        let before = decks[deckIndex].cards[cardIndex]
        var after = before
        try body(&after)
        decks[deckIndex].cards[cardIndex] = after
        return ShadowingReviewChange(
            key: key,
            turn: before.turn,
            generation: decks[deckIndex].progressGeneration,
            before: ShadowingProgress(before),
            after: ShadowingProgress(after)
        )
    }
}
