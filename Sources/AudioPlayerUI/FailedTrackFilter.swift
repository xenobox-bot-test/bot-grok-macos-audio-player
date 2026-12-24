import Foundation
import AudioPlayerCore

public enum FailedTrackFilter: String, CaseIterable, Identifiable, Equatable, Sendable {
    case all
    case damaged
    case unsupported
    case missing
    case other

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all:
            return "All failures"
        case .damaged:
            return "Damaged"
        case .unsupported:
            return "Unsupported"
        case .missing:
            return "Missing"
        case .other:
            return "Other"
        }
    }

    public func matches(_ kind: PlaybackErrorKind) -> Bool {
        switch (self, kind) {
        case (.all, _):
            return true
        case (.damaged, .corruptedFile):
            return true
        case (.unsupported, .unsupportedFormat):
            return true
        case (.missing, .missingFile):
            return true
        case (.other, .failedToStart), (.other, .unknown):
            return true
        default:
            return false
        }
    }
}
