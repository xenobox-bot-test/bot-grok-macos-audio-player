import Foundation

public enum ListenerLetterPermission: String, Codable, CaseIterable, Identifiable, Sendable {
    case unknown
    case allowed
    case denied

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .unknown: return "Not Confirmed"
        case .allowed: return "Allowed on Air"
        case .denied: return "Do Not Broadcast"
        }
    }
}

public enum ListenerLetterStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case received
    case selected
    case answered
    case archived

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .received: return "Received"
        case .selected: return "Selected for Episode"
        case .answered: return "Answered"
        case .archived: return "Archived"
        }
    }
}

public enum ListenerMailbagMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case all
    case pending
    case selected
    case answered
    case permissionNeeded
    case archived

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All Active Letters"
        case .pending: return "Pending"
        case .selected: return "Selected"
        case .answered: return "Answered"
        case .permissionNeeded: return "Permission Needed"
        case .archived: return "Archived"
        }
    }
}

public struct ListenerLetter: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var sender: String
    public var subject: String
    public var message: String
    public var topic: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var anonymous: Bool
    public var permission: ListenerLetterPermission
    public var status: ListenerLetterStatus
    public var assignee: String
    public var response: String
    public var supporters: Int

    public init(id: UUID = UUID(), sender: String = "", subject: String = "", message: String = "",
                topic: String = "General", start: TimeInterval = 0, end: TimeInterval = 5,
                anonymous: Bool = false, permission: ListenerLetterPermission = .unknown) {
        self.id = id
        self.sender = sender
        self.subject = subject
        self.message = message
        self.topic = topic
        self.start = start
        self.end = end
        self.anonymous = anonymous
        self.permission = permission
        self.status = .received
        self.assignee = ""
        self.response = ""
        self.supporters = 1
    }

    public var publicSender: String { anonymous ? "Anonymous Listener" : sender }

    public func cleaned() -> ListenerLetter {
        var value = self
        value.sender = AudioToolText.clean(sender)
        value.subject = AudioToolText.clean(subject)
        value.message = AudioToolText.clean(message)
        value.topic = AudioToolText.clean(topic)
        value.assignee = AudioToolText.clean(assignee)
        value.response = AudioToolText.clean(response)
        return value
    }

    public func validate(audio: AudioToolSegment) throws {
        try ListenerEntryValidation.range(start: start, end: end, audio: audio)
        try ListenerEntryValidation.text(sender, label: "sender", limit: 200)
        try ListenerEntryValidation.text(subject, label: "subject", limit: 200)
        try ListenerEntryValidation.text(message, label: "message", limit: 4000)
        try ListenerEntryValidation.text(topic, label: "topic", limit: 100)
        try ListenerEntryValidation.note(assignee, limit: 200)
        try ListenerEntryValidation.note(response, limit: 4000)
        guard (1...10_000).contains(supporters) else {
            throw AudioToolError.invalid("A letter must have between 1 and 10,000 supporters")
        }
        if status == .selected || status == .answered {
            guard permission == .allowed else {
                throw AudioToolError.invalid("The listener must allow this letter to be broadcast")
            }
        }
        if status == .selected {
            try ListenerEntryValidation.text(assignee, label: "host", limit: 200)
        }
        if status == .answered {
            try ListenerEntryValidation.text(assignee, label: "host", limit: 200)
            try ListenerEntryValidation.text(response, label: "response", limit: 4000)
        }
    }
}

public struct ListenerMailbagTopic: Equatable, Identifiable, Sendable {
    public var id: String
    public var topic: String
    public var letters: Int
    public var supporters: Int
}

public struct ListenerMailbagDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var letters: [ListenerLetter]
}

public struct PodcastListenerMailbagProject: AudioProject {
    public static let kindName = "podcast listener mailbag"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var letters: [ListenerLetter] = []
    public var mode = ListenerMailbagMode.all
    public var topicFilter = ""
    public var timeline = ListenerTimelinePlayback()

