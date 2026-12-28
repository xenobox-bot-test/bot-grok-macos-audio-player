import Foundation

public struct PodcastDecisionCriterion: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var weight: Int

    public init(id: UUID = UUID(), name: String, weight: Int = 3) {
        self.id = id
        self.name = name
        self.weight = weight
    }
}

public struct PodcastDecisionOption: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var notes: String
    public var scores: [String: Int]
    public var eliminated: Bool

    public init(id: UUID = UUID(), title: String, start: TimeInterval, end: TimeInterval,
                notes: String = "", scores: [String: Int] = [:], eliminated: Bool = false) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.notes = notes
        self.scores = scores
        self.eliminated = eliminated
    }
}

public enum PodcastDecisionMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case ranked
    case chronological
    case fullEpisode

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .ranked: return "Highest Score First"
        case .chronological: return "Episode Order"
        case .fullEpisode: return "Entire Episode"
        }
    }
}

public struct PodcastDecisionDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var episodeTitle: String
    public var question: String
    public var criteria: [PodcastDecisionCriterion]
    public var options: [PodcastDecisionOption]
    public var finalChoiceID: UUID?
    public var finalReason: String
}

public struct PodcastDecisionProject: AudioProject {
    public static let kindName = "podcast decision"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var question = ""
    public var criteria: [PodcastDecisionCriterion] = [
        PodcastDecisionCriterion(name: "Usefulness", weight: 3),
        PodcastDecisionCriterion(name: "Feasibility", weight: 3)
    ]
    public var options: [PodcastDecisionOption] = []
    public var finalChoiceID: UUID?
    public var finalReason = ""
    public var mode = PodcastDecisionMode.ranked
    public var currentOptionID: UUID?
    public var position: TimeInterval = 0
    public var finished = false

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public func score(for option: PodcastDecisionOption) -> Double? {
        guard !criteria.isEmpty else { return nil }
        var total = 0
        var weights = 0
        for criterion in criteria {
            guard let value = option.scores[criterion.id.uuidString] else { return nil }
            total += value * criterion.weight
            weights += criterion.weight
        }
        guard weights > 0 else { return nil }
        return Double(total) / Double(weights)
    }

    public var rankedOptions: [PodcastDecisionOption] {
        options.enumerated().sorted { left, right in
            if left.element.eliminated != right.element.eliminated {
                return !left.element.eliminated
            }
            let a = score(for: left.element)
            let b = score(for: right.element)
            switch (a, b) {
            case let (x?, y?) where x != y:
                return x > y
            case (.some, .none):
                return true
            case (.none, .some):
                return false
            default:
                if left.element.start != right.element.start {
                    return left.element.start < right.element.start
                }
                return left.offset < right.offset
            }
        }.map(\.element)
    }

    public var leadingOptions: [PodcastDecisionOption] {
        let available = rankedOptions.filter { !$0.eliminated }
        guard let first = available.first, let best = score(for: first) else { return [] }
        return available.filter {
            guard let value = score(for: $0) else { return false }
            return abs(value - best) < 0.000001
        }
    }

    public var finalChoice: PodcastDecisionOption? {
        options.first { $0.id == finalChoiceID }
    }

    public var queue: [PodcastDecisionOption] {
        switch mode {
        case .ranked:
            return rankedOptions.filter { !$0.eliminated }
        case .chronological:
            return options.enumerated().filter { !$0.element.eliminated }.sorted {
                if $0.element.start == $1.element.start { return $0.offset < $1.offset }
                return $0.element.start < $1.element.start
            }.map(\.element)
        case .fullEpisode:
            return []
        }
    }

    public var currentOption: PodcastDecisionOption? {
        queue.first { $0.id == currentOptionID }
    }

