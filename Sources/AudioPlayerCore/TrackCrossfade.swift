import Foundation

public enum TrackCrossfadeLength: Int, Codable, CaseIterable, Equatable, Sendable {
    case twoSeconds = 2
    case fourSeconds = 4
    case sixSeconds = 6
    case eightSeconds = 8
    case twelveSeconds = 12

    public static let `default` = TrackCrossfadeLength.fourSeconds

    public var seconds: TimeInterval { TimeInterval(rawValue) }

    public var title: String { "\(rawValue) seconds" }

    public static func stored(_ rawValue: Int) -> TrackCrossfadeLength {
        TrackCrossfadeLength(rawValue: rawValue) ?? .default
    }
}

public struct TrackCrossfade: Equatable, Sendable {
    public private(set) var isEnabled = false
    public private(set) var length = TrackCrossfadeLength.default
    public private(set) var fadeInElapsed: TimeInterval?
    public private(set) var fadeInSeconds: TimeInterval = TrackCrossfadeLength.default.seconds

    public init() {}

    public var isFadingIn: Bool { isEnabled && fadeInElapsed != nil }

    public mutating func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        if !enabled {
            fadeInElapsed = nil
        }
    }

    public mutating func setLength(_ newLength: TrackCrossfadeLength) {
        length = newLength
    }

    public mutating func beginFadeIn(trackSeconds: TimeInterval) {
        guard isEnabled else { return }
        let requested = length.seconds
        let capped = trackSeconds.isFinite && trackSeconds > 0 ? min(requested, trackSeconds / 2) : requested
        guard capped > 0 else { return }
        fadeInSeconds = capped
        fadeInElapsed = 0
    }

    public mutating func cancelFadeIn() {
        fadeInElapsed = nil
    }

    public mutating func advanceFadeIn(by elapsed: TimeInterval, isPlaying: Bool) {
        guard let current = fadeInElapsed, isPlaying, elapsed.isFinite, elapsed > 0 else { return }
        let next = current + elapsed
        fadeInElapsed = next >= fadeInSeconds ? nil : next
    }

    public var fadeInGain: Float {
        guard isEnabled, let fadeInElapsed, fadeInSeconds > 0 else { return 1 }
        return Float(min(1, max(0, fadeInElapsed / fadeInSeconds)))
    }

    public func fadeOutSeconds(trackSeconds: TimeInterval) -> TimeInterval {
        let requested = length.seconds
        guard trackSeconds.isFinite, trackSeconds > 0 else { return requested }
        return min(requested, trackSeconds / 2)
    }

    public func fadeOutGain(remainingWallTime: TimeInterval, trackSeconds: TimeInterval, suppressed: Bool) -> Float {
        guard isEnabled, !suppressed, remainingWallTime.isFinite else { return 1 }
        let window = fadeOutSeconds(trackSeconds: trackSeconds)
        guard window > 0, remainingWallTime < window else { return 1 }
        guard remainingWallTime > 0 else { return 0 }
        return Float(remainingWallTime / window)
    }

    public func gain(remainingWallTime: TimeInterval, trackSeconds: TimeInterval, fadeOutSuppressed: Bool) -> Float {
        min(fadeInGain, fadeOutGain(remainingWallTime: remainingWallTime, trackSeconds: trackSeconds, suppressed: fadeOutSuppressed))
    }
}
