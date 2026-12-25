import Foundation

public enum PlaybackVolume {
    public static let minimum: Float = 0
    public static let maximum: Float = 1
    public static let `default`: Float = 1
    public static let step: Float = 0.05

    public static func clamped(_ value: Float) -> Float {
        guard value.isFinite else { return `default` }
        return min(max(value, minimum), maximum)
    }

    public static func percentLabel(_ value: Float) -> String {
        "\(Int((clamped(value) * 100).rounded()))%"
    }

    public static func symbolName(volume: Float, isMuted: Bool) -> String {
        let level = clamped(volume)
        if isMuted || level == 0 { return "speaker.slash.fill" }
        if level < 0.34 { return "speaker.wave.1.fill" }
        if level < 0.67 { return "speaker.wave.2.fill" }
        return "speaker.wave.3.fill"
    }
}
