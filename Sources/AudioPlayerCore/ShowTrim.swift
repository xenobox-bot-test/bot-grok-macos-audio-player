import Foundation

public struct ShowTrim: Codable, Equatable, Sendable, Identifiable {
    public var showKey: String
    public var showName: String
    public var introSeconds: TimeInterval
    public var outroSeconds: TimeInterval

    public var id: String { showKey }

    public init(showKey: String, showName: String, introSeconds: TimeInterval, outroSeconds: TimeInterval) {
        self.showKey = showKey
        self.showName = showName
        self.introSeconds = ShowTrim.sanitized(introSeconds)
        self.outroSeconds = ShowTrim.sanitized(outroSeconds)
    }

    public var isEmpty: Bool {
        introSeconds <= 0 && outroSeconds <= 0
    }

    public static func sanitized(_ seconds: TimeInterval) -> TimeInterval {
        guard seconds.isFinite, seconds > 0 else { return 0 }
        return seconds
    }

    private enum CodingKeys: String, CodingKey {
        case showKey
        case showName
        case introSeconds
        case outroSeconds
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        showKey = try container.decodeIfPresent(String.self, forKey: .showKey) ?? ""
        showName = try container.decodeIfPresent(String.self, forKey: .showName) ?? ""
        introSeconds = ShowTrim.sanitized((try? container.decodeIfPresent(TimeInterval.self, forKey: .introSeconds)) ?? 0)
        outroSeconds = ShowTrim.sanitized((try? container.decodeIfPresent(TimeInterval.self, forKey: .outroSeconds)) ?? 0)
    }
}

public enum ShowTrimLog {
    public static let presets: [TimeInterval] = [5, 10, 15, 30, 45, 60, 90, 120]

    public static func normalized(_ entries: [ShowTrim]) -> [ShowTrim] {
        var latest: [String: ShowTrim] = [:]
        var order: [String] = []
        for entry in entries {
            let key = entry.showKey.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = entry.showName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, !name.isEmpty, !entry.isEmpty else { continue }
            if latest[key] == nil {
                order.append(key)
            }
            latest[key] = ShowTrim(showKey: key, showName: name, introSeconds: entry.introSeconds, outroSeconds: entry.outroSeconds)
        }
        return order.compactMap { latest[$0] }.filter { !$0.isEmpty }
    }

    public static func entry(forShowKey key: String, in entries: [ShowTrim]) -> ShowTrim? {
        entries.last { $0.showKey == key && !$0.isEmpty }
    }

    public static func settingIntro(_ seconds: TimeInterval, showKey: String, showName: String, in entries: [ShowTrim]) -> [ShowTrim] {
        let existing = entry(forShowKey: showKey, in: entries)
        return replacing(
            ShowTrim(showKey: showKey, showName: showName, introSeconds: seconds, outroSeconds: existing?.outroSeconds ?? 0),
            in: entries
        )
    }

    public static func settingOutro(_ seconds: TimeInterval, showKey: String, showName: String, in entries: [ShowTrim]) -> [ShowTrim] {
        let existing = entry(forShowKey: showKey, in: entries)
        return replacing(
            ShowTrim(showKey: showKey, showName: showName, introSeconds: existing?.introSeconds ?? 0, outroSeconds: seconds),
            in: entries
        )
    }

    public static func removing(showKey: String, in entries: [ShowTrim]) -> [ShowTrim] {
        normalized(entries).filter { $0.showKey != showKey }
    }

    private static func replacing(_ entry: ShowTrim, in entries: [ShowTrim]) -> [ShowTrim] {
        var updated = normalized(entries)
        let index = updated.firstIndex { $0.showKey == entry.showKey }
        if entry.isEmpty {
            if let index { updated.remove(at: index) }
            return updated
        }
        if let index {
            updated[index] = entry
        } else {
            updated.append(entry)
        }
        return updated
    }
}

public enum ShowTrimTiming {
    public static let startTolerance: TimeInterval = 0.05

    public static func introTarget(introSeconds: TimeInterval, outroSeconds: TimeInterval, duration: TimeInterval) -> TimeInterval? {
        let intro = ShowTrim.sanitized(introSeconds)
        guard intro > 0, duration.isFinite, duration > 0 else { return nil }
        guard intro < outroStart(outroSeconds: outroSeconds, introSeconds: intro, duration: duration) ?? duration else { return nil }
        guard intro < duration else { return nil }
        return intro
    }

    public static func outroStart(outroSeconds: TimeInterval, introSeconds: TimeInterval, duration: TimeInterval) -> TimeInterval? {
        let outro = ShowTrim.sanitized(outroSeconds)
        guard outro > 0, duration.isFinite, duration > outro else { return nil }
        let start = duration - outro
        guard start > ShowTrim.sanitized(introSeconds) else { return nil }
        return start
    }

    public static func startsAtBeginning(_ time: TimeInterval) -> Bool {
        time.isFinite && time <= startTolerance
    }

    public static func reachedOutro(currentTime: TimeInterval, outroSeconds: TimeInterval, introSeconds: TimeInterval, duration: TimeInterval) -> Bool {
        guard let start = outroStart(outroSeconds: outroSeconds, introSeconds: introSeconds, duration: duration) else { return false }
        return currentTime >= start
    }
}
