import Foundation

public enum PodcastQuizError: Error, Equatable, LocalizedError {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        }
    }
}

public struct PodcastQuizQuestion: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var prompt: String
    public var choices: [String]
    public var correctIndex: Int
    public var explanation: String
    public var source: PodcastGlossarySource

    public init(id: UUID = UUID(), prompt: String = "", choices: [String] = ["", "", "", ""], correctIndex: Int = 0, explanation: String = "", source: PodcastGlossarySource) {
        self.id = id
        self.prompt = prompt
        self.choices = choices
        self.correctIndex = correctIndex
        self.explanation = explanation
        self.source = source
    }

    public var correctAnswer: String {
        choices.indices.contains(correctIndex) ? choices[correctIndex] : ""
    }

    public func cleaned() throws -> PodcastQuizQuestion {
        var result = self
        result.prompt = PodcastGlossaryText.clean(prompt)
        result.explanation = PodcastGlossaryText.clean(explanation)
        guard choices.indices.contains(correctIndex) else {
            throw PodcastQuizError.invalid("Select the correct answer")
        }
        guard !PodcastGlossaryText.clean(choices[correctIndex]).isEmpty else {
            throw PodcastQuizError.invalid("The correct answer cannot be empty")
        }
        var kept: [String] = []
        for (index, choice) in choices.enumerated() {
            let value = PodcastGlossaryText.clean(choice)
            if !value.isEmpty {
                if index == correctIndex { result.correctIndex = kept.count }
                kept.append(value)
            }
        }
        result.choices = kept
        try result.validate()
        return result
    }

    public func validate() throws {
        try source.validate()
        guard !PodcastGlossaryText.clean(prompt).isEmpty, prompt.count <= 1_000 else {
            throw PodcastQuizError.invalid("Enter a question of up to 1,000 characters")
        }
        guard (2...4).contains(choices.count) else {
            throw PodcastQuizError.invalid("Enter between two and four answer choices")
        }
        guard choices.allSatisfy({ !PodcastGlossaryText.clean($0).isEmpty && $0.count <= 300 }) else {
            throw PodcastQuizError.invalid("Each answer choice must contain up to 300 characters")
        }
        guard Set(choices.map { PodcastGlossaryText.key($0) }).count == choices.count else {
            throw PodcastQuizError.invalid("Answer choices must be different from each other")
        }
        guard choices.indices.contains(correctIndex) else {
            throw PodcastQuizError.invalid("Select the correct answer")
        }
        guard explanation.count <= 2_000 else {
            throw PodcastQuizError.invalid("The explanation must be up to 2,000 characters")
        }
    }

    public func shuffledChoices() -> PodcastQuizQuestion {
        var result = self
        guard choices.indices.contains(correctIndex) else { return self }
        let answer = choices[correctIndex]
        result.choices = choices.shuffled()
        result.correctIndex = result.choices.firstIndex(of: answer) ?? correctIndex
        return result
    }
}

public struct PodcastQuiz: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var title: String
    public let createdAt: Date
    public var questions: [PodcastQuizQuestion]

    public init(id: UUID = UUID(), title: String, createdAt: Date = Date(), questions: [PodcastQuizQuestion] = []) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.questions = questions
    }
}

