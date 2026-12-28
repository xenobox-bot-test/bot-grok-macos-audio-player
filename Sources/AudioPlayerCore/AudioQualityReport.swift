import Foundation

public enum AudioQualityIssueKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case dropout
    case clipping
    case backgroundNoise
    case crosstalk
    case timingDrift

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .dropout: return "Dropout"
        case .clipping: return "Clipping"
        case .backgroundNoise: return "Background Noise"
        case .crosstalk: return "Crosstalk"
        case .timingDrift: return "Timing Drift"
        }
    }
}

public enum AudioQualitySeverity: Int, Codable, CaseIterable, Identifiable, Sendable {
    case minor = 1
    case moderate = 2
    case severe = 3

    public var id: Int { rawValue }

    public var title: String {
        switch self {
        case .minor: return "Minor"
        case .moderate: return "Moderate"
        case .severe: return "Severe"
        }
    }
}

public enum AudioQualityMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case entireEpisode
    case skipIssues
    case reviewIssues

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .entireEpisode: return "Entire Episode"
        case .skipIssues: return "Skip Unresolved Issues"
        case .reviewIssues: return "Review Unresolved Issues"
        }
    }
}

public struct AudioQualityIssue: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var kind: AudioQualityIssueKind
    public var severity: AudioQualitySeverity
    public var start: TimeInterval
    public var end: TimeInterval
    public var note: String
    public var resolved: Bool
    public var resolution: String

    public init(id: UUID = UUID(), kind: AudioQualityIssueKind = .dropout,
                severity: AudioQualitySeverity = .moderate, start: TimeInterval, end: TimeInterval,
                note: String = "", resolved: Bool = false, resolution: String = "") {
        self.id = id
        self.kind = kind
        self.severity = severity
        self.start = start
        self.end = end
        self.note = note
        self.resolved = resolved
        self.resolution = resolution
    }

    public func cleaned() -> AudioQualityIssue {
        var value = self
        value.note = AudioToolText.clean(note)
        value.resolution = AudioToolText.clean(resolution)
        return value
    }

    public func validate(audio: AudioToolSegment) throws {
        try ListenerEntryValidation.range(start: start, end: end, audio: audio)
        try ListenerEntryValidation.note(note)
        try ListenerEntryValidation.note(resolution, limit: 500)
        if resolved && resolution.isEmpty {
            throw AudioToolError.invalid("Describe how the audio issue was resolved")
        }
        if !resolved && !resolution.isEmpty {
            throw AudioToolError.invalid("An unresolved issue cannot have a resolution")
        }
    }
}

public struct AudioQualitySummary: Equatable, Identifiable, Sendable {
    public var kind: AudioQualityIssueKind
    public var count: Int
    public var unresolved: Int
    public var duration: TimeInterval

    public var id: String { kind.rawValue }
}

public struct AudioQualityDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var episodeTitle: String
    public var issues: [AudioQualityIssue]
}

public struct AudioQualityProject: AudioProject {
    public static let kindName = "audio quality report"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var issues: [AudioQualityIssue] = []
    public var mode = AudioQualityMode.entireEpisode
    public var minimumSeverity = AudioQualitySeverity.moderate
    public var padding: TimeInterval = 0
    public var timeline = ListenerTimelinePlayback()

    public var position: TimeInterval { timeline.position }

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public func validate() throws {
        try ListenerEntryValidation.audio(audio)
        try timeline.validate(audio: audio)
        guard issues.count <= 200, Set(issues.map(\.id)).count == issues.count else {
            throw AudioToolError.invalid("Save up to 200 audio issues with unique identifiers")
        }
        for issue in issues {
            try issue.validate(audio: audio)
        }
        for index in issues.indices.dropFirst() where issues[index - 1].start > issues[index].start {
            throw AudioToolError.invalid("Audio issues must be saved in time order")
        }
        guard padding.isFinite, (0...10).contains(padding) else {
            throw AudioToolError.invalid("Padding must be between 0 and 10 seconds")
        }
    }

