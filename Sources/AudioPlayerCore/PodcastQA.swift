import Foundation

public enum PodcastQAStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case unanswered
    case answered
    case followUp

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .unanswered: return "Unanswered"
        case .answered: return "Answered"
        case .followUp: return "Needs follow-up"
        }
    }
}

public struct PodcastQAEntry: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var question: SpeakerTurn
    public var answers: [SpeakerTurn]
    public var questionText: String
    public var note: String
    public var tags: [String]
    public var status: PodcastQAStatus
    public var pinned: Bool

    public init(id: UUID = UUID(), question: SpeakerTurn, answers: [SpeakerTurn], questionText: String? = nil) {
        self.id = id
        self.question = question
        self.answers = answers
        self.questionText = questionText ?? question.text
        self.note = ""
        self.tags = []
        self.status = answers.isEmpty ? .unanswered : .answered
        self.pinned = false
    }

    public var playbackTurns: [SpeakerTurn] { [question] + answers }

    public func cleaned() throws -> PodcastQAEntry {
        var value = self
        value.questionText = questionText.trimmingCharacters(in: .whitespacesAndNewlines)
        value.note = note.trimmingCharacters(in: .whitespacesAndNewlines)
        var seen = Set<String>()
        value.tags = tags.map(SpeakerToolText.clean).filter {
            !$0.isEmpty && seen.insert(SpeakerToolText.key($0)).inserted
        }
        try value.validate()
        return value
    }

    public func validate() throws {
        try question.validate()
        guard !questionText.isEmpty, questionText.count <= 20_000 else {
            throw SpeakerMapError.invalid("Enter a question of 1 to 20,000 characters")
        }
        guard note.count <= 10_000 else {
            throw SpeakerMapError.invalid("A note can contain up to 10,000 characters")
        }
        guard tags.count <= 12, tags.allSatisfy({ !$0.isEmpty && $0.count <= 40 && $0 == SpeakerToolText.clean($0) }),
              Set(tags.map(SpeakerToolText.key)).count == tags.count else {
            throw SpeakerMapError.invalid("Use up to 12 different tags of 1 to 40 characters")
        }
        guard answers.count <= 20 else {
            throw SpeakerMapError.invalid("A question can have up to 20 answer turns")
        }
        var previousEnd = question.end
        var ids: Set<UUID> = [question.id]
        for answer in answers {
            try answer.validate()
            guard answer.trackID == question.trackID, answer.start >= previousEnd,
                  ids.insert(answer.id).inserted else {
                throw SpeakerMapError.invalid("Choose answer turns after the question in the same episode")
            }
            previousEnd = answer.end
        }
        if status == .answered && answers.isEmpty && note.isEmpty {
            throw SpeakerMapError.invalid("Add an answer turn or write a note before marking this question as answered")
        }
    }

    public func sourceChanged(in map: SpeakerMapState) -> Bool {
        let current = Dictionary(map.turns.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return playbackTurns.contains { current[$0.id] != $0 }
    }
}

public struct PodcastQAFilter: Codable, Equatable, Sendable {
    public var text = ""
    public var episodeID: UUID?
    public var speaker = ""
    public var tag = ""
    public var status: PodcastQAStatus?
    public var pinnedOnly = false

    public init() {}
}

public struct PodcastQAState: StudyPersistedState {
    public var entries: [PodcastQAEntry] = []
    public var dismissed: [UUID] = []
    public var filter = PodcastQAFilter()
    public var pauseBetweenQuestionAndAnswer = true

    public init() {}

    public func validate() throws {
        guard entries.count <= 2000, dismissed.count <= 10_000 else {
            throw SpeakerMapError.invalid("The question notebook has reached its storage limit")
        }
        guard Set(entries.map { $0.id }).count == entries.count,
              Set(dismissed).count == dismissed.count else {
            throw SpeakerMapError.invalid("The question notebook contains duplicate entries")
        }
        for entry in entries { try entry.validate() }
        guard filter.text.count <= 500, filter.speaker.count <= 80, filter.tag.count <= 40 else {
            throw SpeakerMapError.invalid("The question filter is too long")
        }
    }

    public static func questionSentences(_ text: String) -> String? {
        var sentences: [String] = []
        var current = ""
        for character in text {
            current.append(character)
            if ".!?。！？\n".contains(character) {
                let sentence = SpeakerToolText.clean(current)
                if sentence.contains("?") || sentence.contains("？") {
                    sentences.append(sentence)
                }
                current = ""
            }
        }
        let result = sentences.joined(separator: " ")
        return result.isEmpty ? nil : result
    }