public struct PodcastQuizSession: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let quizID: UUID
    public let quizTitle: String
    public let questions: [PodcastQuizQuestion]
    public private(set) var answers: [Int?]
    public private(set) var index: Int
    public let startedAt: Date
    public private(set) var finishedAt: Date?
    public let isRetry: Bool

    public init(quiz: PodcastQuiz, questions: [PodcastQuizQuestion], shuffle: Bool, isRetry: Bool, now: Date) throws {
        guard !questions.isEmpty else {
            throw PodcastQuizError.invalid("Add at least one question before starting the quiz")
        }
        for question in questions { try question.validate() }
        id = UUID()
        quizID = quiz.id
        quizTitle = quiz.title
        let ordered = shuffle ? questions.shuffled() : questions
        self.questions = shuffle ? ordered.map { $0.shuffledChoices() } : ordered
        answers = Array(repeating: nil, count: questions.count)
        index = 0
        startedAt = now
        finishedAt = nil
        self.isRetry = isRetry
    }

    public var isFinished: Bool { finishedAt != nil }

    public var currentQuestion: PodcastQuizQuestion? {
        guard !isFinished, questions.indices.contains(index) else { return nil }
        return questions[index]
    }

    public var currentAnswer: Int? {
        answers.indices.contains(index) ? answers[index] : nil
    }

    public var answeredCount: Int {
        answers.compactMap { $0 }.count
    }

    public var correctCount: Int {
        questions.indices.filter { isCorrect(at: $0) }.count
    }

    public var percentage: Int {
        guard !questions.isEmpty else { return 0 }
        return Int((Double(correctCount) / Double(questions.count) * 100).rounded())
    }

    public var incorrectQuestions: [PodcastQuizQuestion] {
        questions.indices.filter { answers.indices.contains($0) && answers[$0] != nil && !isCorrect(at: $0) }.map { questions[$0] }
    }

    public func isCorrect(at position: Int) -> Bool {
        guard questions.indices.contains(position), answers.indices.contains(position), let answer = answers[position] else { return false }
        return answer == questions[position].correctIndex
    }

    public mutating func answer(_ choice: Int) throws {
        guard let question = currentQuestion else {
            throw PodcastQuizError.invalid("This quiz is already finished")
        }
        guard answers[index] == nil else {
            throw PodcastQuizError.invalid("This question has already been answered")
        }
        guard question.choices.indices.contains(choice) else {
            throw PodcastQuizError.invalid("Choose one of the available answers")
        }
        answers[index] = choice
    }

    public mutating func advance(now: Date) throws {
        guard currentQuestion != nil else {
            throw PodcastQuizError.invalid("This quiz is already finished")
        }
        guard answers[index] != nil else {
            throw PodcastQuizError.invalid("Answer this question before continuing")
        }
        if index + 1 < questions.count {
            index += 1
        } else {
            finishedAt = max(now, startedAt)
        }
    }

    public func validate() throws {
        guard !questions.isEmpty, questions.count <= 100, answers.count == questions.count,
              questions.indices.contains(index),
              Set(questions.map { $0.id }).count == questions.count else {
            throw PodcastQuizError.invalid("Saved quiz progress is invalid")
        }
        for position in questions.indices {
            try questions[position].validate()
            if let answer = answers[position] {
                guard questions[position].choices.indices.contains(answer), position <= index else {
                    throw PodcastQuizError.invalid("Saved quiz answers are invalid")
                }
            } else if position < index || isFinished {
                throw PodcastQuizError.invalid("Saved quiz progress is incomplete")
            }
        }
    }

    public func markdown() -> String {
        let escape = PodcastGlossaryText.markdown
        var lines = ["# \(escape(quizTitle))", "", "Score: \(correctCount)/\(questions.count) (\(percentage)%)", ""]
        for position in questions.indices {
            let question = questions[position]
            lines.append("## \(position + 1). \(escape(question.prompt))")
            lines.append("")
            if let answer = answers[position], question.choices.indices.contains(answer) {
                lines.append("- Your answer: \(escape(question.choices[answer]))")
            }
            lines.append("- Correct answer: \(escape(question.correctAnswer))")
            lines.append("- Result: \(isCorrect(at: position) ? "Correct" : "Incorrect")")
            if !question.explanation.isEmpty {
                lines.append("- Explanation: \(escape(question.explanation))")
            }
            lines.append("- Episode: \(escape(question.source.episodeTitle)) at \(PodcastGlossaryText.timestamp(question.source.timestamp))")
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }
}

public struct PodcastQuizState: StudyPersistedState {
    public static let historyLimit = 100
    public var quizzes: [PodcastQuiz] = []
    public var active: PodcastQuizSession?
    public var history: [PodcastQuizSession] = []

    public init() {}

    public static func cleanTitle(_ title: String) throws -> String {
        let value = PodcastGlossaryText.clean(title)
        guard !value.isEmpty, value.count <= 120 else {
            throw PodcastQuizError.invalid("Enter a quiz title of up to 120 characters")
        }
        return value
    }

    public func validate() throws {
        guard quizzes.count <= 100, Set(quizzes.map { $0.id }).count == quizzes.count else {
            throw PodcastQuizError.invalid("You can save up to 100 quizzes")
        }
        var titles: Set<String> = []
        for quiz in quizzes {
            let title = try Self.cleanTitle(quiz.title)
            guard titles.insert(PodcastGlossaryText.key(title)).inserted else {
                throw PodcastQuizError.invalid("A quiz with this title already exists")
            }
            guard quiz.questions.count <= 100,
                  Set(quiz.questions.map { $0.id }).count == quiz.questions.count else {
                throw PodcastQuizError.invalid("A quiz can contain up to 100 different questions")
            }
            for question in quiz.questions { try question.validate() }
        }
        if let active {
            try active.validate()
            guard !active.isFinished, quizzes.contains(where: { $0.id == active.quizID }) else {
                throw PodcastQuizError.invalid("Saved quiz progress is invalid")
            }
        }
        guard history.count <= Self.historyLimit,
              Set(history.map { $0.id }).count == history.count else {
            throw PodcastQuizError.invalid("Saved quiz history is invalid")
        }
        for session in history {
            try session.validate()
            guard session.isFinished, session.id != active?.id else {
                throw PodcastQuizError.invalid("Saved quiz history is invalid")
            }
        }
    }

