import Foundation

public enum TrackTimeDisplayMode: String, Codable, CaseIterable, Equatable, Sendable {
    case duration
    case remaining
    case remainingAtCurrentSpeed

    public static let `default` = TrackTimeDisplayMode.duration

    public static func stored(_ rawValue: String) -> TrackTimeDisplayMode {
        TrackTimeDisplayMode(rawValue: rawValue) ?? .default
    }

    public var next: TrackTimeDisplayMode {
        switch self {
        case .duration: return .remaining
        case .remaining: return .remainingAtCurrentSpeed
        case .remainingAtCurrentSpeed: return .duration
        }
    }

    public var title: String {
        switch self {
        case .duration: return "Track Length"
        case .remaining: return "Time Remaining"
        case .remainingAtCurrentSpeed: return "Time Remaining at Current Speed"
        }
    }
}

public enum TrackTimeDisplay {
    public static func displayedTime(
        mode: TrackTimeDisplayMode,
        currentTime: TimeInterval,
        duration: TimeInterval,
        rate: Float
    ) -> TimeInterval {
        guard duration.isFinite, duration > 0 else { return 0 }
        switch mode {
        case .duration:
            return duration
        case .remaining:
            return remaining(currentTime: currentTime, duration: duration)
        case .remainingAtCurrentSpeed:
            let speed = rate.isFinite && rate > 0 ? Double(rate) : 1
            return remaining(currentTime: currentTime, duration: duration) / speed
        }
    }

    public static func showsMinusSign(mode: TrackTimeDisplayMode, duration: TimeInterval) -> Bool {
        mode != .duration && duration.isFinite && duration > 0
    }

    public static func position(forScrubProgress progress: Double?, currentTime: TimeInterval, duration: TimeInterval) -> TimeInterval {
        guard let progress, progress.isFinite, duration.isFinite, duration > 0 else { return currentTime }
        return min(max(progress, 0), 1) * duration
    }

    private static func remaining(currentTime: TimeInterval, duration: TimeInterval) -> TimeInterval {
        let position = currentTime.isFinite ? min(max(currentTime, 0), duration) : 0
        return max(0, duration - position)
    }
}
