import Foundation

public enum PodcastDubbingMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case script
    case unfinished
    case entireEpisode

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .script: return "Script Lines"
        case .unfinished: return "Unapproved Lines"
        case .entireEpisode: return "Entire Episode"
        }
    }
}

public struct PodcastDubbingTake: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var duration: TimeInterval
    public var rating: Int
    public var note: String

    public init(id: UUID = UUID(), duration: TimeInterval, rating: Int = 3, note: String = "") {
        self.id = id
        self.duration = duration
        self.rating = rating
        self.note = note
    }
}

public struct PodcastDubbingLine: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var character: String
    public var actor: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var original: String
    public var dubbed: String
    public var direction: String
    public var takes: [PodcastDubbingTake]
    public var approvedTakeID: UUID?

    public init(id: UUID = UUID(), character: String = "", actor: String = "",
                start: TimeInterval = 0, end: TimeInterval = 5, original: String = "",
                dubbed: String = "", direction: String = "",
                takes: [PodcastDubbingTake] = [], approvedTakeID: UUID? = nil) {
        self.id = id
        self.character = character
        self.actor = actor
        self.start = start
        self.end = end
        self.original = original
        self.dubbed = dubbed
        self.direction = direction
        self.takes = takes
        self.approvedTakeID = approvedTakeID
    }

    public var duration: TimeInterval { end - start }
    public var wordCount: Int { dubbed.split(whereSeparator: { $0.isWhitespace }).count }
    public var wordsPerMinute: Double {
        duration > 0 ? Double(wordCount) * 60 / duration : 0
    }

    public func cleaned() -> PodcastDubbingLine {
        var value = self
        value.character = AudioToolText.clean(character)
        value.actor = AudioToolText.clean(actor)
        value.original = AudioToolText.clean(original)
        value.dubbed = AudioToolText.clean(dubbed)
        value.direction = AudioToolText.clean(direction)
        return value
    }

    public func validate(audio: AudioToolSegment, tolerance: TimeInterval) throws {
        try ListenerEntryValidation.range(start: start, end: end, audio: audio)
        try ListenerEntryValidation.text(character, label: "character", limit: 100)
        try ListenerEntryValidation.note(actor, limit: 100)
        try ListenerEntryValidation.text(original, label: "original line", limit: 2000)
        try ListenerEntryValidation.note(dubbed)
        try ListenerEntryValidation.note(direction, limit: 500)
        guard takes.count <= 20, Set(takes.map { $0.id }).count == takes.count else {
            throw AudioToolError.invalid("Save up to 20 takes with unique identifiers for each line")
        }
        for take in takes {
            guard take.duration.isFinite, take.duration >= 0.1, take.duration <= 3600 else {
                throw AudioToolError.invalid("A take must last between 0.1 and 3600 seconds")
            }
            guard (1...5).contains(take.rating) else {
                throw AudioToolError.invalid("Rate each take from 1 to 5")
            }
            try ListenerEntryValidation.note(take.note, limit: 500)
        }
        if let approvedTakeID {
            guard let take = takes.first(where: { $0.id == approvedTakeID }) else {
                throw AudioToolError.invalid("The approved take no longer exists")
            }
            guard !dubbed.isEmpty else {
                throw AudioToolError.invalid("Write the dubbed line before approving a take")
            }
            guard fits(take, tolerance: tolerance) else {
                throw AudioToolError.invalid("The take duration does not fit this line within the allowed tolerance")
            }
        }
    }

    public func fits(_ take: PodcastDubbingTake, tolerance: TimeInterval) -> Bool {
        abs(take.duration - duration) <= tolerance + 0.000001
    }
}

public struct PodcastDubbingCast: Equatable, Identifiable, Sendable {
    public var character: String
    public var actor: String
    public var lineCount: Int
    public var approvedCount: Int
    public var duration: TimeInterval

    public var id: String { character.lowercased() }
}

public struct PodcastDubbingDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var language: String
    public var lines: [PodcastDubbingLine]
}

