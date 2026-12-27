import Foundation

public struct ListeningCoverageRange: Codable, Equatable, Identifiable, Sendable {
    public var start: TimeInterval
    public var end: TimeInterval

    public init(start: TimeInterval, end: TimeInterval) {
        self.start = start
        self.end = end
    }

    public var id: String { "\(start)-\(end)" }
    public var duration: TimeInterval { end - start }
}

public enum ListeningCoverageMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case wholeEpisode
    case unheardOnly

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .wholeEpisode: return "Whole Episode"
        case .unheardOnly: return "Unheard Sections Only"
        }
    }
}

public struct ListeningCoverageDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var episodeTitle: String
    public var heard: [ListeningCoverageRange]

    public init(episodeTitle: String, heard: [ListeningCoverageRange]) {
        self.format = "audio-player-listening-coverage"
        self.version = 1
        self.episodeTitle = episodeTitle
        self.heard = heard
    }
}

public struct ListeningCoverageProject: AudioProject {
    public static let kindName = "listening coverage"
    public static let minimumGap: TimeInterval = 0.1

    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var heard: [ListeningCoverageRange] = []
    public var mode = ListeningCoverageMode.wholeEpisode
    public var position: TimeInterval = 0
    public var window: ListeningCoverageRange?
    public var finished = false

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public var heardDuration: TimeInterval {
        heard.reduce(0) { $0 + $1.duration }
    }

    public var fraction: Double {
        guard audio.duration > 0 else { return 0 }
        return min(1, max(0, heardDuration / audio.duration))
    }

    public var unheard: [ListeningCoverageRange] {
        var result: [ListeningCoverageRange] = []
        var cursor = audio.start
        for range in heard {
            if range.start > cursor {
                result.append(ListeningCoverageRange(start: cursor, end: range.start))
            }
            cursor = max(cursor, range.end)
        }
        if cursor < audio.end {
            result.append(ListeningCoverageRange(start: cursor, end: audio.end))
        }
        return result
    }

    public var isComplete: Bool { unheard.isEmpty }

    public func validate() throws {
        try audio.validate()
        guard audio.start == 0 else {
            throw AudioToolError.invalid("Listening coverage must start at the beginning of the episode")
        }
        try validateRanges(heard)
        for index in heard.indices.dropFirst() {
            guard heard[index - 1].end < heard[index].start else {
                throw AudioToolError.invalid("Saved listening coverage must contain separate ranges in time order")
            }
        }
        guard position.isFinite, position >= audio.start, position <= audio.end else {
            throw AudioToolError.invalid("The saved position is outside the episode")
        }
        if let window {
            guard mode == .unheardOnly,
                  AudioToolText.validTime(window.start), AudioToolText.validTime(window.end),
                  window.start >= audio.start, window.end <= audio.end,
                  window.duration >= Self.minimumGap - 0.000001,
                  position >= window.start, position <= window.end else {
                throw AudioToolError.invalid("The saved unheard playback section is invalid")
            }
        }
    }

    private func validateRanges(_ ranges: [ListeningCoverageRange]) throws {
        guard ranges.count <= 5000 else {
            throw AudioToolError.invalid("An episode can contain up to 5000 separate listening ranges")
        }
        for range in ranges {
            guard AudioToolText.validTime(range.start), AudioToolText.validTime(range.end),
                  range.start >= audio.start, range.end <= audio.end,
                  range.end > range.start else {
                throw AudioToolError.invalid("Each listening range must be inside the episode and end after it starts")
            }
        }
    }

    private mutating func change(_ body: (inout ListeningCoverageProject) throws -> Void) throws {
        var next = self
        try body(&next)
        try next.validate()
        self = next
    }

    private mutating func insert(_ range: ListeningCoverageRange) {
        guard range.end > range.start else { return }
        let sorted = (heard + [range]).sorted { $0.start < $1.start }
        var merged: [ListeningCoverageRange] = []
        for item in sorted {
            if let last = merged.last, item.start - last.end < Self.minimumGap {
                merged[merged.count - 1].end = max(last.end, item.end)
            } else {
                merged.append(item)
            }
        }
        if let first = merged.first, first.start - audio.start < Self.minimumGap {
            merged[0].start = audio.start
        }
        if let last = merged.last, audio.end - last.end < Self.minimumGap {
            merged[merged.count - 1].end = audio.end
        }
        heard = merged
    }

