import Foundation

public enum FocusListeningPhase: String, Codable, Equatable, Hashable, Sendable {
    case idle
    case focusing
    case onBreak
}

public struct FocusListeningRecord: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var startedAt: Date
    public var endedAt: Date
    public var plannedFocusSeconds: TimeInterval
    public var focusedSeconds: TimeInterval
    public var completedRounds: Int
    public var plannedRounds: Int
    public var trackTitles: [String]
    public var endedEarly: Bool

    public init(
        id: UUID = UUID(),
        startedAt: Date,
        endedAt: Date,
        plannedFocusSeconds: TimeInterval,
        focusedSeconds: TimeInterval,
        completedRounds: Int,
        plannedRounds: Int,
        trackTitles: [String] = [],
        endedEarly: Bool = false
    ) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = max(endedAt, startedAt)
        self.plannedFocusSeconds = plannedFocusSeconds.isFinite ? max(0, plannedFocusSeconds) : 0
        self.focusedSeconds = focusedSeconds.isFinite ? max(0, focusedSeconds) : 0
        self.completedRounds = max(0, completedRounds)
        self.plannedRounds = max(1, plannedRounds)
        var seen: Set<String> = []
        self.trackTitles = trackTitles.filter { !$0.isEmpty && seen.insert($0).inserted }
        self.endedEarly = endedEarly
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case startedAt
        case endedAt
        case plannedFocusSeconds
        case focusedSeconds
        case completedRounds
        case plannedRounds
        case trackTitles
        case endedEarly
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let id = (try? container.decodeIfPresent(UUID.self, forKey: .id)) ?? UUID()
        let startedAt = try container.decode(Date.self, forKey: .startedAt)
        let endedAt = (try? container.decodeIfPresent(Date.self, forKey: .endedAt)) ?? startedAt
        let planned = (try? container.decodeIfPresent(TimeInterval.self, forKey: .plannedFocusSeconds)) ?? 0
        let focused = (try? container.decodeIfPresent(TimeInterval.self, forKey: .focusedSeconds)) ?? 0
        let completed = (try? container.decodeIfPresent(Int.self, forKey: .completedRounds)) ?? 0
        let rounds = (try? container.decodeIfPresent(Int.self, forKey: .plannedRounds)) ?? 1
        let titles = (try? container.decodeIfPresent([String].self, forKey: .trackTitles)) ?? []
        let early = (try? container.decodeIfPresent(Bool.self, forKey: .endedEarly)) ?? false
        self.init(
            id: id,
            startedAt: startedAt,
            endedAt: endedAt,
            plannedFocusSeconds: planned,
            focusedSeconds: focused,
            completedRounds: completed,
            plannedRounds: rounds,
            trackTitles: titles,
            endedEarly: early
        )
    }
}

public struct FocusListeningState: Codable, Equatable, Sendable {
    public static let standard = FocusListeningState()
    public static let minimumFocusMinutes = 5
    public static let maximumFocusMinutes = 180
    public static let minimumBreakMinutes = 1
    public static let maximumBreakMinutes = 60
    public static let maximumRounds = 8
    public static let maximumHistory = 60
    public static let maximumTrackedTitles = 30
    public static let focusMinuteChoices = [10, 15, 20, 25, 30, 45, 60, 90]
    public static let breakMinuteChoices = [3, 5, 10, 15]

    public var focusMinutes: Int
    public var breakMinutes: Int
    public var rounds: Int
    public var pausesPlaybackOnBreak: Bool
    public var resumesPlaybackAfterBreak: Bool
    public var phase: FocusListeningPhase
    public var currentRound: Int
    public var completedRounds: Int
    public var phaseElapsedSeconds: TimeInterval
    public var totalFocusedSeconds: TimeInterval
    public var sessionStartedAt: Date?
    public var sessionTrackTitles: [String]
    public var pausedByBreak: Bool
    public var history: [FocusListeningRecord]

