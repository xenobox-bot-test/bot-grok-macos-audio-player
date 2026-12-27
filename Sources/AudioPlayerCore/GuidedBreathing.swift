import Foundation

public enum BreathingPhaseKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case inhale
    case holdFull
    case exhale
    case holdEmpty

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .inhale: return "Breathe In"
        case .holdFull: return "Hold"
        case .exhale: return "Breathe Out"
        case .holdEmpty: return "Rest"
        }
    }
}

public enum BreathingPreset: String, CaseIterable, Identifiable, Sendable {
    case relaxing
    case box
    case balanced
    case sleep

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .relaxing: return "Relaxing"
        case .box: return "Box Breathing"
        case .balanced: return "Balanced"
        case .sleep: return "Wind Down"
        }
    }

    public var pattern: BreathingPattern {
        switch self {
        case .relaxing: return BreathingPattern(inhale: 4, holdFull: 0, exhale: 6, holdEmpty: 0)
        case .box: return BreathingPattern(inhale: 4, holdFull: 4, exhale: 4, holdEmpty: 4)
        case .balanced: return BreathingPattern(inhale: 5, holdFull: 0, exhale: 5, holdEmpty: 0)
        case .sleep: return BreathingPattern(inhale: 4, holdFull: 7, exhale: 8, holdEmpty: 0)
        }
    }
}

public struct BreathingPattern: Codable, Equatable, Sendable {
    public var inhale: TimeInterval
    public var holdFull: TimeInterval
    public var exhale: TimeInterval
    public var holdEmpty: TimeInterval

    public init(inhale: TimeInterval, holdFull: TimeInterval, exhale: TimeInterval, holdEmpty: TimeInterval) {
        self.inhale = inhale
        self.holdFull = holdFull
        self.exhale = exhale
        self.holdEmpty = holdEmpty
    }

    public var duration: TimeInterval { inhale + holdFull + exhale + holdEmpty }

    public func validate() throws {
        for value in [inhale, exhale] {
            guard value.isFinite, value >= 1, value <= 30 else {
                throw AudioToolError.invalid("Breathing in and out must each last between 1 and 30 seconds")
            }
        }
        for value in [holdFull, holdEmpty] {
            guard value.isFinite, value == 0 || (value >= 1 && value <= 30) else {
                throw AudioToolError.invalid("Holds must be zero or between 1 and 30 seconds")
            }
        }
    }

    public var phases: [(kind: BreathingPhaseKind, duration: TimeInterval)] {
        let values: [(BreathingPhaseKind, TimeInterval)] = [
            (.inhale, inhale), (.holdFull, holdFull), (.exhale, exhale), (.holdEmpty, holdEmpty)
        ]
        return values.filter { $0.1 > 0 }.map { (kind: $0.0, duration: $0.1) }
    }
}

public struct BreathingStep: Equatable, Identifiable, Sendable {
    public var id: Int
    public var cycle: Int
    public var kind: BreathingPhaseKind
    public var start: TimeInterval
    public var end: TimeInterval
    public var elapsedStart: TimeInterval

    public var duration: TimeInterval { end - start }
}

public struct BreathingSessionRecord: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var date: Date
    public var cycles: Int
    public var duration: TimeInterval
    public var comfort: Int?
    public var reflection: String

    public init(id: UUID = UUID(), date: Date = Date(), cycles: Int, duration: TimeInterval,
                comfort: Int? = nil, reflection: String = "") {
        self.id = id
        self.date = date
        self.cycles = cycles
        self.duration = duration
        self.comfort = comfort
        self.reflection = reflection
    }
}

public struct GuidedBreathingDocument: Codable, Equatable, Sendable {
    public var format: String
    public var version: Int
    public var pattern: BreathingPattern
    public var cycles: Int
    public var audioStart: TimeInterval
    public var pauseBetweenCycles: Bool
    public var intention: String
    public var history: [BreathingSessionRecord]

    public init(format: String = "audio-player-guided-breathing", version: Int = 1,
                pattern: BreathingPattern, cycles: Int, audioStart: TimeInterval,
                pauseBetweenCycles: Bool, intention: String, history: [BreathingSessionRecord]) {
        self.format = format
        self.version = version
        self.pattern = pattern
        self.cycles = cycles
        self.audioStart = audioStart
        self.pauseBetweenCycles = pauseBetweenCycles
        self.intention = intention
        self.history = history
    }
}

