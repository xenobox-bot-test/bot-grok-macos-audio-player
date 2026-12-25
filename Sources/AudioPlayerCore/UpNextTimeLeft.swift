import Foundation

public struct UpNextTimeLeft: Equatable, Sendable {
    public let currentTrackRemaining: TimeInterval
    public let upcomingMediaSeconds: TimeInterval
    public let upcomingTrackCount: Int
    public let rate: Float
    public let currentTrackListeningSeconds: TimeInterval
    public let upcomingListeningSeconds: TimeInterval
    public let usesShowSpeeds: Bool

    public init(
        currentTrackDuration: TimeInterval,
        currentTrackPosition: TimeInterval,
        hasCurrentTrack: Bool,
        upcomingDurations: [TimeInterval],
        rate: Float,
        upcomingRates: [Float]? = nil
    ) {
        if hasCurrentTrack {
            let duration = Self.sanitized(currentTrackDuration)
            let position = min(Self.sanitized(currentTrackPosition), duration)
            currentTrackRemaining = duration - position
        } else {
            currentTrackRemaining = 0
        }
        let currentRate = PlaybackRate(rate).value
        self.rate = currentRate
        currentTrackListeningSeconds = currentTrackRemaining / Double(currentRate)
        let durations = upcomingDurations.map(Self.sanitized)
        upcomingMediaSeconds = durations.reduce(0, +)
        upcomingTrackCount = durations.count
        let rates: [Float]
        if let upcomingRates, upcomingRates.count == durations.count {
            rates = upcomingRates.map { PlaybackRate($0).value }
        } else {
            rates = Array(repeating: currentRate, count: durations.count)
        }
        upcomingListeningSeconds = zip(durations, rates).reduce(0) { $0 + $1.0 / Double($1.1) }
        let currentRates: [Float] = hasCurrentTrack && currentTrackRemaining > 0 ? [currentRate] : []
        let activeRates = currentRates + zip(durations, rates).filter { $0.0 > 0 }.map { $0.1 }
        usesShowSpeeds = Set(activeRates).count > 1
    }

    public var mediaSeconds: TimeInterval {
        currentTrackRemaining + upcomingMediaSeconds
    }

    public var listeningSeconds: TimeInterval {
        currentTrackListeningSeconds + upcomingListeningSeconds
    }

    public var adjustsForRate: Bool {
        usesShowSpeeds || abs(listeningSeconds - mediaSeconds) > 0.5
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

    public var speedSuffix: String {
        if usesShowSpeeds {
            return " at show speeds"
        }
        if rate != 1 {
            return " at " + Self.rateText(rate)
        }
        return ""
    }

    public var summarySuffix: String? {
        guard hasAnythingToPlay else { return nil }
        return Self.durationText(listeningSeconds) + " left" + speedSuffix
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
            let speed = usesShowSpeeds ? " at each show's speed" : " at " + Self.rateText(rate)
            parts.append("about " + Self.durationText(listeningSeconds) + " of listening" + speed)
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
