import Foundation

public enum SurveyPhase: String, Codable, CaseIterable, Identifiable, Sendable {
    case before
    case after

    public var id: String { rawValue }
    public var title: String { self == .before ? "Before Listening" : "After Listening" }
}

public enum SurveyPlaybackMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case entireEpisode
    case unanswered
    case changedOpinions
    case disagreements

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .entireEpisode: return "Entire Episode"
        case .unanswered: return "Unanswered Questions"
        case .changedOpinions: return "Changed Opinions"
        case .disagreements: return "Disagreements"
        }
    }
}

public struct SurveyParticipant: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String

    public init(id: UUID = UUID(), name: String) {
        self.id = id
        self.name = name
    }
}

public struct SurveyOption: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String

    public init(id: UUID = UUID(), title: String) {
        self.id = id
        self.title = title
    }
}

public struct SurveyQuestion: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var prompt: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var options: [SurveyOption]

    public init(id: UUID = UUID(), prompt: String, start: TimeInterval, end: TimeInterval,
                options: [SurveyOption] = [SurveyOption(title: "Agree"), SurveyOption(title: "Disagree")]) {
        self.id = id
        self.prompt = prompt
        self.start = start
        self.end = end
        self.options = options
    }

    public func cleaned() throws -> SurveyQuestion {
        var value = self
        value.prompt = try AudioToolText.name(prompt, label: "question", limit: 500)
        value.options = try options.map {
            SurveyOption(id: $0.id, title: try AudioToolText.name($0.title, label: "answer option", limit: 100))
        }
        return value
    }
}

public struct SurveyResponse: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var questionID: UUID
    public var participantID: UUID
    public var phase: SurveyPhase
    public var optionID: UUID
    public var comment: String

    public init(id: UUID = UUID(), questionID: UUID, participantID: UUID, phase: SurveyPhase,
                optionID: UUID, comment: String = "") {
        self.id = id
        self.questionID = questionID
        self.participantID = participantID
        self.phase = phase
        self.optionID = optionID
        self.comment = comment
    }
}

public struct SurveyQuestionResult: Equatable, Sendable {
    public var beforeCounts: [UUID: Int]
    public var afterCounts: [UUID: Int]
    public var beforeTotal: Int
    public var afterTotal: Int
    public var paired: Int
    public var changed: Int

    public var isDisagreement: Bool {
        afterCounts.values.filter { $0 > 0 }.count > 1
    }

    public func fraction(_ optionID: UUID, phase: SurveyPhase) -> Double {
        let total = phase == .before ? beforeTotal : afterTotal
        guard total > 0 else { return 0 }
        let counts = phase == .before ? beforeCounts : afterCounts
        return Double(counts[optionID] ?? 0) / Double(total)
    }
}

public struct PodcastSurveyDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var questions: [SurveyQuestion]
    public var participants: [SurveyParticipant]
    public var responses: [SurveyResponse]
}

public struct PodcastOpinionSurveyProject: AudioProject {
    public static let kindName = "podcast opinion survey"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var questions: [SurveyQuestion] = []
    public var participants: [SurveyParticipant] = []
    public var responses: [SurveyResponse] = []
    public var selectedParticipantID: UUID?
    public var closed = false
    public var mode = SurveyPlaybackMode.entireEpisode
    public var timeline = ListenerTimelinePlayback()

