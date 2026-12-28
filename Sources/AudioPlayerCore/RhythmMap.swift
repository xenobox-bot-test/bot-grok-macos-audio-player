import Foundation

public struct RhythmTapAnalysis: Equatable, Sendable {
    public var bpm: Double
    public var consistency: Double
    public var firstTap: TimeInterval
    public var tapCount: Int
}

public struct RhythmTapCounter: Equatable, Sendable {
    public private(set) var taps: [TimeInterval] = []

    public init() {}

    public mutating func reset() {
        taps = []
    }

    public mutating func tap(at time: TimeInterval) throws {
        guard AudioToolText.validTime(time) else {
            throw AudioToolError.invalid("The tap position is invalid")
        }
        if let last = taps.last {
            if time < last || time - last > 3 {
                taps = [time]
                return
            }
            guard time - last >= 0.15 else {
                throw AudioToolError.invalid("Taps must be at least 0.15 seconds apart")
            }
        }
        taps.append(time)
        if taps.count > 32 {
            taps.removeFirst(taps.count - 32)
        }
    }

    public func analysis() throws -> RhythmTapAnalysis {
        guard taps.count >= 3, let first = taps.first else {
            throw AudioToolError.invalid("Tap at least three times to measure the tempo")
        }
        var intervals: [Double] = []
        for index in 1..<taps.count {
            intervals.append(taps[index] - taps[index - 1])
        }
        let sorted = intervals.sorted()
        let middle = sorted.count / 2
        let median = sorted.count % 2 == 0 ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
        let kept = intervals.filter { abs($0 - median) <= median * 0.25 }
        guard !kept.isEmpty else {
            throw AudioToolError.invalid("The taps are too irregular to measure the tempo")
        }
        let average = kept.reduce(0, +) / Double(kept.count)
        let bpm = 60 / average
        guard bpm.isFinite, bpm >= 20, bpm <= 300 else {
            throw AudioToolError.invalid("The measured tempo must be between 20 and 300 beats per minute")
        }
        let deviation = kept.reduce(0) { $0 + abs($1 - average) } / Double(kept.count)
        let consistency = max(0, min(1, (1 - deviation / average) * Double(kept.count) / Double(intervals.count)))
        return RhythmTapAnalysis(bpm: (bpm * 10).rounded() / 10, consistency: consistency,
                                 firstTap: first, tapCount: taps.count)
    }
}

public struct RhythmSection: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var start: TimeInterval
    public var end: TimeInterval
    public var bpm: Double
    public var beatsPerBar: Int
    public var downbeatOffset: TimeInterval

    public init(id: UUID = UUID(), title: String, start: TimeInterval, end: TimeInterval,
                bpm: Double = 120, beatsPerBar: Int = 4, downbeatOffset: TimeInterval = 0) {
        self.id = id
        self.title = title
        self.start = start
        self.end = end
        self.bpm = bpm
        self.beatsPerBar = beatsPerBar
        self.downbeatOffset = downbeatOffset
    }

    public var duration: TimeInterval { end - start }
    public var beatDuration: TimeInterval { 60 / bpm }
    public var barDuration: TimeInterval { beatDuration * Double(beatsPerBar) }
    public var downbeat: TimeInterval { start + downbeatOffset }

    public func validate() throws {
        guard try AudioToolText.name(title, label: "section title", limit: 120) == title else {
            throw AudioToolError.invalid("Section titles cannot start or end with whitespace")
        }
        guard AudioToolText.validTime(start), AudioToolText.validTime(end), end - start >= 0.1 - 0.000001 else {
            throw AudioToolError.invalid("Each rhythm section must last at least 0.1 seconds")
        }
        guard bpm.isFinite, bpm >= 20, bpm <= 300 else {
            throw AudioToolError.invalid("Tempo must be between 20 and 300 beats per minute")
        }
        guard (1...12).contains(beatsPerBar) else {
            throw AudioToolError.invalid("Choose between 1 and 12 beats per bar")
        }
        guard downbeatOffset.isFinite, downbeatOffset >= 0, downbeatOffset < duration else {
            throw AudioToolError.invalid("The first downbeat must be inside the section")
        }
    }

    public func beatIndex(at time: TimeInterval) -> Int? {
        guard time.isFinite, (try? validate()) != nil, time >= downbeat - 0.000001, time <= end else {
            return nil
        }
        let index = max(0, Int(floor((time - downbeat) / beatDuration + 0.000001)))
        if time == end {
            let last = max(0, Int(ceil((end - downbeat) / beatDuration - 0.000001)) - 1)
            return min(index, last)
        }
        return index
    }

    public func bar(at time: TimeInterval) -> Int? {
        guard let beat = beatIndex(at: time) else { return nil }
        return beat / beatsPerBar + 1
    }

    public func beatInBar(at time: TimeInterval) -> Int? {
        guard let beat = beatIndex(at: time) else { return nil }
        return beat % beatsPerBar + 1
    }

    public func timeOfBar(_ bar: Int) throws -> TimeInterval {
        try validate()
        guard bar >= 1, bar <= 1_000_000 else {
            throw AudioToolError.invalid("Enter a valid bar number")
        }
        let time = downbeat + Double(bar - 1) * barDuration
        guard time < end - 0.000001 else {
            throw AudioToolError.invalid("This bar is beyond the end of the section")
        }
        return time
    }

    public var barCount: Int {
        guard (try? validate()) != nil else { return 0 }
        return max(1, Int(ceil((end - downbeat) / barDuration - 0.000001)))
    }

    public var tempoName: String {
        switch bpm {
        case ..<60: return "Very slow"
        case ..<90: return "Slow"
        case ..<120: return "Moderate"
        case ..<168: return "Fast"
        default: return "Very fast"
        }
    }
}

