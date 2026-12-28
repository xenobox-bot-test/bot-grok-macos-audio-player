import Foundation

public enum AudioDescriptionCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case scene
    case person
    case onScreenText
    case action

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .scene: return "Scene"
        case .person: return "Person"
        case .onScreenText: return "On-Screen Text"
        case .action: return "Action"
        }
    }
}

public enum AudioDescriptionStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case draft
    case approved
    case recorded

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .draft: return "Draft"
        case .approved: return "Approved"
        case .recorded: return "Recorded"
        }
    }
}

public enum AudioDescriptionFilter: String, Codable, CaseIterable, Identifiable, Sendable {
    case all
    case drafts
    case approved
    case recorded
    case essential
    case conflicts

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All Descriptions"
        case .drafts: return "Drafts"
        case .approved: return "Approved"
        case .recorded: return "Recorded"
        case .essential: return "Essential"
        case .conflicts: return "Needs Attention"
        }
    }
}

public struct PodcastDescriptionCue: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var narration: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var category: AudioDescriptionCategory
    public var essential: Bool
    public var status: AudioDescriptionStatus
    public var narrator: String

    public init(id: UUID = UUID(), title: String = "", narration: String = "",
                start: TimeInterval = 0, end: TimeInterval = 5,
                category: AudioDescriptionCategory = .scene, essential: Bool = false) {
        self.id = id
        self.title = title
        self.narration = narration
        self.start = start
        self.end = end
        self.category = category
        self.essential = essential
        self.status = .draft
        self.narrator = ""
    }

    public var wordCount: Int {
        narration.split(whereSeparator: { $0.isWhitespace }).count
    }

    public func estimatedDuration(wordsPerMinute: Int) -> TimeInterval {
        let rate = min(300, max(60, wordsPerMinute))
        return max(0.1, Double(wordCount) * 60 / Double(rate))
    }

    public func cleaned() -> PodcastDescriptionCue {
        var value = self
        value.title = AudioToolText.clean(title)
        value.narration = AudioToolText.clean(narration)
        value.narrator = AudioToolText.clean(narrator)
        return value
    }

    public func validate(audio: AudioToolSegment) throws {
        try ListenerEntryValidation.range(start: start, end: end, audio: audio)
        try ListenerEntryValidation.text(title, label: "description title", limit: 200)
        try ListenerEntryValidation.text(narration, label: "narration", limit: 2000)
        try ListenerEntryValidation.note(narrator, limit: 200)
        if status == .recorded {
            try ListenerEntryValidation.text(narrator, label: "narrator", limit: 200)
        }
    }
}

public struct AudioDescriptionDialogue: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var start: TimeInterval
    public var end: TimeInterval

    public init(id: UUID = UUID(), title: String, start: TimeInterval, end: TimeInterval) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
    }

    public func validate(audio: AudioToolSegment) throws {
        try ListenerEntryValidation.range(start: start, end: end, audio: audio)
        try ListenerEntryValidation.text(title, label: "dialogue title", limit: 200)
    }
}

public struct PodcastAudioDescriptionDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var wordsPerMinute: Int
    public var cues: [PodcastDescriptionCue]
    public var dialogue: [AudioDescriptionDialogue]
}

public struct PodcastAudioDescriptionProject: AudioProject {
    public static let kindName = "podcast audio description"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var cues: [PodcastDescriptionCue] = []
    public var dialogue: [AudioDescriptionDialogue] = []
    public var wordsPerMinute = 150
    public var filter = AudioDescriptionFilter.all
    public var timeline = ListenerTimelinePlayback()

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    private func overlaps(_ aStart: TimeInterval, _ aEnd: TimeInterval,
                          _ bStart: TimeInterval, _ bEnd: TimeInterval) -> Bool {
        aStart < bEnd && bStart < aEnd
    }

    public func issues(for cue: PodcastDescriptionCue) -> [String] {
        var result: [String] = []
        let needed = cue.estimatedDuration(wordsPerMinute: wordsPerMinute)
        if needed > cue.end - cue.start + 0.000001 {
            result.append("Narration needs \(AudioToolText.format(needed)), but this window is \(AudioToolText.format(cue.end - cue.start))")
        }
        for speech in dialogue where overlaps(cue.start, cue.end, speech.start, speech.end) {
            result.append("Overlaps dialogue: \(speech.title)")
        }
        for other in cues where other.id != cue.id && overlaps(cue.start, cue.end, other.start, other.end) {
            result.append("Overlaps description: \(other.title)")
        }
        return result
    }

    public var visibleCues: [PodcastDescriptionCue] {
        cues.filter { cue in
            switch filter {
            case .all: return true
            case .drafts: return cue.status == .draft
            case .approved: return cue.status == .approved
            case .recorded: return cue.status == .recorded
            case .essential: return cue.essential
            case .conflicts: return !issues(for: cue).isEmpty
            }
        }
    }

    public var playbackSegments: [AudioToolSegment] {
        ListenerTimelinePlayback.merged(
            audio: audio, ranges: visibleCues.map { ListenerTimeRange($0.start, $0.end) }
        )
    }

