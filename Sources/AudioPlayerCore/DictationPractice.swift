import Foundation

public enum DictationPracticeError: Error, Equatable, LocalizedError {
    case noEpisode
    case noTranscript
    case emptyAnswer
    case answerTooLong
    case lineUnavailable
    case invalidSettings
    case playbackFailed
    case alreadyFinished

    public var errorDescription: String? {
        switch self {
        case .noEpisode: return "Choose an episode to start dictation practice"
        case .noTranscript: return "This episode has no usable transcript. Add an SRT or VTT file beside the audio and reload"
        case .emptyAnswer: return "Type what you heard before checking your answer"
        case .answerTooLong: return "Answers can have up to 2,000 characters and 200 words"
        case .lineUnavailable: return "This transcript line is no longer available. Reload the transcript"
        case .invalidSettings: return "The passing score must be between 50 and 100 percent"
        case .playbackFailed: return "Could not play this transcript line"
        case .alreadyFinished: return "Choose another line or try this line again"
        }
    }
}

public enum DictationTokenKind: String, Codable, Equatable, Sendable {
    case correct
    case missing
    case extra
    case substituted
}

public struct DictationDifference: Equatable, Sendable, Identifiable {
    public let id: Int
    public let kind: DictationTokenKind
    public let expected: String?
    public let actual: String?
}

public struct DictationResult: Equatable, Sendable {
    public let differences: [DictationDifference]
    public let accuracy: Int
    public let passed: Bool
}

public struct DictationPreferences: Codable, Equatable, Sendable {
    public var ignoreCase: Bool
    public var ignorePunctuation: Bool
    public var passingPercentage: Int
    public var autoAdvance: Bool

    public init(ignoreCase: Bool = true, ignorePunctuation: Bool = true, passingPercentage: Int = 80, autoAdvance: Bool = false) {
        self.ignoreCase = ignoreCase
        self.ignorePunctuation = ignorePunctuation
        self.passingPercentage = passingPercentage
        self.autoAdvance = autoAdvance
    }
}

public enum DictationFilter: String, CaseIterable, Equatable, Sendable, Identifiable {
    case all
    case unfinished
    case needsPractice

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All Lines"
        case .unfinished: return "Unfinished"
        case .needsPractice: return "Needs Practice"
        }
    }
}

public struct DictationLine: Identifiable, Equatable, Sendable {
    public let id: String
    public let cueID: Int
    public let startTime: TimeInterval
    public let endTime: TimeInterval
    public let text: String
}

public struct DictationProgress: Codable, Equatable, Sendable {
    public let lineID: String
    public var attempts: Int
    public var bestAccuracy: Int
    public var lastAccuracy: Int
    public var lastAnswer: String
    public var passed: Bool
    public var revealed: Bool
    public var updatedAt: Date
    public var lastActionWasReveal: Bool? = nil

    public init(
        lineID: String,
        attempts: Int,
        bestAccuracy: Int,
        lastAccuracy: Int,
        lastAnswer: String,
        passed: Bool,
        revealed: Bool,
        updatedAt: Date
    ) {
        self.lineID = lineID
        self.attempts = attempts
        self.bestAccuracy = bestAccuracy
        self.lastAccuracy = lastAccuracy
        self.lastAnswer = lastAnswer
        self.passed = passed
        self.revealed = revealed
        self.updatedAt = updatedAt
    }
}

public struct DictationEpisodeProgress: Codable, Equatable, Sendable, Identifiable {
    public var id: UUID { trackID }
    public let trackID: UUID
    public var title: String
    public var selectedLineID: String?
    public var progress: [DictationProgress]
    public var drafts: [String: String]

    public init(trackID: UUID, title: String) {
        self.trackID = trackID
        self.title = title
        self.selectedLineID = nil
        self.progress = []
        self.drafts = [:]
    }

    public func progress(for lineID: String) -> DictationProgress? {
        progress.first { $0.lineID == lineID }
    }
}

public struct DictationPracticeSavedState: Codable, Equatable, Sendable {
    public var preferences: DictationPreferences
    public var episodes: [DictationEpisodeProgress]