    public init(
        focusMinutes: Int = 25,
        breakMinutes: Int = 5,
        rounds: Int = 4,
        pausesPlaybackOnBreak: Bool = true,
        resumesPlaybackAfterBreak: Bool = true,
        phase: FocusListeningPhase = .idle,
        currentRound: Int = 0,
        completedRounds: Int = 0,
        phaseElapsedSeconds: TimeInterval = 0,
        totalFocusedSeconds: TimeInterval = 0,
        sessionStartedAt: Date? = nil,
        sessionTrackTitles: [String] = [],
        pausedByBreak: Bool = false,
        history: [FocusListeningRecord] = []
    ) {
        self.focusMinutes = min(max(focusMinutes, Self.minimumFocusMinutes), Self.maximumFocusMinutes)
        self.breakMinutes = min(max(breakMinutes, Self.minimumBreakMinutes), Self.maximumBreakMinutes)
        self.rounds = min(max(rounds, 1), Self.maximumRounds)
        self.pausesPlaybackOnBreak = pausesPlaybackOnBreak
        self.resumesPlaybackAfterBreak = resumesPlaybackAfterBreak
        self.phase = phase
        if phase == .idle {
            self.currentRound = 0
            self.completedRounds = 0
            self.phaseElapsedSeconds = 0
            self.totalFocusedSeconds = 0
            self.sessionStartedAt = nil
            self.sessionTrackTitles = []
            self.pausedByBreak = false
        } else {
            self.currentRound = min(max(currentRound, 1), self.rounds)
            self.completedRounds = min(max(completedRounds, 0), self.rounds)
            let elapsed = phaseElapsedSeconds.isFinite ? max(0, phaseElapsedSeconds) : 0
            let phaseDuration = phase == .onBreak ? TimeInterval(self.breakMinutes * 60) : TimeInterval(self.focusMinutes * 60)
            self.phaseElapsedSeconds = min(elapsed, phaseDuration)
            self.totalFocusedSeconds = totalFocusedSeconds.isFinite ? max(0, totalFocusedSeconds) : 0
            self.sessionStartedAt = sessionStartedAt
            var seen: Set<String> = []
            self.sessionTrackTitles = Array(sessionTrackTitles.filter { !$0.isEmpty && seen.insert($0).inserted }.prefix(Self.maximumTrackedTitles))
            self.pausedByBreak = phase == .onBreak ? pausedByBreak : false
        }
        self.history = Array(history.suffix(Self.maximumHistory))
    }

    public var focusSeconds: TimeInterval {
        TimeInterval(focusMinutes * 60)
    }

    public var breakSeconds: TimeInterval {
        TimeInterval(breakMinutes * 60)
    }

    public var phaseDurationSeconds: TimeInterval {
        phase == .onBreak ? breakSeconds : focusSeconds
    }

    public var phaseRemainingSeconds: TimeInterval {
        guard phase != .idle else { return focusSeconds }
        return max(0, phaseDurationSeconds - phaseElapsedSeconds)
    }

    public var phaseProgressFraction: Double {
        guard phase != .idle, phaseDurationSeconds > 0 else { return 0 }
        return min(1, max(0, phaseElapsedSeconds / phaseDurationSeconds))
    }

    public var isActive: Bool {
        phase != .idle
    }

    private enum CodingKeys: String, CodingKey {
        case focusMinutes
        case breakMinutes
        case rounds
        case pausesPlaybackOnBreak
        case resumesPlaybackAfterBreak
        case phase
        case currentRound
        case completedRounds
        case phaseElapsedSeconds
        case totalFocusedSeconds
        case sessionStartedAt
        case sessionTrackTitles
        case pausedByBreak
        case history
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let focus = (try? container.decodeIfPresent(Int.self, forKey: .focusMinutes)) ?? 25
        let rest = (try? container.decodeIfPresent(Int.self, forKey: .breakMinutes)) ?? 5
        let rounds = (try? container.decodeIfPresent(Int.self, forKey: .rounds)) ?? 4
        let pauses = (try? container.decodeIfPresent(Bool.self, forKey: .pausesPlaybackOnBreak)) ?? true
        let resumes = (try? container.decodeIfPresent(Bool.self, forKey: .resumesPlaybackAfterBreak)) ?? true
        let phase = (try? container.decodeIfPresent(FocusListeningPhase.self, forKey: .phase)) ?? .idle
        let currentRound = (try? container.decodeIfPresent(Int.self, forKey: .currentRound)) ?? 0
        let completed = (try? container.decodeIfPresent(Int.self, forKey: .completedRounds)) ?? 0
        let elapsed = (try? container.decodeIfPresent(TimeInterval.self, forKey: .phaseElapsedSeconds)) ?? 0
        let total = (try? container.decodeIfPresent(TimeInterval.self, forKey: .totalFocusedSeconds)) ?? 0
        let started = try? container.decodeIfPresent(Date.self, forKey: .sessionStartedAt)
        let titles = (try? container.decodeIfPresent([String].self, forKey: .sessionTrackTitles)) ?? []
        let paused = (try? container.decodeIfPresent(Bool.self, forKey: .pausedByBreak)) ?? false
        let history = (try? container.decodeIfPresent([FocusListeningRecord].self, forKey: .history)) ?? []
        self.init(
            focusMinutes: focus,
            breakMinutes: rest,
            rounds: rounds,
            pausesPlaybackOnBreak: pauses,
            resumesPlaybackAfterBreak: resumes,
            phase: phase,
            currentRound: currentRound,
            completedRounds: completed,
            phaseElapsedSeconds: elapsed,
            totalFocusedSeconds: total,
            sessionStartedAt: started,
            sessionTrackTitles: titles,
            pausedByBreak: paused,
            history: history
        )
    }
}

