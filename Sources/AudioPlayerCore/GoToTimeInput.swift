import Foundation

public enum GoToTimeParseResult: Equatable, Sendable {
    case time(TimeInterval)
    case empty
    case invalid
}

public enum GoToTimeInput {
    public static func parse(_ text: String) -> GoToTimeParseResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }
        let parts = trimmed.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
        switch parts.count {
        case 1:
            guard let seconds = secondsValue(parts[0]) else { return .invalid }
            return .time(seconds)
        case 2:
            guard let minutes = wholeNumber(parts[0]),
                  let seconds = secondsValue(parts[1]),
                  seconds < 60 else { return .invalid }
            return .time(TimeInterval(minutes) * 60 + seconds)
        case 3:
            guard let hours = wholeNumber(parts[0]),
                  let minutes = wholeNumber(parts[1]),
                  minutes < 60,
                  let seconds = secondsValue(parts[2]),
                  seconds < 60 else { return .invalid }
            return .time(TimeInterval(hours) * 3600 + TimeInterval(minutes) * 60 + seconds)
        default:
            return .invalid
        }
    }

    static func wholeNumber(_ text: String) -> Int? {
        guard !text.isEmpty, text.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return Int(text)
    }

    static func secondsValue(_ text: String) -> TimeInterval? {
        let pieces = text.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard pieces.count <= 2 else { return nil }
        if pieces.count == 2 {
            guard let whole = wholeNumber(pieces[0]),
                  !pieces[1].isEmpty,
                  pieces[1].allSatisfy({ $0.isASCII && $0.isNumber }),
                  let fraction = Double("0." + pieces[1]) else { return nil }
            return TimeInterval(whole) + fraction
        }
        guard let whole = wholeNumber(text) else { return nil }
        return TimeInterval(whole)
    }
}
