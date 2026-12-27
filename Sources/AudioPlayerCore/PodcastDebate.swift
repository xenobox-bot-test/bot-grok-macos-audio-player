import Foundation

public enum PodcastDebateError: Error, Equatable, LocalizedError {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        }
    }
}

public enum PodcastDebateSide: String, Codable, CaseIterable, Identifiable, Sendable {
    case pro
    case con
    case neutral

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pro: return "For"
        case .con: return "Against"
        case .neutral: return "Context"
        }
    }

    public func opposes(_ other: PodcastDebateSide) -> Bool {
        (self == .pro && other == .con) || (self == .con && other == .pro)
    }
}

public enum PodcastDebateVerdict: String, Codable, CaseIterable, Identifiable, Sendable {
    case support
    case oppose
    case undecided

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .support: return "Support"
        case .oppose: return "Oppose"
        case .undecided: return "Undecided"
        }
    }
}

public enum PodcastDebateSort: String, CaseIterable, Identifiable, Sendable {
    case strongest
    case timeline
    case newest

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .strongest: return "Strongest first"
        case .timeline: return "Episode and time"
        case .newest: return "Newest first"
        }
    }
}

public struct PodcastDebateArgument: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var side: PodcastDebateSide
    public var claim: String
    public var evidence: String
    public var speaker: String
    public var strength: Int
    public var included: Bool
    public var source: PodcastGlossarySource
    public var rebuts: UUID?

    public init(id: UUID = UUID(), side: PodcastDebateSide = .pro, claim: String = "", evidence: String = "", speaker: String = "", strength: Int = 3, included: Bool = true, source: PodcastGlossarySource, rebuts: UUID? = nil) {
        self.id = id
        self.side = side
        self.claim = claim
        self.evidence = evidence
        self.speaker = speaker
        self.strength = strength
        self.included = included
        self.source = source
        self.rebuts = rebuts
    }

    public func cleaned() throws -> PodcastDebateArgument {
        var result = self
        result.claim = PodcastGlossaryText.clean(claim)
        result.evidence = PodcastGlossaryText.clean(evidence)
        result.speaker = PodcastGlossaryText.clean(speaker)
        try result.validate()
        return result
    }

    public func validate() throws {
        try source.validate()
        guard !PodcastGlossaryText.clean(claim).isEmpty, claim.count <= 1_000 else {
            throw PodcastDebateError.invalid("Enter an argument of up to 1,000 characters")
        }
        guard evidence.count <= 3_000 else {
            throw PodcastDebateError.invalid("Evidence must be up to 3,000 characters")
        }
        guard speaker.count <= 120 else {
            throw PodcastDebateError.invalid("The speaker name must be up to 120 characters")
        }
        guard (1...5).contains(strength) else {
            throw PodcastDebateError.invalid("Rate the argument strength from 1 to 5")
        }
        guard rebuts != id else {
            throw PodcastDebateError.invalid("An argument cannot rebut itself")
        }
    }
}

public struct PodcastDebateQuestion: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var text: String
    public var answer: String

    public init(id: UUID = UUID(), text: String, answer: String = "") {
        self.id = id
        self.text = text
        self.answer = answer
    }

    public var isResolved: Bool {
        !PodcastGlossaryText.clean(answer).isEmpty
    }
}

public struct PodcastDebateConclusion: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var verdict: PodcastDebateVerdict
    public var reasoning: String
    public var confidence: Int
    public var savedAt: Date
    public var arguments: [PodcastDebateArgument]
    public var unresolvedQuestions: [String]
    public var questions: [PodcastDebateQuestion]?

    public init(id: UUID = UUID(), verdict: PodcastDebateVerdict, reasoning: String, confidence: Int, savedAt: Date, arguments: [PodcastDebateArgument], unresolvedQuestions: [String], questions: [PodcastDebateQuestion]? = nil) {
        self.id = id
        self.verdict = verdict
        self.reasoning = reasoning
        self.confidence = confidence
        self.savedAt = savedAt
        self.arguments = arguments
        self.unresolvedQuestions = unresolvedQuestions
        self.questions = questions
    }
}

public struct PodcastDebateBalance: Equatable, Sendable {
    public let pro: Int
    public let con: Int
    public let proCount: Int
    public let conCount: Int
    public let neutralCount: Int
    public let excludedCount: Int
    public let episodeCount: Int

    public init(arguments: [PodcastDebateArgument]) {
        let included = arguments.filter { $0.included }
        pro = included.filter { $0.side == .pro }.reduce(0) { $0 + $1.strength }
        con = included.filter { $0.side == .con }.reduce(0) { $0 + $1.strength }
        proCount = included.filter { $0.side == .pro }.count
        conCount = included.filter { $0.side == .con }.count
        neutralCount = included.filter { $0.side == .neutral }.count
        excludedCount = arguments.count - included.count
        episodeCount = Set(arguments.map { $0.source.trackID }).count
    }