public enum FocusListeningValidationError: Error, Equatable, Sendable {
    case invalidFocusMinutes
    case invalidBreakMinutes
    case invalidRounds
    case sessionAlreadyActive
    case noActiveSession
    case nothingPlaying

    public var message: String {
        switch self {
        case .invalidFocusMinutes:
            return "Focus length must be between 5 and 180 minutes"
        case .invalidBreakMinutes:
            return "Break length must be between 1 and 60 minutes"
        case .invalidRounds:
            return "Rounds must be between 1 and 8"
        case .sessionAlreadyActive:
            return "A focus session is already running"
        case .noActiveSession:
            return "No focus session is running"
        case .nothingPlaying:
            return "Start playing an episode before beginning a focus session"
        }
    }
}

public enum FocusListeningEvent: Equatable, Sendable {
    case none
    case breakStarted(round: Int)
    case roundStarted(round: Int)
    case sessionCompleted
}

public struct FocusListeningTickResult: Equatable, Sendable {
    public var state: FocusListeningState
    public var event: FocusListeningEvent

    public init(state: FocusListeningState, event: FocusListeningEvent = .none) {
        self.state = state
        self.event = event
    }
}

public enum FocusListeningEngine {
    public static func validate(focusMinutes: Int, breakMinutes: Int, rounds: Int) -> FocusListeningValidationError? {
        guard focusMinutes >= FocusListeningState.minimumFocusMinutes, focusMinutes <= FocusListeningState.maximumFocusMinutes else {
            return .invalidFocusMinutes
        }
        guard breakMinutes >= FocusListeningState.minimumBreakMinutes, breakMinutes <= FocusListeningState.maximumBreakMinutes else {
            return .invalidBreakMinutes
        }
        guard rounds >= 1, rounds <= FocusListeningState.maximumRounds else {
            return .invalidRounds
        }
        return nil
    }

    public static func starting(_ state: FocusListeningState, at date: Date, trackTitle: String?) -> FocusListeningState {
        var updated = state
        updated.phase = .focusing
        updated.currentRound = 1
        updated.completedRounds = 0
        updated.phaseElapsedSeconds = 0
        updated.totalFocusedSeconds = 0
        updated.sessionStartedAt = date
        updated.sessionTrackTitles = []
        updated.pausedByBreak = false
        if let trackTitle, !trackTitle.isEmpty {
            updated.sessionTrackTitles = [trackTitle]
        }
        return updated
    }

    public static func notingTrack(_ title: String, in state: FocusListeningState) -> FocusListeningState {
        guard state.isActive, !title.isEmpty, !state.sessionTrackTitles.contains(title) else { return state }
        guard state.sessionTrackTitles.count < FocusListeningState.maximumTrackedTitles else { return state }
        var updated = state
        updated.sessionTrackTitles.append(title)
        return updated
    }

    public static func advance(
        _ state: FocusListeningState,
        listenedSeconds: TimeInterval,
        breakSeconds elapsedBreak: TimeInterval
    ) -> FocusListeningTickResult {
        var updated = state
        switch state.phase {
        case .idle:
            return FocusListeningTickResult(state: state)
        case .focusing:
            guard listenedSeconds.isFinite, listenedSeconds > 0 else { return FocusListeningTickResult(state: state) }
            let step = min(listenedSeconds, updated.phaseRemainingSeconds)
            updated.phaseElapsedSeconds += step
            updated.totalFocusedSeconds += step
            guard updated.phaseRemainingSeconds <= 0.0001 else {
                return FocusListeningTickResult(state: updated)
            }
            updated.completedRounds += 1
            if updated.completedRounds >= updated.rounds {
                return FocusListeningTickResult(state: updated, event: .sessionCompleted)
            }
            updated.phase = .onBreak
            updated.phaseElapsedSeconds = 0
            return FocusListeningTickResult(state: updated, event: .breakStarted(round: updated.completedRounds))
        case .onBreak:
            guard elapsedBreak.isFinite, elapsedBreak > 0 else { return FocusListeningTickResult(state: state) }
            updated.phaseElapsedSeconds = min(updated.phaseDurationSeconds, updated.phaseElapsedSeconds + elapsedBreak)
            guard updated.phaseRemainingSeconds <= 0.0001 else {
                return FocusListeningTickResult(state: updated)
            }
            updated.phase = .focusing
            updated.currentRound = min(updated.rounds, updated.completedRounds + 1)
            updated.phaseElapsedSeconds = 0
            return FocusListeningTickResult(state: updated, event: .roundStarted(round: updated.currentRound))
        }
    }