public enum RhythmPlaybackMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case fullEpisode
    case sections
    case singleSection

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .fullEpisode: return "Full Episode"
        case .sections: return "All Rhythm Sections"
        case .singleSection: return "Selected Section"
        }
    }
}

public struct RhythmMapDocument: Codable, Equatable, Sendable {
    public var format = "audio-player-rhythm-map"
    public var version = 1
    public var episodeTitle: String
    public var sections: [RhythmSection]
    public var repetitions: Int
}

public struct RhythmMapProject: AudioProject {
    public static let kindName = "rhythm map"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var sections: [RhythmSection] = []
    public var mode = RhythmPlaybackMode.fullEpisode
    public var currentSectionID: UUID?
    public var position: TimeInterval = 0
    public var repetitions = 1
    public var repetition = 1
    public var finished = false

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public var currentSection: RhythmSection? {
        if mode == .fullEpisode {
            return sections.first { position >= $0.start && position < $0.end }
                ?? sections.last.flatMap { position == $0.end && position == audio.end ? $0 : nil }
        }
        return sections.first { $0.id == currentSectionID }
    }

    public var averageBPM: Double? {
        let total = sections.reduce(0) { $0 + $1.duration }
        guard total > 0 else { return nil }
        return sections.reduce(0) { $0 + $1.bpm * $1.duration } / total
    }

    public func validate() throws {
        try audio.validate()
        guard sections.count <= 200, Set(sections.map(\.id)).count == sections.count else {
            throw AudioToolError.invalid("A rhythm map can contain up to 200 sections with unique identifiers")
        }
        for (index, section) in sections.enumerated() {
            try section.validate()
            guard section.start >= audio.start, section.end <= audio.end else {
                throw AudioToolError.invalid("Every rhythm section must be inside the episode")
            }
            if index > 0 && sections[index - 1].end > section.start {
                throw AudioToolError.invalid("Rhythm sections must be in time order and cannot overlap")
            }
        }
        guard (1...10).contains(repetitions), (1...repetitions).contains(repetition) else {
            throw AudioToolError.invalid("Choose between 1 and 10 repetitions")
        }
        guard position.isFinite, position >= audio.start, position <= audio.end else {
            throw AudioToolError.invalid("The saved position is outside the episode")
        }
        if mode != .fullEpisode {
            guard let section = sections.first(where: { $0.id == currentSectionID }),
                  position >= section.start, position <= section.end else {
                throw AudioToolError.invalid("The saved position does not match the selected rhythm section")
            }
        }
    }

    private mutating func change(_ body: (inout RhythmMapProject) throws -> Void) throws {
        var next = self
        try body(&next)
        next.sections.sort { $0.start < $1.start }
        try next.validate()
        self = next
    }

