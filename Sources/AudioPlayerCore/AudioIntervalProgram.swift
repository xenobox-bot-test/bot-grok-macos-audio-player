import Foundation

public enum AudioIntervalKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case warmup
    case work
    case rest
    case cooldown

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .warmup: return "Warm-up"
        case .work: return "Work"
        case .rest: return "Rest"
        case .cooldown: return "Cool-down"
        }
    }

    public var systemImage: String {
        switch self {
        case .warmup: return "figure.walk"
        case .work: return "bolt.fill"
        case .rest: return "pause.circle"
        case .cooldown: return "leaf"
        }
    }
}

public struct AudioIntervalPhase: Codable, Equatable, Sendable {
    public var enabled: Bool
    public var audio: AudioToolSegment
    public var duration: TimeInterval
    public var instruction: String

    public init(enabled: Bool, audio: AudioToolSegment, duration: TimeInterval, instruction: String) {
        self.enabled = enabled
        self.audio = audio
        self.duration = duration
        self.instruction = instruction
    }

    public var cycleCount: Int {
        guard audio.duration.isFinite, audio.duration > 0, duration.isFinite, duration > 0 else { return 0 }
        let count = ceil((duration - 0.000001) / audio.duration)
        guard count.isFinite, count <= 1_000_000 else { return 0 }
        return Int(count)
    }

    public func validate() throws {
        try audio.validate()
        guard duration.isFinite, duration >= 0.1, duration <= 3600 else {
            throw AudioToolError.invalid("Each interval must last between 0.1 seconds and one hour")
        }
        guard instruction.count <= 500 else {
            throw AudioToolError.invalid("Instructions can contain up to 500 characters")
        }
        let cycles = cycleCount
        guard cycles >= 1, cycles <= 200 else {
            throw AudioToolError.invalid("An interval can repeat its audio up to 200 times")
        }
        let remainder = duration - Double(cycles - 1) * audio.duration
        guard remainder >= 0.1 - 0.000001 else {
            throw AudioToolError.invalid("The last repetition would be shorter than 0.1 seconds. Change the interval duration")
        }
    }

    public func segment(cycle: Int) -> AudioToolSegment {
        var result = audio
        let remaining = duration - Double(cycle) * audio.duration
        result.end = min(audio.end, audio.start + max(0, remaining))
        return result
    }
}

public struct AudioIntervalStep: Equatable, Identifiable, Sendable {
    public var id: Int
    public var kind: AudioIntervalKind
    public var round: Int?
    public var phase: AudioIntervalPhase
}

public struct AudioIntervalRecord: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var date: Date
    public var plannedDuration: TimeInterval
    public var completedSteps: Int
    public var skippedSteps: Int
    public var effort: Int?

    public init(id: UUID = UUID(), date: Date = Date(), plannedDuration: TimeInterval,
                completedSteps: Int, skippedSteps: Int, effort: Int? = nil) {
        self.id = id
        self.date = date
        self.plannedDuration = plannedDuration
        self.completedSteps = completedSteps
        self.skippedSteps = skippedSteps
        self.effort = effort
    }
}

public struct AudioIntervalProgram: AudioProject {
    public static let kindName = "audio interval"
    public var id = UUID()
    public var name: String
    public var warmup: AudioIntervalPhase
    public var work: AudioIntervalPhase
    public var rest: AudioIntervalPhase
    public var cooldown: AudioIntervalPhase
    public var rounds: Int
    public var skipFinalRest = true
    public var pauseBetweenSteps = false
    public var stepIndex = 0
    public var cycleIndex = 0
    public var position: TimeInterval
    public var completedSteps = 0
    public var skippedSteps = 0
    public var finished = false
    public var history: [AudioIntervalRecord] = []

    public init(name: String, track: AudioTrack) throws {
        self.name = try AudioToolText.name(name)
        let audio = AudioToolSegment(track: track)
        try audio.validate()
        let length = min(audio.duration, 30)
        warmup = AudioIntervalPhase(enabled: false, audio: audio, duration: length, instruction: "Get ready")
        work = AudioIntervalPhase(enabled: true, audio: audio, duration: length, instruction: "Work")
        rest = AudioIntervalPhase(enabled: true, audio: audio, duration: min(length, 10), instruction: "Rest")
        cooldown = AudioIntervalPhase(enabled: false, audio: audio, duration: length, instruction: "Cool down")
        rounds = 4
        position = audio.start
        try validate()
    }

    public subscript(kind: AudioIntervalKind) -> AudioIntervalPhase {
        get {
            switch kind {
            case .warmup: return warmup
            case .work: return work
            case .rest: return rest
            case .cooldown: return cooldown
            }
        }
        set {
            switch kind {
            case .warmup: warmup = newValue
            case .work: work = newValue
            case .rest: rest = newValue
            case .cooldown: cooldown = newValue
            }
        }
    }