public struct PodcastDubbingProject: AudioProject {
    public static let kindName = "podcast dubbing"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var language = "English"
    public var lines: [PodcastDubbingLine] = []
    public var mode = PodcastDubbingMode.script
    public var characterFilter: String?
    public var maximumWordsPerMinute = 160
    public var tolerance: TimeInterval = 1
    public var pauseAfterLine = true
    public var timeline = ListenerTimelinePlayback()

    public var position: TimeInterval { timeline.position }

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    private static func same(_ a: String, _ b: String) -> Bool {
        a.compare(b, options: [.caseInsensitive]) == .orderedSame
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        try ListenerEntryValidation.text(language, label: "language", limit: 100)
        guard (60...300).contains(maximumWordsPerMinute) else {
            throw AudioToolError.invalid("The speaking pace must be between 60 and 300 words per minute")
        }
        guard tolerance.isFinite, (0...5).contains(tolerance) else {
            throw AudioToolError.invalid("Timing tolerance must be between 0 and 5 seconds")
        }
        guard lines.count <= 200, Set(lines.map { $0.id }).count == lines.count else {
            throw AudioToolError.invalid("Save up to 200 dubbing lines with unique identifiers")
        }
        for line in lines {
            try line.validate(audio: audio, tolerance: tolerance)
        }
        for index in lines.indices.dropFirst() {
            guard lines[index - 1].end <= lines[index].start else {
                throw AudioToolError.invalid("Dubbing lines must be in time order and cannot overlap")
            }
        }
        for member in cast {
            guard lines.allSatisfy({ !Self.same($0.character, member.character) || $0.actor == member.actor }) else {
                throw AudioToolError.invalid("Each character must have one actor. Use the cast controls to change the actor for every line")
            }
        }
        if let characterFilter {
            guard lines.contains(where: { Self.same($0.character, characterFilter) }) else {
                throw AudioToolError.invalid("The selected character no longer has any lines")
            }
        }
    }

    public var cast: [PodcastDubbingCast] {
        var result: [PodcastDubbingCast] = []
        for line in lines {
            if let index = result.firstIndex(where: { Self.same($0.character, line.character) }) {
                result[index].lineCount += 1
                result[index].duration += line.duration
                if line.approvedTakeID != nil { result[index].approvedCount += 1 }
            } else {
                result.append(PodcastDubbingCast(
                    character: line.character, actor: line.actor, lineCount: 1,
                    approvedCount: line.approvedTakeID == nil ? 0 : 1, duration: line.duration
                ))
            }
        }
        return result
    }

    public var visibleLines: [PodcastDubbingLine] {
        guard let characterFilter else { return lines }
        return lines.filter { Self.same($0.character, characterFilter) }
    }

    public var approvedCount: Int { lines.filter { $0.approvedTakeID != nil }.count }
    public var progress: Double { lines.isEmpty ? 0 : Double(approvedCount) / Double(lines.count) }

    public func isTooFast(_ line: PodcastDubbingLine) -> Bool {
        line.wordsPerMinute > Double(maximumWordsPerMinute)
    }

    public var currentLine: PodcastDubbingLine? {
        lines.first { position >= $0.start && position < $0.end }
    }

    public var playbackSegments: [AudioToolSegment] {
        if mode == .entireEpisode { return [audio] }
        let selected = visibleLines.filter { mode != .unfinished || $0.approvedTakeID == nil }
        if pauseAfterLine {
            return selected.map { line in
                var segment = audio
                segment.start = line.start
                segment.end = line.end
                return segment
            }
        }
        return ListenerTimelinePlayback.merged(
            audio: audio, ranges: selected.map { ListenerTimeRange($0.start, $0.end) }
        )
    }