    public var position: TimeInterval { timeline.position }

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public var topics: [ListenerMailbagTopic] {
        var result: [ListenerMailbagTopic] = []
        for letter in letters where letter.status != .archived {
            let key = letter.topic.lowercased()
            if let index = result.firstIndex(where: { $0.id == key }) {
                result[index].letters += 1
                result[index].supporters += letter.supporters
            } else {
                result.append(ListenerMailbagTopic(id: key, topic: letter.topic,
                                                   letters: 1, supporters: letter.supporters))
            }
        }
        return result
    }

    public var visibleLetters: [ListenerLetter] {
        letters.filter { letter in
            if !topicFilter.isEmpty && letter.topic.lowercased() != topicFilter.lowercased() {
                return false
            }
            switch mode {
            case .all: return letter.status != .archived
            case .pending: return letter.status == .received
            case .selected: return letter.status == .selected
            case .answered: return letter.status == .answered
            case .permissionNeeded:
                return letter.status != .archived && letter.permission == .unknown
            case .archived: return letter.status == .archived
            }
        }
    }

    public var recommendedLetters: [ListenerLetter] {
        letters.enumerated().filter {
            $0.element.status == .received && $0.element.permission == .allowed
        }.sorted {
            if $0.element.supporters != $1.element.supporters {
                return $0.element.supporters > $1.element.supporters
            }
            return $0.offset < $1.offset
        }.map { $0.element }
    }

    public var selectedDuration: TimeInterval {
        ListenerTimelinePlayback.merged(
            audio: audio,
            ranges: letters.filter { $0.status == .selected }.map { ListenerTimeRange($0.start, $0.end) }
        ).reduce(0) { $0 + $1.duration }
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        try ListenerEntryValidation.note(topicFilter, limit: 100)
        guard letters.count <= 300, Set(letters.map { $0.id }).count == letters.count else {
            throw AudioToolError.invalid("Save up to 300 listener letters with unique identifiers")
        }
        for (index, letter) in letters.enumerated() {
            try letter.validate(audio: audio)
            if index > 0 && letters[index - 1].start > letter.start {
                throw AudioToolError.invalid("Listener letters must be in time order")
            }
        }
        if !topicFilter.isEmpty {
            guard letters.contains(where: { $0.topic.lowercased() == topicFilter.lowercased() }) else {
                throw AudioToolError.invalid("Choose a topic that exists in this mailbag")
            }
        }
    }

    public var playbackSegments: [AudioToolSegment] {
        ListenerTimelinePlayback.merged(
            audio: audio, ranges: visibleLetters.map { ListenerTimeRange($0.start, $0.end) }
        )
    }

    private mutating func change(_ body: (inout PodcastListenerMailbagProject) throws -> Void) throws {
        var next = self
        let previous = playbackSegments
        let atBeginning = !timeline.finished &&
            (previous.first == nil || timeline.position == previous.first?.start)
        try body(&next)
        next.letters = next.letters.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset :
                $0.element.start < $1.element.start
        }.map { $0.element }
        if !next.topicFilter.isEmpty &&
            !next.letters.contains(where: { $0.topic.lowercased() == next.topicFilter.lowercased() }) {
            next.topicFilter = ""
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
        guard let index = letters.firstIndex(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This listener letter no longer exists")
        }
        return index
    }

    public mutating func save(_ letter: ListenerLetter) throws {
        let value = letter.cleaned()
        try change { next in
            if let index = next.letters.firstIndex(where: { $0.id == value.id }) {
                let previous = next.letters[index]
                guard previous.status != .archived else {
                    throw AudioToolError.invalid("Reopen the archived letter before editing it")
                }
                var updated = value
                updated.status = previous.status
                updated.assignee = previous.assignee
                updated.response = previous.response
                updated.supporters = previous.supporters
                if updated.permission != .allowed &&
                    (updated.status == .selected || updated.status == .answered) {
                    updated.status = .received
                }
                next.letters[index] = updated
            } else {
                var added = value
                added.status = .received
                added.assignee = ""
                added.response = ""
                added.supporters = 1
                next.letters.append(added)
            }
        }
    }