    public var steps: [AudioIntervalStep] {
        var result: [AudioIntervalStep] = []
        func append(_ kind: AudioIntervalKind, _ round: Int?) {
            let phase = self[kind]
            if phase.enabled {
                result.append(AudioIntervalStep(id: result.count, kind: kind, round: round, phase: phase))
            }
        }
        append(.warmup, nil)
        if (1...50).contains(rounds) {
            for round in 1...rounds {
                append(.work, round)
                if !(skipFinalRest && round == rounds) {
                    append(.rest, round)
                }
            }
        }
        append(.cooldown, nil)
        return result
    }

    public var currentStep: AudioIntervalStep? {
        let all = steps
        return all.indices.contains(stepIndex) ? all[stepIndex] : nil
    }

    public var totalDuration: TimeInterval {
        steps.reduce(0) { $0 + $1.phase.duration }
    }

    public var elapsedDuration: TimeInterval {
        let all = steps
        if finished { return all.reduce(0) { $0 + $1.phase.duration } }
        guard all.indices.contains(stepIndex) else { return 0 }
        let previous = all.prefix(stepIndex).reduce(0) { $0 + $1.phase.duration }
        let phase = all[stepIndex].phase
        let current = Double(cycleIndex) * phase.audio.duration + max(0, position - phase.audio.start)
        return previous + min(phase.duration, current)
    }

    public var remainingDuration: TimeInterval {
        max(0, totalDuration - elapsedDuration)
    }

    public func validate() throws {
        guard (1...50).contains(rounds) else {
            throw AudioToolError.invalid("Choose between 1 and 50 rounds")
        }
        guard work.enabled else {
            throw AudioToolError.invalid("The work interval cannot be disabled")
        }
        for kind in AudioIntervalKind.allCases {
            try self[kind].validate()
        }
        let all = steps
        guard all.indices.contains(stepIndex) else {
            throw AudioToolError.invalid("The saved interval no longer exists")
        }
        let phase = all[stepIndex].phase
        guard cycleIndex >= 0, cycleIndex < phase.cycleCount else {
            throw AudioToolError.invalid("The saved audio repetition is invalid")
        }
        let segment = phase.segment(cycle: cycleIndex)
        guard position.isFinite, position >= segment.start, position <= segment.end + 0.000001 else {
            throw AudioToolError.invalid("The saved position is outside the current interval")
        }
        guard completedSteps >= 0, skippedSteps >= 0,
              completedSteps <= all.count,
              skippedSteps <= all.count - completedSteps else {
            throw AudioToolError.invalid("The saved interval progress is invalid")
        }
        guard history.count <= 100, Set(history.map(\.id)).count == history.count else {
            throw AudioToolError.invalid("The interval history is invalid")
        }
        for record in history {
            guard record.date.timeIntervalSinceReferenceDate.isFinite,
                  record.plannedDuration.isFinite, record.plannedDuration > 0,
                  record.completedSteps >= 0, record.skippedSteps >= 0 else {
                throw AudioToolError.invalid("The interval history contains an invalid session")
            }
            if let effort = record.effort, !(1...10).contains(effort) {
                throw AudioToolError.invalid("Rate effort from 1 to 10")
            }
        }
    }

    public mutating func resetProgress() {
        stepIndex = 0
        cycleIndex = 0
        position = steps.first?.phase.audio.start ?? work.audio.start
        completedSteps = 0
        skippedSteps = 0
        finished = false
    }

    public mutating func configure(_ kind: AudioIntervalKind, phase: AudioIntervalPhase) throws {
        var value = phase
        value.instruction = AudioToolText.clean(value.instruction)
        if kind == .work && !value.enabled {
            throw AudioToolError.invalid("The work interval cannot be disabled")
        }
        try value.validate()
        self[kind] = value
        resetProgress()
    }

    public mutating func setRounds(_ value: Int, skipFinalRest: Bool) throws {
        guard (1...50).contains(value) else {
            throw AudioToolError.invalid("Choose between 1 and 50 rounds")
        }
        rounds = value
        self.skipFinalRest = skipFinalRest
        resetProgress()
    }

    public mutating func scaleDurations(to target: TimeInterval) throws {
        guard target.isFinite, target >= 1, target <= 180_000 else {
            throw AudioToolError.invalid("Enter a total duration of at least one second")
        }
        let current = totalDuration
        guard current > 0 else { throw AudioToolError.invalid("The program has no intervals") }
        let factor = target / current
        var next = self
        for kind in AudioIntervalKind.allCases where next[kind].enabled {
            let scaled = next[kind].duration * factor
            next[kind].duration = scaled
            try next[kind].validate()
        }
        next.resetProgress()
        try next.validate()
        self = next
    }

