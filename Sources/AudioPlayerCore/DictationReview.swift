import Foundation

public protocol StudyPersistedState: Codable, Equatable, Sendable {
    init()
    func validate() throws
}

public final class StudyFileStore<Value: StudyPersistedState> {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public var backupURL: URL {
        fileURL.appendingPathExtension("corrupt")
    }

    private func decode(_ data: Data) throws -> Value {
        let value = try JSONDecoder().decode(Value.self, from: data)
        try value.validate()
        return value
    }

    public func load() throws -> Value? {
        let manager = FileManager.default
        guard manager.fileExists(atPath: fileURL.path) else { return nil }
        return try decode(Data(contentsOf: fileURL))
    }

    public func save(_ value: Value) throws {
        try value.validate()
        let manager = FileManager.default
        try manager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(value)
        if manager.fileExists(atPath: fileURL.path) {
            let existing = try Data(contentsOf: fileURL)
            do {
                _ = try decode(existing)
            } catch {
                try existing.write(to: backupURL, options: .atomic)
            }
        }
        try data.write(to: fileURL, options: .atomic)
    }
}

public enum DictationReviewError: Error, Equatable, LocalizedError {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        }
    }
}

public enum DictationReviewGrade: String, Codable, CaseIterable, Sendable, Identifiable {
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

public struct DictationReviewAttempt: Codable, Equatable, Sendable {
    public let trackID: UUID
    public let episodeTitle: String
    public let lineID: String
    public let startTime: TimeInterval
    public let endTime: TimeInterval
    public let text: String
    public let answer: String
    public let revealed: Bool
    public let attemptNumber: Int
    public let date: Date

    public init(trackID: UUID, episodeTitle: String, lineID: String, startTime: TimeInterval, endTime: TimeInterval, text: String, answer: String, revealed: Bool, attemptNumber: Int, date: Date) {
        self.trackID = trackID
        self.episodeTitle = episodeTitle
        self.lineID = lineID
        self.startTime = startTime
        self.endTime = endTime
        self.text = text
        self.answer = answer
        self.revealed = revealed
        self.attemptNumber = attemptNumber
        self.date = date
    }

    public var sourceKey: String {
        "\(trackID.uuidString)|\(attemptNumber)|\(revealed)|\(date.timeIntervalSinceReferenceDate)|\(lineID)"
    }
}

public struct DictationReviewCard: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let key: String
    public let trackID: UUID?
    public var episodeTitle: String
    public var startTime: TimeInterval
    public var endTime: TimeInterval
    public var target: String
    public var context: String
    public var previousAnswer: String
    public var createdAt: Date
    public var dueAt: Date
    public var lastReviewedAt: Date?
    public var intervalDays: Double
    public var ease: Double
    public var repetitions: Int
    public var lapses: Int
    public var occurrences: Int
    public var suspended: Bool
    public var note: String

    public init(id: UUID = UUID(), key: String, trackID: UUID?, episodeTitle: String, startTime: TimeInterval, endTime: TimeInterval, target: String, context: String, previousAnswer: String, createdAt: Date) {
        self.id = id
        self.key = key
        self.trackID = trackID
        self.episodeTitle = episodeTitle
        self.startTime = startTime
        self.endTime = endTime
        self.target = target
        self.context = context
        self.previousAnswer = previousAnswer
        self.createdAt = createdAt
        self.dueAt = createdAt
        self.lastReviewedAt = nil
        self.intervalDays = 0
        self.ease = 2.5
        self.repetitions = 0
        self.lapses = 0
        self.occurrences = 1
        self.suspended = false
        self.note = ""
    }

    public var isMastered: Bool {
        repetitions >= 4 && intervalDays >= 21
    }

    public func isDue(at date: Date) -> Bool {
        !suspended && dueAt <= date
    }