    private mutating func useFullEpisode() {
        mode = .fullEpisode
        currentSectionID = nil
        repetition = 1
        finished = false
        position = min(audio.end, max(audio.start, position))
    }

    public mutating func save(_ section: RhythmSection) throws {
        var value = section
        value.title = AudioToolText.clean(value.title)
        try change { next in
            if let index = next.sections.firstIndex(where: { $0.id == value.id }) {
                next.sections[index] = value
            } else {
                next.sections.append(value)
            }
            if next.mode != .fullEpisode && next.currentSectionID == value.id {
                if next.position < value.start || next.position >= value.end {
                    next.position = value.start
                }
                next.repetition = 1
                next.finished = false
            }
        }
    }

    public mutating func remove(_ sectionID: UUID) throws {
        try change { next in
            guard let index = next.sections.firstIndex(where: { $0.id == sectionID }) else {
                throw AudioToolError.invalid("This rhythm section no longer exists")
            }
            next.sections.remove(at: index)
            if next.currentSectionID == sectionID {
                next.useFullEpisode()
            }
        }
    }

    public mutating func scaleTempo(_ sectionID: UUID, by factor: Double) throws {
        guard factor == 2 || factor == 0.5 else {
            throw AudioToolError.invalid("Tempo can only be doubled or halved")
        }
        try change { next in
            guard let index = next.sections.firstIndex(where: { $0.id == sectionID }) else {
                throw AudioToolError.invalid("This rhythm section no longer exists")
            }
            next.sections[index].bpm *= factor
        }
    }

    public mutating func split(_ sectionID: UUID, atBar bar: Int, newTitle: String) throws {
        let title = try AudioToolText.name(newTitle, label: "section title", limit: 120)
        try change { next in
            guard let index = next.sections.firstIndex(where: { $0.id == sectionID }) else {
                throw AudioToolError.invalid("This rhythm section no longer exists")
            }
            let original = next.sections[index]
            let time = try original.timeOfBar(bar)
            guard time - original.start >= 0.1, original.end - time >= 0.1 else {
                throw AudioToolError.invalid("Split the section into two parts that each last at least 0.1 seconds")
            }
            var first = original
            first.end = time
            let second = RhythmSection(title: title, start: time, end: original.end,
                                       bpm: original.bpm, beatsPerBar: original.beatsPerBar)
            next.sections[index] = first
            next.sections.insert(second, at: index + 1)
            if next.mode != .fullEpisode && next.currentSectionID == sectionID {
                if next.position >= time {
                    next.currentSectionID = second.id
                }
                next.repetition = 1
            }
        }
    }

    public mutating func applyTaps(_ counter: RhythmTapCounter, to sectionID: UUID, alignDownbeat: Bool) throws {
        let result = try counter.analysis()
        try change { next in
            guard let index = next.sections.firstIndex(where: { $0.id == sectionID }) else {
                throw AudioToolError.invalid("This rhythm section no longer exists")
            }
            let section = next.sections[index]
            guard counter.taps.allSatisfy({ $0 >= section.start && $0 < section.end }) else {
                throw AudioToolError.invalid("All taps must be inside the selected rhythm section")
            }
            next.sections[index].bpm = result.bpm
            if alignDownbeat {
                next.sections[index].downbeatOffset = result.firstTap - section.start
            }
        }
    }

    public mutating func setRepetitions(_ value: Int) throws {
        try change { next in
            guard (1...10).contains(value) else {
                throw AudioToolError.invalid("Choose between 1 and 10 repetitions")
            }
            next.repetitions = value
            next.repetition = min(next.repetition, value)
        }
    }

    public mutating func setMode(_ value: RhythmPlaybackMode) throws {
        try change { next in
            guard next.mode != value else { return }
            if value == .fullEpisode {
                next.useFullEpisode()
                return
            }
            guard !next.sections.isEmpty else {
                throw AudioToolError.invalid("Add a rhythm section first")
            }
            let target = next.position
            let section = next.sections.first { target >= $0.start && target < $0.end }
                ?? next.sections.first { $0.start >= target }
                ?? next.sections[0]
            next.mode = value
            next.currentSectionID = section.id
            next.position = target >= section.start && target < section.end ? target : section.start
            next.repetition = 1
            next.finished = false
        }
    }