    public var availablePauses: [AudioToolSegment] {
        var blocked = dialogue.map { ListenerTimeRange($0.start, $0.end) }
        blocked += cues.map { ListenerTimeRange($0.start, $0.end) }
        return ListenerTimelinePlayback.complement(audio: audio, excluding: blocked)
    }

    public var unfinishedEssentialCount: Int {
        cues.filter { $0.essential && $0.status != .recorded }.count
    }

    public var isReadyForRelease: Bool {
        !cues.isEmpty && cues.allSatisfy { $0.status == .recorded && issues(for: $0).isEmpty }
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        guard (60...300).contains(wordsPerMinute) else {
            throw AudioToolError.invalid("Narration speed must be between 60 and 300 words per minute")
        }
        guard cues.count <= 300, Set(cues.map { $0.id }).count == cues.count else {
            throw AudioToolError.invalid("Save up to 300 audio descriptions with unique identifiers")
        }
        guard dialogue.count <= 300, Set(dialogue.map { $0.id }).count == dialogue.count else {
            throw AudioToolError.invalid("Save up to 300 dialogue ranges with unique identifiers")
        }
        for (index, speech) in dialogue.enumerated() {
            try speech.validate(audio: audio)
            if index > 0 && dialogue[index - 1].end > speech.start {
                throw AudioToolError.invalid("Dialogue ranges must be in time order and cannot overlap")
            }
        }
        for (index, cue) in cues.enumerated() {
            try cue.validate(audio: audio)
            if index > 0 && cues[index - 1].start > cue.start {
                throw AudioToolError.invalid("Audio descriptions must be in time order")
            }
            if cue.status != .draft {
                let problems = issues(for: cue)
                guard problems.isEmpty else {
                    throw AudioToolError.invalid("\(cue.title): \(problems.joined(separator: ". "))")
                }
            }
        }
    }

    private func index(of id: UUID) throws -> Int {
        guard let index = cues.firstIndex(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This audio description no longer exists")
        }
        return index
    }

