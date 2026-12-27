import Foundation

public enum ShadowingCoachingFocus: String, Codable, CaseIterable, Identifiable, Sendable {
    case pronunciation
    case stress
    case rhythm
    case linking
    case intonation

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pronunciation: return "Pronunciation"
        case .stress: return "Word stress"
        case .rhythm: return "Rhythm and pauses"
        case .linking: return "Linking sounds"
        case .intonation: return "Intonation"
        }
    }

    public var prompt: String {
        switch self {
        case .pronunciation: return "Which sounds or words need clearer pronunciation?"
        case .stress: return "Which syllables or words should you emphasize?"
        case .rhythm: return "Where should you pause or slow down?"
        case .linking: return "Which words should you connect when speaking?"
        case .intonation: return "Where does the speaker's voice rise or fall?"
        }
    }
}

public struct ShadowingCoachingNote: Codable, Equatable, Sendable {
    public static let maximumLength = 1000

    public var focus: ShadowingCoachingFocus
    public var text: String
    public var createdAt: Date
    public var updatedAt: Date
    public var turn: SpeakerTurn
    public var identity: UUID? = nil
    public var revision: UUID? = nil
    public var restoredFrom: Int? = nil

    public init(focus: ShadowingCoachingFocus, text: String, createdAt: Date, updatedAt: Date, turn: SpeakerTurn) {
        self.focus = focus
        self.text = text
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.turn = turn
    }

    public static func normalized(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func validatedText(_ text: String) throws -> String {
        let value = normalized(text)
        guard !value.isEmpty else {
            throw SpeakerMapError.invalid("Write a coaching note before saving. Use Delete Note to remove a saved note.")
        }
        guard value.count <= maximumLength else {
            throw SpeakerMapError.invalid("A coaching note can contain up to 1,000 characters")
        }
        let hasControl = value.unicodeScalars.contains { scalar in
            scalar.properties.generalCategory == .control && scalar.value != 10 && scalar.value != 9
        }
        guard !hasControl else {
            throw SpeakerMapError.invalid("The coaching note contains unsupported control characters")
        }
        return value
    }

    public func validate() throws {
        guard try Self.validatedText(text) == text else {
            throw SpeakerMapError.invalid("The saved coaching note is not in a valid format")
        }
        guard createdAt.timeIntervalSinceReferenceDate.isFinite,
              updatedAt.timeIntervalSinceReferenceDate.isFinite else {
            throw SpeakerMapError.invalid("The saved coaching note contains an invalid date")
        }
        try turn.validate()
    }

    public var markdownLines: [String] {
        let parts = text.components(separatedBy: "\n")
        var lines = ["  - Coaching note (\(focus.title)): \(SpeakerToolText.clean(parts.first ?? ""))"]
        for part in parts.dropFirst() {
            let cleaned = SpeakerToolText.clean(part)
            if !cleaned.isEmpty {
                lines.append("    \(cleaned)")
            }
        }
        return lines
    }
}

public enum ShadowingCoachingFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case withNotes
    case withoutNotes
    case difficultWithoutNotes

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All cards"
        case .withNotes: return "Cards with coaching notes"
        case .withoutNotes: return "Cards without coaching notes"
        case .difficultWithoutNotes: return "Difficult cards without notes"
        }
    }
}

public struct ShadowingCoachingQuery: Equatable, Sendable {
    public var filter: ShadowingCoachingFilter = .all
    public var focus: ShadowingCoachingFocus?
    public var text = ""

    public init(filter: ShadowingCoachingFilter = .all, focus: ShadowingCoachingFocus? = nil, text: String = "") {
        self.filter = filter
        self.focus = focus
        self.text = text
    }

    private var terms: [String] {
        text.split(whereSeparator: { $0.isWhitespace }).map { SpeakerToolText.key(String($0)) }
    }

    public var isActive: Bool {
        filter != .all || focus != nil || !terms.isEmpty
    }

    public func matches(
        turn: SpeakerTurn,
        note: ShadowingCoachingNote?,
        difficult: Bool,
        episode: String,
        includeTranscript: Bool
    ) -> Bool {
        switch filter {
        case .all: break
        case .withNotes: if note == nil { return false }
        case .withoutNotes: if note != nil { return false }
        case .difficultWithoutNotes: if !difficult || note != nil { return false }
        }
        if let focus, note?.focus != focus { return false }
        let search = terms
        if search.isEmpty { return true }
        var fields = [turn.speaker, episode]
        if includeTranscript { fields.append(turn.text) }
        if let note {
            fields.append(note.text)
            fields.append(note.focus.title)
        }
        let haystack = SpeakerToolText.key(fields.joined(separator: " "))
        return search.allSatisfy { haystack.contains($0) }
    }
}

