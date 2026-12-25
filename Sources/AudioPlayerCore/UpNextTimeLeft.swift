import Foundation

public struct UpNextTimeLeft: Equatable, Sendable {
    public let currentTrackRemaining: TimeInterval
    public let upcomingMediaSeconds: TimeInterval
    public let upcomingTrackCount: Int
    public let rate: Float

    public init(
        currentTrackDuration: TimeInterval,
        currentTrackPosition: TimeInterval,
        hasCurrentTrack: Bool,
        upcomingDurations: [TimeInterval],
        rate: Float
    ) {
        if hasCurrentTrack {
            let duration = Self.sanitized(currentTrackDuration)
            let position = min(Self.sanitized(currentTrackPosition), duration)
            currentTrackRemaining = duration - position
        } else {
            currentTrackRemaining = 0
        }
        upcomingMediaSeconds = upcomingDurations.reduce(0) { $0 + Self.sanitized($1) }
        upcomingTrackCount = upcomingDurations.count
        self.rate = PlaybackRate(rate).value
    }

    public var mediaSeconds: TimeInterval {
        currentTrackRemaining + upcomingMediaSeconds
    }

    public var listeningSeconds: TimeInterval {
        mediaSeconds / Double(rate)
    }

    public var adjustsForRate: Bool {
        rate != 1
    }

    public var hasAnythingToPlay: Bool {
        mediaSeconds > 0
    }

    public static func sanitized(_ seconds: TimeInterval) -> TimeInterval {
        seconds.isFinite ? max(0, seconds) : 0
    }

    public static func durationText(_ seconds: TimeInterval) -> String {
        let total = Int(sanitized(seconds).rounded(.up))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let rest = total % 60
        if hours > 0 {
            return minutes > 0 ? "\(hours) hr \(minutes) min" : "\(hours) hr"
        }
        if minutes > 0 {
            return rest > 0 ? "\(minutes) min \(rest) sec" : "\(minutes) min"
        }
        return "\(rest) sec"
    }

    public var summarySuffix: String? {
        guard hasAnythingToPlay else { return nil }
        var text = Self.durationText(listeningSeconds) + " left"
        if adjustsForRate {
            text += " at " + Self.rateText(rate)
        }
        return text
    }

    public var detailText: String? {
        guard hasAnythingToPlay else { return nil }
        var parts: [String] = []
        if currentTrackRemaining > 0 {
            parts.append(Self.durationText(currentTrackRemaining) + " left in the current track")
        }
        if upcomingTrackCount > 0 {
            let noun = upcomingTrackCount == 1 ? "track" : "tracks"
            parts.append(Self.durationText(upcomingMediaSeconds) + " in \(upcomingTrackCount) upcoming \(noun)")
        }
        if adjustsForRate {
            parts.append("about " + Self.durationText(listeningSeconds) + " of listening at " + Self.rateText(rate))
        }
        return parts.joined(separator: ", ")
    }

    public static func rateText(_ rate: Float) -> String {
        if rate == rate.rounded() {
            return String(format: "%.1fx", rate)
        }
        return String(format: "%gx", rate)
    }
}