    private func checkedRange(_ start: TimeInterval, _ end: TimeInterval) throws -> ListeningCoverageRange {
        guard start.isFinite, end.isFinite, start >= audio.start, end <= audio.end, end > start else {
            throw AudioToolError.invalid("Choose a range inside the episode whose end is after its start")
        }
        return ListeningCoverageRange(start: start, end: end)
    }

    public mutating func markHeard(from start: TimeInterval, to end: TimeInterval) throws {
        let range = try checkedRange(start, end)
        try change { next in
            next.insert(range)
            next.window = nil
        }
    }

    public mutating func markUnheard(from start: TimeInterval, to end: TimeInterval) throws {
        let range = try checkedRange(start, end)
        try change { next in
            var result: [ListeningCoverageRange] = []
            for item in next.heard {
                if item.end <= range.start || item.start >= range.end {
                    result.append(item)
                    continue
                }
                if item.start < range.start {
                    result.append(ListeningCoverageRange(start: item.start, end: range.start))
                }
                if item.end > range.end {
                    result.append(ListeningCoverageRange(start: range.end, end: item.end))
                }
            }
            next.heard = result
            next.window = nil
            next.finished = false
        }
    }

    public mutating func reset() {
        heard = []
        position = audio.start
        window = nil
        finished = false
    }

