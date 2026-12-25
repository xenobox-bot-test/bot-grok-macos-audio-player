import Foundation

public struct ShowSilenceSkipping: Codable, Equatable, Sendable, Identifiable {
    public var showKey: String
    public var showName: String
    public var isEnabled: Bool
    public var thresholdDBFS: Double

    public var id: String { showKey }

    public init(showKey: String, showName: String, isEnabled: Bool, thresholdDBFS: Double) {
        self.showKey = showKey
        self.showName = showName
        self.isEnabled = isEnabled
        self.thresholdDBFS = Self.sanitizedThreshold(thresholdDBFS)
    }

    public static func sanitizedThreshold(_ value: Double) -> Double {
        guard value.isFinite else { return -40 }
        return min(value, 0)
    }

    private enum CodingKeys: String, CodingKey {
        case showKey
        case showName
        case isEnabled
        case thresholdDBFS
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        showKey = try container.decodeIfPresent(String.self, forKey: .showKey) ?? ""
        showName = try container.decodeIfPresent(String.self, forKey: .showName) ?? ""
        isEnabled = ((try? container.decodeIfPresent(Bool.self, forKey: .isEnabled)) ?? nil) ?? false
        let raw = (try? container.decodeIfPresent(Double.self, forKey: .thresholdDBFS)) ?? nil
        thresholdDBFS = Self.sanitizedThreshold(raw ?? -40)
    }
}

public enum ShowSilenceSkippingLog {
    public static func normalized(_ entries: [ShowSilenceSkipping]) -> [ShowSilenceSkipping] {
        var latest: [String: ShowSilenceSkipping] = [:]
        var order: [String] = []
        for entry in entries {
            let key = entry.showKey.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = entry.showName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, !name.isEmpty else { continue }
            if latest[key] == nil {
                order.append(key)
            }
            latest[key] = ShowSilenceSkipping(showKey: key, showName: name, isEnabled: entry.isEnabled, thresholdDBFS: entry.thresholdDBFS)
        }
        return order.compactMap { latest[$0] }
    }

    public static func entry(forShowKey key: String, in entries: [ShowSilenceSkipping]) -> ShowSilenceSkipping? {
        entries.last { $0.showKey == key }
    }

    public static func setting(_ isEnabled: Bool, thresholdDBFS: Double, showKey: String, showName: String, in entries: [ShowSilenceSkipping]) -> [ShowSilenceSkipping] {
        var updated = normalized(entries)
        updated.removeAll { $0.showKey == showKey }
        updated.append(ShowSilenceSkipping(showKey: showKey, showName: showName, isEnabled: isEnabled, thresholdDBFS: thresholdDBFS))
        return normalized(updated)
    }

    public static func removing(showKey: String, in entries: [ShowSilenceSkipping]) -> [ShowSilenceSkipping] {
        normalized(entries).filter { $0.showKey != showKey }
    }
}
