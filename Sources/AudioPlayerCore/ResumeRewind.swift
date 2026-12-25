import Foundation

public enum ResumeRewind {
    public static let presets: [Int] = [0, 5, 10, 15, 30]
    public static let off = 0

    public static func normalized(_ seconds: Int?) -> Int {
        guard let seconds, presets.contains(seconds) else { return off }
        return seconds
    }

    public static func label(for seconds: Int) -> String {
        let value = normalized(seconds)
        return value == off ? "Off" : "\(value)s"
    }

    public static func rewoundTime(
        from position: TimeInterval,
        seconds: Int,
        introSeconds: TimeInterval,
        outroSeconds: TimeInterval,
        duration: TimeInterval
    ) -> TimeInterval {
        let rewind = TimeInterval(normalized(seconds))
        guard rewind > 0, position.isFinite, position > 0 else { return position }
        var floor: TimeInterval = 0
        if let intro = ShowTrimTiming.introTarget(introSeconds: introSeconds, outroSeconds: outroSeconds, duration: duration), position >= intro {
            floor = intro
        }
        return max(floor, position - rewind)
    }
}