    public mutating func replaceAudio(trackID: UUID, with track: AudioTrack) throws {
        let replacement = AudioToolSegment(track: track)
        try replacement.validate()
        var changed = false
        var next = self
        for kind in AudioIntervalKind.allCases where next[kind].audio.trackID == trackID {
            next[kind].audio = replacement
            try next[kind].validate()
            changed = true
        }
        guard changed else {
            throw AudioToolError.invalid("This program does not use the selected audio")
        }
        next.resetProgress()
        self = next
    }

    public mutating func jump(to index: Int) throws {
        let all = steps
        guard all.indices.contains(index) else {
            throw AudioToolError.invalid("Choose an existing interval")
        }
        stepIndex = index
        cycleIndex = 0
        position = all[index].phase.audio.start
        completedSteps = 0
        skippedSteps = index
        finished = false
    }

    public mutating func skipCurrent() throws {
        guard !finished else {
            throw AudioToolError.invalid("This interval program has already finished")
        }
        skippedSteps += 1
        _ = try moveToNextStep(skipped: true)
    }

    public mutating func rate(_ recordID: UUID, effort: Int) throws {
        guard (1...10).contains(effort) else {
            throw AudioToolError.invalid("Rate effort from 1 to 10")
        }
        guard let index = history.firstIndex(where: { $0.id == recordID }) else {
            throw AudioToolError.invalid("This session no longer exists")
        }
        history[index].effort = effort
    }

    public mutating func removeHistory(_ recordID: UUID) throws {
        guard history.contains(where: { $0.id == recordID }) else {
            throw AudioToolError.invalid("This session no longer exists")
        }
        history.removeAll { $0.id == recordID }
    }

    public func summaryData() -> Data {
        var lines = [name, "Total duration: \(AudioToolText.format(totalDuration))", ""]
        var offset = 0.0
        for step in steps {
            let round = step.round.map { " \( $0 )/\(rounds)" } ?? ""
            var line = "\(AudioToolText.format(offset)) \(step.kind.title)\(round), \(AudioToolText.format(step.phase.duration)), \(step.phase.audio.sourceTitle)"
            if !step.phase.instruction.isEmpty { line += ", \(step.phase.instruction)" }
            lines.append(line)
            offset += step.phase.duration
        }
        lines.append("")
        lines.append("Finished sessions: \(history.count)")
        return Data(lines.joined(separator: "\n").utf8)
    }

    public mutating func preparePlayback() throws {
        try validate()
        if finished { resetProgress() }
        let cursor = try playbackCursor()
        if position >= cursor.segment.end - 0.000001 {
            position = cursor.segment.start
        }
    }

    public func playbackCursor() throws -> AudioProjectCursor {
        guard let step = currentStep else {
            throw AudioToolError.invalid("Choose an interval to play")
        }
        return AudioProjectCursor(segment: step.phase.segment(cycle: cycleIndex), position: position)
    }

    public mutating func recordPlayback(_ position: TimeInterval) {
        guard position.isFinite, let step = currentStep else { return }
        let segment = step.phase.segment(cycle: cycleIndex)
        self.position = min(segment.end, max(segment.start, position))
    }

    public mutating func seekPlayback(to position: TimeInterval) throws {
        let cursor = try playbackCursor()
        guard !finished else {
            throw AudioToolError.invalid("Restart the program before seeking")
        }
        guard position.isFinite, position >= cursor.segment.start, position < cursor.segment.end else {
            throw AudioToolError.invalid("Choose a position inside the current interval")
        }
        self.position = position
    }

    public mutating func advancePlayback() throws -> AudioProjectAdvance {
        guard let step = currentStep else {
            throw AudioToolError.invalid("The current interval no longer exists")
        }
        if cycleIndex + 1 < step.phase.cycleCount {
            cycleIndex += 1
            position = step.phase.audio.start
            return .continuePlaying
        }
        completedSteps += 1
        return try moveToNextStep(skipped: false)
    }

    private mutating func moveToNextStep(skipped: Bool) throws -> AudioProjectAdvance {
        let all = steps
        if stepIndex + 1 < all.count {
            stepIndex += 1
            cycleIndex = 0
            position = all[stepIndex].phase.audio.start
            if pauseBetweenSteps && !skipped {
                return .stop("Next interval: \(all[stepIndex].kind.title). Play when you are ready")
            }
            return .continuePlaying
        }
        finished = true
        position = try playbackCursor().segment.end
        history.append(AudioIntervalRecord(
            plannedDuration: totalDuration,
            completedSteps: completedSteps,
            skippedSteps: skippedSteps
        ))
        if history.count > 100 {
            history.removeFirst(history.count - 100)
        }
        return .stop("Finished the interval program")
    }
}
