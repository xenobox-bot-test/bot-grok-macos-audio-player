import Foundation

public enum SpeakerMapError: Error, Equatable, LocalizedError {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        }
    }
}

public struct SpeakerTurn: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var trackID: UUID
    public var speaker: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var text: String

    public init(id: UUID = UUID(), trackID: UUID, speaker: String, start: TimeInterval, end: TimeInterval, text: String = "") {
        self.id = id
        self.trackID = trackID
        self.speaker = speaker
        self.start = start
        self.end = end
        self.text = text
    }

    public var duration: TimeInterval { end - start }
    public var speakerKey: String { SpeakerMapTime.key(speaker) }

    public func contains(_ time: TimeInterval) -> Bool {
        time >= start && time < end
    }

    public func cleaned() throws -> SpeakerTurn {
        var value = self
        value.speaker = speaker.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        value.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        try value.validate()
        return value
    }

    public func validate() throws {
        guard !speaker.isEmpty,
              speaker == speaker.split(whereSeparator: { $0.isWhitespace }).joined(separator: " "),
              speaker.count <= 80 else {
            throw SpeakerMapError.invalid("Enter a speaker name of 1 to 80 characters")
        }
        guard start.isFinite, end.isFinite, start >= 0, end <= 1_000_000, end - start >= 0.1 else {
            throw SpeakerMapError.invalid("The end must be at least 0.1 seconds after the start, within the supported time range")
        }
        guard text.count <= 20_000 else {
            throw SpeakerMapError.invalid("A speaker turn can contain up to 20,000 characters")
        }
    }
}

public struct SpeakerTalkTime: Identifiable, Equatable, Sendable {
    public var id: String { SpeakerMapTime.key(speaker) }
    public let speaker: String
    public let duration: TimeInterval
    public let turnCount: Int
    public let share: Double
}

public struct SpeakerImportPreview: Equatable, Sendable {
    public let trackID: UUID
    public let turns: [SpeakerTurn]
    public let skippedCues: Int
    public let preservedTurns: Int
}

public enum SpeakerMapTime {
    public static func key(_ name: String) -> String {
        name.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
    }

    private static func digits(_ value: Substring) -> Bool {
        !value.isEmpty && value.utf8.allSatisfy { $0 >= 48 && $0 <= 57 }
    }

    public static func parse(_ input: String) throws -> TimeInterval {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let invalid = SpeakerMapError.invalid("Enter a time as seconds, minutes:seconds, or hours:minutes:seconds")
        guard !text.isEmpty, text.count <= 20 else { throw invalid }
        let decimal = text.split(separator: ".", omittingEmptySubsequences: false)
        guard decimal.count <= 2 else { throw invalid }
        var fraction = 0.0
        if decimal.count == 2 {
            guard digits(decimal[1]), decimal[1].count <= 3 else { throw invalid }
            fraction = Double("0." + String(decimal[1])) ?? 0
        }
        let parts = decimal[0].split(separator: ":", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count), parts.allSatisfy({ digits($0) }) else { throw invalid }
        let values = parts.compactMap { Int($0) }
        guard values.count == parts.count else { throw invalid }
        if values.count > 1, values[values.count - 1] >= 60 { throw invalid }
        if values.count == 3, values[1] >= 60 { throw invalid }
        let result = values.reduce(0.0) { $0 * 60 + Double($1) } + fraction
        guard result.isFinite, result <= 1_000_000 else { throw invalid }
        return result
    }

    public static func format(_ time: TimeInterval) -> String {
        guard time.isFinite, time >= 0, time <= 1_000_000 else { return "0:00" }
        let total = Int((time * 1000).rounded())
        let seconds = total / 1000
        let millis = total % 1000
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        let remainder = seconds % 60
        var result = hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, remainder)
            : String(format: "%d:%02d", minutes, remainder)
        if millis > 0 {
            var suffix = String(format: "%03d", millis)
            while suffix.last == "0" { suffix.removeLast() }
            result += "." + suffix
        }
        return result
    }
}