    public func validate() throws {
        try audio.validate()
        guard audio.start == 0 else {
            throw AudioToolError.invalid("A decision matrix must start at the beginning of the episode")
        }
        guard question.count <= 500, AudioToolText.clean(question) == question,
              finalReason.count <= 2000, AudioToolText.clean(finalReason) == finalReason else {
            throw AudioToolError.invalid("The question can contain up to 500 characters and the decision reason up to 2000")
        }
        guard (1...10).contains(criteria.count),
              Set(criteria.map(\.id)).count == criteria.count else {
            throw AudioToolError.invalid("Use between 1 and 10 criteria with unique identifiers")
        }
        var names = Set<String>()
        for criterion in criteria {
            guard try AudioToolText.name(criterion.name, label: "criterion", limit: 80) == criterion.name,
                  (1...5).contains(criterion.weight) else {
                throw AudioToolError.invalid("Each criterion needs a name and a weight from 1 to 5")
            }
            guard names.insert(criterion.name.lowercased()).inserted else {
                throw AudioToolError.invalid("Criterion names must be unique")
            }
        }
        guard options.count <= 50, Set(options.map(\.id)).count == options.count else {
            throw AudioToolError.invalid("Save up to 50 options with unique identifiers")
        }
        let criterionKeys = Set(criteria.map { $0.id.uuidString })
        for option in options {
            guard try AudioToolText.name(option.title, label: "option title") == option.title else {
                throw AudioToolError.invalid("Option titles cannot start or end with whitespace")
            }
            guard AudioToolText.validTime(option.start), AudioToolText.validTime(option.end),
                  option.start >= audio.start, option.end <= audio.end,
                  option.end - option.start >= 0.1 - 0.000001 else {
                throw AudioToolError.invalid("Each option must refer to at least 0.1 seconds inside the episode")
            }
            guard option.notes.count <= 2000, AudioToolText.clean(option.notes) == option.notes else {
                throw AudioToolError.invalid("Option notes can contain up to 2000 characters without surrounding whitespace")
            }
            for (key, value) in option.scores {
                guard criterionKeys.contains(key), (0...5).contains(value) else {
                    throw AudioToolError.invalid("Scores must refer to existing criteria and be between 0 and 5")
                }
            }
        }
        if let finalChoiceID {
            guard let choice = options.first(where: { $0.id == finalChoiceID }), !choice.eliminated else {
                throw AudioToolError.invalid("The final decision must refer to an available option")
            }
            guard score(for: choice) != nil else {
                throw AudioToolError.invalid("Score every criterion for the chosen option")
            }
        } else if !finalReason.isEmpty {
            throw AudioToolError.invalid("Choose an option before saving a decision reason")
        }
        guard position.isFinite, position >= audio.start, position <= audio.end else {
            throw AudioToolError.invalid("The saved position is outside the episode")
        }
        if mode != .fullEpisode {
            if let currentOptionID {
                guard let current = queue.first(where: { $0.id == currentOptionID }),
                      position >= current.start, position <= current.end else {
                    throw AudioToolError.invalid("The saved position does not match the current option")
                }
            } else if !queue.isEmpty {
                throw AudioToolError.invalid("Select an option before saving")
            }
        }
    }

    private mutating func change(_ body: (inout PodcastDecisionProject) throws -> Void) throws {
        var next = self
        try body(&next)
        if let choiceID = next.finalChoiceID {
            if let choice = next.options.first(where: { $0.id == choiceID }),
               !choice.eliminated, next.score(for: choice) != nil {
            } else {
                next.finalChoiceID = nil
                next.finalReason = ""
            }
        }
        if next.mode != .fullEpisode {
            if let current = next.currentOption {
                if next.position < current.start || next.position > current.end {
                    next.position = current.start
                    next.finished = false
                }
            } else {
                next.restart()
            }
        }
        try next.validate()
        self = next
    }

    public mutating func setQuestion(_ value: String) throws {
        try change { $0.question = AudioToolText.clean(value) }
    }

    public mutating func saveCriterion(_ criterion: PodcastDecisionCriterion) throws {
        var value = criterion
        value.name = try AudioToolText.name(value.name, label: "criterion", limit: 80)
        try change { next in
            if let index = next.criteria.firstIndex(where: { $0.id == value.id }) {
                next.criteria[index] = value
            } else {
                next.criteria.append(value)
            }
        }
    }

    public mutating func removeCriterion(_ criterionID: UUID) throws {
        try change { next in
            guard next.criteria.contains(where: { $0.id == criterionID }) else {
                throw AudioToolError.invalid("This criterion no longer exists")
            }
            guard next.criteria.count > 1 else {
                throw AudioToolError.invalid("Keep at least one criterion")
            }
            next.criteria.removeAll { $0.id == criterionID }
            for index in next.options.indices {
                next.options[index].scores.removeValue(forKey: criterionID.uuidString)
            }
        }
    }

