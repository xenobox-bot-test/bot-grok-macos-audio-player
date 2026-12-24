import Foundation
import AudioPlayerCore

public enum ErrorHistoryResultFilter: String, CaseIterable, Identifiable, Equatable, Sendable {
    case all
    case waiting
    case skipped
    case retried
    case stopped

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all:
            return "All results"
        case .waiting:
            return "Waiting"
        case .skipped:
            return "Skipped"
        case .retried:
            return "Retried"
        case .stopped:
            return "Stopped"
        }
    }

    public func matches(_ result: RecoveryResult) -> Bool {
        switch (self, result) {
        case (.all, _):
            return true
        case (.waiting, .pending):
            return true
        case (.skipped, .skippedToNextTrack):
            return true
        case (.retried, .retriedSuccessfully):
            return true
        case (.stopped, .stoppedNoPlayableTrack), (.stopped, .stoppedAtFailureLimit), (.stopped, .stoppedByPolicy):
            return true
        default:
            return false
        }
    }
}