    public func suggestions(map: SpeakerMapState, tracks: [AudioTrack], aliases: SpeakerSearchState) -> [PodcastQAEntry] {
        let savedQuestions = Set(entries.map { $0.question.id })
        let hidden = Set(dismissed)
        var result: [PodcastQAEntry] = []
        let grouped = Dictionary(grouping: map.turns, by: { $0.trackID })
        var trackOrder: [UUID] = []
        var seen = Set<UUID>()
        for track in tracks where seen.insert(track.id).inserted {
            trackOrder.append(track.id)
        }
        for trackID in trackOrder {
            let turns = (grouped[trackID] ?? []).sorted { $0.start < $1.start }
            for index in turns.indices {
                let question = turns[index]
                guard !savedQuestions.contains(question.id), !hidden.contains(question.id),
                      let text = Self.questionSentences(question.text) else { continue }
                var answers: [SpeakerTurn] = []
                var previous = question
                let asker = SpeakerToolText.key(aliases.canonical(question.speaker))
                for next in turns.dropFirst(index + 1) {
                    guard next.start - previous.end <= 15 else { break }
                    let speaker = SpeakerToolText.key(aliases.canonical(next.speaker))
                    if answers.isEmpty {
                        guard speaker != asker else { break }
                        answers.append(next)
                    } else {
                        let responder = SpeakerToolText.key(aliases.canonical(answers[0].speaker))
                        guard speaker == responder, answers.count < 20 else { break }
                        answers.append(next)
                    }
                    previous = next
                }
                result.append(PodcastQAEntry(id: question.id, question: question, answers: answers, questionText: text))
            }
        }
        return result
    }

    public func matches(_ entry: PodcastQAEntry, filter: PodcastQAFilter, tracks: [AudioTrack]) -> Bool {
        if let episode = filter.episodeID, entry.question.trackID != episode { return false }
        if let status = filter.status, entry.status != status { return false }
        if filter.pinnedOnly && !entry.pinned { return false }
        let speaker = SpeakerToolText.key(filter.speaker)
        if !speaker.isEmpty && !entry.playbackTurns.contains(where: { SpeakerToolText.key($0.speaker).contains(speaker) }) {
            return false
        }
        let tag = SpeakerToolText.key(filter.tag)
        if !tag.isEmpty && !entry.tags.contains(where: { SpeakerToolText.key($0) == tag }) { return false }
        let title = tracks.first(where: { $0.id == entry.question.trackID })?.title ?? ""
        let fields = [entry.questionText, entry.note, title] + entry.tags + entry.playbackTurns.flatMap { [$0.speaker, $0.text] }
        let haystack = SpeakerToolText.key(fields.joined(separator: " "))
        return SpeakerToolText.key(filter.text).split(separator: " ").allSatisfy { haystack.contains(String($0)) }
    }

    public var allTags: [String] {
        var seen = Set<String>()
        var result: [String] = []
        for tag in entries.flatMap({ $0.tags }) where seen.insert(SpeakerToolText.key(tag)).inserted {
            result.append(tag)
        }
        return result.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    public mutating func put(_ input: PodcastQAEntry) throws {
        let value = try input.cleaned()
        var next = self
        if let index = next.entries.firstIndex(where: { $0.id == value.id }) {
            guard next.entries[index].question.id == value.question.id,
                  next.entries[index].question.trackID == value.question.trackID else {
                throw SpeakerMapError.invalid("A saved question cannot be moved to another speaker turn")
            }
            next.entries[index] = value
        } else {
            guard !next.entries.contains(where: { $0.question.id == value.question.id }) else {
                throw SpeakerMapError.invalid("This question is already in the notebook")
            }
            next.entries.append(value)
        }
        next.dismissed.removeAll { $0 == value.question.id }
        try next.validate()
        self = next
    }

    public mutating func refresh(_ id: UUID, map: SpeakerMapState) throws {
        guard let index = entries.firstIndex(where: { $0.id == id }) else {
            throw SpeakerMapError.invalid("This question no longer exists")
        }
        var entry = entries[index]
        let current = Dictionary(map.turns.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        guard let question = current[entry.question.id], question.trackID == entry.question.trackID else {
            throw SpeakerMapError.invalid("The original question was deleted from Speaker Map. The saved copy is still available")
        }
        var answers: [SpeakerTurn] = []
        for answer in entry.answers {
            guard let updated = current[answer.id] else {
                throw SpeakerMapError.invalid("An answer turn was deleted from Speaker Map. Edit this question to choose another answer")
            }
            answers.append(updated)
        }
        entry.question = question
        entry.answers = answers
        try put(entry)
    }

    public static func markdown(_ entries: [PodcastQAEntry], tracks: [AudioTrack]) -> String {
        guard !entries.isEmpty else { return "" }
        var lines = ["# Podcast Questions and Answers", ""]
        for entry in entries {
            let title = tracks.first(where: { $0.id == entry.question.trackID })?.title ?? "Missing episode"
            lines.append("## " + SpeakerToolText.clean(entry.questionText))
            lines.append("")
            lines.append("\(SpeakerToolText.clean(title)) · \(SpeakerMapTime.format(entry.question.start)) · \(SpeakerToolText.clean(entry.question.speaker)) · \(entry.status.title)")
            lines.append("")
            for answer in entry.answers {
                let text = answer.text.isEmpty ? "(No transcript)" : SpeakerToolText.clean(answer.text)
                lines.append("- **\(SpeakerToolText.clean(answer.speaker))** (\(SpeakerMapTime.format(answer.start))–\(SpeakerMapTime.format(answer.end))): \(text)")
            }
            if !entry.note.isEmpty {
                lines.append("")
                lines.append("Note: " + SpeakerToolText.clean(entry.note))
            }
            if !entry.tags.isEmpty {
                lines.append("")
                lines.append("Tags: " + entry.tags.joined(separator: ", "))
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }
}
