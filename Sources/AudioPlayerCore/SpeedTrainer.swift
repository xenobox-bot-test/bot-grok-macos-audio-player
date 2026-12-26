import Foundation

public struct SpeedTrainerMilestone: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var reachedRate: Float
    public var reachedAt: Date
    public var totalTrainedSeconds: TimeInterval

    public init(
        id: UUID = UUID(),
        reachedRate: Float,
        reachedAt: Date = Date(),
        totalTrainedSeconds: TimeInterval = 0
    ) {
        self.id = id
        self.reachedRate = PlaybackRate(reachedRate).value
        self.reachedAt = reachedAt
        self.totalTrainedSeconds = totalTrainedSeconds.isFinite ? max(0, totalTrainedSeconds) : 0
    }
}

public struct SpeedTrainerState: Codable, Equatable, Sendable {
    public static let standard = SpeedTrainerState()
    public static let minimumStepIncrement: Float = 0.05
    public static let maximumStepIncrement: Float = 0.5
    public static let minimumStepIntervalMinutes = 1
    public static let maximumStepIntervalMinutes = 120
    public static let maximumMilestones = 40

    public var isEnabled: Bool
    public var startRate: Float
    public var targetRate: Float
    public var stepIncrement: Float
    public var stepIntervalMinutes: Int
    public var currentRate: Float
    public var accumulatedSecondsInStep: TimeInterval
    public var totalTrainedSeconds: TimeInterval
    public var pausesOnManualRateChange: Bool
    public var milestones: [SpeedTrainerMilestone]

    public init(
        isEnabled: Bool = false,
        startRate: Float = 1.0,
        targetRate: Float = 1.5,
        stepIncrement: Float = 0.05,
        stepIntervalMinutes: Int = 10,
        currentRate: Float? = nil,
        accumulatedSecondsInStep: TimeInterval = 0,
        totalTrainedSeconds: TimeInterval = 0,
        pausesOnManualRateChange: Bool = true,
        milestones: [SpeedTrainerMilestone] = []
    ) {
        let clampedStart = Self.roundedRate(min(max(startRate.isFinite ? startRate : 1.0, PlaybackRate.minimum), PlaybackRate.maximum - 0.05))
        let rawTarget = targetRate.isFinite ? targetRate : 1.5
        let clampedTarget = Self.roundedRate(min(max(rawTarget, clampedStart + 0.05), PlaybackRate.maximum))
        let rawStep = stepIncrement.isFinite ? stepIncrement : 0.05
        let clampedStep = Self.roundedRate(min(max(rawStep, Self.minimumStepIncrement), Self.maximumStepIncrement))
        let clampedInterval = min(max(stepIntervalMinutes, Self.minimumStepIntervalMinutes), Self.maximumStepIntervalMinutes)
        let rawCurrent = (currentRate ?? clampedStart)
        let clampedCurrent = Self.roundedRate(min(max(rawCurrent.isFinite ? rawCurrent : clampedStart, clampedStart), clampedTarget))
        let intervalSeconds = TimeInterval(clampedInterval * 60)

        self.isEnabled = isEnabled
        self.startRate = clampedStart
        self.targetRate = clampedTarget
        self.stepIncrement = clampedStep
        self.stepIntervalMinutes = clampedInterval
        self.currentRate = clampedCurrent
        if accumulatedSecondsInStep.isFinite, accumulatedSecondsInStep > 0 {
            self.accumulatedSecondsInStep = min(accumulatedSecondsInStep, max(0, intervalSeconds - 0.001))
        } else {
            self.accumulatedSecondsInStep = 0
        }
        self.totalTrainedSeconds = totalTrainedSeconds.isFinite ? max(0, totalTrainedSeconds) : 0
        self.pausesOnManualRateChange = pausesOnManualRateChange
        self.milestones = Array(milestones.suffix(Self.maximumMilestones))
    }

    public static func roundedRate(_ value: Float) -> Float {
        (value * 100).rounded() / 100
    }

    public var stepIntervalSeconds: TimeInterval {
        TimeInterval(stepIntervalMinutes * 60)
    }

    public var isComplete: Bool {
        currentRate >= targetRate - 0.001
    }

    public var progressFraction: Double {
        let span = Double(targetRate - startRate)
        guard span > 0.001 else { return 1 }
        if isComplete { return 1 }
        let completedRate = Double(currentRate - startRate)
        let partialStep = min(1, accumulatedSecondsInStep / max(1, stepIntervalSeconds)) * Double(min(stepIncrement, targetRate - currentRate))
        return min(1, max(0, (completedRate + partialStep) / span))
    }

