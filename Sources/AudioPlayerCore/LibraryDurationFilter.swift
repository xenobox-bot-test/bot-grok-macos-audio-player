import Foundation

public enum LibraryDurationFilter: String, Codable, CaseIterable, Identifiable, Sendable {
    case anyLength
    case under15Minutes
    case from15To45Minutes
    case over45Minutes

    public static let shortLimit: TimeInterval = 15 * 60
    public static let longLimit: TimeInterval = 45 * 60

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .anyLength: return "Any Length"
        case .under15Minutes: return "Under 15 min"
        case .from15To45Minutes: return "15-45 min"
        case .over45Minutes: return "45 min or Longer"
        }
    }

    public var isActive: Bool {
        self != .anyLength
    }

    public func includes(duration: TimeInterval) -> Bool {
        let seconds = duration.isFinite ? max(0, duration) : 0
        switch self {
        case .anyLength:
            return true
        case .under15Minutes:
            return seconds < Self.shortLimit
        case .from15To45Minutes:
            return seconds >= Self.shortLimit && seconds < Self.longLimit
        case .over45Minutes:
            return seconds >= Self.longLimit
        }
    }

    public func filtered(_ tracks: [AudioTrack]) -> [AudioTrack] {
        guard isActive else { return tracks }
        return tracks.filter { includes(duration: $0.duration) }
    }

    public static func stored(_ rawValue: String?) -> LibraryDurationFilter {
        guard let rawValue, let filter = LibraryDurationFilter(rawValue: rawValue) else { return .anyLength }
        return filter
    }
}
