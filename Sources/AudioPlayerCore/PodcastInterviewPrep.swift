import Foundation

public enum InterviewPriority: String, Codable, CaseIterable, Identifiable, Sendable {
    case essential
    case normal
    case optional

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .essential: return "Essential"
        case .normal: return "Normal"
        case .optional: return "Optional"
        }
    }

    public var rank: Int {
        switch self {
        case .essential: return 0
        case .normal: return 1
        case .optional: return 2
        }
    }
}

public enum InterviewQuestionStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case planned
    case answered
    case partial
    case declined

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .planned: return "Planned"
        case .answered: return "Answered"
        case .partial: return "Partially Answered"
        case .declined: return "Declined"
        }
    }
}

public enum InterviewMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case all
    case unresolved
    case answered
    case essential
    case followUps
    case topic

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All Questions"
        case .unresolved: return "Unresolved"
        case .answered: return "Answered"
        case .essential: return "Essential"
        case .followUps: return "Follow-ups"
        case .topic: return "Topic"
        }
    }
}

public struct InterviewQuestion: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var text: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var topic: String
    public var priority: InterviewPriority
    public var parentID: UUID?
    public var estimatedMinutes: Int
    public var status: InterviewQuestionStatus
    public var answer: String
    public var rating: Int
    public var offRecord: Bool
    public var notes: String

    public init(id: UUID = UUID(), text: String = "", start: TimeInterval = 0,
                end: TimeInterval = 5, topic: String = "General",
                priority: InterviewPriority = .normal, parentID: UUID? = nil,
                estimatedMinutes: Int = 3, notes: String = "") {
        self.id = id
        self.text = text
        self.start = start
        self.end = end
        self.topic = topic
        self.priority = priority
        self.parentID = parentID
        self.estimatedMinutes = estimatedMinutes
        self.status = .planned
        self.answer = ""
        self.rating = 0
        self.offRecord = false
        self.notes = notes
    }

    public var unresolved: Bool { status == .planned || status == .partial }

    public func cleaned() -> InterviewQuestion {
        var value = self
        value.text = AudioToolText.clean(text)
        value.topic = AudioToolText.clean(topic)
        value.answer = AudioToolText.clean(answer)
        value.notes = AudioToolText.clean(notes)
        return value
    }

    public func validate(audio: AudioToolSegment) throws {
        try ListenerEntryValidation.range(start: start, end: end, audio: audio)
        try ListenerEntryValidation.text(text, label: "interview question", limit: 500)
        try ListenerEntryValidation.text(topic, label: "topic", limit: 100)
        try ListenerEntryValidation.note(answer, limit: 4000)
        try ListenerEntryValidation.note(notes, limit: 2000)
        guard (1...120).contains(estimatedMinutes) else {
            throw AudioToolError.invalid("The estimated time for a question must be between 1 and 120 minutes")
        }
        guard parentID != id else {
            throw AudioToolError.invalid("A question cannot be a follow-up to itself")
        }
        guard (0...5).contains(rating) else {
            throw AudioToolError.invalid("Rate the answer from 1 to 5 or leave it unrated")
        }
        switch status {
        case .planned:
            guard answer.isEmpty, rating == 0 else {
                throw AudioToolError.invalid("A planned question cannot have an answer or rating")
            }
        case .answered, .partial:
            try ListenerEntryValidation.text(answer, label: "answer summary", limit: 4000)
        case .declined:
            guard rating == 0 else {
                throw AudioToolError.invalid("A declined question cannot have an answer rating")
            }
        }
    }
}

public struct InterviewTopicSummary: Equatable, Identifiable, Sendable {
    public var id: String
    public var topic: String
    public var total: Int
    public var answered: Int
    public var remainingMinutes: Int
}

public struct InterviewDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var guest: String
    public var background: String
    public var offLimits: [String]
    public var timeBudget: Int
    public var questions: [InterviewQuestion]
}