    public mutating func saveOption(_ option: PodcastDecisionOption) throws {
        var value = option
        value.title = try AudioToolText.name(value.title, label: "option title")
        value.notes = AudioToolText.clean(value.notes)
        try change { next in
            if let index = next.options.firstIndex(where: { $0.id == value.id }) {
                next.options[index] = value
            } else {
                next.options.append(value)
            }
        }
    }

    public mutating func removeOption(_ optionID: UUID) throws {
        try change { next in
            guard next.options.contains(where: { $0.id == optionID }) else {
                throw AudioToolError.invalid("This option no longer exists")
            }
            next.options.removeAll { $0.id == optionID }
        }
    }

    public mutating func setScore(_ score: Int?, optionID: UUID, criterionID: UUID) throws {
        if let score, !(0...5).contains(score) {
            throw AudioToolError.invalid("Scores must be between 0 and 5")
        }
        try change { next in
            guard let index = next.options.firstIndex(where: { $0.id == optionID }) else {
                throw AudioToolError.invalid("This option no longer exists")
            }
            guard next.criteria.contains(where: { $0.id == criterionID }) else {
                throw AudioToolError.invalid("This criterion no longer exists")
            }
            next.options[index].scores[criterionID.uuidString] = score
        }
    }

    public mutating func setEliminated(_ eliminated: Bool, optionID: UUID) throws {
        try change { next in
            guard let index = next.options.firstIndex(where: { $0.id == optionID }) else {
                throw AudioToolError.invalid("This option no longer exists")
            }
            next.options[index].eliminated = eliminated
        }
    }

    public mutating func decide(_ optionID: UUID?, reason: String) throws {
        let text = AudioToolText.clean(reason)
        if let optionID {
            guard let option = options.first(where: { $0.id == optionID }) else {
                throw AudioToolError.invalid("This option no longer exists")
            }
            guard !option.eliminated else {
                throw AudioToolError.invalid("Restore this option before choosing it")
            }
            guard score(for: option) != nil else {
                throw AudioToolError.invalid("Score every criterion for the chosen option")
            }
        } else if !text.isEmpty {
            throw AudioToolError.invalid("Choose an option before saving a decision reason")
        }
        try change { next in
            next.finalChoiceID = optionID
            next.finalReason = text
        }
    }

    public mutating func setMode(_ value: PodcastDecisionMode) throws {
        try change { next in
            next.mode = value
            next.restart()
        }
    }

    public mutating func restart() {
        finished = false
        if mode == .fullEpisode {
            currentOptionID = nil
            position = audio.start
        } else {
            currentOptionID = queue.first?.id
            position = queue.first?.start ?? audio.start
        }
    }