public struct SpeakerMapState: StudyPersistedState {
    public var turns: [SpeakerTurn] = []

    public init() {}

    public func turns(for trackID: UUID) -> [SpeakerTurn] {
        turns.filter { $0.trackID == trackID }.sorted { $0.start < $1.start }
    }

    public func validate() throws {
        guard turns.count <= 10_000 else {
            throw SpeakerMapError.invalid("The speaker map can save up to 10,000 turns")
        }
        var ids = Set<UUID>()
        for turn in turns {
            try turn.validate()
            guard ids.insert(turn.id).inserted else {
                throw SpeakerMapError.invalid("The saved speaker map contains duplicate turns")
            }
        }
        let grouped = Dictionary(grouping: turns, by: { $0.trackID })
        for group in grouped.values {
            let ordered = group.sorted { $0.start < $1.start }
            for index in ordered.indices.dropFirst() {
                let previous = ordered[index - 1]
                let current = ordered[index]
                if current.start < previous.end {
                    throw SpeakerMapError.invalid("This time overlaps \(previous.speaker) at \(SpeakerMapTime.format(previous.start))–\(SpeakerMapTime.format(previous.end))")
                }
            }
        }
    }

    private func canonicalName(_ name: String, trackID: UUID, excluding: UUID? = nil) -> String {
        let key = SpeakerMapTime.key(name)
        return turns.first { $0.trackID == trackID && $0.id != excluding && $0.speakerKey == key }?.speaker ?? name
    }

    public mutating func put(_ input: SpeakerTurn, track: AudioTrack) throws {
        guard input.trackID == track.id else {
            throw SpeakerMapError.invalid("This speaker turn belongs to another episode")
        }
        var value = try input.cleaned()
        if track.duration > 0, value.end > track.duration {
            throw SpeakerMapError.invalid("The speaker turn ends after this episode (\(SpeakerMapTime.format(track.duration)))")
        }
        value.speaker = canonicalName(value.speaker, trackID: track.id, excluding: value.id)
        var next = self
        if let index = next.turns.firstIndex(where: { $0.id == value.id }) {
            guard next.turns[index].trackID == track.id else {
                throw SpeakerMapError.invalid("A saved speaker turn cannot move to another episode")
            }
            next.turns[index] = value
        } else {
            next.turns.append(value)
        }
        try next.validate()
        self = next
    }

    public mutating func remove(_ id: UUID) throws {
        guard let index = turns.firstIndex(where: { $0.id == id }) else {
            throw SpeakerMapError.invalid("This speaker turn no longer exists")
        }
        turns.remove(at: index)
    }

    public mutating func rename(speaker: String, to newName: String, trackID: UUID) throws {
        let key = SpeakerMapTime.key(speaker)
        let targetKey = SpeakerMapTime.key(newName)
        guard turns.contains(where: { $0.trackID == trackID && $0.speakerKey == key }) else {
            throw SpeakerMapError.invalid("This speaker no longer exists")
        }
        let existing = turns.first { $0.trackID == trackID && $0.speakerKey == targetKey && $0.speakerKey != key }
        var next = self
        for index in next.turns.indices where next.turns[index].trackID == trackID && next.turns[index].speakerKey == key {
            next.turns[index].speaker = existing?.speaker ?? newName
            next.turns[index] = try next.turns[index].cleaned()
        }
        try next.validate()
        self = next
    }

