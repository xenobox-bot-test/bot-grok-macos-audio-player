import Foundation

public enum SkipInterval {
    public static let presets: [Int] = [5, 10, 15, 30, 45, 60]
    public static let defaultSeconds = 15

    public static func normalized(_ seconds: Int?) -> Int {
        guard let seconds, presets.contains(seconds) else { return defaultSeconds }
        return seconds
    }

    public static func label(for seconds: Int) -> String {
        "\(normalized(seconds))s"
    }

    public static func symbolName(backward: Bool, seconds: Int) -> String {
        let value = normalized(seconds)
        let base = backward ? "gobackward" : "goforward"
        return value == 5 ? base : "\(base).\(value)"
    }
}
