import Foundation

public enum PlaybackErrorKind: Equatable, Hashable, Sendable {
    case corruptedFile
    case unsupportedFormat
    case missingFile
    case failedToStart
    case unknown(String)

    public init(_ failure: PlaybackFailure) {
        switch failure {
        case .corruptedFile:
            self = .corruptedFile
        case .unsupportedFormat:
            self = .unsupportedFormat
        case .fileNotFound:
            self = .missingFile
        case .unknown(let message):
            self = .unknown(message)
        }
    }

    public var displayName: String {
        switch self {
        case .corruptedFile:
            return "damaged or unreadable"
        case .unsupportedFormat:
            return "an unsupported format"
        case .missingFile:
            return "missing"
        case .failedToStart:
            return "unable to start playback"
        case .unknown(let message):
            return "unavailable (\(message))"
        }
    }
}

public enum RecoveryResult: Equatable, Hashable, Sendable {
    case pending
    case skippedToNextTrack
    case retriedSuccessfully
    case stoppedNoPlayableTrack
    case stoppedAtFailureLimit
    case stoppedByPolicy
}

extension RecoveryResult {
    public var displayName: String {
        switch self {
        case .pending:
            return "waiting for recovery"
        case .skippedToNextTrack:
            return "skipped to the next track"
        case .retriedSuccessfully:
            return "retried successfully"
        case .stoppedNoPlayableTrack:
            return "no playable track remains"
        case .stoppedAtFailureLimit:
            return "stopped after repeated failures"
        case .stoppedByPolicy:
            return "stopped on the failed track"
        }
    }
}

public struct PlaybackErrorRecord: Identifiable, Equatable, Hashable, Sendable {
    public let id: UUID
    public let trackID: UUID
    public let trackTitle: String
    public let kind: PlaybackErrorKind
    public private(set) var result: RecoveryResult

    public init(
        id: UUID = UUID(),
        trackID: UUID,
        trackTitle: String,
        kind: PlaybackErrorKind,
        result: RecoveryResult = .pending
    ) {
        self.id = id
        self.trackID = trackID
        self.trackTitle = trackTitle
        self.kind = kind
        self.result = result
    }

    public mutating func resolve(_ result: RecoveryResult) {
        self.result = result
    }
}

public struct ErrorRecoveryPolicy: Equatable, Sendable {
    public var automaticallySkipsToNextPlayableTrack: Bool
    public var consecutiveFailureLimit: Int

    public init(automaticallySkipsToNextPlayableTrack: Bool = true, consecutiveFailureLimit: Int = 5) {
        self.automaticallySkipsToNextPlayableTrack = automaticallySkipsToNextPlayableTrack
        self.consecutiveFailureLimit = max(1, consecutiveFailureLimit)
    }

    public static let automatic = ErrorRecoveryPolicy()

    public static let manual = ErrorRecoveryPolicy(automaticallySkipsToNextPlayableTrack: false)

    public func reachedLimit(consecutiveFailures: Int) -> Bool {
        consecutiveFailures >= consecutiveFailureLimit
    }
}

public enum RecoveryOutcome: Equatable, Sendable {
    case noError
    case playing
    case recovered(trackID: UUID, skippedTrackIDs: [UUID])
    case retrySucceeded(trackID: UUID)
    case stoppedNoPlayableTrack(skippedTrackIDs: [UUID])
    case stoppedAtFailureLimit(skippedTrackIDs: [UUID])
    case stoppedByPolicy(trackID: UUID)

    public var didRecover: Bool {
        switch self {
        case .playing, .recovered, .retrySucceeded:
            return true
        case .noError, .stoppedNoPlayableTrack, .stoppedAtFailureLimit, .stoppedByPolicy:
            return false
        }
    }
}
