import Foundation

public enum SoundboardColor: String, Codable, CaseIterable, Identifiable, Sendable {
    case blue, green, orange, purple, pink, gray

    public var id: String { rawValue }
    public var title: String { rawValue.capitalized }
}

public enum SoundboardRetrigger: String, Codable, CaseIterable, Identifiable, Sendable {
    case stop
    case restart

    public var id: String { rawValue }
    public var title: String {
        self == .stop ? "Stop the playing pad" : "Restart the playing pad"
    }
}

public struct SoundboardPad: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var audio: AudioToolSegment
    public var color: SoundboardColor
    public var shortcut: Int?
    public var repetitions: Int
    public var cooldown: TimeInterval
    public var triggerCount: Int
    public var lastTriggered: Date?

    public init(id: UUID = UUID(), name: String, audio: AudioToolSegment, color: SoundboardColor = .blue,
                shortcut: Int? = nil, repetitions: Int = 1, cooldown: TimeInterval = 0) {
        self.id = id
        self.name = name
        self.audio = audio
        self.color = color
        self.shortcut = shortcut
        self.repetitions = repetitions
        self.cooldown = cooldown
        self.triggerCount = 0
        self.lastTriggered = nil
    }

    public var loopsForever: Bool { repetitions == 0 }

    public func remainingCooldown(at date: Date) -> TimeInterval {
        guard cooldown > 0, let lastTriggered else { return 0 }
        let elapsed = date.timeIntervalSince(lastTriggered)
        if elapsed < 0 { return cooldown }
        return max(0, cooldown - elapsed)
    }

    public func validate() throws {
        _ = try AudioToolText.name(name, label: "pad name", limit: 100)
        try audio.validate()
        if let shortcut, !(0...9).contains(shortcut) {
            throw AudioToolError.invalid("Choose a shortcut from 0 to 9")
        }
        guard (0...50).contains(repetitions) else {
            throw AudioToolError.invalid("Choose 1 to 50 repetitions, or loop continuously")
        }
        guard cooldown.isFinite, cooldown >= 0, cooldown <= 3600 else {
            throw AudioToolError.invalid("Cooldown must be between 0 and 3600 seconds")
        }
        guard triggerCount >= 0 else {
            throw AudioToolError.invalid("The pad usage count is invalid")
        }
        if let lastTriggered, !lastTriggered.timeIntervalSinceReferenceDate.isFinite {
            throw AudioToolError.invalid("The pad usage date is invalid")
        }
    }
}

public struct SoundboardQueueEntry: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var padID: UUID

    public init(id: UUID = UUID(), padID: UUID) {
        self.id = id
        self.padID = padID
    }
}