    public mutating func select(_ optionID: UUID) throws {
        guard let option = options.first(where: { $0.id == optionID }) else {
            throw AudioToolError.invalid("This option no longer exists")
        }
        guard !option.eliminated else {
            throw AudioToolError.invalid("Restore this option before playing it")
        }
        if mode == .fullEpisode { mode = .chronological }
        currentOptionID = option.id
        position = option.start
        finished = false
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                next.options.removeAll { $0.end > track.duration }
            }
            next.restart()
        }
    }

    public mutating func preparePlayback() throws {
        if finished { restart() }
        if mode == .fullEpisode {
            if position >= audio.end { position = audio.start }
            return
        }
        guard let current = currentOption else {
            throw AudioToolError.invalid("Add or restore an option before playing")
        }
        if position >= current.end { position = current.start }
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        guard mode != .fullEpisode, let current = currentOption else {
            return AudioProjectCursor(segment: audio, position: position)
        }
        var segment = audio
        segment.start = current.start
        segment.end = current.end
        return AudioProjectCursor(segment: segment, position: position)
    }

    public mutating func recordPlayback(_ time: TimeInterval) {
        guard time.isFinite else { return }
        if mode != .fullEpisode, let current = currentOption {
            position = min(current.end, max(current.start, time))
        } else {
            position = min(audio.end, max(audio.start, time))
        }
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        if mode == .fullEpisode {
            position = audio.end
            finished = true
            return .stop("Finished the episode")
        }
        let items = queue
        guard let index = items.firstIndex(where: { $0.id == currentOptionID }) else {
            throw AudioToolError.invalid("The current option no longer exists")
        }
        guard index + 1 < items.count else {
            position = items[index].end
            finished = true
            return .stop("Finished listening to the options")
        }
        currentOptionID = items[index + 1].id
        position = items[index + 1].start
        return .continuePlaying
    }

    public mutating func seekPlayback(to time: TimeInterval) throws {
        guard time.isFinite, time >= audio.start, time < audio.end else {
            throw AudioToolError.invalid("Choose a position inside the episode")
        }
        if mode != .fullEpisode {
            if let current = currentOption, time >= current.start, time < current.end {
                position = time
                finished = false
                return
            }
            guard let match = queue.first(where: { time >= $0.start && time < $0.end }) else {
                throw AudioToolError.invalid("Choose a time inside an available option, or switch to the entire episode")
            }
            currentOptionID = match.id
        }
        position = time
        finished = false
    }

    public func playbackBoundaryChanged(from segment: AudioToolSegment) -> AudioProjectSeekAction {
        if finished { return .stop }
        guard let cursor = try? playbackCursor() else { return .stop }
        return cursor.segment == segment ? .keep : .restart
    }

    public func documentData() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(PodcastDecisionDocument(
            format: "audio-player-podcast-decision", version: 1,
            episodeTitle: audio.sourceTitle, question: question, criteria: criteria,
            options: options, finalChoiceID: finalChoiceID, finalReason: finalReason
        ))
    }

    public mutating func importDocument(_ data: Data) throws {
        guard !data.isEmpty, data.count <= 10_000_000 else {
            throw AudioToolError.invalid("Choose a decision document smaller than 10 MB")
        }
        let document: PodcastDecisionDocument
        do {
            document = try JSONDecoder().decode(PodcastDecisionDocument.self, from: data)
        } catch {
            throw AudioToolError.invalid("This file is not a valid podcast decision document")
        }
        guard document.format == "audio-player-podcast-decision", document.version == 1 else {
            throw AudioToolError.invalid("This podcast decision format or version is not supported")
        }
        var imported = self
        imported.question = AudioToolText.clean(document.question)
        imported.criteria = document.criteria
        imported.options = document.options
        imported.finalChoiceID = document.finalChoiceID
        imported.finalReason = AudioToolText.clean(document.finalReason)
        imported.restart()
        try imported.validate()

        var criterionMap: [String: String] = [:]
        for index in imported.criteria.indices {
            let replacement = UUID()
            criterionMap[imported.criteria[index].id.uuidString] = replacement.uuidString
            imported.criteria[index].id = replacement
        }
        var optionMap: [UUID: UUID] = [:]
        for index in imported.options.indices {
            let replacement = UUID()
            optionMap[imported.options[index].id] = replacement
            imported.options[index].id = replacement
            var scores: [String: Int] = [:]
            for (key, value) in imported.options[index].scores {
                guard let mapped = criterionMap[key] else {
                    throw AudioToolError.invalid("An imported score refers to an unknown criterion")
                }
                scores[mapped] = value
            }
            imported.options[index].scores = scores
        }
        if let choice = imported.finalChoiceID {
            imported.finalChoiceID = optionMap[choice]
        }
        imported.restart()
        try imported.validate()
        self = imported
    }

    public func csvData() -> Data {
        var header = ["option", "start_seconds", "end_seconds", "eliminated", "weighted_score", "final_choice"]
        header.append(contentsOf: criteria.map { "\($0.name) (weight \($0.weight))" })
        header.append("notes")
        var lines = [header.map { ListenerCSV.field($0) }.joined(separator: ",")]
        for option in rankedOptions {
            var row = [
                option.title, String(option.start), String(option.end),
                option.eliminated ? "yes" : "no",
                score(for: option).map { String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), $0) } ?? "",
                finalChoiceID == option.id ? "yes" : "no"
            ]
            row.append(contentsOf: criteria.map { criterion in
                option.scores[criterion.id.uuidString].map(String.init) ?? ""
            })
            row.append(option.notes)
            lines.append(row.map { ListenerCSV.field($0) }.joined(separator: ","))
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }
}