public struct PodcastInterviewPrepProject: AudioProject {
    public static let kindName = "podcast interview preparation"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var questions: [InterviewQuestion] = []
    public var guest = ""
    public var background = ""
    public var offLimits: [String] = []
    public var timeBudget = 45
    public var mode = InterviewMode.all
    public var topicFilter = ""
    public var timeline = ListenerTimelinePlayback()

    public var position: TimeInterval { timeline.position }

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public func question(_ id: UUID?) -> InterviewQuestion? {
        guard let id else { return nil }
        return questions.first { $0.id == id }
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        try ListenerEntryValidation.note(guest, limit: 200)
        try ListenerEntryValidation.note(background, limit: 4000)
        guard (1...600).contains(timeBudget) else {
            throw AudioToolError.invalid("The interview time budget must be between 1 and 600 minutes")
        }
        guard offLimits.count <= 30,
              Set(offLimits.map { $0.lowercased() }).count == offLimits.count else {
            throw AudioToolError.invalid("Save up to 30 different off-limits topics")
        }
        for topic in offLimits {
            try ListenerEntryValidation.text(topic, label: "off-limits topic", limit: 100)
        }
        guard questions.count <= 300, Set(questions.map { $0.id }).count == questions.count else {
            throw AudioToolError.invalid("Save up to 300 interview questions with unique identifiers")
        }
        var positions: [UUID: Int] = [:]
        for (index, question) in questions.enumerated() { positions[question.id] = index }
        let forbidden = Set(offLimits.map { $0.lowercased() })
        for (index, question) in questions.enumerated() {
            try question.validate(audio: audio)
            if index > 0 && questions[index - 1].start > question.start {
                throw AudioToolError.invalid("Interview questions must be in time order")
            }
            guard !forbidden.contains(question.topic.lowercased()) else {
                throw AudioToolError.invalid("The topic \(question.topic) is off limits for this guest")
            }
            if let parentID = question.parentID {
                guard let parentIndex = positions[parentID] else {
                    throw AudioToolError.invalid("A follow-up question refers to a question that no longer exists")
                }
                guard parentIndex < index else {
                    throw AudioToolError.invalid("A follow-up question must come after the question it follows")
                }
                if questions[parentIndex].offRecord && !question.offRecord {
                    throw AudioToolError.invalid("Follow-ups to an off-record question must also be off the record")
                }
            }
        }
        if mode == .topic {
            guard topics.contains(where: { $0.lowercased() == topicFilter.lowercased() }) else {
                throw AudioToolError.invalid("Choose a topic that exists in this interview")
            }
        }
    }

    public var topics: [String] {
        var result: [String] = []
        var seen = Set<String>()
        for question in questions {
            if seen.insert(question.topic.lowercased()).inserted {
                result.append(question.topic)
            }
        }
        return result
    }

    public var topicSummaries: [InterviewTopicSummary] {
        topics.map { topic in
            let matching = questions.filter { $0.topic.lowercased() == topic.lowercased() }
            return InterviewTopicSummary(
                id: topic.lowercased(), topic: topic, total: matching.count,
                answered: matching.filter { $0.status == .answered }.count,
                remainingMinutes: matching.filter { $0.unresolved }.reduce(0) { $0 + $1.estimatedMinutes }
            )
        }
    }

    public var remainingMinutes: Int {
        questions.filter { $0.unresolved }.reduce(0) { $0 + $1.estimatedMinutes }
    }

    public var completion: Double {
        questions.isEmpty ? 0 :
            Double(questions.filter { !$0.unresolved }.count) / Double(questions.count)
    }

    public func followUps(of id: UUID) -> [InterviewQuestion] {
        questions.filter { $0.parentID == id }
    }

    public func descendants(of id: UUID) -> Set<UUID> {
        var result = Set<UUID>()
        var queue = [id]
        while let current = queue.popLast() {
            for child in questions where child.parentID == current {
                if result.insert(child.id).inserted {
                    queue.append(child.id)
                }
            }
        }
        return result
    }

