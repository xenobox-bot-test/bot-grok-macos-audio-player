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
        rate: Float,
        playbackEnd: TimeInterval? = nil
    ) -> TimeInterval {
        guard duration.isFinite, duration > 0 else { return 0 }
        switch mode {
        case .duration:
            return duration
        case .remaining:
            return remaining(currentTime: currentTime, duration: duration, playbackEnd: playbackEnd)
        case .remainingAtCurrentSpeed:
            let speed = rate.isFinite && rate > 0 ? Double(rate) : 1
            return remaining(currentTime: currentTime, duration: duration, playbackEnd: playbackEnd) / speed
        }
    }

    public static func showsMinusSign(mode: TrackTimeDisplayMode, duration: TimeInterval) -> Bool {
        mode != .duration && duration.isFinite && duration > 0
    }

    public static func position(forScrubProgress progress: Double?, currentTime: TimeInterval, duration: TimeInterval) -> TimeInterval {
        guard let progress, progress.isFinite, duration.isFinite, duration > 0 else { return currentTime }
        return min(max(progress, 0), 1) * duration
    }

    public static func playbackEnd(
        duration: TimeInterval,
        introSeconds: TimeInterval,
        outroSeconds: TimeInterval,
        keepsPlayingThroughOutro: Bool
    ) -> TimeInterval {
        guard duration.isFinite, duration > 0 else { return 0 }
        guard !keepsPlayingThroughOutro else { return duration }
        return ShowTrimTiming.outroStart(outroSeconds: outroSeconds, introSeconds: introSeconds, duration: duration) ?? duration
    }

    private static func remaining(currentTime: TimeInterval, duration: TimeInterval, playbackEnd: TimeInterval?) -> TimeInterval {
        let position = currentTime.isFinite ? min(max(currentTime, 0), duration) : 0
        var end = duration
        if let playbackEnd, playbackEnd.isFinite, playbackEnd > position, playbackEnd < duration {
            end = playbackEnd
        }
        return max(0, end - position)
    }
}