    public var maskedContext: String {
        guard let range = context.range(of: target, options: [.caseInsensitive]) else {
            return "Type the missing words"
        }
        let count = max(1, DictationPractice.words(target).count)
        return context.replacingCharacters(in: range, with: Array(repeating: "_____", count: count).joined(separator: " "))
    }
}

public struct DictationReviewSettings: Codable, Equatable, Sendable {
    public var sessionSize: Int
    public var dailyLimit: Int
    public var collectAutomatically: Bool

    public init(sessionSize: Int = 10, dailyLimit: Int = 50, collectAutomatically: Bool = true) {
        self.sessionSize = sessionSize
        self.dailyLimit = dailyLimit
        self.collectAutomatically = collectAutomatically
    }
}

public struct DictationReviewFeedback: Codable, Equatable, Sendable {
    public let answer: String
    public let correct: Bool
    public let revealed: Bool

    public init(answer: String, correct: Bool, revealed: Bool) {
        self.answer = answer
        self.correct = correct
        self.revealed = revealed
    }
}

public struct DictationReviewSession: Codable, Equatable, Sendable {
    public var cardIDs: [UUID]
    public var index: Int
    public var startedAt: Date
    public var completed: Int
    public var correct: Int
    public var draft: String
    public var usedHint: Bool
    public var feedback: DictationReviewFeedback?

    public init(cardIDs: [UUID], startedAt: Date) {
        self.cardIDs = cardIDs
        self.index = 0
        self.startedAt = startedAt
        self.completed = 0
        self.correct = 0
        self.draft = ""
        self.usedHint = false
        self.feedback = nil
    }

    public var currentCardID: UUID? {
        cardIDs.indices.contains(index) ? cardIDs[index] : nil
    }

    public var isFinished: Bool {
        index >= cardIDs.count
    }
}

public struct DictationReviewRecord: Codable, Equatable, Sendable, Identifiable {
    public let id: UUID
    public let cardID: UUID
    public let date: Date
    public let grade: DictationReviewGrade
    public let correct: Bool

    public init(id: UUID = UUID(), cardID: UUID, date: Date, grade: DictationReviewGrade, correct: Bool) {
        self.id = id
        self.cardID = cardID
        self.date = date
        self.grade = grade
        self.correct = correct
    }
}

public struct DictationReviewUndo: Codable, Equatable, Sendable {
    public let card: DictationReviewCard
    public let session: DictationReviewSession
    public let recordID: UUID

    public init(card: DictationReviewCard, session: DictationReviewSession, recordID: UUID) {
        self.card = card
        self.session = session
        self.recordID = recordID
    }
}

public struct DictationReviewState: StudyPersistedState {
    public var cards: [DictationReviewCard]
    public var settings: DictationReviewSettings
    public var session: DictationReviewSession?
    public var records: [DictationReviewRecord]
    public var processedSources: [String]
    public var undo: DictationReviewUndo?

    public init() {
        cards = []
        settings = DictationReviewSettings()
        session = nil
        records = []
        processedSources = []
        undo = nil
    }

    public func card(_ id: UUID) -> DictationReviewCard? {
        cards.first { $0.id == id }
    }

    public var currentCard: DictationReviewCard? {
        guard let id = session?.currentCardID else { return nil }
        return card(id)
    }

