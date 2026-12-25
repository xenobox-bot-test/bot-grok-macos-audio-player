import Foundation

public enum SleepFadeOut {
    public static let defaultDuration: TimeInterval = 10

    public static func gain(remaining: TimeInterval, fadeDuration: TimeInterval = defaultDuration) -> Float {
        guard remaining.isFinite, fadeDuration.isFinite, fadeDuration > 0 else { return 1 }
        guard remaining < fadeDuration else { return 1 }
        guard remaining > 0 else { return 0 }
        return Float(remaining / fadeDuration)
    }

    public static func remainingTrackTime(currentTime: TimeInterval, duration: TimeInterval, rate: Float) -> TimeInterval {
        guard currentTime.isFinite, duration.isFinite, duration > 0 else { return .infinity }
        let speed = rate.isFinite && rate > 0 ? Double(rate) : 1
        return max(0, duration - currentTime) / speed
    }
}
