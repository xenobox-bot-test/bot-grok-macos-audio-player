import Foundation

public enum ExpiringAudioCategory: String, Codable, CaseIterable, Identifiable, Sendable {
    case news
    case promotion
    case event
    case announcement

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .news: return "News"
        case .promotion: return "Promotion"
        case .event: return "Event"
        case .announcement: return "Announcement"
        }
    }
}

public enum ExpiringAudioMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case skipExpired
    case expiredOnly
    case entireEpisode

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .skipExpired: return "Skip Expired Sections"
        case .expiredOnly: return "Review Expired Sections"
        case .entireEpisode: return "Entire Episode"
        }
    }
}

public struct ExpiringAudioSection: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var title: String
    public var category: ExpiringAudioCategory
    public var start: TimeInterval
    public var end: TimeInterval
    public var expiresAt: Date
    public var note: String
    public var keepListening: Bool

    public init(id: UUID = UUID(), title: String, category: ExpiringAudioCategory = .news,
                start: TimeInterval, end: TimeInterval, expiresAt: Date,
                note: String = "", keepListening: Bool = false) {
        self.id = id
        self.title = title
        self.category = category
        self.start = start
        self.end = end
        self.expiresAt = expiresAt
        self.note = note
        self.keepListening = keepListening
    }

    public func isExpired(at date: Date) -> Bool {
        expiresAt <= date
    }
}

public struct ExpiringAudioDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var episodeTitle: String
    public var sections: [ExpiringAudioSection]
}

public struct ExpiringAudioProject: AudioProject {
    public static let kindName = "time-sensitive audio"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var sections: [ExpiringAudioSection] = []
    public var mode = ExpiringAudioMode.skipExpired
    public var evaluatedAt: Date
    public var position: TimeInterval = 0
    public var finished = false