    public mutating func selectSection(_ sectionID: UUID, bar: Int = 1) throws {
        try change { next in
            guard let section = next.sections.first(where: { $0.id == sectionID }) else {
                throw AudioToolError.invalid("This rhythm section no longer exists")
            }
            let time = try section.timeOfBar(bar)
            if next.mode != .sections {
                next.mode = .singleSection
            }
            next.currentSectionID = sectionID
            next.position = bar == 1 ? section.start : time
            next.repetition = 1
            next.finished = false
        }
    }

    public mutating func moveBar(by offset: Int) throws {
        guard offset == -1 || offset == 1 else {
            throw AudioToolError.invalid("Move one bar forward or backward")
        }
        try change { next in
            guard let section = next.currentSection else {
                throw AudioToolError.invalid("Move to a rhythm section to navigate by bars")
            }
            let current = section.bar(at: next.position) ?? 0
            var target: TimeInterval
            if current == 0 {
                guard offset > 0 else {
                    throw AudioToolError.invalid("There is no previous bar")
                }
                target = section.downbeat
            } else if offset < 0 {
                let currentTime = section.downbeat + Double(current - 1) * section.barDuration
                let destination = next.position - currentTime > 0.25 ? current : current - 1
                guard destination >= 1 else {
                    throw AudioToolError.invalid("There is no previous bar")
                }
                target = try section.timeOfBar(destination)
            } else {
                guard current < section.barCount else {
                    throw AudioToolError.invalid("There is no next bar")
                }
                target = try section.timeOfBar(current + 1)
            }
            guard target < section.end else {
                throw AudioToolError.invalid("There is no bar at that position")
            }
            next.position = target
            next.finished = false
        }
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                next.sections.removeAll { $0.end > track.duration }
            }
            next.position = 0
            next.useFullEpisode()
        }
    }

    private mutating func restart() {
        finished = false
        repetition = 1
        if mode == .fullEpisode {
            position = audio.start
        } else if mode == .sections, let first = sections.first {
            currentSectionID = first.id
            position = first.start
        } else if let section = currentSection {
            position = section.start
        }
    }

    public mutating func preparePlayback() throws {
        try validate()
        if finished { restart() }
        let cursor = try playbackCursor()
        if position >= cursor.segment.end - 0.001 {
            position = cursor.segment.start
        }
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        if mode == .fullEpisode {
            return AudioProjectCursor(segment: audio, position: position)
        }
        guard let section = currentSection else {
            throw AudioToolError.invalid("Select a rhythm section to play")
        }
        var segment = audio
        segment.start = section.start
        segment.end = section.end
        return AudioProjectCursor(segment: segment, position: position)
    }

    public mutating func recordPlayback(_ time: TimeInterval) {
        guard time.isFinite else { return }
        if mode == .fullEpisode {
            position = min(audio.end, max(audio.start, time))
        } else if let section = currentSection {
            position = min(section.end, max(section.start, time))
        }
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        if mode == .fullEpisode {
            position = audio.end
            finished = true
            return .stop("Finished the episode")
        }
        guard let index = sections.firstIndex(where: { $0.id == currentSectionID }) else {
            throw AudioToolError.invalid("The current rhythm section no longer exists")
        }
        if repetition < repetitions {
            repetition += 1
            position = sections[index].start
            return .continuePlaying
        }
        repetition = 1
        if mode == .sections && index + 1 < sections.count {
            currentSectionID = sections[index + 1].id
            position = sections[index + 1].start
            return .continuePlaying
        }
        position = sections[index].end
        finished = true
        return .stop("Finished the rhythm sections")
    }

    public mutating func seekPlayback(to time: TimeInterval) throws {
        guard time.isFinite, time >= audio.start, time < audio.end else {
            throw AudioToolError.invalid("Choose a position inside the episode")
        }
        if mode == .fullEpisode {
            position = time
            finished = false
            return
        }
        guard let section = sections.first(where: { time >= $0.start && time < $0.end }) else {
            throw AudioToolError.invalid("Choose a time inside a rhythm section, or switch to the full episode")
        }
        if currentSectionID != section.id { repetition = 1 }
        currentSectionID = section.id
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
        return try encoder.encode(RhythmMapDocument(episodeTitle: audio.sourceTitle,
                                                    sections: sections, repetitions: repetitions))
    }

    private mutating func applyImport(_ imported: [RhythmSection], replacing: Bool) throws {
        guard !imported.isEmpty else {
            throw AudioToolError.invalid("The file does not contain any rhythm sections")
        }
        var values = imported
        for index in values.indices {
            values[index].id = UUID()
            values[index].title = AudioToolText.clean(values[index].title)
        }
        sections = (replacing ? [] : sections) + values
        sections.sort { $0.start < $1.start }
        useFullEpisode()
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document: RhythmMapDocument
        do {
            document = try JSONDecoder().decode(RhythmMapDocument.self, from: data)
        } catch {
            throw AudioToolError.invalid("This file is not a valid rhythm map document")
        }
        guard document.format == "audio-player-rhythm-map", document.version == 1 else {
            throw AudioToolError.invalid("This rhythm map format or version is not supported")
        }
        try change { next in
            try next.applyImport(document.sections, replacing: replacing)
            if replacing {
                next.repetitions = document.repetitions
                next.repetition = 1
            }
        }
    }

    public static func parseText(_ text: String) throws -> [RhythmSection] {
        var result: [RhythmSection] = []
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
        for (index, raw) in lines.enumerated() {
            let line = AudioToolText.clean(raw.replacingOccurrences(of: "\u{FEFF}", with: ""))
            if line.isEmpty { continue }
            do {
                let fields = line.split(separator: "|", maxSplits: 4, omittingEmptySubsequences: false)
                    .map { AudioToolText.clean(String($0)) }
                guard fields.count == 5 else {
                    throw AudioToolError.invalid("Use start - end | BPM | beats per bar | downbeat offset | title")
                }
                let range = fields[0].components(separatedBy: "-").map { AudioToolText.clean($0) }
                guard range.count == 2 else {
                    throw AudioToolError.invalid("Enter a start and end time separated by -")
                }
                guard let bpm = Double(fields[1]), bpm.isFinite else {
                    throw AudioToolError.invalid("Enter a valid tempo")
                }
                guard let beats = Int(fields[2]) else {
                    throw AudioToolError.invalid("Enter a whole number of beats per bar")
                }
                let section = RhythmSection(
                    title: try AudioToolText.name(fields[4], label: "section title", limit: 120),
                    start: try AudioToolText.parse(range[0]),
                    end: try AudioToolText.parse(range[1]),
                    bpm: bpm, beatsPerBar: beats,
                    downbeatOffset: try AudioToolText.parse(fields[3])
                )
                try section.validate()
                result.append(section)
            } catch {
                throw AudioToolError.invalid("Line \(index + 1): \(error.localizedDescription)")
            }
        }
        guard !result.isEmpty else {
            throw AudioToolError.invalid("The text does not contain any rhythm sections")
        }
        return result
    }

    public mutating func importText(_ data: Data, replacing: Bool) throws {
        guard let text = String(data: data, encoding: .utf8) else {
            throw AudioToolError.invalid("The text file must use UTF-8")
        }
        let parsed = try Self.parseText(text)
        try change { next in
            try next.applyImport(parsed, replacing: replacing)
        }
    }

    public func textData() -> Data {
        let lines = sections.map { section in
            "\(String(section.start)) - \(String(section.end)) | \(String(section.bpm)) | \(section.beatsPerBar) | \(String(section.downbeatOffset)) | \(section.title.components(separatedBy: .newlines).joined(separator: " "))"
        }
        return Data((lines.joined(separator: "\n") + (lines.isEmpty ? "" : "\n")).utf8)
    }

    public func csvData() -> Data {
        var lines = ["episode,title,start_seconds,end_seconds,bpm,beats_per_bar,downbeat_seconds,bars"]
        for section in sections {
            lines.append([
                ListenerCSV.field(audio.sourceTitle),
                ListenerCSV.field(section.title),
                String(section.start), String(section.end), String(section.bpm),
                String(section.beatsPerBar), String(section.downbeat), String(section.barCount)
            ].joined(separator: ","))
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }
}