    private mutating func change(_ body: (inout PodcastDubbingProject) throws -> Void) throws {
        var next = self
        try body(&next)
        next.lines = next.lines.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset : $0.element.start < $1.element.start
        }.map { $0.element }
        if let filter = next.characterFilter {
            next.characterFilter = next.lines.first(where: { Self.same($0.character, filter) })?.character
        }
        try next.validate()
        next.timeline.reconcile(next.playbackSegments, audio: next.audio)
        try next.validate()
        self = next
    }

    private func index(of lineID: UUID) throws -> Int {
        guard let index = lines.firstIndex(where: { $0.id == lineID }) else {
            throw AudioToolError.invalid("This dubbing line no longer exists")
        }
        return index
    }

    public mutating func save(_ line: PodcastDubbingLine) throws {
        let value = line.cleaned()
        let isNew = !lines.contains(where: { $0.id == value.id })
        let previousStart = playbackSegments.first?.start
        let atBeginning = !timeline.finished &&
            (previousStart == nil || timeline.position == previousStart)
        try change { next in
            if let index = next.lines.firstIndex(where: { $0.id == value.id }) {
                let previous = next.lines[index]
                var updated = value
                let changed = previous.character != value.character || previous.actor != value.actor ||
                    previous.start != value.start || previous.end != value.end ||
                    previous.original != value.original || previous.dubbed != value.dubbed ||
                    previous.direction != value.direction
                if changed {
                    updated.takes = []
                    updated.approvedTakeID = nil
                } else {
                    updated.takes = previous.takes
                    updated.approvedTakeID = previous.approvedTakeID
                }
                next.lines[index] = updated
            } else {
                var added = value
                added.takes = []
                added.approvedTakeID = nil
                if added.actor.isEmpty,
                   let existing = next.lines.first(where: { Self.same($0.character, added.character) }) {
                    added.actor = existing.actor
                }
                next.lines.append(added)
            }
        }
        if isNew && atBeginning, let first = playbackSegments.first {
            if let previousStart {
                if first.start < previousStart { restart() }
            } else {
                restart()
            }
        }
    }

    public mutating func remove(_ lineID: UUID) throws {
        let index = try index(of: lineID)
        try change { $0.lines.remove(at: index) }
    }

    public mutating func addTake(_ take: PodcastDubbingTake, to lineID: UUID) throws {
        let index = try index(of: lineID)
        var value = take
        value.note = AudioToolText.clean(take.note)
        try change { next in
            guard !next.lines[index].dubbed.isEmpty else {
                throw AudioToolError.invalid("Write the dubbed line before recording a take")
            }
            next.lines[index].takes.append(value)
        }
    }

    public mutating func removeTake(_ takeID: UUID, from lineID: UUID) throws {
        let index = try index(of: lineID)
        guard let takeIndex = lines[index].takes.firstIndex(where: { $0.id == takeID }) else {
            throw AudioToolError.invalid("This take no longer exists")
        }
        try change { next in
            next.lines[index].takes.remove(at: takeIndex)
            if next.lines[index].approvedTakeID == takeID {
                next.lines[index].approvedTakeID = nil
            }
        }
    }

    public mutating func approve(_ takeID: UUID?, for lineID: UUID) throws {
        let index = try index(of: lineID)
        try change { $0.lines[index].approvedTakeID = takeID }
    }

    public mutating func castActor(_ actor: String, as character: String) throws {
        let name = AudioToolText.clean(actor)
        try ListenerEntryValidation.note(name, limit: 100)
        guard lines.contains(where: { Self.same($0.character, character) }) else {
            throw AudioToolError.invalid("This character no longer has any lines")
        }
        try change { next in
            for index in next.lines.indices where Self.same(next.lines[index].character, character) {
                if next.lines[index].actor != name {
                    next.lines[index].actor = name
                    next.lines[index].takes = []
                    next.lines[index].approvedTakeID = nil
                }
            }
        }
    }

    public mutating func shiftLines(by offset: TimeInterval) throws {
        guard offset.isFinite, abs(offset) <= 10_000_000 else {
            throw AudioToolError.invalid("Enter a valid time offset")
        }
        guard !lines.isEmpty else {
            throw AudioToolError.invalid("Add dubbing lines before shifting the script")
        }
        try change { next in
            for index in next.lines.indices {
                next.lines[index].start += offset
                next.lines[index].end += offset
            }
            next.restart()
        }
    }

    public mutating func configure(mode: PodcastDubbingMode, character: String?,
                                   maximumWordsPerMinute: Int, tolerance: TimeInterval,
                                   pauseAfterLine: Bool) throws {
        try change { next in
            let playbackChanged = next.mode != mode || next.characterFilter != character
            next.mode = mode
            next.characterFilter = character
            next.maximumWordsPerMinute = maximumWordsPerMinute
            next.tolerance = tolerance
            next.pauseAfterLine = pauseAfterLine
            if let character {
                guard next.lines.contains(where: { Self.same($0.character, character) }) else {
                    throw AudioToolError.invalid("This character no longer has any lines")
                }
            }
            for index in next.lines.indices {
                if let approved = next.lines[index].approvedTakeID,
                   let take = next.lines[index].takes.first(where: { $0.id == approved }),
                   !next.lines[index].fits(take, tolerance: tolerance) {
                    next.lines[index].approvedTakeID = nil
                }
            }
            if playbackChanged { next.restart() }
        }
    }

    public mutating func setLanguage(_ language: String) throws {
        let value = try AudioToolText.name(language, label: "language", limit: 100)
        guard value != self.language else { return }
        try change { next in
            next.language = value
            for index in next.lines.indices {
                next.lines[index].approvedTakeID = nil
                next.lines[index].takes = []
                next.lines[index].dubbed = ""
            }
        }
    }

    public mutating func select(_ lineID: UUID) throws {
        let line = lines[try index(of: lineID)]
        if mode != .entireEpisode {
            if let characterFilter, !Self.same(line.character, characterFilter) {
                throw AudioToolError.invalid("This line is hidden by the character filter")
            }
            if mode == .unfinished && line.approvedTakeID != nil {
                throw AudioToolError.invalid("This line is approved. Choose Script Lines to play it")
            }
        }
        try seekPlayback(to: line.start)
    }

    public mutating func restart() {
        timeline.restart(playbackSegments, audio: audio)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                next.lines.removeAll { $0.end > next.audio.end }
            }
            for index in next.lines.indices {
                next.lines[index].takes = []
                next.lines[index].approvedTakeID = nil
            }
            next.restart()
        }
    }

    public mutating func preparePlayback() throws {
        try validate()
        try timeline.prepare(playbackSegments, audio: audio,
                             emptyMessage: "There are no dubbing lines available in this playback mode")
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        let result = timeline.advance(playbackSegments, audio: audio,
                                      message: "Finished listening to the dubbing script")
        if pauseAfterLine && mode != .entireEpisode && result == .continuePlaying {
            return .stop("Paused before the next dubbing line")
        }
        return result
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
        return try ListenerEntryValidation.encode(PodcastDubbingDocument(
            format: "audio-player-podcast-dubbing", version: 1, language: language, lines: lines
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(PodcastDubbingDocument.self, from: data)
        guard document.format == "audio-player-podcast-dubbing", document.version == 1 else {
            throw AudioToolError.invalid("This dubbing format or version is not supported")
        }
        guard !document.lines.isEmpty else {
            throw AudioToolError.invalid("The file does not contain any dubbing lines")
        }
        let importedLanguage = try AudioToolText.name(document.language, label: "language", limit: 100)
        guard replacing || lines.isEmpty || Self.same(importedLanguage, language) else {
            throw AudioToolError.invalid("The imported script uses a different language. Replace the existing lines or change the language first")
        }
        let imported = document.lines.map { line -> PodcastDubbingLine in
            var value = line.cleaned()
            value.id = UUID()
            value.takes = []
            value.approvedTakeID = nil
            return value
        }
        try change { next in
            next.lines = (replacing ? [] : next.lines) + imported
            if replacing || next.lines.count == imported.count {
                next.language = importedLanguage
            }
        }
    }

    public func csvData() -> Data {
        var rows = ["character,actor,start_seconds,end_seconds,original,dubbed,direction,words_per_minute,approved"]
        for line in lines {
            rows.append([
                ListenerCSV.field(line.character),
                ListenerCSV.field(line.actor),
                String(line.start),
                String(line.end),
                ListenerCSV.field(line.original),
                ListenerCSV.field(line.dubbed),
                ListenerCSV.field(line.direction),
                String(format: "%.1f", line.wordsPerMinute),
                line.approvedTakeID == nil ? "no" : "yes"
            ].joined(separator: ","))
        }
        return Data((rows.joined(separator: "\n") + "\n").utf8)
    }
}