    private func editableIndex(_ id: UUID) throws -> Int {
        guard active == nil else {
            throw PodcastQuizError.invalid("Finish or abandon the current quiz attempt before editing quizzes")
        }
        guard let index = quizzes.firstIndex(where: { $0.id == id }) else {
            throw PodcastQuizError.invalid("This quiz no longer exists")
        }
        return index
    }

    @discardableResult
    public mutating func create(title: String, questions: [PodcastQuizQuestion] = [], now: Date) throws -> UUID {
        guard active == nil else {
            throw PodcastQuizError.invalid("Finish or abandon the current quiz attempt before editing quizzes")
        }
        let quiz = PodcastQuiz(title: try Self.cleanTitle(title), createdAt: now, questions: questions)
        quizzes.append(quiz)
        return quiz.id
    }

    public mutating func rename(_ id: UUID, title: String) throws {
        let index = try editableIndex(id)
        quizzes[index].title = try Self.cleanTitle(title)
    }

    public mutating func delete(_ id: UUID) throws {
        let index = try editableIndex(id)
        quizzes.remove(at: index)
        history.removeAll { $0.quizID == id }
    }

    public mutating func saveQuestion(_ question: PodcastQuizQuestion, in id: UUID) throws {
        let index = try editableIndex(id)
        let value = try question.cleaned()
        let key = PodcastGlossaryText.key(value.prompt)
        guard !quizzes[index].questions.contains(where: { $0.id != value.id && PodcastGlossaryText.key($0.prompt) == key }) else {
            throw PodcastQuizError.invalid("This quiz already contains the same question")
        }
        if let existing = quizzes[index].questions.firstIndex(where: { $0.id == value.id }) {
            quizzes[index].questions[existing] = value
        } else {
            quizzes[index].questions.append(value)
        }
    }

    public mutating func deleteQuestion(_ questionID: UUID, from id: UUID) throws {
        let index = try editableIndex(id)
        guard quizzes[index].questions.contains(where: { $0.id == questionID }) else {
            throw PodcastQuizError.invalid("This question no longer exists")
        }
        quizzes[index].questions.removeAll { $0.id == questionID }
    }

    public mutating func start(_ id: UUID, shuffle: Bool, retry: UUID? = nil, now: Date) throws {
        guard active == nil else {
            throw PodcastQuizError.invalid("Finish or abandon the current quiz attempt first")
        }
        guard let quiz = quizzes.first(where: { $0.id == id }) else {
            throw PodcastQuizError.invalid("This quiz no longer exists")
        }
        var questions = quiz.questions
        if let retry {
            guard let previous = history.first(where: { $0.id == retry && $0.quizID == id }) else {
                throw PodcastQuizError.invalid("This quiz result no longer exists")
            }
            let missed = Set(previous.incorrectQuestions.map { $0.id })
            questions = quiz.questions.filter { missed.contains($0.id) }
            guard !questions.isEmpty else {
                throw PodcastQuizError.invalid("There are no missed questions left to retry")
            }
        }
        active = try PodcastQuizSession(quiz: quiz, questions: questions, shuffle: shuffle, isRetry: retry != nil, now: now)
    }

    public mutating func answer(_ choice: Int) throws {
        guard var session = active else {
            throw PodcastQuizError.invalid("Start a quiz first")
        }
        try session.answer(choice)
        active = session
    }

    public mutating func advance(now: Date) throws {
        guard var session = active else {
            throw PodcastQuizError.invalid("Start a quiz first")
        }
        try session.advance(now: now)
        if session.isFinished {
            history.insert(session, at: 0)
            if history.count > Self.historyLimit {
                history = Array(history.prefix(Self.historyLimit))
            }
            active = nil
        } else {
            active = session
        }
    }

    public func results(for id: UUID) -> [PodcastQuizSession] {
        history.filter { $0.quizID == id }
    }
}

