import Foundation

public enum PodcastErratumSeverity: String, Codable, CaseIterable, Identifiable, Sendable {
    case minor
    case factual
    case critical

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .minor: return "Minor"
        case .factual: return "Factual"
        case .critical: return "Critical"
        }
    }
}

public struct PodcastErratum: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var time: TimeInterval
    public var original: String
    public var correction: String
    public var source: String
    public var severity: PodcastErratumSeverity
    public var acknowledged: Bool
    public var retracted: Bool

    public init(id: UUID = UUID(), time: TimeInterval, original: String, correction: String,
                source: String = "", severity: PodcastErratumSeverity = .factual,
                acknowledged: Bool = false, retracted: Bool = false) {
        self.id = id
        self.time = time
        self.original = original
        self.correction = correction
        self.source = source
        self.severity = severity
        self.acknowledged = acknowledged
        self.retracted = retracted
    }
}

public struct PodcastErrataDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var episodeTitle: String
    public var duration: TimeInterval
    public var entries: [PodcastErratum]

    public init(episodeTitle: String, duration: TimeInterval, entries: [PodcastErratum]) {
        self.format = "audio-player-podcast-errata"
        self.version = 1
        self.episodeTitle = episodeTitle
        self.duration = duration
        self.entries = entries
    }
}