    public var selectedIssues: [AudioQualityIssue] {
        issues.filter { !$0.resolved && $0.severity.rawValue >= minimumSeverity.rawValue }
    }

    private func ranges(_ values: [AudioQualityIssue], padding: TimeInterval = 0) -> [ListenerTimeRange] {
        values.map {
            ListenerTimeRange(max(audio.start, $0.start - padding), min(audio.end, $0.end + padding))
        }
    }

    public var unresolvedDuration: TimeInterval {
        ListenerTimelinePlayback.merged(audio: audio, ranges: ranges(issues.filter { !$0.resolved }))
            .reduce(0) { $0 + $1.duration }
    }

    public var affectedFraction: Double {
        audio.duration > 0 ? min(1, unresolvedDuration / audio.duration) : 0
    }

    public var summaries: [AudioQualitySummary] {
        AudioQualityIssueKind.allCases.compactMap { kind in
            let matching = issues.filter { $0.kind == kind }
            guard !matching.isEmpty else { return nil }
            let duration = ListenerTimelinePlayback.merged(audio: audio, ranges: ranges(matching))
                .reduce(0) { $0 + $1.duration }
            return AudioQualitySummary(kind: kind, count: matching.count,
                                       unresolved: matching.filter { !$0.resolved }.count,
                                       duration: duration)
        }
    }

    public var playbackSegments: [AudioToolSegment] {
        let selected = ranges(selectedIssues, padding: padding)
        switch mode {
        case .entireEpisode:
            return [audio]
        case .skipIssues:
            return ListenerTimelinePlayback.complement(audio: audio, excluding: selected)
        case .reviewIssues:
            return ListenerTimelinePlayback.merged(audio: audio, ranges: selected)
        }
    }

    public var playbackDuration: TimeInterval {
        playbackSegments.reduce(0) { $0 + $1.duration }
    }