    public mutating func selectForEpisode(_ id: UUID, host: String) throws {
        let index = try index(of: id)
        guard letters[index].status == .received || letters[index].status == .selected else {
            throw AudioToolError.invalid("Reopen this letter before selecting it for the episode")
        }
        let cleaned = try AudioToolText.name(host, label: "host", limit: 200)
        try change {
            $0.letters[index].status = .selected
            $0.letters[index].assignee = cleaned
        }
    }

    public mutating func answer(_ id: UUID, response: String) throws {
        let index = try index(of: id)
        guard letters[index].status == .selected || letters[index].status == .answered else {
            throw AudioToolError.invalid("Select this letter for the episode before recording an answer")
        }
        let cleaned = try AudioToolText.name(response, label: "response", limit: 4000)
        try change {
            $0.letters[index].status = .answered
            $0.letters[index].response = cleaned
        }
    }

    public mutating func setPermission(_ id: UUID, _ permission: ListenerLetterPermission) throws {
        let index = try index(of: id)
        try change {
            $0.letters[index].permission = permission
            if permission != .allowed &&
                ($0.letters[index].status == .selected || $0.letters[index].status == .answered) {
                $0.letters[index].status = .received
            }
        }
    }

    public mutating func archive(_ id: UUID) throws {
        let index = try index(of: id)
        guard letters[index].status != .archived else {
            throw AudioToolError.invalid("This letter is already archived")
        }
        try change { $0.letters[index].status = .archived }
    }

    public mutating func reopen(_ id: UUID) throws {
        let index = try index(of: id)
        guard letters[index].status != .received else {
            throw AudioToolError.invalid("This letter is already pending")
        }
        try change { $0.letters[index].status = .received }
    }

    public mutating func remove(_ id: UUID) throws {
        let index = try index(of: id)
        try change { $0.letters.remove(at: index) }
    }

    public mutating func combine(_ sourceID: UUID, into targetID: UUID) throws {
        guard sourceID != targetID else {
            throw AudioToolError.invalid("Choose two different letters to combine")
        }
        let sourceIndex = try index(of: sourceID)
        let targetIndex = try index(of: targetID)
        let source = letters[sourceIndex]
        let target = letters[targetIndex]
        guard source.status == .received else {
            throw AudioToolError.invalid("Only a pending letter can be combined into another letter")
        }
        guard target.status != .archived else {
            throw AudioToolError.invalid("Reopen the archived letter before combining letters into it")
        }
        guard source.topic.lowercased() == target.topic.lowercased() else {
            throw AudioToolError.invalid("Only letters about the same topic can be combined")
        }
        guard source.permission == .allowed, target.permission == .allowed else {
            throw AudioToolError.invalid("Both listeners must allow their letters to be broadcast before combining")
        }
        let combined = target.message + "\n\n" + source.publicSender + ": " + source.message
        guard combined.count <= 4000 else {
            throw AudioToolError.invalid("The combined message would exceed 4,000 characters")
        }
        guard target.supporters + source.supporters <= 10_000 else {
            throw AudioToolError.invalid("A letter can have up to 10,000 supporters")
        }
        try change { next in
            next.letters[targetIndex].message = combined
            next.letters[targetIndex].supporters += source.supporters
            next.letters[targetIndex].anonymous = target.anonymous || source.anonymous
            next.letters.remove(at: sourceIndex)
        }
    }