    public func validate() throws {
        guard (1...50).contains(settings.sessionSize), (1...500).contains(settings.dailyLimit) else {
            throw DictationReviewError.invalid("Choose a session size from 1 to 50 and a daily limit from 1 to 500")
        }
        guard cards.count <= 2_000 else {
            throw DictationReviewError.invalid("The review collection can hold up to 2,000 cards. Remove some cards first")
        }
        guard Set(cards.map(\.id)).count == cards.count, Set(cards.map(\.key)).count == cards.count else {
            throw DictationReviewError.invalid("The saved review collection contains duplicate cards")
        }
        for card in cards {
            guard !card.target.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  card.target.count <= 1_000, card.context.count <= 5_000,
                  card.note.count <= 1_000,
                  card.startTime.isFinite, card.endTime.isFinite,
                  card.startTime >= 0, card.endTime >= card.startTime,
                  card.intervalDays.isFinite, card.intervalDays >= 0, card.intervalDays <= 365,
                  card.ease.isFinite, card.ease >= 1.3, card.ease <= 3.0,
                  card.repetitions >= 0, card.lapses >= 0, card.occurrences >= 1,
                  card.createdAt.timeIntervalSinceReferenceDate.isFinite,
                  card.dueAt.timeIntervalSinceReferenceDate.isFinite else {
                throw DictationReviewError.invalid("A saved review card contains invalid data")
            }
        }
        if let session {
            let ids = Set(cards.map(\.id))
            guard session.index >= 0, session.index <= session.cardIDs.count,
                  Set(session.cardIDs).count == session.cardIDs.count,
                  session.cardIDs.allSatisfy({ ids.contains($0) }),
                  session.draft.count <= 2_000,
                  session.completed >= 0, session.correct >= 0 else {
                throw DictationReviewError.invalid("The saved review session is invalid")
            }
        }
    }