    public var secondsUntilNextStep: TimeInterval {
        guard !isComplete else { return 0 }
        return max(0, stepIntervalSeconds - accumulatedSecondsInStep)
    }

    private enum CodingKeys: String, CodingKey {
        case isEnabled
        case startRate
        case targetRate
        case stepIncrement
        case stepIntervalMinutes
        case currentRate
        case accumulatedSecondsInStep
        case totalTrainedSeconds
        case pausesOnManualRateChange
        case milestones
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let isEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .isEnabled)) ?? false
        let startRate = (try? container.decodeIfPresent(Float.self, forKey: .startRate)) ?? 1.0
        let targetRate = (try? container.decodeIfPresent(Float.self, forKey: .targetRate)) ?? 1.5
        let stepIncrement = (try? container.decodeIfPresent(Float.self, forKey: .stepIncrement)) ?? 0.05
        let stepIntervalMinutes = (try? container.decodeIfPresent(Int.self, forKey: .stepIntervalMinutes)) ?? 10
        let currentRate = try? container.decodeIfPresent(Float.self, forKey: .currentRate)
        let accumulated = (try? container.decodeIfPresent(TimeInterval.self, forKey: .accumulatedSecondsInStep)) ?? 0
        let total = (try? container.decodeIfPresent(TimeInterval.self, forKey: .totalTrainedSeconds)) ?? 0
        let pausesOnManual = (try? container.decodeIfPresent(Bool.self, forKey: .pausesOnManualRateChange)) ?? true
        let milestones = (try? container.decodeIfPresent([SpeedTrainerMilestone].self, forKey: .milestones)) ?? []
        self.init(
            isEnabled: isEnabled,
            startRate: startRate,
            targetRate: targetRate,
            stepIncrement: stepIncrement,
            stepIntervalMinutes: stepIntervalMinutes,
            currentRate: currentRate,
            accumulatedSecondsInStep: accumulated,
            totalTrainedSeconds: total,
            pausesOnManualRateChange: pausesOnManual,
            milestones: milestones
        )
    }
}

public enum SpeedTrainerValidationError: Error, Equatable, Sendable {
    case invalidStartRate
    case invalidTargetRate
    case targetNotAboveStart
    case invalidStepIncrement
    case invalidStepInterval

    public var message: String {
        switch self {
        case .invalidStartRate:
            return "Start speed must be between 0.5× and 1.95×"
        case .invalidTargetRate:
            return "Target speed must be between 0.55× and 2.0×"
        case .targetNotAboveStart:
            return "Target speed must be faster than start speed"
        case .invalidStepIncrement:
            return "Step increment must be between 0.05× and 0.5×"
        case .invalidStepInterval:
            return "Step interval must be between 1 and 120 minutes"
        }
    }
}

public struct SpeedTrainerTickResult: Equatable, Sendable {
    public var state: SpeedTrainerState
    public var appliedRate: Float?
    public var reachedTarget: Bool

    public init(state: SpeedTrainerState, appliedRate: Float? = nil, reachedTarget: Bool = false) {
        self.state = state
        self.appliedRate = appliedRate
        self.reachedTarget = reachedTarget
    }
}

public struct SpeedTrainerStoreLoadResult: Equatable, Sendable {
    public var state: SpeedTrainerState
    public var recoveryWarning: String?

    public init(state: SpeedTrainerState, recoveryWarning: String? = nil) {
        self.state = state
        self.recoveryWarning = recoveryWarning
    }
}

public enum SpeedTrainerEngine {
    public static func validate(
        startRate: Float,
        targetRate: Float,
        stepIncrement: Float,
        stepIntervalMinutes: Int
    ) -> SpeedTrainerValidationError? {
        guard startRate.isFinite, startRate >= PlaybackRate.minimum, startRate <= PlaybackRate.maximum - 0.05 else {
            return .invalidStartRate
        }
        guard targetRate.isFinite, targetRate >= PlaybackRate.minimum + 0.05, targetRate <= PlaybackRate.maximum else {
            return .invalidTargetRate
        }
        guard targetRate > startRate + 0.001 else {
            return .targetNotAboveStart
        }
        guard stepIncrement.isFinite,
              stepIncrement >= SpeedTrainerState.minimumStepIncrement - 0.0001,
              stepIncrement <= SpeedTrainerState.maximumStepIncrement + 0.0001 else {
            return .invalidStepIncrement
        }
        guard stepIntervalMinutes >= SpeedTrainerState.minimumStepIntervalMinutes,
              stepIntervalMinutes <= SpeedTrainerState.maximumStepIntervalMinutes else {
            return .invalidStepInterval
        }
        return nil
    }