    public mutating func split(_ id: UUID, at time: TimeInterval, secondSpeaker: String) throws {
        guard let index = turns.firstIndex(where: { $0.id == id }) else {
            throw SpeakerMapError.invalid("This speaker turn no longer exists")
        }
        let original = turns[index]
        guard time.isFinite, time - original.start >= 0.1, original.end - time >= 0.1 else {
            throw SpeakerMapError.invalid("Choose a split point at least 0.1 seconds inside the speaker turn")
        }
        let words = original.text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let boundary = Int((Double(words.count) * (time - original.start) / original.duration).rounded())
        var first = original
        first.end = time
        first.text = words.prefix(boundary).joined(separator: " ")
        var second = SpeakerTurn(
            trackID: original.trackID,
            speaker: canonicalName(secondSpeaker, trackID: original.trackID),
            start: time,
            end: original.end,
            text: words.dropFirst(boundary).joined(separator: " ")
        )
        second = try second.cleaned()
        var next = self
        next.turns[index] = first
        next.turns.append(second)
        try next.validate()
        self = next
    }

    public func talkTimes(for trackID: UUID) -> [SpeakerTalkTime] {
        let ordered = turns(for: trackID)
        let total = ordered.reduce(0.0) { $0 + $1.duration }
        var order: [String] = []
        var groups: [String: [SpeakerTurn]] = [:]
        for turn in ordered {
            if groups[turn.speakerKey] == nil { order.append(turn.speakerKey) }
            groups[turn.speakerKey, default: []].append(turn)
        }
        let result = order.compactMap { key -> SpeakerTalkTime? in
            guard let group = groups[key], let first = group.first else { return nil }
            let duration = group.reduce(0.0) { $0 + $1.duration }
            return SpeakerTalkTime(speaker: first.speaker, duration: duration, turnCount: group.count, share: total > 0 ? duration / total : 0)
        }
        return result.enumerated().sorted {
            if $0.element.duration != $1.element.duration { return $0.element.duration > $1.element.duration }
            return $0.offset < $1.offset
        }.map { $0.element }
    }

    public func preview(cues: [TranscriptCue], track: AudioTrack, offset: TimeInterval = 0, continueUnlabeled: Bool = false) throws -> SpeakerImportPreview {
        guard offset.isFinite else {
            throw SpeakerMapError.invalid("The transcript timing offset is invalid")
        }
        let existing = turns(for: track.id)
        let ordered = cues.enumerated().sorted {
            if $0.element.startTime != $1.element.startTime { return $0.element.startTime < $1.element.startTime }
            return $0.offset < $1.offset
        }.map { $0.element }
        var candidates: [SpeakerTurn] = []
        var skipped = 0
        var previousSpeaker: String?
        var previousEnd: TimeInterval = 0
        var coveredUntil: TimeInterval = 0

        for cue in ordered {
            guard cue.startTime.isFinite, cue.endTime.isFinite,
                  cue.startTime >= 0, cue.endTime > cue.startTime else {
                skipped += 1
                previousSpeaker = nil
                continue
            }
            var speaker: String?
            var spoken = cue.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if let labeled = Self.labeledText(spoken) {
                speaker = labeled.speaker
                spoken = labeled.text
            } else if continueUnlabeled, let previousSpeaker,
                      cue.startTime >= previousEnd - 0.001,
                      cue.startTime - previousEnd <= 1.5 {
                speaker = previousSpeaker
            }
            previousSpeaker = speaker
            previousEnd = cue.endTime
            guard let speaker else {
                skipped += 1
                continue
            }
            var start = max(0, cue.startTime - offset, coveredUntil)
            var end = min(1_000_000, cue.endTime - offset)
            if track.duration > 0 { end = min(end, track.duration) }
            guard start.isFinite, end.isFinite, end - start >= 0.1 else {
                skipped += 1
                continue
            }
            coveredUntil = end
            var pieces: [(TimeInterval, TimeInterval)] = []
            for saved in existing {
                if saved.end <= start { continue }
                if saved.start >= end { break }
                if saved.start > start { pieces.append((start, min(saved.start, end))) }
                start = max(start, saved.end)
                if start >= end { break }
            }
            if start < end { pieces.append((start, end)) }
            let usable = pieces.filter { $0.1 - $0.0 >= 0.1 }
            if usable.isEmpty {
                skipped += 1
                continue
            }
            let name = canonicalName(speaker, trackID: track.id)
            for piece in usable {
                let turn = SpeakerTurn(trackID: track.id, speaker: name, start: piece.0, end: piece.1, text: String(spoken.prefix(20_000)))
                if let last = candidates.last,
                   last.speakerKey == turn.speakerKey,
                   turn.start >= last.end,
                   turn.start - last.end <= 1.0,
                   !existing.contains(where: { $0.start < turn.start && $0.end > last.end }),
                   last.text.count + turn.text.count + 1 <= 20_000 {
                    candidates[candidates.count - 1].end = turn.end
                    candidates[candidates.count - 1].text = [last.text, turn.text].filter { !$0.isEmpty }.joined(separator: " ")
                } else {
                    var normalized = turn
                    if let match = candidates.first(where: { $0.speakerKey == turn.speakerKey }) {
                        normalized.speaker = match.speaker
                    }
                    candidates.append(normalized)
                }
            }
        }
        guard candidates.count + turns.count <= 10_000 else {
            throw SpeakerMapError.invalid("Importing these turns would exceed the 10,000-turn limit")
        }
        return SpeakerImportPreview(trackID: track.id, turns: candidates, skippedCues: skipped, preservedTurns: existing.count)
    }