    public init(preferences: DictationPreferences = DictationPreferences(), episodes: [DictationEpisodeProgress] = []) {
        self.preferences = preferences
        self.episodes = episodes
    }

    public func episode(for trackID: UUID) -> DictationEpisodeProgress? {
        episodes.first { $0.trackID == trackID }
    }

    public mutating func setEpisode(_ episode: DictationEpisodeProgress) {
        if let index = episodes.firstIndex(where: { $0.trackID == episode.trackID }) {
            episodes[index] = episode
        } else {
            episodes.append(episode)
        }
    }
}

public struct DictationSummary: Equatable, Sendable {
    public let total: Int
    public let attempted: Int
    public let passed: Int
    public let averageAccuracy: Int
}

public enum DictationPractice {
    private struct Token {
        let display: String
        let normalized: String
    }

    private static func isUnspacedCharacter(_ character: Character) -> Bool {
        character.unicodeScalars.contains { scalar in
            switch scalar.value {
            case 0x3040...0x30FF, 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF:
                return true
            default:
                return false
            }
        }
    }

    private static func isPunctuation(_ character: Character) -> Bool {
        !character.unicodeScalars.isEmpty && character.unicodeScalars.allSatisfy {
            CharacterSet.punctuationCharacters.contains($0)
        }
    }

    private static func tokens(_ text: String, preferences: DictationPreferences) -> [Token] {
        var pieces: [String] = []
        var current = ""

        func flush() {
            if !current.isEmpty {
                pieces.append(current)
                current = ""
            }
        }

        let normalizedText = text.precomposedStringWithCanonicalMapping
            .replacingOccurrences(of: "’", with: "'")
        for character in normalizedText {
            if character.isWhitespace {
                flush()
            } else if isPunctuation(character) {
                if character == "'" && !current.isEmpty {
                    current.append(character)
                } else if preferences.ignorePunctuation {
                    flush()
                } else {
                    flush()
                    pieces.append(String(character))
                }
            } else if isUnspacedCharacter(character) {
                flush()
                pieces.append(String(character))
            } else {
                current.append(character)
            }
        }
        flush()

        return pieces.compactMap { piece in
            var display = piece
            if preferences.ignorePunctuation {
                while display.hasSuffix("'") {
                    display.removeLast()
                }
            }
            guard !display.isEmpty else { return nil }
            let normalized = preferences.ignoreCase ? display.lowercased() : display
            return Token(display: display, normalized: normalized)
        }
    }

    public static func words(_ text: String, preferences: DictationPreferences = DictationPreferences()) -> [String] {
        tokens(text, preferences: preferences).map(\.display)
    }