public struct Soundboard: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var pads: [SoundboardPad]
    public var queue: [SoundboardQueueEntry]
    public var retrigger: SoundboardRetrigger
    public var skipUnavailable: Bool

    public init(name: String) {
        self.id = UUID()
        self.name = name
        self.pads = []
        self.queue = []
        self.retrigger = .stop
        self.skipUnavailable = false
    }

    public func pad(_ id: UUID) -> SoundboardPad? {
        pads.first { $0.id == id }
    }

    public func nextShortcut() -> Int? {
        let used = Set(pads.compactMap(\.shortcut))
        return [1, 2, 3, 4, 5, 6, 7, 8, 9, 0].first { !used.contains($0) }
    }

    public func validate() throws {
        _ = try AudioToolText.name(name, label: "soundboard name")
        guard pads.count <= 100, queue.count <= 200 else {
            throw AudioToolError.invalid("A soundboard supports up to 100 pads and 200 queued entries")
        }
        let ids = Set(pads.map(\.id))
        guard ids.count == pads.count else {
            throw AudioToolError.invalid("The soundboard contains duplicate pads")
        }
        var shortcuts = Set<Int>()
        for pad in pads {
            try pad.validate()
            if let shortcut = pad.shortcut, !shortcuts.insert(shortcut).inserted {
                throw AudioToolError.invalid("Shortcut \(shortcut) is already assigned to another pad")
            }
        }
        guard Set(queue.map(\.id)).count == queue.count,
              queue.allSatisfy({ ids.contains($0.padID) }) else {
            throw AudioToolError.invalid("The soundboard queue refers to a missing or duplicate entry")
        }
    }

    public mutating func savePad(_ value: SoundboardPad) throws {
        var cleaned = value
        cleaned.name = try AudioToolText.name(value.name, label: "pad name", limit: 100)
        try cleaned.validate()
        if let index = pads.firstIndex(where: { $0.id == cleaned.id }) {
            cleaned.triggerCount = pads[index].triggerCount
            cleaned.lastTriggered = pads[index].lastTriggered
            pads[index] = cleaned
        } else {
            pads.append(cleaned)
        }
        try validate()
    }

    public mutating func removePad(_ id: UUID) throws {
        guard pad(id) != nil else {
            throw AudioToolError.invalid("This pad no longer exists")
        }
        pads.removeAll { $0.id == id }
        queue.removeAll { $0.padID == id }
    }

    public mutating func movePad(_ id: UUID, by offset: Int) throws {
        guard let index = pads.firstIndex(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This pad no longer exists")
        }
        let target = index + offset
        guard pads.indices.contains(target) else {
            throw AudioToolError.invalid("The pad cannot move further in that direction")
        }
        let value = pads.remove(at: index)
        pads.insert(value, at: target)
    }

    public mutating func enqueue(_ padID: UUID) throws {
        guard pad(padID) != nil else {
            throw AudioToolError.invalid("This pad no longer exists")
        }
        guard queue.count < 200 else {
            throw AudioToolError.invalid("The soundboard queue can contain up to 200 entries")
        }
        queue.append(SoundboardQueueEntry(padID: padID))
    }

    public mutating func moveQueueEntry(_ id: UUID, by offset: Int) throws {
        guard let index = queue.firstIndex(where: { $0.id == id }) else {
            throw AudioToolError.invalid("This queue entry no longer exists")
        }
        let target = index + offset
        guard queue.indices.contains(target) else {
            throw AudioToolError.invalid("The queue entry cannot move further in that direction")
        }
        let value = queue.remove(at: index)
        queue.insert(value, at: target)
    }

    public mutating func recordTrigger(_ padID: UUID, at date: Date) throws {
        guard let index = pads.firstIndex(where: { $0.id == padID }) else {
            throw AudioToolError.invalid("This pad no longer exists")
        }
        if pads[index].triggerCount < Int.max {
            pads[index].triggerCount += 1
        }
        pads[index].lastTriggered = date
    }

    public var queuedDuration: TimeInterval {
        queue.reduce(0) { total, entry in
            guard let pad = pad(entry.padID) else { return total }
            return total + pad.audio.duration * Double(max(1, pad.repetitions))
        }
    }

    public func duplicated() throws -> Soundboard {
        try validate()
        var copy = self
        copy.id = UUID()
        copy.name = String(name.prefix(193)) + " (copy)"
        var mapping: [UUID: UUID] = [:]
        copy.pads = pads.map { original in
            var value = original
            value.id = UUID()
            value.triggerCount = 0
            value.lastTriggered = nil
            mapping[original.id] = value.id
            return value
        }
        copy.queue = queue.compactMap { entry in
            guard let mapped = mapping[entry.padID] else { return nil }
            return SoundboardQueueEntry(padID: mapped)
        }
        return copy
    }
}

public struct SoundboardState: StudyPersistedState {
    public var boards: [Soundboard] = []
    public var selectedID: UUID? = nil

    public init() {}

    public var selected: Soundboard? {
        boards.first { $0.id == selectedID }
    }

    public func validate() throws {
        guard boards.count <= 100, Set(boards.map(\.id)).count == boards.count else {
            throw AudioToolError.invalid("You can save up to 100 soundboards with unique identifiers")
        }
        for board in boards { try board.validate() }
        if let selectedID, !boards.contains(where: { $0.id == selectedID }) {
            throw AudioToolError.invalid("The selected soundboard no longer exists")
        }
    }
}