public extension SpeakerShadowingState {
    mutating func saveCoachingNote(
        _ text: String,
        focus: ShadowingCoachingFocus,
        for key: ShadowingReviewKey,
        expectedTurn: SpeakerTurn,
        expectedNote: ShadowingCoachingNote?,
        at date: Date
    ) throws {
        let value = try ShadowingCoachingNote.validatedText(text)
        guard date.timeIntervalSinceReferenceDate.isFinite else {
            throw SpeakerMapError.invalid("The coaching note date is invalid")
        }
        guard let deckIndex = decks.firstIndex(where: { $0.id == key.deckID }),
              let cardIndex = decks[deckIndex].cards.firstIndex(where: { $0.id == key.cardID }) else {
            throw SpeakerMapError.invalid("This card or its practice deck no longer exists")
        }
        let card = decks[deckIndex].cards[cardIndex]
        guard card.turn == expectedTurn else {
            throw SpeakerMapError.invalid("This card changed in Speaker Map. Close the editor and open the current card.")
        }
        guard card.coachingNote == expectedNote else {
            throw SpeakerMapError.invalid("This coaching note changed while you were editing it. Reload the saved note or cancel.")
        }
        if let existing = card.coachingNote, existing.text == value, existing.focus == focus, existing.turn == card.turn {
            return
        }
        var note = ShadowingCoachingNote(
            focus: focus,
            text: value,
            createdAt: card.coachingNote?.createdAt ?? date,
            updatedAt: date,
            turn: card.turn
        )
        if let existing = card.coachingNote {
            note.identity = existing.identity
        } else {
            note.identity = UUID()
        }
        note.revision = UUID()
        try decks[deckIndex].cards[cardIndex].archiveCoachingNote(at: date, end: .edited)
        decks[deckIndex].cards[cardIndex].coachingNote = note
    }

    mutating func deleteCoachingNote(for key: ShadowingReviewKey, expectedNote: ShadowingCoachingNote?, at date: Date = Date()) throws {
        guard let deckIndex = decks.firstIndex(where: { $0.id == key.deckID }),
              let cardIndex = decks[deckIndex].cards.firstIndex(where: { $0.id == key.cardID }) else {
            throw SpeakerMapError.invalid("This card or its practice deck no longer exists")
        }
        let existing = decks[deckIndex].cards[cardIndex].coachingNote
        guard existing == expectedNote else {
            throw SpeakerMapError.invalid("This coaching note changed while you were editing it. Reload the saved note or cancel.")
        }
        guard existing != nil else {
            throw SpeakerMapError.invalid("This card has no coaching note to delete")
        }
        try decks[deckIndex].cards[cardIndex].archiveCoachingNote(at: date, end: .deleted)
        decks[deckIndex].cards[cardIndex].coachingNote = nil
    }

    mutating func replaceCoachingNote(
        for key: ShadowingReviewKey,
        with note: ShadowingCoachingNote?,
        revisions: [ShadowingCoachingRevision]?
    ) {
        guard let deckIndex = decks.firstIndex(where: { $0.id == key.deckID }),
              let cardIndex = decks[deckIndex].cards.firstIndex(where: { $0.id == key.cardID }) else { return }
        decks[deckIndex].cards[cardIndex].coachingNote = note
        decks[deckIndex].cards[cardIndex].coachingRevisions = revisions
    }

    mutating func preserveCoachingNotes(from current: SpeakerShadowingState) {
        for deckIndex in decks.indices {
            guard let latest = current.decks.first(where: { $0.id == decks[deckIndex].id }) else { continue }
            for cardIndex in decks[deckIndex].cards.indices {
                let id = decks[deckIndex].cards[cardIndex].id
                if let card = latest.cards.first(where: { $0.id == id }) {
                    decks[deckIndex].cards[cardIndex].coachingNote = card.coachingNote
                    decks[deckIndex].cards[cardIndex].coachingRevisions = card.coachingRevisions
                }
            }
        }
    }
}

public extension ShadowingFocusedSummary {
    func filteredCards(_ query: ShadowingCoachingQuery, tracks: [AudioTrack], includeTranscript: Bool) -> [ShadowingFocusedCardSummary] {
        cards.filter { card in
            query.matches(
                turn: card.turn,
                note: card.coachingNote,
                difficult: card.outcome == .difficult,
                episode: tracks.first(where: { $0.id == card.turn.trackID })?.title ?? "Missing episode",
                includeTranscript: includeTranscript
            )
        }
    }
}