public struct GuidedBreathingProject: AudioProject {
    public static let kindName = "guided breathing"
    public var id = UUID()
    public var name: String
    public var audio: AudioToolSegment
    public var audioStart: TimeInterval = 0
    public var pattern: BreathingPattern
    public var cycles: Int
    public var pauseBetweenCycles = false
    public var intention = ""
    public var stepIndex = 0
    public var position: TimeInterval = 0
    public var finished = false
    public var history: [BreathingSessionRecord] = []

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        self.audio = AudioToolSegment(track: track)
        try audio.validate()
        if track.duration >= 10 {
            pattern = BreathingPreset.relaxing.pattern
        } else if track.duration >= 2 {
            pattern = BreathingPattern(inhale: 1, holdFull: 0, exhale: 1, holdEmpty: 0)
        } else {
            throw AudioToolError.invalid("Guided breathing needs audio that lasts at least 2 seconds")
        }
        cycles = max(1, min(5, Int(floor(track.duration / pattern.duration))))
        try validate()
    }

    public var totalDuration: TimeInterval { pattern.duration * Double(cycles) }

    public var steps: [BreathingStep] {
        guard (1...100).contains(cycles), (try? pattern.validate()) != nil else { return [] }
        var result: [BreathingStep] = []
        var cursor = audioStart
        var elapsed: TimeInterval = 0
        for cycle in 1...cycles {
            for phase in pattern.phases {
                if cursor + phase.duration > audio.end + 0.000001 {
                    cursor = audioStart
                }
                let end = min(audio.end, cursor + phase.duration)
                result.append(BreathingStep(id: result.count, cycle: cycle, kind: phase.kind,
                                            start: cursor, end: end, elapsedStart: elapsed))
                cursor = end
                elapsed += phase.duration
            }
        }
        return result
    }

    public var currentStep: BreathingStep? {
        let all = steps
        return all.indices.contains(stepIndex) ? all[stepIndex] : nil
    }

    public var elapsed: TimeInterval {
        if finished { return totalDuration }
        guard let step = currentStep else { return 0 }
        return step.elapsedStart + min(step.duration, max(0, position - step.start))
    }

    public var phaseProgress: Double {
        guard let step = currentStep, step.duration > 0 else { return 0 }
        if finished { return 1 }
        return min(1, max(0, (position - step.start) / step.duration))
    }

    public var breathSize: Double {
        guard let step = currentStep else { return 0 }
        switch step.kind {
        case .inhale: return phaseProgress
        case .holdFull: return 1
        case .exhale: return 1 - phaseProgress
        case .holdEmpty: return 0
        }
    }

    public func validate() throws {
        try audio.validate()
        try pattern.validate()
        guard (1...100).contains(cycles) else {
            throw AudioToolError.invalid("Choose between 1 and 100 breathing cycles")
        }
        guard AudioToolText.validTime(audioStart), audioStart >= audio.start, audioStart < audio.end else {
            throw AudioToolError.invalid("Choose an audio start inside the episode")
        }
        let longest = pattern.phases.map(\.duration).max() ?? 0
        guard audio.end - audioStart + 0.000001 >= longest else {
            throw AudioToolError.invalid("The audio after the start must be at least as long as the longest breathing phase")
        }
        guard intention.count <= 500, AudioToolText.clean(intention) == intention else {
            throw AudioToolError.invalid("The intention can contain up to 500 characters without surrounding whitespace")
        }
        let all = steps
        guard all.indices.contains(stepIndex) else {
            throw AudioToolError.invalid("The saved breathing phase no longer exists")
        }
        let step = all[stepIndex]
        guard position.isFinite, position >= step.start, position <= step.end else {
            throw AudioToolError.invalid("The saved position is outside the breathing phase")
        }
        if finished && (stepIndex != all.count - 1 || position != step.end) {
            throw AudioToolError.invalid("A finished breathing session must be at the end of its last phase")
        }
        guard history.count <= 100, Set(history.map(\.id)).count == history.count else {
            throw AudioToolError.invalid("Breathing history can contain up to 100 sessions with unique identifiers")
        }
        for record in history {
            guard (1...100).contains(record.cycles), record.duration.isFinite,
                  record.duration > 0, record.duration <= 12000,
                  record.date.timeIntervalSinceReferenceDate.isFinite,
                  record.reflection.count <= 1000 else {
                throw AudioToolError.invalid("A breathing history entry is invalid")
            }
            if let comfort = record.comfort, !(1...5).contains(comfort) {
                throw AudioToolError.invalid("Comfort must be between 1 and 5")
            }
        }
    }

    private mutating func change(_ body: (inout GuidedBreathingProject) throws -> Void) throws {
        var next = self
        try body(&next)
        try next.validate()
        self = next
    }

    public mutating func restart() {
        stepIndex = 0
        position = audioStart
        finished = false
    }

    public mutating func configure(pattern: BreathingPattern, cycles: Int, audioStart: TimeInterval,
                                   pauseBetweenCycles: Bool, intention: String) throws {
        try change { next in
            next.pattern = pattern
            next.cycles = cycles
            next.audioStart = audioStart
            next.pauseBetweenCycles = pauseBetweenCycles
            next.intention = AudioToolText.clean(intention)
            guard next.intention.count <= 500 else {
                throw AudioToolError.invalid("The intention can contain up to 500 characters")
            }
            next.restart()
        }
    }

    public mutating func fitCyclesToAudio() throws {
        try change { next in
            let count = Int(floor((next.audio.end - next.audioStart + 0.000001) / next.pattern.duration))
            guard count >= 1 else {
                throw AudioToolError.invalid("Not even one breathing cycle fits in the remaining audio")
            }
            next.cycles = min(100, count)
            next.restart()
        }
    }

    public mutating func replaceAudio(with track: AudioTrack, removeOutOfRange: Bool) throws {
        try change { next in
            next.audio = AudioToolSegment(track: track)
            try next.audio.validate()
            if next.audioStart >= track.duration ||
                track.duration - next.audioStart < (next.pattern.phases.map(\.duration).max() ?? 0) {
                guard removeOutOfRange else {
                    throw AudioToolError.invalid("The replacement audio is too short for the current start. Choose to reset the start or select longer audio")
                }
                next.audioStart = 0
            }
            next.restart()
        }
    }

    public mutating func review(_ id: UUID, comfort: Int?, reflection: String) throws {
        try change { next in
            guard let index = next.history.firstIndex(where: { $0.id == id }) else {
                throw AudioToolError.invalid("This breathing session no longer exists")
            }
            next.history[index].comfort = comfort
            next.history[index].reflection = AudioToolText.clean(reflection)
        }
    }

    public mutating func removeHistory(_ id: UUID) throws {
        try change { next in
            guard next.history.contains(where: { $0.id == id }) else {
                throw AudioToolError.invalid("This breathing session no longer exists")
            }
            next.history.removeAll { $0.id == id }
        }
    }

    private mutating func finish() {
        finished = true
        history.append(BreathingSessionRecord(cycles: cycles, duration: totalDuration))
        if history.count > 100 {
            history.removeFirst(history.count - 100)
        }
    }

    public mutating func preparePlayback() throws {
        if finished { restart() }
        let all = steps
        guard all.indices.contains(stepIndex) else {
            throw AudioToolError.invalid("The saved breathing phase no longer exists")
        }
        if position >= all[stepIndex].end - 0.001 {
            _ = try advancePlayback()
            if finished {
                throw AudioToolError.invalid("The breathing session is complete. Press Play to start another session")
            }
        }
    }

    public func blockedPlaybackState() -> GuidedBreathingProject? {
        guard !finished else { return nil }
        let all = steps
        guard let last = all.last, stepIndex == last.id, position >= last.end - 0.001 else { return nil }
        var next = self
        next.position = last.end
        next.finish()
        return next
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        guard let step = currentStep else {
            throw AudioToolError.invalid("The saved breathing phase no longer exists")
        }
        var segment = audio
        segment.start = step.start
        segment.end = step.end
        return AudioProjectCursor(segment: segment, position: position)
    }

    public mutating func recordPlayback(_ time: TimeInterval) {
        guard time.isFinite, !finished, let step = currentStep else { return }
        position = min(step.end, max(step.start, time))
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        guard !finished else { return .stop("Finished the breathing session") }
        let all = steps
        guard all.indices.contains(stepIndex) else {
            throw AudioToolError.invalid("The saved breathing phase no longer exists")
        }
        if stepIndex + 1 >= all.count {
            position = all[stepIndex].end
            finish()
            return .stop("Finished the breathing session")
        }
        let previous = all[stepIndex]
        stepIndex += 1
        let next = all[stepIndex]
        position = next.start
        if pauseBetweenCycles && previous.cycle != next.cycle {
            return .stop("Completed breathing cycle \(previous.cycle). Press Play for the next cycle")
        }
        return .continuePlaying
    }

    public mutating func move(toCycle cycle: Int) throws {
        try change { next in
            guard let step = next.steps.first(where: { $0.cycle == cycle }) else {
                throw AudioToolError.invalid("Choose an existing breathing cycle")
            }
            next.stepIndex = step.id
            next.position = step.start
            next.finished = false
        }
    }

    public mutating func seekPlayback(to time: TimeInterval) throws {
        guard time.isFinite, time >= audio.start, time < audio.end else {
            throw AudioToolError.invalid("Choose a position inside the episode")
        }
        let all = steps
        guard all.indices.contains(stepIndex) else {
            throw AudioToolError.invalid("The saved breathing phase no longer exists")
        }
        let current = all[stepIndex]
        if time >= current.start && time < current.end {
            position = time
            finished = false
            return
        }
        var candidates = all.filter { $0.cycle == current.cycle && time >= $0.start && time < $0.end }
        if candidates.isEmpty {
            candidates = all.filter { time >= $0.start && time < $0.end }
        }
        guard let match = candidates.min(by: { abs($0.id - current.id) < abs($1.id - current.id) }) else {
            throw AudioToolError.invalid("This time is not part of the breathing session")
        }
        stepIndex = match.id
        position = time
        finished = false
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
        return try encoder.encode(GuidedBreathingDocument(
            pattern: pattern, cycles: cycles, audioStart: audioStart,
            pauseBetweenCycles: pauseBetweenCycles, intention: intention, history: history
        ))
    }

    public mutating func importDocument(_ data: Data, mergingHistory: Bool) throws {
        let document: GuidedBreathingDocument
        do {
            document = try JSONDecoder().decode(GuidedBreathingDocument.self, from: data)
        } catch {
            throw AudioToolError.invalid("This file is not a valid guided breathing document")
        }
        guard document.format == "audio-player-guided-breathing", document.version == 1 else {
            throw AudioToolError.invalid("This guided breathing format or version is not supported")
        }
        try change { next in
            try next.configure(pattern: document.pattern, cycles: document.cycles,
                               audioStart: document.audioStart,
                               pauseBetweenCycles: document.pauseBetweenCycles,
                               intention: document.intention)
            if mergingHistory {
                let existing = Set(next.history.map(\.id))
                next.history.append(contentsOf: document.history.filter { !existing.contains($0.id) })
                next.history.sort { $0.date < $1.date }
                if next.history.count > 100 {
                    next.history.removeFirst(next.history.count - 100)
                }
            } else {
                next.history = document.history
            }
        }
    }

    public mutating func importText(_ data: Data) throws {
        guard let text = String(data: data, encoding: .utf8) else {
            throw AudioToolError.invalid("The text file must use UTF-8")
        }
        let lines = text.replacingOccurrences(of: "\u{FEFF}", with: "")
            .components(separatedBy: .newlines)
            .map { AudioToolText.clean($0) }
            .filter { !$0.isEmpty }
        guard lines.count == 1 else {
            throw AudioToolError.invalid("Use one line: inhale | hold | exhale | rest | cycles")
        }
        let fields = lines[0].components(separatedBy: "|").map { AudioToolText.clean($0) }
        guard fields.count == 5 else {
            throw AudioToolError.invalid("Use one line: inhale | hold | exhale | rest | cycles")
        }
        let values = try fields.prefix(4).map { try AudioToolText.parse($0) }
        guard let count = Int(fields[4]), (1...100).contains(count) else {
            throw AudioToolError.invalid("Choose between 1 and 100 breathing cycles")
        }
        try configure(
            pattern: BreathingPattern(inhale: values[0], holdFull: values[1], exhale: values[2], holdEmpty: values[3]),
            cycles: count, audioStart: audioStart, pauseBetweenCycles: pauseBetweenCycles, intention: intention
        )
    }

    public func textData() -> Data {
        Data("\(pattern.inhale) | \(pattern.holdFull) | \(pattern.exhale) | \(pattern.holdEmpty) | \(cycles)\n".utf8)
    }

    public func csvData() -> Data {
        let formatter = ISO8601DateFormatter()
        var lines = ["date,cycles,duration_seconds,comfort,reflection"]
        for record in history {
            lines.append([
                formatter.string(from: record.date),
                String(record.cycles),
                String(record.duration),
                record.comfort.map(String.init) ?? "",
                ListenerCSV.field(record.reflection)
            ].joined(separator: ","))
        }
        return Data((lines.joined(separator: "\n") + "\n").utf8)
    }
}
