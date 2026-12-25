import Foundation

public struct ShowSkipInterval: Codable, Equatable, Sendable, Identifiable {
    public var showKey: String
    public var showName: String
    public var backwardSeconds: Int
    public var forwardSeconds: Int

    public var id: String { showKey }

    public init(showKey: String, showName: String, backwardSeconds: Int, forwardSeconds: Int) {
        self.showKey = showKey
        self.showName = showName
        self.backwardSeconds = SkipInterval.normalized(backwardSeconds)
        self.forwardSeconds = SkipInterval.normalized(forwardSeconds)
    }

    private enum CodingKeys: String, CodingKey {
        case showKey
        case showName
        case backwardSeconds
        case forwardSeconds
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        showKey = try container.decodeIfPresent(String.self, forKey: .showKey) ?? ""
        showName = try container.decodeIfPresent(String.self, forKey: .showName) ?? ""
        backwardSeconds = SkipInterval.normalized((try? container.decodeIfPresent(Int.self, forKey: .backwardSeconds)) ?? nil)
        forwardSeconds = SkipInterval.normalized((try? container.decodeIfPresent(Int.self, forKey: .forwardSeconds)) ?? nil)
    }
}

public enum ShowSkipIntervalLog {
    public static func normalized(_ entries: [ShowSkipInterval]) -> [ShowSkipInterval] {
        var latest: [String: ShowSkipInterval] = [:]
        var order: [String] = []
        for entry in entries {
            let key = entry.showKey.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = entry.showName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, !name.isEmpty else { continue }
            if latest[key] == nil {
                order.append(key)
            }
            latest[key] = ShowSkipInterval(showKey: key, showName: name, backwardSeconds: entry.backwardSeconds, forwardSeconds: entry.forwardSeconds)
        }
        return order.compactMap { latest[$0] }
    }

    public static func entry(forShowKey key: String, in entries: [ShowSkipInterval]) -> ShowSkipInterval? {
        entries.last { $0.showKey == key }
    }

    public static func setting(backwardSeconds: Int, forwardSeconds: Int, showKey: String, showName: String, in entries: [ShowSkipInterval]) -> [ShowSkipInterval] {
        var updated = normalized(entries)
        updated.removeAll { $0.showKey == showKey }
        updated.append(ShowSkipInterval(showKey: showKey, showName: showName, backwardSeconds: backwardSeconds, forwardSeconds: forwardSeconds))
        return normalized(updated)
    }

    public static func removing(showKey: String, in entries: [ShowSkipInterval]) -> [ShowSkipInterval] {
        normalized(entries).filter { $0.showKey != showKey }
    }
}