    public func dueCards(at date: Date, trackID: UUID? = nil) -> [DictationReviewCard] {
        cards.filter { card in
            card.isDue(at: date) && (trackID == nil || card.trackID == trackID)
        }.sorted { lhs, rhs in
            if lhs.dueAt != rhs.dueAt { return lhs.dueAt < rhs.dueAt }
            if lhs.lapses != rhs.lapses { return lhs.lapses > rhs.lapses }
            if lhs.occurrences != rhs.occurrences { return lhs.occurrences > rhs.occurrences }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }

    public func reviewedCount(on date: Date, calendar: Calendar = .current) -> Int {
        records.filter { calendar.isDate($0.date, inSameDayAs: date) }.count
    }

    public static func normalized(_ text: String) -> String {
        DictationPractice.words(text).joined(separator: " ").lowercased()
    }

    private struct Extracted {
        let target: String
        let previous: String
    }

    private static func extract(_ attempt: DictationReviewAttempt, preferences: DictationPreferences) throws -> [Extracted] {
        let allWords = DictationPractice.words(attempt.text, preferences: preferences)
        guard !allWords.isEmpty else {
            throw DictationReviewError.invalid("This dictation line has no words to review")
        }
        if attempt.revealed {
            var output: [Extracted] = []
            var start = 0
            while start < allWords.count {
                let end = min(allWords.count, start + 12)
                let target = allWords[start..<end].joined(separator: " ")
                output.append(Extracted(target: String(target.prefix(1_000)), previous: attempt.answer))
                start = end
            }
            return output
        }
        let result = try DictationPractice.evaluate(expected: attempt.text, answer: attempt.answer, preferences: preferences)
        let differences = result.differences
        var output: [Extracted] = []
        var index = 0
        while index < differences.count {
            let difference = differences[index]
            if difference.kind == .correct {
                index += 1
                continue
            }
            let start = index
            var expected: [String] = []
            var actual: [String] = []
            while index < differences.count && differences[index].kind != .correct {
                if let word = differences[index].expected { expected.append(word) }
                if let word = differences[index].actual { actual.append(word) }
                index += 1
            }
            if expected.isEmpty {
                var neighbors: [String] = []
                if start > 0, let before = differences[start - 1].expected {
                    neighbors.append(before)
                }
                if index < differences.count, let after = differences[index].expected {
                    neighbors.append(after)
                }
                expected = neighbors.isEmpty ? Array(allWords.prefix(12)) : neighbors
            }
            var offset = 0
            while offset < expected.count {
                let end = min(expected.count, offset + 12)
                output.append(Extracted(
                    target: String(expected[offset..<end].joined(separator: " ").prefix(1_000)),
                    previous: String(actual.joined(separator: " ").prefix(2_000))
                ))
                offset = end
            }
        }
        return output
    }

    @discardableResult
    public mutating func collect(_ attempt: DictationReviewAttempt, preferences: DictationPreferences = DictationPreferences()) throws -> Int {
        guard !processedSources.contains(attempt.sourceKey) else { return 0 }
        guard attempt.startTime.isFinite, attempt.endTime.isFinite,
              attempt.startTime >= 0, attempt.endTime > attempt.startTime,
              attempt.date.timeIntervalSinceReferenceDate.isFinite else {
            throw DictationReviewError.invalid("The dictation attempt has invalid timing")
        }
        let extracted = try Self.extract(attempt, preferences: preferences)
        var next = self
        var added = 0
        for item in extracted {
            let normalized = Self.normalized(item.target)
            guard !normalized.isEmpty else { continue }
            let key = "\(attempt.trackID.uuidString)|\(normalized)"
            if let index = next.cards.firstIndex(where: { $0.key == key }) {
                next.cards[index].occurrences = min(next.cards[index].occurrences, 1_000_000) + 1
                next.cards[index].previousAnswer = item.previous
                next.cards[index].episodeTitle = attempt.episodeTitle
                next.cards[index].context = String(attempt.text.prefix(5_000))
                next.cards[index].startTime = attempt.startTime
                next.cards[index].endTime = attempt.endTime
                next.cards[index].dueAt = min(next.cards[index].dueAt, attempt.date)
                next.cards[index].repetitions = 0
                next.cards[index].intervalDays = 0
                next.cards[index].ease = max(1.3, next.cards[index].ease - 0.1)
            } else {
                next.cards.append(DictationReviewCard(
                    key: key,
                    trackID: attempt.trackID,
                    episodeTitle: attempt.episodeTitle,
                    startTime: attempt.startTime,
                    endTime: attempt.endTime,
                    target: item.target,
                    context: String(attempt.text.prefix(5_000)),
                    previousAnswer: item.previous,
                    createdAt: attempt.date
                ))
                added += 1
            }
        }
        next.processedSources.append(attempt.sourceKey)
        if next.processedSources.count > 5_000 {
            next.processedSources.removeFirst(next.processedSources.count - 5_000)
        }
        if !extracted.isEmpty {
            next.undo = nil
        }
        try next.validate()
        self = next
        return added
    }

    @discardableResult
    public mutating func addManual(target: String, context: String, trackID: UUID?, episodeTitle: String, now: Date) throws -> UUID {
        let cleaned = target.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = Self.normalized(cleaned)
        guard !normalized.isEmpty, cleaned.count <= 1_000, DictationPractice.words(cleaned).count <= 100 else {
            throw DictationReviewError.invalid("Enter a word or phrase with up to 100 words and 1,000 characters")
        }
        let cleanedContext = context.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleanedContext.count <= 5_000 else {
            throw DictationReviewError.invalid("The context can have up to 5,000 characters")
        }
        let key = "\(trackID?.uuidString ?? "manual")|\(normalized)"
        guard !cards.contains(where: { $0.key == key }) else {
            throw DictationReviewError.invalid("This word or phrase is already in the review collection")
        }
        let card = DictationReviewCard(
            key: key,
            trackID: trackID,
            episodeTitle: episodeTitle,
            startTime: 0,
            endTime: 0,
            target: cleaned,
            context: cleanedContext.isEmpty ? cleaned : cleanedContext,
            previousAnswer: "",
            createdAt: now
        )
        var next = self
        next.cards.append(card)
        try next.validate()
        self = next
        return card.id
    }

    public mutating func startSession(now: Date, trackID: UUID? = nil, calendar: Calendar = .current) throws {
        if let session, !session.isFinished {
            throw DictationReviewError.invalid("Finish or end the current review session first")
        }
        let remaining = settings.dailyLimit - reviewedCount(on: now, calendar: calendar)
        guard remaining > 0 else {
            throw DictationReviewError.invalid("You reached today's review limit. Increase the daily limit or return tomorrow")
        }
        let due = dueCards(at: now, trackID: trackID)
        guard !due.isEmpty else {
            throw DictationReviewError.invalid("No review cards are due right now")
        }
        let selected = due.prefix(min(settings.sessionSize, remaining)).map(\.id)
        session = DictationReviewSession(cardIDs: selected, startedAt: now)
        undo = nil
    }

    public mutating func checkAnswer(_ answer: String, reveal: Bool = false) throws {
        guard var session, let card = currentCard else {
            throw DictationReviewError.invalid("Start a review session first")
        }
        guard session.feedback == nil else {
            throw DictationReviewError.invalid("Choose how well you remembered this card")
        }
        if reveal {
            session.feedback = DictationReviewFeedback(answer: String(answer.prefix(2_000)), correct: false, revealed: true)
        } else {
            let result = try DictationPractice.evaluate(
                expected: card.target,
                answer: answer,
                preferences: DictationPreferences(ignoreCase: true, ignorePunctuation: true, passingPercentage: 100)
            )
            session.feedback = DictationReviewFeedback(
                answer: answer,
                correct: result.differences.allSatisfy { $0.kind == .correct },
                revealed: false
            )
        }
        session.draft = String(answer.prefix(2_000))
        self.session = session
    }

    public var allowedGrades: [DictationReviewGrade] {
        guard let session, let feedback = session.feedback, session.currentCardID != nil else { return [] }
        if !feedback.correct || feedback.revealed { return [.again] }
        if session.usedHint { return [.hard] }
        return [.hard, .good, .easy]
    }

    public static func scheduled(_ card: DictationReviewCard, grade: DictationReviewGrade, now: Date) -> DictationReviewCard {
        var result = card
        result.lastReviewedAt = now
        switch grade {
        case .again:
            result.repetitions = 0
            result.lapses = min(result.lapses, 1_000_000) + 1
            result.intervalDays = 0
            result.ease = max(1.3, result.ease - 0.2)
            result.dueAt = now.addingTimeInterval(600)
            return result
        case .hard:
            result.intervalDays = result.repetitions == 0 ? 1 : max(result.intervalDays + 1, result.intervalDays * 1.2)
            result.ease = max(1.3, result.ease - 0.15)
        case .good:
            if result.repetitions == 0 {
                result.intervalDays = 1
            } else if result.repetitions == 1 {
                result.intervalDays = 3
            } else {
                result.intervalDays = max(result.intervalDays + 1, result.intervalDays * result.ease)
            }
        case .easy:
            result.intervalDays = result.repetitions == 0 ? 3 : max(result.intervalDays + 2, result.intervalDays * result.ease * 1.3)
            result.ease = min(3.0, result.ease + 0.15)
        }
        result.intervalDays = min(365, result.intervalDays)
        result.repetitions = min(result.repetitions, 1_000_000) + 1
        result.dueAt = now.addingTimeInterval(result.intervalDays * 86_400)
        return result
    }

    public mutating func grade(_ grade: DictationReviewGrade, now: Date, calendar: Calendar = .current) throws {
        guard var session, let card = currentCard, let feedback = session.feedback,
              let index = cards.firstIndex(where: { $0.id == card.id }) else {
            throw DictationReviewError.invalid("Check or reveal the answer before scheduling this card")
        }
        guard allowedGrades.contains(grade) else {
            throw DictationReviewError.invalid("That rating is not available for this answer")
        }
        guard reviewedCount(on: now, calendar: calendar) < settings.dailyLimit else {
            throw DictationReviewError.invalid("You reached today's review limit. Increase the daily limit or return tomorrow")
        }
        let previousSession = session
        cards[index] = Self.scheduled(card, grade: grade, now: now)
        let record = DictationReviewRecord(cardID: card.id, date: now, grade: grade, correct: feedback.correct)
        records.append(record)
        if records.count > 5_000 {
            records.removeFirst(records.count - 5_000)
        }
        session.completed += 1
        if feedback.correct { session.correct += 1 }
        session.index += 1
        session.draft = ""
        session.usedHint = false
        session.feedback = nil
        self.session = session
        undo = DictationReviewUndo(card: card, session: previousSession, recordID: record.id)
    }

    public mutating func undoLastReview() throws {
        guard let undo, let index = cards.firstIndex(where: { $0.id == undo.card.id }),
              undo.session.cardIDs.allSatisfy({ id in cards.contains(where: { $0.id == id }) }) else {
            throw DictationReviewError.invalid("There is no review to undo")
        }
        cards[index] = undo.card
        session = undo.session
        records.removeAll { $0.id == undo.recordID }
        self.undo = nil
    }

    public mutating func removeCard(_ id: UUID) throws {
        guard cards.contains(where: { $0.id == id }) else {
            throw DictationReviewError.invalid("This review card no longer exists")
        }
        cards.removeAll { $0.id == id }
        removeFromSession(id)
        undo = nil
    }

    private mutating func removeFromSession(_ id: UUID) {
        guard var session, let position = session.cardIDs.firstIndex(of: id) else { return }
        session.cardIDs.remove(at: position)
        if position < session.index {
            session.index -= 1
        } else if position == session.index {
            session.draft = ""
            session.feedback = nil
            session.usedHint = false
        }
        self.session = session
    }

    public mutating func setSuspended(_ id: UUID, suspended: Bool) throws {
        guard let index = cards.firstIndex(where: { $0.id == id }) else {
            throw DictationReviewError.invalid("This review card no longer exists")
        }
        cards[index].suspended = suspended
        if suspended, let session, let position = session.cardIDs.firstIndex(of: id), position >= session.index {
            removeFromSession(id)
        }
        undo = nil
    }

    public mutating func updateNote(_ id: UUID, note: String) throws {
        guard let index = cards.firstIndex(where: { $0.id == id }) else {
            throw DictationReviewError.invalid("This review card no longer exists")
        }
        guard note.count <= 1_000 else {
            throw DictationReviewError.invalid("Notes can have up to 1,000 characters")
        }
        cards[index].note = note
        undo = nil
    }

    public mutating func postpone(_ id: UUID, days: Int, now: Date) throws {
        guard (1...30).contains(days) else {
            throw DictationReviewError.invalid("Postpone a card by 1 to 30 days")
        }
        guard let index = cards.firstIndex(where: { $0.id == id }) else {
            throw DictationReviewError.invalid("This review card no longer exists")
        }
        cards[index].dueAt = now.addingTimeInterval(Double(days) * 86_400)
        if let session, let position = session.cardIDs.firstIndex(of: id), position >= session.index {
            removeFromSession(id)
        }
        undo = nil
    }

    public func markdown() -> String {
        func clean(_ value: String) -> String {
            value.components(separatedBy: .newlines).joined(separator: " ")
        }
        let formatter = ISO8601DateFormatter()
        var output = ["# Dictation Mistake Review", ""]
        for card in cards {
            output.append("## \(clean(card.target))")
            output.append("")
            output.append("- Episode: \(clean(card.episodeTitle))")
            output.append("- Context: \(clean(card.context))")
            if !card.previousAnswer.isEmpty {
                output.append("- Previous answer: \(clean(card.previousAnswer))")
            }
            output.append("- Next review: \(card.suspended ? "Suspended" : formatter.string(from: card.dueAt))")
            output.append("- Successful reviews: \(card.repetitions)")
            if !card.note.isEmpty {
                output.append("- Note: \(clean(card.note))")
            }
            output.append("")
        }
        return output.joined(separator: "\n")
    }
}
