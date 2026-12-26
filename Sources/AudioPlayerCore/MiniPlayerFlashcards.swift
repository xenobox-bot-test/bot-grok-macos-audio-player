import Foundation

public enum MiniPlayerFlashcardError: Error, Equatable, LocalizedError {
    case emptyQuestion
    case emptyAnswer
    case tooLong
    case duplicate
    case missingCard
    case answerHidden
    case notDue

    public var errorDescription: String? {
        switch self {
        case .emptyQuestion: return "Enter a question for the flashcard"
        case .emptyAnswer: return "Enter an answer for the flashcard"
        case .tooLong: return "Questions can have up to 500 characters and answers up to 2,000 characters"
        case .duplicate: return "This flashcard already exists"
        case .missingCard: return "This flashcard no longer exists"
        case .answerHidden: return "Reveal the answer before rating the flashcard"
        case .notDue: return "This flashcard is not due for review yet"
        }
    }
}

public enum MiniPlayerFlashcardRating: String, CaseIterable, Equatable, Sendable, Identifiable {
    case again
    case good
    case easy

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .again: return "Again"
        case .good: return "Good"
        case .easy: return "Easy"
        }
    }
}

public enum MiniPlayerFlashcardScope: String, Codable, CaseIterable, Equatable, Sendable, Identifiable {
    case allEpisodes
    case currentEpisode

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .allEpisodes: return "All Episodes"
        case .currentEpisode: return "Current Episode"
        }
    }
}

public struct MiniPlayerFlashcardDraft: Equatable, Sendable {
    public var editingID: UUID?
    public var trackID: UUID?
    public var episodeTitle: String?
    public var position: TimeInterval?
    public var question: String
    public var answer: String

    public init(
        editingID: UUID? = nil,
        trackID: UUID? = nil,
        episodeTitle: String? = nil,
        position: TimeInterval? = nil,
        question: String = "",
        answer: String = ""
    ) {
        self.editingID = editingID
        self.trackID = trackID
        self.episodeTitle = episodeTitle
        self.position = position
        self.question = question
        self.answer = answer
    }
}

public struct MiniPlayerFlashcard: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public var trackID: UUID?
    public var episodeTitle: String?
    public var position: TimeInterval?
    public var question: String
    public var answer: String
    public var level: Int
    public var dueAt: Date
    public var reviewCount: Int
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        trackID: UUID?,
        episodeTitle: String?,
        position: TimeInterval?,
        question: String,
        answer: String,
        level: Int = 0,
        dueAt: Date,
        reviewCount: Int = 0,
        createdAt: Date
    ) {
        self.id = id
        self.trackID = trackID
        self.episodeTitle = episodeTitle
        self.position = position
        self.question = question
        self.answer = answer
        self.level = level
        self.dueAt = dueAt
        self.reviewCount = reviewCount
        self.createdAt = createdAt
    }

    public var draft: MiniPlayerFlashcardDraft {
        MiniPlayerFlashcardDraft(
            editingID: id,
            trackID: trackID,
            episodeTitle: episodeTitle,
            position: position,
            question: question,
            answer: answer
        )
    }

    public func rated(_ rating: MiniPlayerFlashcardRating, now: Date) -> MiniPlayerFlashcard {
        var result = self
        let current = min(max(level, 0), MiniPlayerFlashcards.intervalDays.count)
        switch rating {
        case .again:
            result.level = 0
            result.dueAt = now.addingTimeInterval(600)
        case .good:
            result.level = min(current + 1, MiniPlayerFlashcards.intervalDays.count)
            result.dueAt = now.addingTimeInterval(TimeInterval(MiniPlayerFlashcards.intervalDays[result.level - 1]) * 86_400)
        case .easy:
            result.level = min(current + 2, MiniPlayerFlashcards.intervalDays.count)
            result.dueAt = now.addingTimeInterval(TimeInterval(MiniPlayerFlashcards.intervalDays[result.level - 1]) * 86_400)
        }
        result.reviewCount = min(max(reviewCount, 0), 1_000_000) + 1
        return result
    }

    public func ratingTitle(_ rating: MiniPlayerFlashcardRating, now: Date) -> String {
        let next = rated(rating, now: now)
        if rating == .again {
            return "\(rating.title) (10 min)"
        }
        let days = MiniPlayerFlashcards.intervalDays[next.level - 1]
        return "\(rating.title) (\(days) \(days == 1 ? "day" : "days"))"
    }
}

public struct MiniPlayerFlashcardDeck: Codable, Equatable, Sendable {
    public var cards: [MiniPlayerFlashcard]
    public var scope: MiniPlayerFlashcardScope

    public init(cards: [MiniPlayerFlashcard] = [], scope: MiniPlayerFlashcardScope = .allEpisodes) {
        self.cards = cards
        self.scope = scope
    }
}