    public static func advance(
        state: SpeedTrainerState,
        elapsed: TimeInterval,
        now: Date = Date()
    ) -> SpeedTrainerTickResult {
        guard state.isEnabled, !state.isComplete, elapsed.isFinite, elapsed > 0 else {
            return SpeedTrainerTickResult(state: state)
        }
        var updated = state
        let interval = updated.stepIntervalSeconds
        updated.accumulatedSecondsInStep += elapsed
        updated.totalTrainedSeconds += elapsed

        var appliedRate: Float?
        var reachedTarget = false

        while updated.accumulatedSecondsInStep >= interval, !updated.isComplete {
            updated.accumulatedSecondsInStep -= interval
            let nextRate = SpeedTrainerState.roundedRate(min(updated.targetRate, updated.currentRate + updated.stepIncrement))
            updated.currentRate = nextRate
            appliedRate = nextRate
            let milestone = SpeedTrainerMilestone(
                reachedRate: nextRate,
                reachedAt: now,
                totalTrainedSeconds: updated.totalTrainedSeconds
            )
            updated.milestones.append(milestone)
            if updated.milestones.count > SpeedTrainerState.maximumMilestones {
                updated.milestones.removeFirst(updated.milestones.count - SpeedTrainerState.maximumMilestones)
            }
            if updated.isComplete {
                updated.accumulatedSecondsInStep = 0
                reachedTarget = true
                break
            }
        }

        return SpeedTrainerTickResult(state: updated, appliedRate: appliedRate, reachedTarget: reachedTarget)
    }

    public static func resetProgress(state: SpeedTrainerState) -> SpeedTrainerState {
        var updated = state
        updated.currentRate = updated.startRate
        updated.accumulatedSecondsInStep = 0
        updated.totalTrainedSeconds = 0
        updated.milestones = []
        return updated
    }

    public static func formatRate(_ value: Float) -> String {
        String(format: "%.2f×", SpeedTrainerState.roundedRate(value))
    }

    public static func formatDuration(_ seconds: TimeInterval) -> String {
        let clamped = max(0, Int(seconds.rounded()))
        let minutes = clamped / 60
        let secs = clamped % 60
        return String(format: "%d:%02d", minutes, secs)
    }
}

public protocol SpeedTrainerStore: AnyObject {
    func loadSpeedTrainerStateWithRecovery() -> SpeedTrainerStoreLoadResult
    func saveSpeedTrainerState(_ state: SpeedTrainerState)
}

public final class InMemorySpeedTrainerStore: SpeedTrainerStore {
    private var state: SpeedTrainerState
    public var simulatedRecoveryWarning: String?
    public private(set) var saveCount = 0

    public init(state: SpeedTrainerState = .standard, simulatedRecoveryWarning: String? = nil) {
        self.state = state
        self.simulatedRecoveryWarning = simulatedRecoveryWarning
    }

    public func loadSpeedTrainerStateWithRecovery() -> SpeedTrainerStoreLoadResult {
        SpeedTrainerStoreLoadResult(state: state, recoveryWarning: simulatedRecoveryWarning)
    }

    public func saveSpeedTrainerState(_ state: SpeedTrainerState) {
        self.state = state
        saveCount += 1
    }
}

public final class FileSpeedTrainerStore: SpeedTrainerStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadSpeedTrainerStateWithRecovery() -> SpeedTrainerStoreLoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return SpeedTrainerStoreLoadResult(state: .standard)
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            return SpeedTrainerStoreLoadResult(
                state: .standard,
                recoveryWarning: "Could not read speed trainer progress. Using default settings."
            )
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode(SpeedTrainerState.self, from: data) {
            return SpeedTrainerStoreLoadResult(state: decoded)
        }
        let backup = CorruptStoreBackup.preserveCorruptedFile(at: fileURL)
        try? FileManager.default.removeItem(at: fileURL)
        let warning: String
        if let backup {
            warning = "Speed trainer file was corrupted and backed up to \(backup.lastPathComponent)."
        } else {
            warning = "Speed trainer file was corrupted and reset."
        }
        return SpeedTrainerStoreLoadResult(state: .standard, recoveryWarning: warning)
    }

    public func saveSpeedTrainerState(_ state: SpeedTrainerState) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(state) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
