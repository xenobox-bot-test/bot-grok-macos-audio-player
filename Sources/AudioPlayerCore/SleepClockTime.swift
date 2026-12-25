import Foundation

public struct SleepClockTime: Equatable, Hashable, Sendable {
    public let hour: Int
    public let minute: Int

    public init(hour: Int, minute: Int) {
        self.hour = hour
        self.minute = minute
    }

    public var label: String {
        String(format: "%02d:%02d", hour, minute)
    }
}

public enum SleepClockTimeInputResult: Equatable, Sendable {
    case valid(SleepClockTime)
    case invalid(String)
}

public enum SleepClockTimeInput {
    public static let emptyMessage = "Enter a time"
    public static let invalidMessage = "Enter a time like 23:30 or 11:30 PM"

    public static func parse(_ text: String) -> SleepClockTimeInputResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .invalid(emptyMessage) }
        var body = trimmed.uppercased()
        var meridiem: String?
        if body.hasSuffix("AM") || body.hasSuffix("PM") {
            meridiem = String(body.suffix(2))
            body = String(body.dropLast(2)).trimmingCharacters(in: .whitespaces)
        }
        let parts = body.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2,
              parts[0].allSatisfy(\.isNumber),
              parts[1].allSatisfy(\.isNumber),
              (1...2).contains(parts[0].count),
              parts[1].count == 2,
              let hour = Int(parts[0]),
              let minute = Int(parts[1]),
              (0...59).contains(minute)
        else { return .invalid(invalidMessage) }
        if let meridiem {
            guard (1...12).contains(hour) else { return .invalid(invalidMessage) }
            let normalizedHour: Int
            if meridiem == "AM" {
                normalizedHour = hour == 12 ? 0 : hour
            } else {
                normalizedHour = hour == 12 ? 12 : hour + 12
            }
            return .valid(SleepClockTime(hour: normalizedHour, minute: minute))
        }
        guard (0...23).contains(hour) else { return .invalid(invalidMessage) }
        return .valid(SleepClockTime(hour: hour, minute: minute))
    }

    public static func nextOccurrence(of time: SleepClockTime, after now: Date, calendar: Calendar = .current) -> Date? {
        var components = calendar.dateComponents([.year, .month, .day], from: now)
        components.hour = time.hour
        components.minute = time.minute
        components.second = 0
        guard let today = calendar.date(from: components) else { return nil }
        if today > now { return today }
        return calendar.date(byAdding: .day, value: 1, to: today)
    }

    public static func secondsUntilNextOccurrence(of time: SleepClockTime, after now: Date, calendar: Calendar = .current) -> TimeInterval? {
        guard let target = nextOccurrence(of: time, after: now, calendar: calendar) else { return nil }
        let seconds = target.timeIntervalSince(now)
        guard seconds.isFinite, seconds > 0 else { return nil }
        return seconds
    }

    public static func stopsTomorrow(_ time: SleepClockTime, after now: Date, calendar: Calendar = .current) -> Bool {
        guard let target = nextOccurrence(of: time, after: now, calendar: calendar) else { return false }
        return !calendar.isDate(target, inSameDayAs: now)
    }
}