    public static func skippingBreak(_ state: FocusListeningState) -> FocusListeningTickResult {
        guard state.phase == .onBreak else { return FocusListeningTickResult(state: state) }
        var updated = state
        updated.phase = .focusing
        updated.currentRound = min(updated.rounds, updated.completedRounds + 1)
        updated.phaseElapsedSeconds = 0
        return FocusListeningTickResult(state: updated, event: .roundStarted(round: updated.currentRound))
    }

    public static func finishing(_ state: FocusListeningState, at date: Date, endedEarly: Bool) -> FocusListeningState {
        guard state.isActive else { return state }
        var updated = state
        let record = FocusListeningRecord(
            startedAt: state.sessionStartedAt ?? date,
            endedAt: date,
            plannedFocusSeconds: state.focusSeconds * Double(state.rounds),
            focusedSeconds: state.totalFocusedSeconds,
            completedRounds: state.completedRounds,
            plannedRounds: state.rounds,
            trackTitles: state.sessionTrackTitles,
            endedEarly: endedEarly
        )
        updated.history.append(record)
        updated.phase = .idle
        return FocusListeningState(
            focusMinutes: updated.focusMinutes,
            breakMinutes: updated.breakMinutes,
            rounds: updated.rounds,
            pausesPlaybackOnBreak: updated.pausesPlaybackOnBreak,
            resumesPlaybackAfterBreak: updated.resumesPlaybackAfterBreak,
            phase: .idle,
            history: updated.history
        )
    }

    public static func formatClock(_ seconds: TimeInterval) -> String {
        let clamped = max(0, Int(seconds.isFinite ? seconds.rounded(.up) : 0))
        let hours = clamped / 3600
        let minutes = (clamped % 3600) / 60
        let secs = clamped % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    public static func formatMinutes(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int((seconds.isFinite ? seconds : 0) / 60))
        if minutes >= 60 {
            let hours = minutes / 60
            let rest = minutes % 60
            return rest > 0 ? "\(hours) hr \(rest) min" : "\(hours) hr"
        }
        return "\(minutes) min"
    }

    public static func recordSummary(_ record: FocusListeningRecord) -> String {
        let rounds = "\(record.completedRounds)/\(record.plannedRounds) rounds"
        let outcome = record.endedEarly ? "ended early" : "completed"
        let episodes = record.trackTitles.isEmpty ? "" : ", \(record.trackTitles.count) episode\(record.trackTitles.count == 1 ? "" : "s")"
        return "\(formatMinutes(record.focusedSeconds)) focused, \(rounds), \(outcome)\(episodes)"
    }

    public static func totalFocusedSeconds(in history: [FocusListeningRecord]) -> TimeInterval {
        history.reduce(0) { $0 + $1.focusedSeconds }
    }
}

public struct FocusListeningLoadResult: Equatable, Sendable {
    public var state: FocusListeningState
    public var recoveryWarning: String?

    public init(state: FocusListeningState, recoveryWarning: String? = nil) {
        self.state = state
        self.recoveryWarning = recoveryWarning
    }
}

public protocol FocusListeningStore: AnyObject {
    func loadFocusListeningStateWithRecovery() -> FocusListeningLoadResult
    func saveFocusListeningState(_ state: FocusListeningState)
}

public final class InMemoryFocusListeningStore: FocusListeningStore {
    private var state: FocusListeningState
    public var simulatedRecoveryWarning: String?
    public private(set) var saveCount = 0

    public init(state: FocusListeningState = .standard, simulatedRecoveryWarning: String? = nil) {
        self.state = state
        self.simulatedRecoveryWarning = simulatedRecoveryWarning
    }

    public func loadFocusListeningStateWithRecovery() -> FocusListeningLoadResult {
        FocusListeningLoadResult(state: state, recoveryWarning: simulatedRecoveryWarning)
    }

    public func saveFocusListeningState(_ state: FocusListeningState) {
        self.state = state
        saveCount += 1
    }
}

public final class FileFocusListeningStore: FocusListeningStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadFocusListeningStateWithRecovery() -> FocusListeningLoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return FocusListeningLoadResult(state: .standard)
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            return FocusListeningLoadResult(
                state: .standard,
                recoveryWarning: "Could not read focus sessions. Using default settings."
            )
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode(FocusListeningState.self, from: data) {
            return FocusListeningLoadResult(state: decoded)
        }
        let backup = CorruptStoreBackup.preserveCorruptedFile(at: fileURL)
        try? FileManager.default.removeItem(at: fileURL)
        let warning: String
        if let backup {
            warning = "Focus session file was corrupted and backed up to \(backup.lastPathComponent)."
        } else {
            warning = "Focus session file was corrupted and reset."
        }
        return FocusListeningLoadResult(state: .standard, recoveryWarning: warning)
    }

    public func saveFocusListeningState(_ state: FocusListeningState) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(state) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