    private static func sortedCues(_ values: [PodcastDescriptionCue]) -> [PodcastDescriptionCue] {
        values.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset :
                $0.element.start < $1.element.start
        }.map { $0.element }
    }

    public mutating func save(_ cue: PodcastDescriptionCue) throws {
        let value = cue.cleaned()
        try value.validate(audio: audio)
        let cleaned = value
        try change { next in
            if let index = next.cues.firstIndex(where: { $0.id == cleaned.id }) {
                let previous = next.cues[index]
                var updated = cleaned
                updated.status = previous.status
                updated.narrator = previous.narrator
                if updated.title != previous.title || updated.narration != previous.narration ||
                    updated.start != previous.start || updated.end != previous.end ||
                    updated.category != previous.category {
                    updated.status = .draft
                    updated.narrator = ""
                }
                next.cues[index] = updated
            } else {
                var added = cleaned
                added.status = .draft
                added.narrator = ""
                next.cues.append(added)
            }
            next.cues = Self.sortedCues(next.cues)
        }
    }

    public mutating func approve(_ id: UUID) throws {
        let index = try index(of: id)
        guard cues[index].status == .draft else {
            throw AudioToolError.invalid("Only draft descriptions can be approved")
        }
        try change { $0.cues[index].status = .approved }
    }

    public mutating func markRecorded(_ id: UUID, narrator: String) throws {
        let index = try index(of: id)
        guard cues[index].status == .approved else {
            throw AudioToolError.invalid("Approve this description before marking it as recorded")
        }
        let cleaned = try AudioToolText.name(narrator, label: "narrator", limit: 200)
        try change {
            $0.cues[index].status = .recorded
            $0.cues[index].narrator = cleaned
        }
    }

    public mutating func returnToDraft(_ id: UUID) throws {
        let index = try index(of: id)
        guard cues[index].status != .draft else {
            throw AudioToolError.invalid("This description is already a draft")
        }
        try change {
            $0.cues[index].status = .draft
            $0.cues[index].narrator = ""
        }
    }

    public mutating func remove(_ id: UUID) throws {
        let index = try index(of: id)
        try change { $0.cues.remove(at: index) }
    }

    public mutating func setSpeed(_ value: Int) throws {
        guard (60...300).contains(value) else {
            throw AudioToolError.invalid("Narration speed must be between 60 and 300 words per minute")
        }
        try change { $0.wordsPerMinute = value }
    }

    public mutating func setFilter(_ value: AudioDescriptionFilter) throws {
        try change { $0.filter = value }
    }

    public mutating func addDialogue(_ speech: AudioDescriptionDialogue) throws {
        var value = speech
        value.title = try AudioToolText.name(speech.title, label: "dialogue title", limit: 200)
        try value.validate(audio: audio)
        guard !dialogue.contains(where: { $0.id == value.id }) else {
            throw AudioToolError.invalid("This dialogue range already exists")
        }
        let added = value
        try change { next in
            next.dialogue.append(added)
            next.dialogue.sort { $0.start < $1.start }
        }
    }

    public mutating func removeDialogue(_ id: UUID) throws {
        guard let index = dialogue.firstIndex(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This dialogue range no longer exists")
        }
        try change { $0.dialogue.remove(at: index) }
    }

    public mutating func fitIntoPause(_ id: UUID) throws {
        let index = try index(of: id)
        let cue = cues[index]
        guard cue.status == .draft else {
            throw AudioToolError.invalid("Return this description to draft before moving it")
        }
        let needed = cue.estimatedDuration(wordsPerMinute: wordsPerMinute)
        var blocked = dialogue.map { ListenerTimeRange($0.start, $0.end) }
        blocked += cues.filter { $0.id != id }.map { ListenerTimeRange($0.start, $0.end) }
        var candidates: [TimeInterval] = [cue.start, audio.start]
        candidates += blocked.map { $0.end }
        candidates = Array(Set(candidates)).sorted()
        let ordered = candidates.filter { $0 >= cue.start } + candidates.filter { $0 < cue.start }
        for start in ordered {
            let end = start + needed
            guard end <= audio.end + 0.000001 else { continue }
            let boundedEnd = min(end, audio.end)
            let conflict = blocked.contains { overlaps(start, boundedEnd, $0.start, $0.end) }
            if !conflict {
                try change { next in
                    next.cues[index].start = start
                    next.cues[index].end = boundedEnd
                    next.cues = Self.sortedCues(next.cues)
                }
                return
            }
        }
        throw AudioToolError.invalid("There is no pause long enough for this description")
    }

    @discardableResult
    public mutating func approveAllFitting() throws -> Int {
        var count = 0
        try change { next in
            for index in next.cues.indices where next.cues[index].status == .draft {
                if next.issues(for: next.cues[index]).isEmpty {
                    next.cues[index].status = .approved
                    count += 1
                }
            }
        }
        return count
    }

    public mutating func select(_ id: UUID) throws {
        guard let cue = visibleCues.first(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This description is hidden by the current filter or no longer exists")
        }
        try seekPlayback(to: cue.start)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                next.cues.removeAll { $0.end > next.audio.end }
                next.dialogue.removeAll { $0.end > next.audio.end }
            }
            next.restart()
        }
    }

    public func documentData() throws -> Data {
        try validate()
        return try ListenerEntryValidation.encode(PodcastAudioDescriptionDocument(
            format: "audio-player-podcast-audio-description", version: 1,
            wordsPerMinute: wordsPerMinute, cues: cues, dialogue: dialogue
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(PodcastAudioDescriptionDocument.self, from: data)
        guard document.format == "audio-player-podcast-audio-description", document.version == 1 else {
            throw AudioToolError.invalid("This audio description format or version is not supported")
        }
        var imported = self
        imported.cues = document.cues
        imported.dialogue = document.dialogue
        imported.wordsPerMinute = document.wordsPerMinute
        try imported.validate()
        if !replacing && (!cues.isEmpty || !dialogue.isEmpty) && wordsPerMinute != document.wordsPerMinute {
            throw AudioToolError.invalid("The imported descriptions use a different narration speed. Match the speed or replace existing entries")
        }
        let newCues = document.cues.map { cue -> PodcastDescriptionCue in
            var value = cue
            value.id = UUID()
            return value
        }
        let newDialogue = document.dialogue.map { speech -> AudioDescriptionDialogue in
            var value = speech
            value.id = UUID()
            return value
        }
        try change { next in
            next.cues = Self.sortedCues((replacing ? [] : next.cues) + newCues)
            next.dialogue = ((replacing ? [] : next.dialogue) + newDialogue).sorted { $0.start < $1.start }
            next.wordsPerMinute = document.wordsPerMinute
            if replacing { next.restart() }
        }
    }

    public func csvData() -> Data {
        var rows = ["title,narration,start_seconds,end_seconds,category,essential,status,narrator"]
        for cue in visibleCues {
            rows.append([
                cue.title, cue.narration, String(cue.start), String(cue.end),
                cue.category.title, cue.essential ? "yes" : "no", cue.status.title, cue.narrator
            ].map { ListenerCSV.field($0) }.joined(separator: ","))
        }
        return Data((rows.joined(separator: "\n") + "\n").utf8)
    }
}

extension PodcastAudioDescriptionProject {
    public var position: TimeInterval { timeline.position }

    mutating func change(_ body: (inout PodcastAudioDescriptionProject) throws -> Void) throws {
        var next = self
        let previous = playbackSegments
        try body(&next)
        try next.validate()
        let segments = next.playbackSegments
        if previous != segments {
            if segments.isEmpty {
                next.timeline = ListenerTimelinePlayback()
            } else if previous.isEmpty || next.timeline.finished || next.timeline.position == previous.first?.start {
                next.timeline.restart(segments, audio: next.audio)
            } else {
                next.timeline.reconcile(segments, audio: next.audio)
            }
        }
        try next.validate()
        self = next
    }

    public mutating func restart() {
        timeline.restart(playbackSegments, audio: audio)
    }

    public mutating func preparePlayback() throws {
        try validate()
        try timeline.prepare(playbackSegments, audio: audio, emptyMessage: "There are no audio descriptions available with this filter")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the audio descriptions")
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
}
