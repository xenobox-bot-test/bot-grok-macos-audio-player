import Foundation

public struct ListenerTimeRange: Equatable, Sendable {
    public var start: TimeInterval
    public var end: TimeInterval

    public init(_ start: TimeInterval, _ end: TimeInterval) {
        self.start = start
        self.end = end
    }
}

public struct ListenerTimelinePlayback: Codable, Equatable, Sendable {
    public var position: TimeInterval = 0
    public var finished = false

    public init() {}

    public static func merged(audio: AudioToolSegment, ranges: [ListenerTimeRange]) -> [AudioToolSegment] {
        let sorted = ranges.compactMap { range -> ListenerTimeRange? in
            let start = max(audio.start, range.start)
            let end = min(audio.end, range.end)
            return end > start ? ListenerTimeRange(start, end) : nil
        }.sorted {
            $0.start == $1.start ? $0.end < $1.end : $0.start < $1.start
        }
        var result: [ListenerTimeRange] = []
        for range in sorted {
            if let last = result.last, range.start <= last.end + 0.000001 {
                result[result.count - 1].end = max(last.end, range.end)
            } else {
                result.append(range)
            }
        }
        return result.filter { $0.end - $0.start >= 0.1 - 0.000001 }.map {
            var segment = audio
            segment.start = $0.start
            segment.end = $0.end
            return segment
        }
    }

    public static func complement(audio: AudioToolSegment, excluding ranges: [ListenerTimeRange]) -> [AudioToolSegment] {
        let excluded = merged(audio: audio, ranges: ranges)
        var result: [ListenerTimeRange] = []
        var cursor = audio.start
        for segment in excluded {
            if segment.start > cursor {
                result.append(ListenerTimeRange(cursor, segment.start))
            }
            cursor = max(cursor, segment.end)
        }
        if cursor < audio.end {
            result.append(ListenerTimeRange(cursor, audio.end))
        }
        return merged(audio: audio, ranges: result)
    }

    public func validate(audio: AudioToolSegment) throws {
        guard position.isFinite, position >= audio.start, position <= audio.end else {
            throw AudioToolError.invalid("The saved position is outside the episode")
        }
    }

    public mutating func restart(_ segments: [AudioToolSegment], audio: AudioToolSegment) {
        position = segments.first?.start ?? audio.start
        finished = false
    }

    public mutating func reconcile(_ segments: [AudioToolSegment], audio: AudioToolSegment) {
        guard !finished else { return }
        if segments.contains(where: { position >= $0.start && position < $0.end }) { return }
        if let next = segments.first(where: { $0.start >= position }) {
            position = next.start
        } else if let last = segments.last {
            position = last.end
            finished = true
        } else {
            position = audio.start
        }
    }

    public mutating func prepare(_ segments: [AudioToolSegment], audio: AudioToolSegment, emptyMessage: String) throws {
        try validate(audio: audio)
        guard !segments.isEmpty else {
            throw AudioToolError.invalid(emptyMessage)
        }
        if finished { restart(segments, audio: audio) }
        reconcile(segments, audio: audio)
        if finished { restart(segments, audio: audio) }
    }

    public func cursor(_ segments: [AudioToolSegment], audio: AudioToolSegment) -> AudioProjectCursor {
        if finished, let last = segments.last {
            return AudioProjectCursor(segment: last, position: last.end)
        }
        if let current = segments.first(where: { position >= $0.start && position < $0.end }) {
            return AudioProjectCursor(segment: current, position: position)
        }
        if let next = segments.first(where: { $0.start >= position }) {
            return AudioProjectCursor(segment: next, position: next.start)
        }
        if let last = segments.last {
            return AudioProjectCursor(segment: last, position: last.end)
        }
        return AudioProjectCursor(segment: audio, position: position)
    }

    public mutating func record(_ time: TimeInterval, audio: AudioToolSegment) {
        guard time.isFinite else { return }
        position = min(audio.end, max(audio.start, time))
    }

    public mutating func advance(_ segments: [AudioToolSegment], audio: AudioToolSegment, message: String) -> AudioProjectAdvance {
        if let next = segments.first(where: { $0.start >= position - 0.000001 && $0.start > audio.start }) {
            position = next.start
            finished = false
            return .continuePlaying
        }
        position = segments.last?.end ?? audio.end
        finished = true
        return .stop(message)
    }

    public mutating func seek(to time: TimeInterval, segments: [AudioToolSegment], audio: AudioToolSegment) throws {
        guard time.isFinite, time >= audio.start, time < audio.end else {
            throw AudioToolError.invalid("Choose a position inside the episode")
        }
        if segments.contains(where: { time >= $0.start && time < $0.end }) {
            position = time
        } else if let next = segments.first(where: { $0.start > time }) {
            position = next.start
        } else {
            throw AudioToolError.invalid("There is no playable audio after this position in the current mode")
        }
        finished = false
    }

    public func boundaryChanged(from segment: AudioToolSegment, segments: [AudioToolSegment], audio: AudioToolSegment) -> AudioProjectSeekAction {
        if finished { return .stop }
        return cursor(segments, audio: audio).segment == segment ? .keep : .restart
    }
}

public enum ListenerEntryValidation {
    public static func range(start: TimeInterval, end: TimeInterval, audio: AudioToolSegment) throws {
        guard AudioToolText.validTime(start), AudioToolText.validTime(end),
              start >= audio.start, end <= audio.end, end - start >= 0.1 - 0.000001 else {
            throw AudioToolError.invalid("Each entry must be inside the episode and last at least 0.1 seconds")
        }
    }

    public static func text(_ value: String, label: String, limit: Int = 200) throws {
        guard try AudioToolText.name(value, label: label, limit: limit) == value else {
            throw AudioToolError.invalid("The \(label) cannot start or end with whitespace")
        }
    }

    public static func note(_ value: String, limit: Int = 2000) throws {
        guard value.count <= limit, AudioToolText.clean(value) == value else {
            throw AudioToolError.invalid("Notes can contain up to \(limit) characters without surrounding whitespace")
        }
    }

    public static func audio(_ audio: AudioToolSegment) throws {
        try audio.validate()
        guard audio.start == 0 else {
            throw AudioToolError.invalid("The project must start at the beginning of the episode")
        }
    }

    public static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(value)
    }

    public static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        guard !data.isEmpty, data.count <= 10_000_000 else {
            throw AudioToolError.invalid("Choose a nonempty file smaller than 10 MB")
        }
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch {
            throw AudioToolError.invalid("This file is damaged or has an unsupported format")
        }
    }
}
