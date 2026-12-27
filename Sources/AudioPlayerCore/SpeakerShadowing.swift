import Foundation

public enum ShadowingRating: String, Codable, CaseIterable, Identifiable, Sendable {
    case again
    case hard
    case good
    case easy

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .again: return "Again"
        case .hard: return "Hard"
        case .good: return "Good"
        case .easy: return "Easy"
        }
    }
}

public struct ShadowingSettings: Codable, Equatable, Sendable {
    public var repetitions = 2
    public var pauseMultiplier = 1.0
    public var automaticAdvance = false
    public var hideTranscript = true

    public init() {}

    public func validate() throws {
        guard (1...5).contains(repetitions) else {
            throw SpeakerMapError.invalid("Choose between 1 and 5 repetitions")
        }
        guard pauseMultiplier.isFinite, pauseMultiplier >= 0.5, pauseMultiplier <= 3 else {
            throw SpeakerMapError.invalid("Speaking time must be between 0.5 and 3 times the original turn")
        }
    }

    public func speakingTime(for turn: SpeakerTurn) -> TimeInterval {
        min(120, max(2, turn.duration * pauseMultiplier))
    }
}

public struct ShadowingCard: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID { turn.id }
    public var turn: SpeakerTurn
    public var note = ""
    public var attempts = 0
    public var streak = 0
    public var lastRating: ShadowingRating?
    public var dueAt: Date?
    public var suspended = false
    public var scheduledBeforePractice: Bool?
    public var coachingNote: ShadowingCoachingNote?
    public var coachingRevisions: [ShadowingCoachingRevision]? = nil

    public init(turn: SpeakerTurn) {
        self.turn = turn
    }

    public func isDue(at date: Date) -> Bool {
        !suspended && (dueAt == nil || (dueAt ?? date) <= date)
    }

    public mutating func rate(_ rating: ShadowingRating, at date: Date) {
        attempts += 1
        lastRating = rating
        let days: Double
        switch rating {
        case .again:
            streak = 0
            days = 0
        case .hard:
            streak = max(1, streak)
            days = 1
        case .good:
            streak += 1
            days = min(60, pow(2, Double(min(streak, 6) - 1)))
        case .easy:
            streak += 1
            days = min(90, 3 * pow(2, Double(min(streak, 6) - 1)))
        }
        dueAt = date.addingTimeInterval(days == 0 ? 600 : days * 86_400)
    }
}

public struct ShadowingDeck: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var name: String
    public var speaker: String
    public var settings = ShadowingSettings()
    public var cards: [ShadowingCard]
    public var progressGeneration = 0

    public init(id: UUID = UUID(), name: String, speaker: String, cards: [ShadowingCard]) {
        self.id = id
        self.name = name
        self.speaker = speaker
        self.cards = cards
    }

    public func validate() throws {
        guard !name.isEmpty, name == SpeakerToolText.clean(name), name.count <= 100 else {
            throw SpeakerMapError.invalid("Enter a practice deck name of 1 to 100 characters")
        }
        guard !speaker.isEmpty, speaker.count <= 80 else {
            throw SpeakerMapError.invalid("Choose a speaker")
        }
        try settings.validate()
        guard cards.count <= 500, Set(cards.map { $0.id }).count == cards.count else {
            throw SpeakerMapError.invalid("A practice deck can contain up to 500 different speaker turns")
        }
        for card in cards {
            try card.turn.validate()
            try card.coachingNote?.validate()
            try card.validateCoachingRevisions()
            guard card.note.count <= 2000, card.attempts >= 0, card.streak >= 0,
                  card.dueAt?.timeIntervalSinceReferenceDate.isFinite ?? true else {
                throw SpeakerMapError.invalid("A practice card contains invalid progress or a note longer than 2,000 characters")
            }
        }
    }
}

public struct SpeakerShadowingState: StudyPersistedState {
    public var decks: [ShadowingDeck] = []
    public var selectedDeckID: UUID?
    public var dailyReview: ShadowingDailyReviewState?

    public init() {}

    public func validate() throws {
        guard decks.count <= 100, Set(decks.map { $0.id }).count == decks.count else {
            throw SpeakerMapError.invalid("You can save up to 100 different practice decks")
        }
        var names = Set<String>()
        for deck in decks {
            try deck.validate()
            guard names.insert(SpeakerToolText.key(deck.name)).inserted else {
                throw SpeakerMapError.invalid("A practice deck already uses this name")
            }
        }
        try dailyReview?.validate()
        if let selectedDeckID, !decks.contains(where: { $0.id == selectedDeckID }) {
            throw SpeakerMapError.invalid("The selected practice deck no longer exists")
        }
    }

    public static func candidates(
        speaker: String,
        map: SpeakerMapState,
        tracks: [AudioTrack],
        aliases: SpeakerSearchState,
        maximumDuration: TimeInterval
    ) throws -> [SpeakerTurn] {
        let name = SpeakerToolText.clean(speaker)
        guard !name.isEmpty else {
            throw SpeakerMapError.invalid("Choose a speaker")
        }
        guard maximumDuration.isFinite, maximumDuration >= 1, maximumDuration <= 120 else {
            throw SpeakerMapError.invalid("Maximum turn length must be between 1 and 120 seconds")
        }
        let available = Dictionary(tracks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let key = SpeakerToolText.key(aliases.canonical(name))
        return SpeakerToolText.orderedTurns(map, tracks: tracks).filter { turn in
            guard let track = available[turn.trackID] else { return false }
            return SpeakerToolText.key(aliases.canonical(turn.speaker)) == key
                && turn.duration <= maximumDuration
                && (track.duration == 0 || turn.end <= track.duration)
        }
    }

    public mutating func modifyDeck(_ id: UUID, _ body: (inout ShadowingDeck) throws -> Void) throws {
        guard let index = decks.firstIndex(where: { $0.id == id }) else {
            throw SpeakerMapError.invalid("This practice deck no longer exists")
        }
        var next = self
        try body(&next.decks[index])
        try next.validate()
        self = next
    }

    public static func markdown(_ deck: ShadowingDeck, tracks: [AudioTrack]) -> String {
        guard !deck.cards.isEmpty else { return "" }
        var lines = ["# " + SpeakerToolText.clean(deck.name), "", "Speaker: " + SpeakerToolText.clean(deck.speaker), ""]
        for card in deck.cards {
            let title = tracks.first(where: { $0.id == card.turn.trackID })?.title ?? "Missing episode"
            let rating = card.lastRating?.title ?? "Not practiced"
            let text = card.turn.text.isEmpty ? "(No transcript)" : SpeakerToolText.clean(card.turn.text)
            lines.append("- \(SpeakerToolText.clean(title)) \(SpeakerMapTime.format(card.turn.start))–\(SpeakerMapTime.format(card.turn.end)): \(text)")
            lines.append("  - \(rating), \(card.attempts) attempts" + (card.suspended ? ", suspended" : ""))
            if !card.note.isEmpty {
                lines.append("  - Note: " + SpeakerToolText.clean(card.note))
            }
            if let coaching = card.coachingNote {
                lines.append(contentsOf: coaching.markdownLines)
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