    public static func lines(from cues: [TranscriptCue]) -> [DictationLine] {
        var seen: Set<String> = []
        return cues.compactMap { cue in
            let text = cue.text.components(separatedBy: .newlines).joined(separator: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard cue.startTime.isFinite, cue.endTime.isFinite,
                  cue.startTime >= 0, cue.endTime > cue.startTime,
                  !words(text).isEmpty else { return nil }
            let id = "\(cue.id)|\(cue.startTime)|\(text)"
            guard seen.insert(id).inserted else { return nil }
            return DictationLine(id: id, cueID: cue.id, startTime: cue.startTime, endTime: cue.endTime, text: text)
        }
    }

    public static func evaluate(expected: String, answer: String, preferences: DictationPreferences) throws -> DictationResult {
        guard (50...100).contains(preferences.passingPercentage) else {
            throw DictationPracticeError.invalidSettings
        }
        let actual = tokens(answer, preferences: preferences)
        guard !actual.isEmpty else { throw DictationPracticeError.emptyAnswer }
        guard answer.count <= 2_000, actual.count <= 200 else {
            throw DictationPracticeError.answerTooLong
        }
        let reference = tokens(expected, preferences: preferences)
        guard !reference.isEmpty else { throw DictationPracticeError.lineUnavailable }
        guard reference.count <= 400 else { throw DictationPracticeError.lineUnavailable }

        let rows = reference.count
        let columns = actual.count
        var costs = Array(repeating: Array(repeating: 0, count: columns + 1), count: rows + 1)
        for row in 0...rows { costs[row][0] = row }
        for column in 0...columns { costs[0][column] = column }
        for row in 1...rows {
            for column in 1...columns {
                let substitution = costs[row - 1][column - 1]
                    + (reference[row - 1].normalized == actual[column - 1].normalized ? 0 : 1)
                costs[row][column] = min(substitution, min(costs[row - 1][column] + 1, costs[row][column - 1] + 1))
            }
        }

        var reversed: [(DictationTokenKind, String?, String?)] = []
        var row = rows
        var column = columns
        while row > 0 || column > 0 {
            if row > 0, column > 0 {
                let same = reference[row - 1].normalized == actual[column - 1].normalized
                if costs[row][column] == costs[row - 1][column - 1] + (same ? 0 : 1) {
                    reversed.append((same ? .correct : .substituted, reference[row - 1].display, actual[column - 1].display))
                    row -= 1
                    column -= 1
                    continue
                }
            }
            if row > 0, costs[row][column] == costs[row - 1][column] + 1 {
                reversed.append((.missing, reference[row - 1].display, nil))
                row -= 1
                continue
            }
            reversed.append((.extra, nil, actual[column - 1].display))
            column -= 1
        }

        let differences = reversed.reversed().enumerated().map { index, item in
            DictationDifference(id: index, kind: item.0, expected: item.1, actual: item.2)
        }
        let distance = costs[rows][columns]
        let accuracy = max(0, Int((Double(rows - min(rows, distance)) / Double(rows) * 100).rounded()))
        return DictationResult(
            differences: differences,
            accuracy: accuracy,
            passed: accuracy >= preferences.passingPercentage
        )
    }

    public static func hint(for text: String) -> String {
        words(text).map { word in
            guard let first = word.first else { return word }
            return String(first) + String(repeating: "_", count: max(0, word.count - 1))
        }.joined(separator: " ")
    }

    public static func filtered(
        _ lines: [DictationLine],
        episode: DictationEpisodeProgress?,
        filter: DictationFilter
    ) -> [DictationLine] {
        lines.filter { line in
            let progress = episode?.progress(for: line.id)
            switch filter {
            case .all:
                return true
            case .unfinished:
                return progress?.passed != true
            case .needsPractice:
                guard let progress else { return false }
                return !progress.passed
            }
        }
    }

    public static func summary(lines: [DictationLine], episode: DictationEpisodeProgress?) -> DictationSummary {
        let progress = lines.compactMap { episode?.progress(for: $0.id) }
        let attempted = progress.filter { $0.attempts > 0 }
        let average = attempted.isEmpty ? 0 : Int((Double(attempted.reduce(0) { $0 + $1.bestAccuracy }) / Double(attempted.count)).rounded())
        return DictationSummary(
            total: lines.count,
            attempted: attempted.count,
            passed: progress.filter(\.passed).count,
            averageAccuracy: average
        )
    }

    public static func markdown(lines: [DictationLine], episode: DictationEpisodeProgress) -> String {
        let summary = summary(lines: lines, episode: episode)
        var output = [
            "# Dictation Practice: \(episode.title.components(separatedBy: .newlines).joined(separator: " "))",
            "",
            "Passed \(summary.passed) of \(summary.total) lines. Average best score: \(summary.averageAccuracy)%",
            ""
        ]
        for (index, line) in lines.enumerated() {
            guard let progress = episode.progress(for: line.id) else { continue }
            let seconds = Int(min(line.startTime, Double(Int32.max)))
            let time = String(format: "%d:%02d", seconds / 60, seconds % 60)
            output.append("## \(index + 1). \(time)")
            output.append("")
            output.append("- Transcript: \(line.text)")
            output.append("- Your answer: \(progress.lastAnswer.components(separatedBy: .newlines).joined(separator: " "))")
            output.append("- Best score: \(progress.bestAccuracy)%")
            output.append("- Attempts: \(progress.attempts)")
            if progress.revealed {
                output.append("- Answer revealed")
            }
            output.append("")
        }
        return output.joined(separator: "\n")
    }
}