    public var suggestedQuestions: [InterviewQuestion] {
        questions.enumerated().filter { $0.element.unresolved }.sorted {
            let a = $0.element
            let b = $1.element
            if a.priority.rank != b.priority.rank { return a.priority.rank < b.priority.rank }
            if (a.status == .partial) != (b.status == .partial) { return a.status == .partial }
            return $0.offset < $1.offset
        }.map { $0.element }
    }

    public var fittingPlan: [InterviewQuestion] {
        var used = 0
        var chosen = Set<UUID>()
        for question in suggestedQuestions {
            if used + question.estimatedMinutes <= timeBudget {
                chosen.insert(question.id)
                used += question.estimatedMinutes
            }
        }
        return questions.filter { chosen.contains($0.id) }
    }

    public var visibleQuestions: [InterviewQuestion] {
        questions.filter { question in
            switch mode {
            case .all: return true
            case .unresolved: return question.unresolved
            case .answered: return question.status == .answered
            case .essential: return question.priority == .essential
            case .followUps: return question.parentID != nil
            case .topic: return question.topic.lowercased() == topicFilter.lowercased()
            }
        }
    }

    private func audibleSegments() -> [AudioToolSegment] {
        let hidden = questions.filter { $0.offRecord }
        var ranges: [ListenerTimeRange] = []
        for question in visibleQuestions where !question.offRecord {
            var pieces = [ListenerTimeRange(question.start, question.end)]
            for secret in hidden {
                var next: [ListenerTimeRange] = []
                for piece in pieces {
                    if secret.end <= piece.start || secret.start >= piece.end {
                        next.append(piece)
                    } else {
                        if secret.start > piece.start {
                            next.append(ListenerTimeRange(piece.start, secret.start))
                        }
                        if secret.end < piece.end {
                            next.append(ListenerTimeRange(secret.end, piece.end))
                        }
                    }
                }
                pieces = next
            }
            ranges.append(contentsOf: pieces)
        }
        return ListenerTimelinePlayback.merged(audio: audio, ranges: ranges)
    }

    public var playbackSegments: [AudioToolSegment] { audibleSegments() }

    private mutating func change(_ body: (inout PodcastInterviewPrepProject) throws -> Void) throws {
        var next = self
        let previous = playbackSegments
        let atBeginning = !timeline.finished &&
            (previous.first == nil || timeline.position == previous.first?.start)
        try body(&next)
        var parents: [UUID: UUID] = [:]
        for question in next.questions {
            if let parent = question.parentID { parents[question.id] = parent }
        }
        var depths: [UUID: Int] = [:]
        for question in next.questions {
            var depth = 0
            var current = question.id
            var seen: Set<UUID> = [current]
            while let parent = parents[current], seen.insert(parent).inserted {
                depth += 1
                current = parent
            }
            depths[question.id] = depth
        }
        next.questions = next.questions.enumerated().sorted {
            if $0.element.start != $1.element.start {
                return $0.element.start < $1.element.start
            }
            let first = depths[$0.element.id] ?? 0
            let second = depths[$1.element.id] ?? 0
            return first == second ? $0.offset < $1.offset : first < second
        }.map { $0.element }
        if next.mode == .topic &&
            !next.topics.contains(where: { $0.lowercased() == next.topicFilter.lowercased() }) {
            next.mode = .all
            next.topicFilter = ""
            next.restart()
        }
        try next.validate()
        let segments = next.playbackSegments
        if segments.isEmpty {
            next.timeline = ListenerTimelinePlayback()
            next.timeline.position = next.audio.start
        } else if atBeginning && previous.first?.start != segments.first?.start {
            next.restart()
        } else if next.timeline.finished {
            if !segments.contains(where: { $0.end == next.timeline.position }) {
                next.timeline.finished = false
                next.timeline.reconcile(segments, audio: next.audio)
            }
        } else {
            next.timeline.reconcile(segments, audio: next.audio)
        }
        try next.validate()
        self = next
    }

    private func index(of id: UUID) throws -> Int {
        guard let index = questions.firstIndex(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This interview question no longer exists")
        }
        return index
    }