    public mutating func apply(_ preview: SpeakerImportPreview, track: AudioTrack) throws {
        guard preview.trackID == track.id else {
            throw SpeakerMapError.invalid("This import belongs to another episode")
        }
        guard !preview.turns.isEmpty else {
            throw SpeakerMapError.invalid("There are no new speaker turns to import")
        }
        var next = self
        for turn in preview.turns {
            guard turn.trackID == track.id, !next.turns.contains(where: { $0.id == turn.id }) else {
                throw SpeakerMapError.invalid("The import contains an invalid or duplicate turn")
            }
            let value = try turn.cleaned()
            if track.duration > 0, value.end > track.duration {
                throw SpeakerMapError.invalid("An imported turn ends after this episode")
            }
            next.turns.append(value)
        }
        try next.validate()
        self = next
    }

    static func labeledText(_ input: String) -> (speaker: String, text: String)? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        var label = ""
        var remainder = ""
        if text.hasPrefix("["), let close = text.firstIndex(of: "]") {
            label = String(text[text.index(after: text.startIndex)..<close])
            remainder = String(text[text.index(after: close)...])
        } else if let colon = text.firstIndex(where: { $0 == ":" || $0 == "：" }) {
            label = String(text[..<colon])
            remainder = String(text[text.index(after: colon)...])
        } else {
            return nil
        }
        label = label.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        let ignored: Set<String> = ["note", "http", "https", "music", "sound", "applause", "laughter", "laughs", "silence", "noise", "music playing", "sound effect"]
        guard !label.isEmpty, label.count <= 80,
              label.split(separator: " ").count <= 6,
              label.contains(where: { $0.isLetter }),
              !label.contains(where: { ".!?;/\\\n".contains($0) }),
              !ignored.contains(SpeakerMapTime.key(label)) else { return nil }
        return (label, remainder.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public func markdown(for track: AudioTrack) -> String {
        func line(_ value: String) -> String {
            value.components(separatedBy: .newlines).joined(separator: " ")
        }
        var lines = ["# \(line(track.title)) — Speaker Map", "", "## Speaking Time", ""]
        for item in talkTimes(for: track.id) {
            lines.append("- \(line(item.speaker)): \(SpeakerMapTime.format(item.duration)) (\(Int((item.share * 100).rounded()))%, \(item.turnCount) turns)")
        }
        lines.append(contentsOf: ["", "## Speaker Turns", ""])
        for turn in turns(for: track.id) {
            let suffix = turn.text.isEmpty ? "" : ": \(line(turn.text))"
            lines.append("- \(SpeakerMapTime.format(turn.start))–\(SpeakerMapTime.format(turn.end)) **\(line(turn.speaker))**\(suffix)")
        }
        return lines.joined(separator: "\n") + "\n"
    }
}