    public var proShare: Double? {
        let total = pro + con
        return total == 0 ? nil : Double(pro) / Double(total)
    }

    public var summary: String {
        if pro == 0 && con == 0 { return "No weighted arguments yet" }
        if pro == con { return "Both sides carry equal weight" }
        if pro > con { return "Arguments for lead by \(pro - con) points" }
        return "Arguments against lead by \(con - pro) points"
    }
}

public struct PodcastDebate: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public var title: String
    public var context: String
    public let createdAt: Date
    public var arguments: [PodcastDebateArgument]
    public var questions: [PodcastDebateQuestion]
    public var conclusions: [PodcastDebateConclusion]

    public init(id: UUID = UUID(), title: String, context: String = "", createdAt: Date = Date()) {
        self.id = id
        self.title = title
        self.context = context
        self.createdAt = createdAt
        self.arguments = []
        self.questions = []
        self.conclusions = []
    }

    public var balance: PodcastDebateBalance {
        PodcastDebateBalance(arguments: arguments)
    }

    public var conclusion: PodcastDebateConclusion? {
        conclusions.last
    }

    public var unresolvedQuestions: [PodcastDebateQuestion] {
        questions.filter { !$0.isResolved }
    }

    public var conclusionNeedsReview: Bool {
        guard let conclusion else { return false }
        if let savedQuestions = conclusion.questions, savedQuestions != questions { return true }
        return conclusion.arguments != arguments || conclusion.unresolvedQuestions != unresolvedQuestions.map { $0.text }
    }

    public func rebuttals(to id: UUID) -> [PodcastDebateArgument] {
        arguments.filter { $0.rebuts == id }
    }

    public func rebuttalCandidates(for argument: PodcastDebateArgument) -> [PodcastDebateArgument] {
        arguments.filter { candidate in
            guard candidate.id != argument.id, argument.side.opposes(candidate.side) else { return false }
            var cursor: PodcastDebateArgument? = candidate
            var visited: Set<UUID> = []
            while let current = cursor {
                if current.id == argument.id || !visited.insert(current.id).inserted { return false }
                cursor = current.rebuts.flatMap { next in arguments.first { $0.id == next } }
            }
            return true
        }
    }

    public func filteredArguments(side: PodcastDebateSide? = nil, search: String = "", minimumStrength: Int = 1, sort: PodcastDebateSort = .strongest) -> [PodcastDebateArgument] {
        let query = PodcastGlossaryText.key(search)
        let matches = arguments.enumerated().filter { _, argument in
            guard side == nil || argument.side == side, argument.strength >= minimumStrength else { return false }
            guard !query.isEmpty else { return true }
            return [argument.claim, argument.evidence, argument.speaker, argument.source.episodeTitle, argument.source.show]
                .contains { PodcastGlossaryText.key($0).contains(query) }
        }
        return matches.sorted { left, right in
            let a = left.element
            let b = right.element
            switch sort {
            case .strongest:
                if a.strength != b.strength { return a.strength > b.strength }
            case .timeline:
                let episodeOrder = PodcastGlossaryText.key(a.source.episodeTitle)
                let otherOrder = PodcastGlossaryText.key(b.source.episodeTitle)
                if episodeOrder != otherOrder { return episodeOrder < otherOrder }
                if a.source.trackID != b.source.trackID {
                    return a.source.trackID.uuidString < b.source.trackID.uuidString
                }
                if a.source.timestamp != b.source.timestamp { return a.source.timestamp < b.source.timestamp }
            case .newest:
                return left.offset > right.offset
            }
            return left.offset < right.offset
        }.map { $0.element }
    }

    public mutating func put(_ input: PodcastDebateArgument) throws {
        let argument = try input.cleaned()
        let duplicate = arguments.contains {
            $0.id != argument.id && $0.side == argument.side &&
            $0.source.trackID == argument.source.trackID &&
            PodcastGlossaryText.key($0.claim) == PodcastGlossaryText.key(argument.claim)
        }
        guard !duplicate else {
            throw PodcastDebateError.invalid("This argument is already saved from the same episode")
        }
        if let target = argument.rebuts {
            guard rebuttalCandidates(for: argument).contains(where: { $0.id == target }) else {
                throw PodcastDebateError.invalid("Choose an opposing argument to rebut without creating a cycle")
            }
        }
        if let index = arguments.firstIndex(where: { $0.id == argument.id }) {
            arguments[index] = argument
        } else {
            arguments.append(argument)
        }
        for index in arguments.indices where arguments[index].rebuts == argument.id {
            if !arguments[index].side.opposes(argument.side) {
                arguments[index].rebuts = nil
            }
        }
    }

    public mutating func removeArgument(_ id: UUID) throws {
        guard let index = arguments.firstIndex(where: { $0.id == id }) else {
            throw PodcastDebateError.invalid("This argument no longer exists")
        }
        arguments.remove(at: index)
        for index in arguments.indices where arguments[index].rebuts == id {
            arguments[index].rebuts = nil
        }
    }

    public mutating func saveConclusion(verdict: PodcastDebateVerdict, reasoning: String, confidence: Int, now: Date) throws {
        let text = PodcastGlossaryText.clean(reasoning)
        guard !text.isEmpty, text.count <= 3_000 else {
            throw PodcastDebateError.invalid("Write a conclusion of up to 3,000 characters")
        }
        guard (1...5).contains(confidence) else {
            throw PodcastDebateError.invalid("Rate your confidence from 1 to 5")
        }
        if verdict == .support {
            guard arguments.contains(where: { $0.included && $0.side == .pro }) else {
                throw PodcastDebateError.invalid("Add or include an argument for this position before supporting it")
            }
        }
        if verdict == .oppose {
            guard arguments.contains(where: { $0.included && $0.side == .con }) else {
                throw PodcastDebateError.invalid("Add or include an argument against this position before opposing it")
            }
        }
        conclusions.append(PodcastDebateConclusion(
            verdict: verdict,
            reasoning: text,
            confidence: confidence,
            savedAt: now,
            arguments: arguments,
            unresolvedQuestions: unresolvedQuestions.map { $0.text },
            questions: questions
        ))
        if conclusions.count > 50 {
            conclusions.removeFirst(conclusions.count - 50)
        }
    }

    public func validate() throws {
        guard !PodcastGlossaryText.clean(title).isEmpty, title.count <= 160 else {
            throw PodcastDebateError.invalid("Enter a debate question of up to 160 characters")
        }
        guard context.count <= 2_000 else {
            throw PodcastDebateError.invalid("The debate description must be up to 2,000 characters")
        }
        guard arguments.count <= 200 else {
            throw PodcastDebateError.invalid("A debate can contain up to 200 arguments")
        }
        guard questions.count <= 100, conclusions.count <= 50 else {
            throw PodcastDebateError.invalid("This debate has reached its storage limit")
        }
        guard Set(arguments.map { $0.id }).count == arguments.count,
              Set(questions.map { $0.id }).count == questions.count,
              Set(conclusions.map { $0.id }).count == conclusions.count else {
            throw PodcastDebateError.invalid("The debate contains duplicate entries")
        }
        let byID = Dictionary(uniqueKeysWithValues: arguments.map { ($0.id, $0) })
        for argument in arguments {
            try argument.validate()
            var visited: Set<UUID> = [argument.id]
            var current = argument
            while let targetID = current.rebuts {
                guard let target = byID[targetID], current.side.opposes(target.side) else {
                    throw PodcastDebateError.invalid("A rebuttal must refer to an opposing argument")
                }
                guard visited.insert(targetID).inserted else {
                    throw PodcastDebateError.invalid("Rebuttals cannot form a cycle")
                }
                current = target
            }
        }
        for question in questions {
            guard !PodcastGlossaryText.clean(question.text).isEmpty, question.text.count <= 500,
                  question.answer.count <= 2_000 else {
                throw PodcastDebateError.invalid("Enter a question of up to 500 characters and an answer of up to 2,000 characters")
            }
        }
        for conclusion in conclusions {
            guard !PodcastGlossaryText.clean(conclusion.reasoning).isEmpty, conclusion.reasoning.count <= 3_000,
                  (1...5).contains(conclusion.confidence) else {
                throw PodcastDebateError.invalid("A saved conclusion is invalid")
            }
            for argument in conclusion.arguments {
                try argument.validate()
            }
        }
    }

    public func matches(_ search: String) -> Bool {
        let query = PodcastGlossaryText.key(search)
        guard !query.isEmpty else { return true }
        if [title, context].contains(where: { PodcastGlossaryText.key($0).contains(query) }) { return true }
        if !filteredArguments(search: query).isEmpty { return true }
        if questions.contains(where: {
            PodcastGlossaryText.key($0.text).contains(query) || PodcastGlossaryText.key($0.answer).contains(query)
        }) { return true }
        return conclusions.contains { PodcastGlossaryText.key($0.reasoning).contains(query) }
    }

    public func markdown() -> String {
        let escape = PodcastGlossaryText.markdown
        let balance = self.balance
        var lines = ["# \(escape(title))", ""]
        if !context.isEmpty {
            lines += [escape(context), ""]
        }
        lines += [
            "## Balance",
            "",
            "For: \(balance.pro) points (\(balance.proCount) arguments)",
            "",
            "Against: \(balance.con) points (\(balance.conCount) arguments)",
            "",
            "\(balance.summary). Episodes: \(balance.episodeCount). Excluded arguments: \(balance.excludedCount).",
            ""
        ]
        for side in PodcastDebateSide.allCases {
            lines += ["## \(side.title)", ""]
            let entries = filteredArguments(side: side)
            if entries.isEmpty {
                lines += ["No arguments saved.", ""]
            }
            for argument in entries {
                let excluded = argument.included ? "" : " (excluded from balance)"
                lines.append("- **\(escape(argument.claim))** — strength \(argument.strength)/5\(excluded)")
                let speaker = argument.speaker.isEmpty ? "" : "\(escape(argument.speaker)), "
                lines.append("  - Source: \(speaker)\(escape(argument.source.episodeTitle)) at \(PodcastGlossaryText.timestamp(argument.source.timestamp))")
                if !argument.evidence.isEmpty {
                    lines.append("  - Evidence: \(escape(argument.evidence).replacingOccurrences(of: "\n", with: " "))")
                }
                if let target = argument.rebuts, let other = arguments.first(where: { $0.id == target }) {
                    lines.append("  - Rebuts: \(escape(other.claim))")
                }
            }
            if !entries.isEmpty { lines.append("") }
        }
        if !questions.isEmpty {
            lines += ["## Questions", ""]
            for question in questions {
                if question.isResolved {
                    lines.append("- \(escape(question.text)): \(escape(question.answer))")
                } else {
                    lines.append("- Unresolved: \(escape(question.text))")
                }
            }
            lines.append("")
        }
        lines += ["## Conclusion", ""]
        if let conclusion {
            lines += [
                "**\(conclusion.verdict.title)** — confidence \(conclusion.confidence)/5",
                "",
                escape(conclusion.reasoning),
                ""
            ]
            if conclusionNeedsReview {
                lines += ["The arguments or unresolved questions changed after this conclusion was saved.", ""]
            }
        } else {
            lines += ["No conclusion saved.", ""]
        }
        if conclusions.count > 1 {
            lines += ["## Earlier conclusions", ""]
            for previous in conclusions.dropLast().reversed() {
                lines.append("- \(previous.verdict.title) (confidence \(previous.confidence)/5): \(escape(previous.reasoning))")
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }

    public func csv() -> String {
        var rows = [["Debate", "Side", "Argument", "Speaker", "Evidence", "Strength", "Included", "Episode", "Show", "Timestamp", "Rebuts"]]
        for argument in filteredArguments(sort: .timeline) {
            let target = argument.rebuts.flatMap { id in arguments.first { $0.id == id } }?.claim ?? ""
            rows.append([
                title,
                argument.side.title,
                argument.claim,
                argument.speaker,
                argument.evidence,
                String(argument.strength),
                argument.included ? "Yes" : "No",
                argument.source.episodeTitle,
                argument.source.show,
                PodcastGlossaryText.timestamp(argument.source.timestamp),
                target
            ])
        }
        return rows.map { row in row.map { PodcastGlossaryText.csv($0) }.joined(separator: ",") }.joined(separator: "\n") + "\n"
    }
}

public struct PodcastDebateState: StudyPersistedState {
    public var debates: [PodcastDebate] = []

    public init() {}

    public func validate() throws {
        guard debates.count <= 100 else {
            throw PodcastDebateError.invalid("You can save up to 100 debates")
        }
        guard Set(debates.map { $0.id }).count == debates.count else {
            throw PodcastDebateError.invalid("The saved debates contain duplicate entries")
        }
        guard Set(debates.map { PodcastGlossaryText.key($0.title) }).count == debates.count else {
            throw PodcastDebateError.invalid("A debate with this question already exists")
        }
        for debate in debates {
            try debate.validate()
        }
    }

    public mutating func create(title: String, now: Date) throws -> UUID {
        let debate = PodcastDebate(title: PodcastGlossaryText.clean(title), createdAt: now)
        debates.insert(debate, at: 0)
        return debate.id
    }

    public func index(of id: UUID) throws -> Int {
        guard let index = debates.firstIndex(where: { $0.id == id }) else {
            throw PodcastDebateError.invalid("This debate no longer exists")
        }
        return index
    }
}