    @discardableResult
    public mutating func importLines(_ text: String) throws -> Int {
        let lines = text.components(separatedBy: .newlines)
        var added: [ListenerLetter] = []
        var cursor = position <= audio.end - 0.1 ? position : audio.start
        for (offset, line) in lines.enumerated() {
            if AudioToolText.clean(line).isEmpty { continue }
            let parts = line.components(separatedBy: "\t")
            guard parts.count == 3 || parts.count == 4 else {
                throw AudioToolError.invalid("Line \(offset + 1) must contain tab-separated sender, subject, message, and optional topic")
            }
            guard cursor <= audio.end - 0.1 else {
                throw AudioToolError.invalid("There is not enough audio after the current position for line \(offset + 1)")
            }
            let end = min(audio.end, cursor + 5)
            let letter = ListenerLetter(
                sender: parts[0], subject: parts[1], message: parts[2],
                topic: parts.count == 4 ? parts[3] : "General",
                start: cursor, end: end
            ).cleaned()
            do {
                try letter.validate(audio: audio)
            } catch {
                throw AudioToolError.invalid("Line \(offset + 1): \(error.localizedDescription)")
            }
            added.append(letter)
            cursor = end
        }
        guard !added.isEmpty else {
            throw AudioToolError.invalid("Enter at least one listener letter")
        }
        try change { $0.letters.append(contentsOf: added) }
        return added.count
    }

    public mutating func configure(mode: ListenerMailbagMode, topic: String) throws {
        let cleaned = AudioToolText.clean(topic)
        if !cleaned.isEmpty &&
            !letters.contains(where: { $0.topic.lowercased() == cleaned.lowercased() }) {
            throw AudioToolError.invalid("Choose a topic that exists in this mailbag")
        }
        try change { next in
            if next.mode != mode || next.topicFilter != cleaned {
                next.mode = mode
                next.topicFilter = cleaned
                next.restart()
            }
        }
    }

    public func playbackStart(for id: UUID) -> TimeInterval? {
        visibleLetters.first(where: { $0.id == id })?.start
    }

    public mutating func select(_ id: UUID) throws {
        guard let start = playbackStart(for: id) else {
            throw AudioToolError.invalid("This letter is hidden by the current filter or no longer exists")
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
                next.letters.removeAll { $0.end > next.audio.end }
            }
            next.restart()
        }
    }

    public mutating func preparePlayback() throws {
        try validate()
        try timeline.prepare(playbackSegments, audio: audio,
                             emptyMessage: "There are no listener letters available with these filters")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the listener mailbag")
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
        return try ListenerEntryValidation.encode(ListenerMailbagDocument(
            format: "audio-player-podcast-listener-mailbag", version: 1, letters: letters
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(ListenerMailbagDocument.self, from: data)
        guard document.format == "audio-player-podcast-listener-mailbag", document.version == 1 else {
            throw AudioToolError.invalid("This listener mailbag format or version is not supported")
        }
        var imported = self
        imported.letters = document.letters.map { $0.cleaned() }
        imported.topicFilter = ""
        imported.timeline = ListenerTimelinePlayback()
        imported.timeline.position = audio.start
        try imported.validate()
        let newLetters = imported.letters.map { letter -> ListenerLetter in
            var value = letter
            value.id = UUID()
            return value
        }
        try change { next in
            next.letters = (replacing ? [] : next.letters) + newLetters
            if replacing { next.restart() }
        }
    }

    public var exportableLetters: [ListenerLetter] {
        visibleLetters.filter { $0.permission == .allowed }
    }

    public func csvData() -> Data {
        var rows = ["sender,subject,message,topic,start_seconds,end_seconds,status,host,response,supporters"]
        for letter in exportableLetters {
            rows.append([
                letter.publicSender, letter.subject, letter.message, letter.topic,
                String(letter.start), String(letter.end), letter.status.title,
                letter.assignee, letter.response, String(letter.supporters)
            ].map { ListenerCSV.field($0) }.joined(separator: ","))
        }
        return Data((rows.joined(separator: "\n") + "\n").utf8)
    }
}