    public mutating func setMode(_ mode: ListeningCoverageMode) {
        guard self.mode != mode else { return }
        self.mode = mode
        window = nil
        finished = false
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            let replacement = AudioToolSegment(track: track)
            try replacement.validate()
            if next.heard.contains(where: { $0.end > replacement.end }) && !removeOutOfRange {
                throw AudioToolError.invalid("Some heard sections extend beyond the replacement audio. Remove or trim those sections to continue")
            }
            next.heard = next.heard.compactMap { range in
                guard range.start < replacement.end else { return nil }
                return ListeningCoverageRange(start: range.start, end: min(range.end, replacement.end))
            }
            next.audio = replacement
            next.position = 0
            next.window = nil
            next.finished = false
        }
    }

    private mutating func locateUnheard(from time: TimeInterval, wrap: Bool) -> Bool {
        let gaps = unheard.filter { $0.duration >= Self.minimumGap - 0.000001 }
        for gap in gaps where gap.end > time {
            let start = max(time, gap.start)
            if gap.end - start >= Self.minimumGap - 0.000001 {
                window = ListeningCoverageRange(start: start, end: gap.end)
                position = start
                finished = false
                return true
            }
        }
        if wrap, let first = gaps.first {
            window = first
            position = first.start
            finished = false
            return true
        }
        window = nil
        finished = true
        return false
    }

    public mutating func preparePlayback() throws {
        switch mode {
        case .wholeEpisode:
            if finished || position >= audio.end - 0.001 {
                position = audio.start
            }
            finished = false
            window = nil
        case .unheardOnly:
            if finished {
                position = audio.start
                window = nil
            }
            if let current = window, current.end - position >= Self.minimumGap - 0.000001 {
                finished = false
                return
            }
            guard locateUnheard(from: position, wrap: true) else {
                throw AudioToolError.invalid("You have heard the entire episode. Mark a section as unheard or switch to the whole episode")
            }
        }
    }

    public func blockedPlaybackState() -> ListeningCoverageProject? {
        guard mode == .unheardOnly else { return nil }
        var next = self
        if next.unheard.contains(where: { $0.duration >= Self.minimumGap - 0.000001 }) {
            return nil
        }
        next.window = nil
        next.finished = true
        return next
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        var segment = audio
        if mode == .unheardOnly, let window {
            segment.start = window.start
            segment.end = window.end
        }
        return AudioProjectCursor(segment: segment, position: position)
    }

    public mutating func recordPlayback(_ time: TimeInterval) {
        guard time.isFinite else { return }
        let lower = mode == .unheardOnly ? (window?.start ?? audio.start) : audio.start
        let upper = mode == .unheardOnly ? (window?.end ?? audio.end) : audio.end
        let value = min(upper, max(lower, time))
        if value > position {
            insert(ListeningCoverageRange(start: position, end: value))
        }
        position = value
    }

    public mutating func recordPlaybackDiscontinuity(_ time: TimeInterval) {
        guard time.isFinite else { return }
        let lower = mode == .unheardOnly ? (window?.start ?? audio.start) : audio.start
        let upper = mode == .unheardOnly ? (window?.end ?? audio.end) : audio.end
        position = min(upper, max(lower, time))
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        if mode == .wholeEpisode {
            position = audio.end
            finished = true
            return .stop("Finished the episode")
        }
        let end = window?.end ?? position
        window = nil
        if locateUnheard(from: end, wrap: true) {
            return .continuePlaying
        }
        position = audio.end
        finished = true
        return .stop("Finished all unheard sections")
    }

    public mutating func skipToNextUnheard() throws {
        try change { next in
            guard next.mode == .unheardOnly else {
                throw AudioToolError.invalid("Switch to unheard sections only to move between unheard sections")
            }
            let start = next.window?.end ?? next.position
            _ = next.locateUnheard(from: start, wrap: true)
        }
    }

    public mutating func seekPlayback(to time: TimeInterval) throws {
        guard time.isFinite, time >= audio.start, time < audio.end else {
            throw AudioToolError.invalid("Choose a position inside the episode")
        }
        try change { next in
            next.finished = false
            if next.mode == .wholeEpisode {
                next.position = time
                return
            }
            if let current = next.window, time >= current.start, time < current.end {
                next.position = time
                return
            }
            guard next.locateUnheard(from: time, wrap: true) else {
                throw AudioToolError.invalid("There are no unheard sections left")
            }
        }
    }

    public func playbackBoundaryChanged(from segment: AudioToolSegment) -> AudioProjectSeekAction {
        if finished { return .stop }
        guard let cursor = try? playbackCursor() else { return .stop }
        if cursor.segment != segment || position < segment.start || position >= segment.end {
            return .restart
        }
        return .keep
    }

    public func documentData() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(ListeningCoverageDocument(episodeTitle: audio.sourceTitle, heard: heard))
    }

    private mutating func applyImport(_ ranges: [ListeningCoverageRange], replacing: Bool) throws {
        guard !ranges.isEmpty else {
            throw AudioToolError.invalid("The file does not contain any heard sections")
        }
        try validateRanges(ranges)
        try change { next in
            if replacing { next.heard = [] }
            for range in ranges { next.insert(range) }
            next.window = nil
            next.finished = false
        }
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document: ListeningCoverageDocument
        do {
            document = try JSONDecoder().decode(ListeningCoverageDocument.self, from: data)
        } catch {
            throw AudioToolError.invalid("This file is not a valid listening coverage document")
        }
        guard document.format == "audio-player-listening-coverage", document.version == 1 else {
            throw AudioToolError.invalid("This listening coverage format or version is not supported")
        }
        try applyImport(document.heard, replacing: replacing)
    }

    public static func parseText(_ text: String) throws -> [ListeningCoverageRange] {
        var result: [ListeningCoverageRange] = []
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        for (index, raw) in lines.enumerated() {
            let line = AudioToolText.clean(raw.replacingOccurrences(of: "\u{FEFF}", with: ""))
            if line.isEmpty { continue }
            do {
                let fields = line.components(separatedBy: "-").map { AudioToolText.clean($0) }
                guard fields.count == 2 else {
                    throw AudioToolError.invalid("Use start - end for each heard section")
                }
                let start = try AudioToolText.parse(fields[0])
                let end = try AudioToolText.parse(fields[1])
                guard end > start else {
                    throw AudioToolError.invalid("The end must be after the start")
                }
                result.append(ListeningCoverageRange(start: start, end: end))
            } catch {
                throw AudioToolError.invalid("Line \(index + 1): \(error.localizedDescription)")
            }
        }
        guard !result.isEmpty else {
            throw AudioToolError.invalid("The text does not contain any heard sections")
        }
        return result
    }

    public mutating func importText(_ data: Data, replacing: Bool) throws {
        guard let text = String(data: data, encoding: .utf8) else {
            throw AudioToolError.invalid("The text file must use UTF-8")
        }
        try applyImport(Self.parseText(text), replacing: replacing)
    }

    public func textData() -> Data {
        let lines = heard.map { "\(String($0.start)) - \(String($0.end))" }
        return Data((lines.joined(separator: "\n") + (lines.isEmpty ? "" : "\n")).utf8)
    }

    public func csvData() -> Data {
        var lines = ["episode,status,start_seconds,end_seconds,duration_seconds"]
        let rows = heard.map { ("heard", $0) } + unheard.map { ("unheard", $0) }
        for (status, range) in rows.sorted(by: { $0.1.start < $1.1.start }) {
            lines.append([
                ListenerCSV.field(audio.sourceTitle),
                ListenerCSV.field(status),
                String(range.start),
                String(range.end),
                String(range.duration)
            ].joined(separator: ","))
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }
}