public struct PodcastErrataProject: AudioProject {
    public static let kindName = "podcast corrections"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var entries: [PodcastErratum] = []
    public var position: TimeInterval = 0
    public var pendingID: UUID?
    public var finished = false
    public var pauseOnlyForCritical = false

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try validate()
    }

    public var pending: PodcastErratum? {
        entries.first { $0.id == pendingID }
    }

    public var unreadCount: Int {
        entries.filter { !$0.acknowledged && !$0.retracted }.count
    }

    private func requiresPause(_ entry: PodcastErratum) -> Bool {
        !entry.acknowledged && !entry.retracted && (!pauseOnlyForCritical || entry.severity == .critical)
    }

    private func check(_ entry: PodcastErratum) throws {
        guard AudioToolText.validTime(entry.time), entry.time >= audio.start,
              entry.time <= audio.end - 0.1 else {
            throw AudioToolError.invalid("Place the correction at least 0.1 seconds before the end of the episode")
        }
        for (text, label) in [(entry.original, "original statement"), (entry.correction, "correction")] {
            guard try AudioToolText.name(text, label: label, limit: 2000) == text else {
                throw AudioToolError.invalid("Remove surrounding whitespace from the \(label)")
            }
        }
        guard entry.original != entry.correction else {
            throw AudioToolError.invalid("The correction must differ from the original statement")
        }
        guard entry.source.count <= 1000 else {
            throw AudioToolError.invalid("The source can contain up to 1000 characters")
        }
    }

    public func validate() throws {
        try audio.validate()
        guard entries.count <= 300, Set(entries.map(\.id)).count == entries.count else {
            throw AudioToolError.invalid("An episode can contain up to 300 corrections with unique identifiers")
        }
        for (index, entry) in entries.enumerated() {
            try check(entry)
            if index > 0 && entry.time - entries[index - 1].time < 0.1 {
                throw AudioToolError.invalid("Corrections must be in time order and at least 0.1 seconds apart")
            }
        }
        guard position.isFinite, position >= audio.start, position <= audio.end else {
            throw AudioToolError.invalid("The saved position is outside the episode")
        }
        if let pendingID {
            guard let entry = entries.first(where: { $0.id == pendingID }),
                  requiresPause(entry), abs(position - entry.time) < 0.001, !finished else {
                throw AudioToolError.invalid("The pending correction does not match the saved position")
            }
        }
    }

    private mutating func refreshPending() {
        pendingID = nil
        guard !finished else { return }
        if let entry = entries.first(where: {
            requiresPause($0) && $0.time <= position + 0.0001 && position - $0.time < 0.1
        }) {
            pendingID = entry.id
            position = entry.time
        }
    }

    public mutating func save(_ entry: PodcastErratum) throws {
        var value = entry
        value.original = AudioToolText.clean(value.original)
        value.correction = AudioToolText.clean(value.correction)
        value.source = AudioToolText.clean(value.source)
        try check(value)
        var next = self
        if let index = next.entries.firstIndex(where: { $0.id == value.id }) {
            let old = next.entries[index]
            if old.time != value.time || old.original != value.original || old.correction != value.correction ||
                old.source != value.source || old.severity != value.severity ||
                (old.retracted && !value.retracted) {
                value.acknowledged = false
            }
            next.entries[index] = value
        } else {
            guard next.entries.count < 300 else {
                throw AudioToolError.invalid("An episode can contain up to 300 corrections")
            }
            next.entries.append(value)
        }
        next.entries.sort { $0.time < $1.time }
        next.refreshPending()
        try next.validate()
        self = next
    }

    public mutating func remove(_ id: UUID) throws {
        guard entries.contains(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This correction no longer exists")
        }
        entries.removeAll { $0.id == id }
        if pendingID == id { pendingID = nil }
        refreshPending()
    }

    public mutating func setRetracted(_ id: UUID, retracted: Bool) throws {
        guard let index = entries.firstIndex(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This correction no longer exists")
        }
        var value = entries[index]
        value.retracted = retracted
        try save(value)
    }

    public mutating func acknowledge(_ id: UUID) throws {
        guard let index = entries.firstIndex(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This correction no longer exists")
        }
        guard !entries[index].retracted else {
            throw AudioToolError.invalid("Restore the retracted correction before acknowledging it")
        }
        entries[index].acknowledged = true
        if pendingID == id { pendingID = nil }
    }

    public mutating func acknowledgeAll() {
        for i in entries.indices where !entries[i].retracted {
            entries[i].acknowledged = true
        }
        pendingID = nil
    }

    public mutating func markUnread(_ id: UUID) throws {
        guard let index = entries.firstIndex(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This correction no longer exists")
        }
        entries[index].acknowledged = false
        refreshPending()
    }

    public mutating func setPauseOnlyForCritical(_ value: Bool) {
        pauseOnlyForCritical = value
        refreshPending()
    }

    public mutating func go(to id: UUID, context: TimeInterval = 5) throws {
        guard let entry = entries.first(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This correction no longer exists")
        }
        guard context.isFinite, context >= 0 else {
            throw AudioToolError.invalid("Enter a valid amount of preceding audio")
        }
        position = max(audio.start, entry.time - context)
        finished = false
        pendingID = nil
        refreshPending()
    }

    public mutating func restart(resetAcknowledgements: Bool) {
        position = audio.start
        pendingID = nil
        finished = false
        if resetAcknowledgements {
            for i in entries.indices { entries[i].acknowledged = false }
        }
        refreshPending()
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        var next = self
        next.audio = AudioToolSegment(track: track)
        try next.audio.validate()
        if removeOutOfRange {
            next.entries.removeAll { $0.time > track.duration - 0.1 }
        }
        next.position = 0
        next.pendingID = nil
        next.finished = false
        next.refreshPending()
        try next.validate()
        self = next
    }

    public mutating func shift(by offset: TimeInterval) throws {
        guard offset.isFinite else {
            throw AudioToolError.invalid("Enter a valid time offset")
        }
        var next = self
        for i in next.entries.indices {
            next.entries[i].time += offset
            try next.check(next.entries[i])
        }
        next.pendingID = nil
        next.refreshPending()
        try next.validate()
        self = next
    }

    public func documentData() throws -> Data {
        try validate()
        let document = PodcastErrataDocument(episodeTitle: audio.sourceTitle, duration: audio.duration,
                                             entries: entries)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(document)
    }

    public mutating func importDocument(_ data: Data, replacing: Bool) throws {
        let document: PodcastErrataDocument
        do {
            document = try JSONDecoder().decode(PodcastErrataDocument.self, from: data)
        } catch {
            throw AudioToolError.invalid("This file is not a valid podcast corrections document")
        }
        guard document.format == "audio-player-podcast-errata", document.version == 1 else {
            throw AudioToolError.invalid("This corrections document format or version is not supported")
        }
        guard AudioToolText.validTime(document.duration), document.duration >= 0.1 else {
            throw AudioToolError.invalid("The corrections document has an invalid duration")
        }
        guard !document.entries.isEmpty else {
            throw AudioToolError.invalid("The corrections document does not contain any corrections")
        }
        var next = self
        var imported = document.entries
        for i in imported.indices {
            imported[i].id = UUID()
            imported[i].acknowledged = false
        }
        next.entries = ((replacing ? [] : entries) + imported).sorted { $0.time < $1.time }
        next.pendingID = nil
        next.refreshPending()
        try next.validate()
        self = next
    }

    public func reportData() -> Data {
        var lines = [name, "Episode: \(audio.sourceTitle)", ""]
        for entry in entries {
            let state = entry.retracted ? "Retracted" : (entry.acknowledged ? "Read" : "Unread")
            lines.append("\(AudioToolText.format(entry.time)) [\(entry.severity.title), \(state)]")
            lines.append("Original: \(entry.original)")
            lines.append("Correction: \(entry.correction)")
            if !entry.source.isEmpty { lines.append("Source: \(entry.source)") }
            lines.append("")
        }
        return Data(lines.joined(separator: "\n").utf8)
    }

    private var nextInterruptingEntry: PodcastErratum? {
        entries.first { requiresPause($0) && $0.time >= position - 0.0001 }
    }

    public mutating func preparePlayback() throws {
        if finished {
            position = audio.start
            finished = false
            pendingID = nil
        }
        if pendingID == nil {
            refreshPending()
            if pendingID == nil, let next = nextInterruptingEntry, next.time - position < 0.1 {
                pendingID = next.id
                position = next.time
            }
        }
        if let pending {
            throw AudioToolError.invalid("Read and acknowledge the correction at \(AudioToolText.format(pending.time)) before continuing")
        }
        if position >= audio.end - 0.001 {
            position = audio.start
            try preparePlayback()
        }
    }

    public func blockedPlaybackState() -> PodcastErrataProject? {
        var next = self
        if next.finished || (next.pendingID == nil && next.position >= next.audio.end - 0.001) {
            next.position = next.audio.start
            next.finished = false
            next.pendingID = nil
        }
        next.refreshPending()
        if next.pendingID == nil, let entry = next.nextInterruptingEntry,
           entry.time - next.position < 0.1 {
            next.pendingID = entry.id
            next.position = entry.time
        }
        return next.pendingID == nil ? nil : next
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        var segment = audio
        if let pending {
            segment.start = pending.time
            segment.end = audio.end
            return AudioProjectCursor(segment: segment, position: pending.time)
        }
        if let next = nextInterruptingEntry, next.time - position >= 0.1 {
            segment.end = next.time
        }
        if position >= segment.end {
            segment.start = max(audio.start, audio.end - 0.1)
            segment.end = audio.end
        }
        return AudioProjectCursor(segment: segment, position: position)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        guard position.isFinite else { return }
        self.position = min(audio.end, max(audio.start, position))
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        if let next = entries.first(where: {
            requiresPause($0) && abs($0.time - position) <= 0.001
        }) ?? entries.first(where: {
            requiresPause($0) && $0.time > position && $0.time - position < 0.1
        }) {
            pendingID = next.id
            position = next.time
            return .stop("Paused for a correction at \(AudioToolText.format(next.time))")
        }
        if position >= audio.end - 0.001 {
            finished = true
            pendingID = nil
            return .stop("Finished the episode")
        }
        return .continuePlaying
    }

    public func playbackBoundaryChanged(from segment: AudioToolSegment) -> AudioProjectSeekAction {
        if pendingID != nil { return .stop }
        guard let cursor = try? playbackCursor() else { return .stop }
        if cursor.segment != segment || position < segment.start || position >= segment.end {
            return .restart
        }
        return .keep
    }

    public mutating func seekPlayback(to position: TimeInterval) throws {
        guard position.isFinite, position >= audio.start, position < audio.end else {
            throw AudioToolError.invalid("Choose a position inside the episode")
        }
        self.position = position
        finished = false
        pendingID = nil
        refreshPending()
        if pendingID == nil, let next = nextInterruptingEntry, next.time - position < 0.1 {
            pendingID = next.id
            self.position = next.time
        }
    }
}