public enum PodcastQuizGenerator {
    private static let common: Set<String> = [
        "about", "after", "again", "because", "before", "being", "could", "every", "first",
        "going", "their", "there", "these", "thing", "things", "think", "those", "through",
        "today", "under", "until", "where", "which", "while", "would", "other", "really",
        "should", "still", "something", "people", "actually", "little", "right", "never"
    ]

    private struct Token {
        let text: String
        let range: Range<String.Index>
        var key: String { PodcastGlossaryText.key(text) }
    }

    private static func tokens(_ text: String) -> [Token] {
        var result: [Token] = []
        var start: String.Index?
        var index = text.startIndex
        while index < text.endIndex {
            let character = text[index]
            if character.isLetter || character.isNumber {
                if start == nil { start = index }
            } else if let beginning = start {
                result.append(Token(text: String(text[beginning..<index]), range: beginning..<index))
                start = nil
            }
            index = text.index(after: index)
        }
        if let beginning = start {
            result.append(Token(text: String(text[beginning..<text.endIndex]), range: beginning..<text.endIndex))
        }
        return result
    }

    private static func isCandidate(_ token: Token) -> Bool {
        guard token.text.contains(where: { $0.isLetter }), !common.contains(token.key) else { return false }
        let nonASCII = token.text.unicodeScalars.contains { !$0.isASCII }
        return token.text.count >= (nonASCII ? 2 : 5) && token.text.count <= 40
    }

    public static func generate(from cues: [TranscriptCue], track: AudioTrack, limit: Int = 5) throws -> [PodcastQuizQuestion] {
        guard (1...20).contains(limit) else {
            throw PodcastQuizError.invalid("Choose between 1 and 20 questions")
        }
        let usable = cues.filter { cue in
            cue.startTime.isFinite && cue.startTime >= 0 && cue.startTime <= 1_000_000 &&
            (track.duration == 0 || cue.startTime <= track.duration)
        }.sorted { $0.startTime < $1.startTime }

        var vocabulary: [Token] = []
        var seenVocabulary: Set<String> = []
        for cue in usable {
            for token in tokens(String(cue.text.prefix(1_000))) where isCandidate(token) {
                if seenVocabulary.insert(token.key).inserted {
                    vocabulary.append(token)
                }
            }
        }
        guard vocabulary.count >= 2 else {
            throw PodcastQuizError.invalid("This episode needs a transcript with at least two distinct meaningful words")
        }

        var questions: [PodcastQuizQuestion] = []
        var usedAnswers: Set<String> = []
        var usedPrompts: Set<String> = []
        for cue in usable {
            let text = cue.text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            guard text.count <= 1_000 else { continue }
            let words = tokens(text)
            guard words.count >= 3 else { continue }
            var selected: Token?
            for word in words where isCandidate(word) && !usedAnswers.contains(word.key) {
                if selected == nil || word.text.count > (selected?.text.count ?? 0) {
                    selected = word
                }
            }
            guard let answer = selected else { continue }
            var prompt = ""
            var cursor = text.startIndex
            for word in words where word.key == answer.key {
                prompt += String(text[cursor..<word.range.lowerBound])
                prompt += "_____"
                cursor = word.range.upperBound
            }
            prompt += String(text[cursor...])
            guard prompt.count <= 1_000, usedPrompts.insert(PodcastGlossaryText.key(prompt)).inserted else { continue }

            let present = Set(words.map { $0.key })
            let distractors = vocabulary.enumerated().filter { _, word in
                word.key != answer.key && !present.contains(word.key)
            }.sorted { lhs, rhs in
                let left = abs(lhs.element.text.count - answer.text.count)
                let right = abs(rhs.element.text.count - answer.text.count)
                if left != right { return left < right }
                return lhs.offset < rhs.offset
            }.prefix(3).map { $0.element.text }
            guard !distractors.isEmpty else { continue }

            var choices = [answer.text] + distractors
            let rotation = (questions.count + 1) % choices.count
            choices = Array(choices[rotation...]) + Array(choices[..<rotation])
            let question = PodcastQuizQuestion(
                prompt: prompt,
                choices: choices,
                correctIndex: choices.firstIndex(of: answer.text) ?? 0,
                explanation: text,
                source: try PodcastGlossarySource(track: track, timestamp: cue.startTime)
            )
            try question.validate()
            questions.append(question)
            usedAnswers.insert(answer.key)
            if questions.count == limit { break }
        }
        guard !questions.isEmpty else {
            throw PodcastQuizError.invalid("No quiz questions could be created from this transcript. Add your own questions instead")
        }
        return questions
    }
}