    public var position: TimeInterval { timeline.position }

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public var orderedQuestions: [SurveyQuestion] {
        questions.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset : $0.element.start < $1.element.start
        }.map(\.element)
    }

    public var selectedParticipant: SurveyParticipant? {
        participants.first { $0.id == selectedParticipantID }
    }

    public func response(question: UUID, participant: UUID, phase: SurveyPhase) -> SurveyResponse? {
        responses.first { $0.questionID == question && $0.participantID == participant && $0.phase == phase }
    }

    public func result(for questionID: UUID) -> SurveyQuestionResult {
        var result = SurveyQuestionResult(beforeCounts: [:], afterCounts: [:], beforeTotal: 0,
                                          afterTotal: 0, paired: 0, changed: 0)
        for response in responses where response.questionID == questionID {
            if response.phase == .before {
                result.beforeCounts[response.optionID, default: 0] += 1
                result.beforeTotal += 1
            } else {
                result.afterCounts[response.optionID, default: 0] += 1
                result.afterTotal += 1
            }
        }
        for participant in participants {
            if let before = response(question: questionID, participant: participant.id, phase: .before),
               let after = response(question: questionID, participant: participant.id, phase: .after) {
                result.paired += 1
                if before.optionID != after.optionID { result.changed += 1 }
            }
        }
        return result
    }

    public func completedResponses(for participantID: UUID) -> Int {
        responses.filter { $0.participantID == participantID }.count
    }

    public var completionFraction: Double {
        let total = questions.count * participants.count * 2
        return total == 0 ? 0 : Double(responses.count) / Double(total)
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        guard questions.count <= 100, Set(questions.map(\.id)).count == questions.count else {
            throw AudioToolError.invalid("Save up to 100 survey questions with unique identifiers")
        }
        guard participants.count <= 50, Set(participants.map(\.id)).count == participants.count else {
            throw AudioToolError.invalid("Save up to 50 participants with unique identifiers")
        }
        let names = participants.map { $0.name.lowercased() }
        guard Set(names).count == names.count else {
            throw AudioToolError.invalid("Participant names must be different")
        }
        for participant in participants {
            try ListenerEntryValidation.text(participant.name, label: "participant name", limit: 100)
        }
        if let selectedParticipantID, !participants.contains(where: { $0.id == selectedParticipantID }) {
            throw AudioToolError.invalid("The selected participant no longer exists")
        }
        if selectedParticipantID == nil && !participants.isEmpty {
            throw AudioToolError.invalid("Select a survey participant")
        }
        for question in questions {
            try ListenerEntryValidation.text(question.prompt, label: "question", limit: 500)
            try ListenerEntryValidation.range(start: question.start, end: question.end, audio: audio)
            guard (2...8).contains(question.options.count),
                  Set(question.options.map(\.id)).count == question.options.count else {
                throw AudioToolError.invalid("Each question needs 2 to 8 answer options with unique identifiers")
            }
            for option in question.options {
                try ListenerEntryValidation.text(option.title, label: "answer option", limit: 100)
            }
            guard Set(question.options.map { $0.title.lowercased() }).count == question.options.count else {
                throw AudioToolError.invalid("Answer options within a question must be different")
            }
        }
        let questionLookup = Dictionary(uniqueKeysWithValues: questions.map { ($0.id, $0) })
        let participantIDs = Set(participants.map(\.id))
        var responseIDs = Set<UUID>()
        var keys = Set<String>()
        let beforeKeys = Set(responses.filter { $0.phase == .before }.map {
            $0.questionID.uuidString + $0.participantID.uuidString
        })
        guard responses.count <= 10000 else {
            throw AudioToolError.invalid("The survey contains too many responses")
        }
        for response in responses {
            guard let question = questionLookup[response.questionID],
                  participantIDs.contains(response.participantID),
                  question.options.contains(where: { $0.id == response.optionID }) else {
                throw AudioToolError.invalid("A response refers to a missing question, participant, or answer option")
            }
            let key = response.questionID.uuidString + response.participantID.uuidString + response.phase.rawValue
            guard responseIDs.insert(response.id).inserted, keys.insert(key).inserted else {
                throw AudioToolError.invalid("Each participant can give only one response per question and phase")
            }
            try ListenerEntryValidation.note(response.comment, limit: 1000)
            if response.phase == .after &&
                !beforeKeys.contains(response.questionID.uuidString + response.participantID.uuidString) {
                throw AudioToolError.invalid("Record the participant's opinion before listening first")
            }
        }
    }

    private mutating func change(_ body: (inout PodcastOpinionSurveyProject) throws -> Void) throws {
        var next = self
        try body(&next)
        try next.validate()
        next.timeline.reconcile(next.playbackSegments, audio: next.audio)
        try next.validate()
        self = next
    }

    private func requireOpen() throws {
        guard !closed else {
            throw AudioToolError.invalid("Reopen the survey before changing questions, participants, or responses")
        }
    }

    private func questionIndex(_ questionID: UUID) throws -> Int {
        guard let index = questions.firstIndex(where: { $0.id == questionID }) else {
            throw AudioToolError.invalid("This survey question no longer exists")
        }
        return index
    }

    public mutating func save(_ question: SurveyQuestion) throws {
        try requireOpen()
        let value = try question.cleaned()
        try change { next in
            if let index = next.questions.firstIndex(where: { $0.id == value.id }) {
                let previous = next.questions[index]
                if previous != value && next.responses.contains(where: { $0.questionID == value.id }) {
                    throw AudioToolError.invalid("Clear this question's responses before changing the question")
                }
                next.questions[index] = value
            } else {
                next.questions.append(value)
            }
        }
    }

    public mutating func removeQuestion(_ questionID: UUID) throws {
        try requireOpen()
        _ = try questionIndex(questionID)
        try change { next in
            next.questions.removeAll { $0.id == questionID }
            next.responses.removeAll { $0.questionID == questionID }
        }
    }

    @discardableResult
    public mutating func addParticipant(_ name: String) throws -> UUID {
        try requireOpen()
        let participant = SurveyParticipant(name: try AudioToolText.name(name, label: "participant name", limit: 100))
        try change { next in
            next.participants.append(participant)
            next.selectedParticipantID = participant.id
        }
        return participant.id
    }

    public mutating func selectParticipant(_ participantID: UUID) throws {
        guard participants.contains(where: { $0.id == participantID }) else {
            throw AudioToolError.invalid("Choose a survey participant")
        }
        try change { $0.selectedParticipantID = participantID }
    }

    public mutating func renameParticipant(_ participantID: UUID, to name: String) throws {
        try requireOpen()
        let value = try AudioToolText.name(name, label: "participant name", limit: 100)
        guard let index = participants.firstIndex(where: { $0.id == participantID }) else {
            throw AudioToolError.invalid("Choose a survey participant")
        }
        try change { $0.participants[index].name = value }
    }

    public mutating func removeParticipant(_ participantID: UUID) throws {
        try requireOpen()
        guard participants.contains(where: { $0.id == participantID }) else {
            throw AudioToolError.invalid("Choose a survey participant")
        }
        try change { next in
            next.participants.removeAll { $0.id == participantID }
            next.responses.removeAll { $0.participantID == participantID }
            if next.selectedParticipantID == participantID {
                next.selectedParticipantID = next.participants.first?.id
            }
        }
    }

    public mutating func answer(question questionID: UUID, participant participantID: UUID?,
                                phase: SurveyPhase, option optionID: UUID, comment: String = "") throws {
        try requireOpen()
        _ = try questionIndex(questionID)
        guard let participantID, participants.contains(where: { $0.id == participantID }) else {
            throw AudioToolError.invalid("Add or select a participant before recording a response")
        }
        let value = SurveyResponse(questionID: questionID, participantID: participantID, phase: phase,
                                   optionID: optionID, comment: AudioToolText.clean(comment))
        try change { next in
            if let index = next.responses.firstIndex(where: {
                $0.questionID == questionID && $0.participantID == participantID && $0.phase == phase
            }) {
                var updated = value
                updated.id = next.responses[index].id
                next.responses[index] = updated
            } else {
                next.responses.append(value)
            }
        }
    }

    public mutating func removeResponse(question questionID: UUID, participant participantID: UUID,
                                        phase: SurveyPhase) throws {
        try requireOpen()
        guard response(question: questionID, participant: participantID, phase: phase) != nil else {
            throw AudioToolError.invalid("This response no longer exists")
        }
        try change { next in
            next.responses.removeAll {
                $0.questionID == questionID && $0.participantID == participantID &&
                (phase == .before || $0.phase == .after)
            }
        }
    }

    public mutating func clearResponses(for questionID: UUID) throws {
        try requireOpen()
        _ = try questionIndex(questionID)
        try change { $0.responses.removeAll { $0.questionID == questionID } }
    }

    public mutating func setClosed(_ value: Bool) throws {
        if value {
            guard !questions.isEmpty, !participants.isEmpty, !responses.isEmpty else {
                throw AudioToolError.invalid("Add questions and participants and record responses before closing the survey")
            }
        }
        try change { $0.closed = value }
    }

    public var playbackSegments: [AudioToolSegment] {
        let selected: [SurveyQuestion]
        switch mode {
        case .entireEpisode:
            return [audio]
        case .unanswered:
            guard let participant = selectedParticipantID else { return [] }
            selected = questions.filter {
                response(question: $0.id, participant: participant, phase: .before) == nil ||
                response(question: $0.id, participant: participant, phase: .after) == nil
            }
        case .changedOpinions:
            selected = questions.filter { result(for: $0.id).changed > 0 }
        case .disagreements:
            selected = questions.filter { result(for: $0.id).isDisagreement }
        }
        return ListenerTimelinePlayback.merged(audio: audio, ranges: selected.map { ListenerTimeRange($0.start, $0.end) })
    }

    public mutating func setMode(_ value: SurveyPlaybackMode) throws {
        guard value != mode else { return }
        try change {
            $0.mode = value
            $0.restart()
        }
    }

    public mutating func selectQuestion(_ questionID: UUID) throws {
        let question = questions[try questionIndex(questionID)]
        guard playbackSegments.contains(where: { question.start >= $0.start && question.start < $0.end }) else {
            throw AudioToolError.invalid("This question is excluded by the current playback mode")
        }
        try seekPlayback(to: question.start)
    }

    public mutating func restart() {
        timeline.restart(playbackSegments, audio: audio)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try requireOpen()
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                let removed = Set(next.questions.filter { $0.end > track.duration }.map(\.id))
                next.questions.removeAll { removed.contains($0.id) }
                next.responses.removeAll { removed.contains($0.questionID) }
            }
            next.restart()
        }
    }

    public mutating func preparePlayback() throws {
        try validate()
        try timeline.prepare(playbackSegments, audio: audio,
                             emptyMessage: "No survey questions match this playback mode")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ time: TimeInterval) {
        timeline.record(time, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the survey audio")
    }

    public mutating func seekPlayback(to time: TimeInterval) throws {
        try timeline.seek(to: time, segments: playbackSegments, audio: audio)
    }

    public func playbackBoundaryChanged(from segment: AudioToolSegment) -> AudioProjectSeekAction {
        timeline.boundaryChanged(from: segment, segments: playbackSegments, audio: audio)
    }

    public func resolvedSeekPosition(for requested: TimeInterval) throws -> TimeInterval {
        try playbackCursor().position
    }

    public func documentData() throws -> Data {
        try validate()
        return try ListenerEntryValidation.encode(PodcastSurveyDocument(
            format: "audio-player-opinion-survey", version: 1,
            questions: questions, participants: participants, responses: responses
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        try requireOpen()
        let document = try ListenerEntryValidation.decode(PodcastSurveyDocument.self, from: data)
        guard document.format == "audio-player-opinion-survey", document.version == 1 else {
            throw AudioToolError.invalid("This survey format or version is not supported")
        }
        guard !document.questions.isEmpty else {
            throw AudioToolError.invalid("The file does not contain any survey questions")
        }
        var incoming = self
        incoming.questions = document.questions
        incoming.participants = document.participants
        incoming.responses = document.responses
        incoming.selectedParticipantID = document.participants.first?.id
        try incoming.validate()

        var next = self
        if replacing {
            next.questions = []
            next.participants = []
            next.responses = []
            next.selectedParticipantID = nil
        }
        var participantMap: [UUID: UUID] = [:]
        for participant in document.participants {
            if let existing = next.participants.first(where: {
                $0.name.lowercased() == participant.name.lowercased()
            }) {
                participantMap[participant.id] = existing.id
            } else {
                let added = SurveyParticipant(name: participant.name)
                next.participants.append(added)
                participantMap[participant.id] = added.id
            }
        }
        var questionMap: [UUID: UUID] = [:]
        var optionMaps: [UUID: [UUID: UUID]] = [:]
        for question in document.questions {
            var added = question
            added.id = UUID()
            var options: [UUID: UUID] = [:]
            added.options = question.options.map { option in
                let mapped = SurveyOption(title: option.title)
                options[option.id] = mapped.id
                return mapped
            }
            questionMap[question.id] = added.id
            optionMaps[question.id] = options
            next.questions.append(added)
        }
        for response in document.responses {
            guard let question = questionMap[response.questionID],
                  let participant = participantMap[response.participantID],
                  let option = optionMaps[response.questionID]?[response.optionID] else {
                throw AudioToolError.invalid("The imported survey contains an invalid response")
            }
            var added = response
            added.id = UUID()
            added.questionID = question
            added.participantID = participant
            added.optionID = option
            next.responses.append(added)
        }
        if next.selectedParticipantID == nil {
            next.selectedParticipantID = next.participants.first?.id
        }
        let imported = next
        try change { value in
            value = imported
            if replacing { value.restart() }
        }
    }

    public func csvData() -> Data {
        var lines = ["question,start_seconds,end_seconds,option,before_count,after_count"]
        for question in orderedQuestions {
            let result = result(for: question.id)
            for option in question.options {
                lines.append([
                    ListenerCSV.field(question.prompt), String(question.start), String(question.end),
                    ListenerCSV.field(option.title), String(result.beforeCounts[option.id] ?? 0),
                    String(result.afterCounts[option.id] ?? 0)
                ].joined(separator: ","))
            }
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }

    public func reportData() throws -> Data {
        try validate()
        guard !questions.isEmpty else {
            throw AudioToolError.invalid("Add a survey question before exporting a report")
        }
        var lines = [
            "# \(name)", "", audio.sourceTitle, "",
            "Participants: \(participants.count)",
            "Responses: \(responses.count) of \(questions.count * participants.count * 2)", ""
        ]
        for (index, question) in orderedQuestions.enumerated() {
            let result = result(for: question.id)
            lines.append("## \(index + 1). \(question.prompt)")
            lines.append("")
            lines.append("\(AudioToolText.format(question.start)) to \(AudioToolText.format(question.end))")
            lines.append("")
            for option in question.options {
                lines.append("- \(option.title): before \(result.beforeCounts[option.id] ?? 0), after \(result.afterCounts[option.id] ?? 0)")
            }
            lines.append("")
            lines.append("Changed opinions: \(result.changed) of \(result.paired) participants who answered both phases")
            lines.append("")
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }
}