    private mutating func change(_ body: (inout AudioQualityProject) throws -> Void) throws {
        var next = self
        try body(&next)
        next.issues = next.issues.enumerated().sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset : $0.element.start < $1.element.start
        }.map(\.element)
        try next.validate()
        next.timeline.reconcile(next.playbackSegments, audio: next.audio)
        try next.validate()
        self = next
    }

    private func index(of issueID: UUID) throws -> Int {
        guard let index = issues.firstIndex(where: { $0.id == issueID }) else {
            throw AudioToolError.invalid("This audio issue no longer exists")
        }
        return index
    }

    public mutating func save(_ issue: AudioQualityIssue) throws {
        let value = issue.cleaned()
        try change { next in
            if let index = next.issues.firstIndex(where: { $0.id == value.id }) {
                next.issues[index] = value
            } else {
                next.issues.append(value)
            }
        }
    }

    public mutating func remove(_ issueID: UUID) throws {
        let index = try index(of: issueID)
        try change { $0.issues.remove(at: index) }
    }

    public mutating func resolve(_ issueID: UUID, resolution: String) throws {
        let index = try index(of: issueID)
        let text = try AudioToolText.name(resolution, label: "resolution", limit: 500)
        try change { next in
            next.issues[index].resolved = true
            next.issues[index].resolution = text
        }
    }

    public mutating func reopen(_ issueID: UUID) throws {
        let index = try index(of: issueID)
        try change { next in
            next.issues[index].resolved = false
            next.issues[index].resolution = ""
        }
    }

    public mutating func split(_ issueID: UUID, at time: TimeInterval) throws {
        let index = try index(of: issueID)
        let issue = issues[index]
        guard time.isFinite, time - issue.start >= 0.1, issue.end - time >= 0.1 else {
            throw AudioToolError.invalid("Split the issue so that both parts last at least 0.1 seconds")
        }
        try change { next in
            var second = issue
            second.id = UUID()
            second.start = time
            next.issues[index].end = time
            next.issues.insert(second, at: index + 1)
        }
    }

    @discardableResult
    public mutating func mergeOverlapping() throws -> Int {
        var removed = 0
        try change { next in
            var result: [AudioQualityIssue] = []
            for issue in next.issues {
                var current = issue
                if !current.resolved {
                    while let index = result.firstIndex(where: {
                        !$0.resolved && $0.kind == current.kind &&
                        current.start <= $0.end && $0.start <= current.end
                    }) {
                        let previous = result.remove(at: index)
                        var combined = previous
                        combined.start = min(previous.start, current.start)
                        combined.end = max(previous.end, current.end)
                        if current.severity.rawValue > previous.severity.rawValue {
                            combined.severity = current.severity
                        }
                        if previous.note.isEmpty {
                            combined.note = current.note
                        } else if !current.note.isEmpty && current.note != previous.note {
                            combined.note = previous.note + "\n" + current.note
                        }
                        guard combined.note.count <= 2000 else {
                            throw AudioToolError.invalid("The combined notes are too long. Shorten them before merging")
                        }
                        current = combined
                        removed += 1
                    }
                }
                result.append(current)
            }
            next.issues = result
        }
        return removed
    }

    public mutating func configure(mode: AudioQualityMode, minimumSeverity: AudioQualitySeverity,
                                   padding: TimeInterval) throws {
        try change { next in
            next.mode = mode
            next.minimumSeverity = minimumSeverity
            next.padding = padding
            next.restart()
        }
    }

    public mutating func select(_ issueID: UUID) throws {
        let issue = issues[try index(of: issueID)]
        if mode == .reviewIssues {
            guard selectedIssues.contains(where: { $0.id == issueID }) else {
                throw AudioToolError.invalid("This issue is resolved or below the selected severity")
            }
            try seekPlayback(to: max(audio.start, issue.start - padding))
        } else if mode == .skipIssues {
            guard playbackSegments.contains(where: { issue.start >= $0.start && issue.start < $0.end }) else {
                throw AudioToolError.invalid("This issue is skipped. Choose Review Unresolved Issues or Entire Episode to hear it")
            }
            try seekPlayback(to: issue.start)
        } else {
            try seekPlayback(to: issue.start)
        }
    }

    public mutating func restart() {
        timeline.restart(playbackSegments, audio: audio)
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                next.issues.removeAll { $0.end > track.duration }
            }
            next.restart()
        }
    }

    public mutating func preparePlayback() throws {
        try validate()
        let message = mode == .reviewIssues
            ? "There are no unresolved audio issues at this severity"
            : "Every part of this episode is skipped. Change the severity or playback mode"
        try timeline.prepare(playbackSegments, audio: audio, emptyMessage: message)
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        timeline.cursor(playbackSegments, audio: audio)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        timeline.record(position, audio: audio)
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        timeline.advance(playbackSegments, audio: audio, message: "Finished listening to the audio quality report")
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
        return try ListenerEntryValidation.encode(AudioQualityDocument(
            format: "audio-player-audio-quality", version: 1,
            episodeTitle: audio.sourceTitle, issues: issues
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document = try ListenerEntryValidation.decode(AudioQualityDocument.self, from: data)
        guard document.format == "audio-player-audio-quality", document.version == 1 else {
            throw AudioToolError.invalid("This audio quality format or version is not supported")
        }
        guard !document.issues.isEmpty else {
            throw AudioToolError.invalid("The file does not contain any audio issues")
        }
        let imported = document.issues.map { issue -> AudioQualityIssue in
            var value = issue.cleaned()
            value.id = UUID()
            return value
        }
        try change { next in
            next.issues = (replacing ? [] : next.issues) + imported
        }
    }

    public func csvData() -> Data {
        var lines = ["episode,type,severity,start_seconds,end_seconds,status,note,resolution"]
        for issue in issues {
            lines.append([
                ListenerCSV.field(audio.sourceTitle),
                ListenerCSV.field(issue.kind.title),
                ListenerCSV.field(issue.severity.title),
                String(issue.start),
                String(issue.end),
                issue.resolved ? "resolved" : "unresolved",
                ListenerCSV.field(issue.note),
                ListenerCSV.field(issue.resolution)
            ].joined(separator: ","))
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }
}