    public mutating func save(_ question: InterviewQuestion) throws {
        let value = question.cleaned()
        try change { next in
            if let index = next.questions.firstIndex(where: { $0.id == value.id }) {
                let previous = next.questions[index]
                var updated = value
                updated.status = previous.status
                updated.answer = previous.answer
                updated.rating = previous.rating
                updated.offRecord = previous.offRecord
                next.questions[index] = updated
            } else {
                var added = value
                added.status = .planned
                added.answer = ""
                added.rating = 0
                if let parent = next.question(added.parentID), parent.offRecord {
                    added.offRecord = true
                }
                next.questions.append(added)
            }
        }
    }

    @discardableResult
    public mutating func addFollowUp(to id: UUID, text: String, start: TimeInterval,
                                     end: TimeInterval, priority: InterviewPriority = .normal) throws -> UUID {
        let parent = questions[try index(of: id)]
        guard parent.status != .declined else {
            throw AudioToolError.invalid("The guest declined this question. Reopen it before adding a follow-up")
        }
        let followUp = InterviewQuestion(
            text: text, start: start, end: end, topic: parent.topic,
            priority: priority, parentID: parent.id, estimatedMinutes: 2
        )
        try save(followUp)
        return followUp.id
    }

    public mutating func recordAnswer(_ id: UUID, status: InterviewQuestionStatus,
                                      answer: String, rating: Int) throws {
        let index = try index(of: id)
        try change {
            $0.questions[index].status = status
            $0.questions[index].answer = AudioToolText.clean(answer)
            $0.questions[index].rating = rating
        }
    }

    public mutating func reopen(_ id: UUID) throws {
        let index = try index(of: id)
        try change {
            $0.questions[index].status = .planned
            $0.questions[index].answer = ""
            $0.questions[index].rating = 0
        }
    }

    public mutating func setOffRecord(_ id: UUID, _ offRecord: Bool) throws {
        let index = try index(of: id)
        if !offRecord, let parent = question(questions[index].parentID), parent.offRecord {
            throw AudioToolError.invalid("Put the original question back on the record before its follow-ups")
        }
        let affected = descendants(of: id).union([id])
        try change { next in
            for index in next.questions.indices where affected.contains(next.questions[index].id) {
                next.questions[index].offRecord = offRecord
            }
        }
    }

    public mutating func remove(_ id: UUID) throws {
        _ = try index(of: id)
        let removed = descendants(of: id).union([id])
        try change { $0.questions.removeAll { removed.contains($0.id) } }
    }

    public mutating func configureGuest(guest: String, background: String,
                                        offLimits: [String], timeBudget: Int) throws {
        let cleaned = offLimits.map { AudioToolText.clean($0) }.filter { !$0.isEmpty }
        try change {
            $0.guest = AudioToolText.clean(guest)
            $0.background = AudioToolText.clean(background)
            $0.offLimits = cleaned
            $0.timeBudget = timeBudget
        }
    }

    public mutating func configure(mode: InterviewMode, topic: String = "") throws {
        try change { next in
            let filter = mode == .topic ? AudioToolText.clean(topic) : ""
            let changed = next.mode != mode || next.topicFilter != filter
            next.mode = mode
            next.topicFilter = filter
            if mode == .topic && !next.topics.contains(where: { $0.lowercased() == filter.lowercased() }) {
                throw AudioToolError.invalid("Choose a topic that exists in this interview")
            }
            if changed { next.restart() }
        }
    }

    public func playbackStart(for id: UUID) -> TimeInterval? {
        guard let question = question(id), !question.offRecord,
              visibleQuestions.contains(where: { $0.id == id }) else { return nil }
        guard let segment = playbackSegments.first(where: {
            $0.end > question.start && $0.start < question.end
        }) else { return nil }
        return max(question.start, segment.start)
    }

    public mutating func select(_ id: UUID) throws {
        guard let start = playbackStart(for: id) else {
            throw AudioToolError.invalid("This question is off the record or hidden by the current filter")
        }
        try seekPlayback(to: start)
    }