    public init(name: String, track: AudioTrack, now: Date = Date()) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        self.evaluatedAt = now
        try validate()
    }

    public func validate() throws {
        try audio.validate()
        guard audio.start == 0 else {
            throw AudioToolError.invalid("Time-sensitive audio must start at the beginning of the episode")
        }
        guard evaluatedAt.timeIntervalSinceReferenceDate.isFinite else {
            throw AudioToolError.invalid("The expiration check date is invalid")
        }
        guard sections.count <= 100, Set(sections.map(\.id)).count == sections.count else {
            throw AudioToolError.invalid("Save up to 100 time-sensitive sections with unique identifiers")
        }
        for (index, section) in sections.enumerated() {
            guard try AudioToolText.name(section.title, label: "section title") == section.title else {
                throw AudioToolError.invalid("Section titles cannot start or end with whitespace")
            }
            guard AudioToolText.validTime(section.start), AudioToolText.validTime(section.end),
                  section.start >= audio.start, section.end <= audio.end,
                  section.end - section.start >= 0.1 - 0.000001 else {
                throw AudioToolError.invalid("Each section must be inside the episode and last at least 0.1 seconds")
            }
            if index > 0 && sections[index - 1].end > section.start {
                throw AudioToolError.invalid("Time-sensitive sections must be in time order and cannot overlap")
            }
            guard section.expiresAt.timeIntervalSinceReferenceDate.isFinite else {
                throw AudioToolError.invalid("Choose a valid expiration date")
            }
            guard section.note.count <= 1000, AudioToolText.clean(section.note) == section.note else {
                throw AudioToolError.invalid("Notes can contain up to 1000 characters without surrounding whitespace")
            }
        }
        guard position.isFinite, position >= audio.start, position <= audio.end else {
            throw AudioToolError.invalid("The saved position is outside the episode")
        }
    }

    public var playbackSegments: [AudioToolSegment] {
        var ranges: [(Double, Double)] = []
        switch mode {
        case .entireEpisode:
            ranges = [(audio.start, audio.end)]
        case .expiredOnly:
            for section in sections where section.isExpired(at: evaluatedAt) {
                ranges.append((section.start, section.end))
            }
        case .skipExpired:
            var cursor = audio.start
            for section in sections where section.isExpired(at: evaluatedAt) && !section.keepListening {
                if section.start > cursor {
                    ranges.append((cursor, section.start))
                }
                cursor = max(cursor, section.end)
            }
            if cursor < audio.end {
                ranges.append((cursor, audio.end))
            }
        }
        var merged: [(Double, Double)] = []
        for range in ranges {
            if let last = merged.last, abs(last.1 - range.0) < 0.000001 {
                merged[merged.count - 1].1 = range.1
            } else {
                merged.append(range)
            }
        }
        return merged.filter { $0.1 - $0.0 >= 0.1 }.map { range in
            var segment = audio
            segment.start = range.0
            segment.end = range.1
            return segment
        }
    }

    public var playbackDuration: TimeInterval {
        playbackSegments.reduce(0) { $0 + $1.duration }
    }

    public var omittedDuration: TimeInterval {
        max(0, audio.duration - playbackDuration)
    }

    public func expiredSections(at date: Date = Date()) -> [ExpiringAudioSection] {
        sections.filter { $0.isExpired(at: date) }
    }

    public func upcomingSections(at date: Date = Date(), withinDays days: Int = 7) -> [ExpiringAudioSection] {
        guard days > 0 else { return [] }
        let limit = date.addingTimeInterval(Double(days) * 86_400)
        return sections.filter { $0.expiresAt > date && $0.expiresAt <= limit }
            .sorted { $0.expiresAt < $1.expiresAt }
    }

    public func needsExpirationRefresh(at date: Date = Date()) -> Bool {
        sections.contains { $0.isExpired(at: date) != $0.isExpired(at: evaluatedAt) }
    }

    private mutating func change(_ body: (inout ExpiringAudioProject) throws -> Void) throws {
        var next = self
        try body(&next)
        next.sections.sort { $0.start < $1.start }
        try next.validate()
        next.reconcile()
        try next.validate()
        self = next
    }

    private mutating func reconcile() {
        guard !finished else { return }
        let segments = playbackSegments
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

    public mutating func save(_ section: ExpiringAudioSection) throws {
        var value = section
        value.title = try AudioToolText.name(value.title, label: "section title")
        value.note = AudioToolText.clean(value.note)
        try change { next in
            if let index = next.sections.firstIndex(where: { $0.id == value.id }) {
                next.sections[index] = value
            } else {
                next.sections.append(value)
            }
        }
    }

    public mutating func remove(_ sectionID: UUID) throws {
        try change { next in
            guard let index = next.sections.firstIndex(where: { $0.id == sectionID }) else {
                throw AudioToolError.invalid("This section no longer exists")
            }
            next.sections.remove(at: index)
        }
    }

    public mutating func extend(_ sectionID: UUID, days: Int, now: Date = Date()) throws {
        guard (1...365).contains(days), now.timeIntervalSinceReferenceDate.isFinite else {
            throw AudioToolError.invalid("Extend a section by 1 to 365 days")
        }
        try change { next in
            guard let index = next.sections.firstIndex(where: { $0.id == sectionID }) else {
                throw AudioToolError.invalid("This section no longer exists")
            }
            let base = max(now, next.sections[index].expiresAt)
            next.sections[index].expiresAt = base.addingTimeInterval(Double(days) * 86_400)
            next.evaluatedAt = now
        }
    }

    public mutating func setMode(_ value: ExpiringAudioMode, now: Date = Date()) throws {
        try change { next in
            next.mode = value
            next.evaluatedAt = now
            next.restart()
        }
    }

    public mutating func refresh(now: Date = Date()) throws {
        try change { next in
            next.evaluatedAt = now
        }
    }

    public mutating func restart() {
        finished = false
        position = playbackSegments.first?.start ?? audio.start
    }

    public mutating func select(_ sectionID: UUID) throws {
        guard let section = sections.first(where: { $0.id == sectionID }) else {
            throw AudioToolError.invalid("This section no longer exists")
        }
        guard playbackSegments.contains(where: { section.start >= $0.start && section.start < $0.end }) else {
            throw AudioToolError.invalid("This section is not included in the current playback mode")
        }
        position = section.start
        finished = false
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if removeOutOfRange {
                next.sections.removeAll { $0.end > track.duration }
            }
            next.restart()
        }
    }

    public mutating func preparePlayback() throws {
        try preparePlayback(now: Date())
    }

    public mutating func preparePlayback(now: Date) throws {
        evaluatedAt = now
        if finished { restart() }
        let segments = playbackSegments
        guard !segments.isEmpty else {
            if mode == .expiredOnly {
                throw AudioToolError.invalid("There are no expired sections to review")
            }
            throw AudioToolError.invalid("Every part of this episode has expired. Keep a section or choose another playback mode")
        }
        reconcile()
        if finished { restart() }
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        let segments = playbackSegments
        guard !segments.isEmpty else {
            return AudioProjectCursor(segment: audio, position: position)
        }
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
        throw AudioToolError.invalid("There is no audio to play")
    }

    public mutating func recordPlayback(_ time: TimeInterval) {
        guard time.isFinite else { return }
        position = min(audio.end, max(audio.start, time))
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        let segments = playbackSegments
        if let next = segments.first(where: { $0.start >= position - 0.000001 && $0.start > audio.start }) {
            position = next.start
            finished = false
            return .continuePlaying
        }
        position = segments.last?.end ?? audio.end
        finished = true
        return .stop("Finished listening to the selected sections")
    }

    public mutating func seekPlayback(to time: TimeInterval) throws {
        guard time.isFinite, time >= audio.start, time < audio.end else {
            throw AudioToolError.invalid("Choose a position inside the episode")
        }
        let segments = playbackSegments
        if segments.contains(where: { time >= $0.start && time < $0.end }) {
            position = time
        } else if let next = segments.first(where: { $0.start > time }) {
            position = next.start
        } else {
            throw AudioToolError.invalid("There is no playable audio after this position in the current mode")
        }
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
        return try encoder.encode(ExpiringAudioDocument(
            format: "audio-player-expiring-audio", version: 1,
            episodeTitle: audio.sourceTitle, sections: sections
        ))
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        guard !data.isEmpty, data.count <= 10_000_000 else {
            throw AudioToolError.invalid("Choose a time-sensitive audio document smaller than 10 MB")
        }
        let document: ExpiringAudioDocument
        do {
            document = try JSONDecoder().decode(ExpiringAudioDocument.self, from: data)
        } catch {
            throw AudioToolError.invalid("This file is not a valid time-sensitive audio document")
        }
        guard document.format == "audio-player-expiring-audio", document.version == 1 else {
            throw AudioToolError.invalid("This time-sensitive audio format or version is not supported")
        }
        guard !document.sections.isEmpty else {
            throw AudioToolError.invalid("The file does not contain any time-sensitive sections")
        }
        var imported = document.sections
        for index in imported.indices {
            imported[index].id = UUID()
            imported[index].title = try AudioToolText.name(imported[index].title, label: "section title")
            imported[index].note = AudioToolText.clean(imported[index].note)
        }
        try change { next in
            next.sections = (replacing ? [] : next.sections) + imported
        }
    }

    public func csvData() -> Data {
        let formatter = ISO8601DateFormatter()
        var lines = ["episode,title,category,start_seconds,end_seconds,expires_at,expired,keep_listening,note"]
        for section in sections {
            lines.append([
                ListenerCSV.field(audio.sourceTitle),
                ListenerCSV.field(section.title),
                ListenerCSV.field(section.category.title),
                String(section.start),
                String(section.end),
                ListenerCSV.field(formatter.string(from: section.expiresAt)),
                section.isExpired(at: evaluatedAt) ? "yes" : "no",
                section.keepListening ? "yes" : "no",
                ListenerCSV.field(section.note)
            ].joined(separator: ","))
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }
}