public enum MiniPlayerFlashcards {
    public static let intervalDays = [1, 3, 7, 14, 30, 60]

    private static let commonWords: Set<String> = [
        "about", "after", "again", "also", "because", "been", "before", "could", "from",
        "have", "here", "into", "just", "more", "some", "than", "that", "their", "them",
        "then", "there", "these", "they", "this", "those", "very", "were", "what", "when",
        "where", "which", "while", "will", "with", "would", "your", "today"
    ]

    public static func draft(
        from cue: TranscriptCue,
        trackID: UUID,
        episodeTitle: String
    ) throws -> MiniPlayerFlashcardDraft {
        let text = MiniPlayerTranscriptList.singleLine(cue.text)
        guard !text.isEmpty else { throw MiniPlayerFlashcardError.emptyAnswer }
        var words = text.split(separator: " ").map(String.init)
        var bestIndex: Int?
        var bestCount = 0
        for (index, word) in words.enumerated() {
            let trimmed = word.trimmingCharacters(in: .punctuationCharacters)
            let count = trimmed.filter { $0.isLetter || $0.isNumber }.count
            guard count >= 4, !commonWords.contains(trimmed.lowercased()) else { continue }
            if count > bestCount {
                bestIndex = index
                bestCount = count
            }
        }
        let question: String
        if let index = bestIndex {
            let word = words[index]
            let trimmed = word.trimmingCharacters(in: .punctuationCharacters)
            if let range = word.range(of: trimmed) {
                words[index] = word.replacingCharacters(in: range, with: "_____")
            }
            question = "Fill in the blank: " + words.joined(separator: " ")
        } else {
            question = "What was said at \(MiniPlayerTimeText.clock(cue.startTime)) in \(episodeTitle)?"
        }
        return MiniPlayerFlashcardDraft(
            trackID: trackID,
            episodeTitle: episodeTitle,
            position: cue.startTime.isFinite ? max(0, cue.startTime) : 0,
            question: String(question.prefix(500)),
            answer: text
        )
    }

    public static func saving(_ draft: MiniPlayerFlashcardDraft, in deck: MiniPlayerFlashcardDeck, now: Date) throws -> MiniPlayerFlashcardDeck {
        let question = MiniPlayerTranscriptList.singleLine(draft.question)
        let answer = MiniPlayerTranscriptList.singleLine(draft.answer)
        guard !question.isEmpty else { throw MiniPlayerFlashcardError.emptyQuestion }
        guard !answer.isEmpty else { throw MiniPlayerFlashcardError.emptyAnswer }
        guard question.count <= 500, answer.count <= 2000 else { throw MiniPlayerFlashcardError.tooLong }
        let duplicate = deck.cards.contains { card in
            card.id != draft.editingID
                && card.trackID == draft.trackID
                && TranscriptSearch.normalized(card.question) == TranscriptSearch.normalized(question)
                && TranscriptSearch.normalized(card.answer) == TranscriptSearch.normalized(answer)
        }
        guard !duplicate else { throw MiniPlayerFlashcardError.duplicate }
        var result = deck
        if let id = draft.editingID {
            guard let index = result.cards.firstIndex(where: { $0.id == id }) else {
                throw MiniPlayerFlashcardError.missingCard
            }
            let changed = result.cards[index].question != question || result.cards[index].answer != answer
            result.cards[index].question = question
            result.cards[index].answer = answer
            if changed {
                result.cards[index].level = 0
                result.cards[index].dueAt = now
            }
        } else {
            result.cards.append(MiniPlayerFlashcard(
                trackID: draft.trackID,
                episodeTitle: draft.episodeTitle,
                position: draft.position,
                question: question,
                answer: answer,
                dueAt: now,
                createdAt: now
            ))
        }
        return result
    }

    public static func scoped(_ deck: MiniPlayerFlashcardDeck, currentTrackID: UUID?) -> [MiniPlayerFlashcard] {
        switch deck.scope {
        case .allEpisodes:
            return deck.cards
        case .currentEpisode:
            guard let currentTrackID else { return [] }
            return deck.cards.filter { $0.trackID == currentTrackID }
        }
    }

    public static func due(_ cards: [MiniPlayerFlashcard], now: Date) -> [MiniPlayerFlashcard] {
        cards.enumerated()
            .filter { $0.element.dueAt <= now }
            .sorted { lhs, rhs in
                if lhs.element.dueAt != rhs.element.dueAt {
                    return lhs.element.dueAt < rhs.element.dueAt
                }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    public static func matching(_ cards: [MiniPlayerFlashcard], search: String) -> [MiniPlayerFlashcard] {
        let needle = TranscriptSearch.normalized(search)
        guard !needle.isEmpty else { return cards }
        return cards.filter { card in
            [card.question, card.answer, card.episodeTitle ?? ""].contains {
                TranscriptSearch.normalized($0).contains(needle)
            }
        }
    }
}