    public mutating func restart() {
        timeline.restart(playbackSegments, audio: audio)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                var removed = Set<UUID>()
                for question in next.questions where question.end > next.audio.end {
                    removed.insert(question.id)
                    removed.formUnion(next.descendants(of: question.id))
                }
                next.questions.removeAll { removed.contains($0.id) }
            }
            next.restart()
        }
    }

    public mutating func preparePlayback() throws {
        try validate()
        try timeline.prepare(playbackSegments, audio: audio,
                             emptyMessage: "There are no interview questions available with these filters")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the interview questions")
    }

    public mutating func seekPlayback(to position: TimeInterval) throws {
        try timeline.seek(to: position, segments: playbackSegments, audio: audio)
    }

    public func playbackBoundaryChanged(from segment: AudioToolSegment) -> AudioProjectSeekAction {
        timeline.boundaryChanged(from: segment, segments: playbackSegments, audio: audio)
    }

    public func resolvedSeekPosition(for requested: TimeInterval) throws -> TimeInterval {
        try playbackCursor().position
    }

    public func documentData() throws -> Data {
        try validate()
        return try ListenerEntryValidation.encode(InterviewDocument(
            format: "audio-player-podcast-interview-prep", version: 1,
            guest: guest, background: background, offLimits: offLimits,
            timeBudget: timeBudget, questions: questions
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(InterviewDocument.self, from: data)
        guard document.format == "audio-player-podcast-interview-prep", document.version == 1 else {
            throw AudioToolError.invalid("This interview format or version is not supported")
        }
        guard document.questions.count <= 300,
              Set(document.questions.map { $0.id }).count == document.questions.count else {
            throw AudioToolError.invalid("Save up to 300 interview questions with unique identifiers")
        }
        var mapping: [UUID: UUID] = [:]
        for question in document.questions { mapping[question.id] = UUID() }
        let imported = try document.questions.map { question -> InterviewQuestion in
            var value = question.cleaned()
            try value.validate(audio: audio)
            guard let id = mapping[question.id] else {
                throw AudioToolError.invalid("An imported question has no identifier")
            }
            value.id = id
            if let parentID = question.parentID {
                guard let mapped = mapping[parentID] else {
                    throw AudioToolError.invalid("An imported follow-up refers to a missing question")
                }
                value.parentID = mapped
            }
            return value
        }
        try change { next in
            next.questions = (replacing ? [] : next.questions) + imported
            if replacing {
                next.guest = AudioToolText.clean(document.guest)
                next.background = AudioToolText.clean(document.background)
                next.offLimits = document.offLimits.map { AudioToolText.clean($0) }
                next.timeBudget = document.timeBudget
                next.restart()
            } else {
                for topic in document.offLimits.map({ AudioToolText.clean($0) }) {
                    if !next.offLimits.contains(where: { $0.lowercased() == topic.lowercased() }) {
                        next.offLimits.append(topic)
                    }
                }
                if next.guest.isEmpty {
                    next.guest = AudioToolText.clean(document.guest)
                }
                if next.background.isEmpty {
                    next.background = AudioToolText.clean(document.background)
                }
            }
        }
    }

    public func csvData() -> Data {
        var rows = ["question,start_seconds,end_seconds,topic,priority,status,follows,estimated_minutes,answer,rating,notes"]
        for question in visibleQuestions where !question.offRecord {
            rows.append([
                ListenerCSV.field(question.text),
                String(question.start),
                String(question.end),
                ListenerCSV.field(question.topic),
                ListenerCSV.field(question.priority.title),
                ListenerCSV.field(question.status.title),
                ListenerCSV.field(self.question(question.parentID)?.text ?? ""),
                String(question.estimatedMinutes),
                ListenerCSV.field(question.answer),
                question.rating == 0 ? "" : String(question.rating),
                ListenerCSV.field(question.notes)
            ].joined(separator: ","))
        }
        return Data((rows.joined(separator: "\n") + "\n").utf8)
    }
}
