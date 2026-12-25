import Foundation

public struct ShowPlaybackVolume: Codable, Equatable, Sendable, Identifiable {
    public var showKey: String
    public var showName: String
    public var volume: Float

    public var id: String { showKey }

    public init(showKey: String, showName: String, volume: Float) {
        self.showKey = showKey
        self.showName = showName
        self.volume = PlaybackVolume.clamped(volume)
    }

    private enum CodingKeys: String, CodingKey {
        case showKey
        case showName
        case volume
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        showKey = ((try? container.decodeIfPresent(String.self, forKey: .showKey)) ?? nil) ?? ""
        showName = ((try? container.decodeIfPresent(String.self, forKey: .showName)) ?? nil) ?? ""
        let raw = (try? container.decodeIfPresent(Float.self, forKey: .volume)) ?? nil
        volume = PlaybackVolume.clamped(raw ?? PlaybackVolume.default)
    }
}

public enum ShowPlaybackVolumeError: Error, Equatable, Sendable {
    case noCurrentShow
    case showNotRemembered
    case invalidVolume

    public var message: String {
        switch self {
        case .noCurrentShow: return "Play a track that belongs to a show or album to remember its volume"
        case .showNotRemembered: return "That show does not have a remembered volume"
        case .invalidVolume: return "Volume must be a number between 0% and 100%"
        }
    }
}

public enum ShowPlaybackVolumeLog {
    public static func normalized(_ entries: [ShowPlaybackVolume]) -> [ShowPlaybackVolume] {
        var latest: [String: ShowPlaybackVolume] = [:]
        var order: [String] = []
        for entry in entries {
            let key = entry.showKey.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = entry.showName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, !name.isEmpty, entry.volume.isFinite else { continue }
            if latest[key] == nil {
                order.append(key)
            }
            latest[key] = ShowPlaybackVolume(showKey: key, showName: name, volume: entry.volume)
        }
        return order.compactMap { latest[$0] }
    }

    public static func entry(forShowKey key: String, in entries: [ShowPlaybackVolume]) -> ShowPlaybackVolume? {
        entries.last { $0.showKey == key }
    }

    public static func volume(forShowKey key: String, in entries: [ShowPlaybackVolume]) -> Float? {
        entry(forShowKey: key, in: entries)?.volume
    }

    public static func setting(_ volume: Float, showKey: String, showName: String, in entries: [ShowPlaybackVolume]) -> [ShowPlaybackVolume] {
        var updated = normalized(entries)
        updated.removeAll { $0.showKey == showKey }
        updated.append(ShowPlaybackVolume(showKey: showKey, showName: showName, volume: volume))
        return normalized(updated)
    }

    public static func removing(showKey: String, in entries: [ShowPlaybackVolume]) -> [ShowPlaybackVolume] {
        normalized(entries).filter { $0.showKey != showKey }
    }

    public static func sortedByName(_ entries: [ShowPlaybackVolume]) -> [ShowPlaybackVolume] {
        normalized(entries).sorted { lhs, rhs in
            let order = lhs.showName.localizedCaseInsensitiveCompare(rhs.showName)
            if order != .orderedSame { return order == .orderedAscending }
            return lhs.showKey < rhs.showKey
        }
    }

    public static func matching(search: String, in entries: [ShowPlaybackVolume]) -> [ShowPlaybackVolume] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let sorted = sortedByName(entries)
        guard !query.isEmpty else { return sorted }
        return sorted.filter { $0.showName.localizedCaseInsensitiveContains(query) }
    }

    public static func percentText(_ volume: Float) -> String {
        PlaybackVolume.percentLabel(volume)
    }

    public static func parsedPercent(_ text: String) -> Float? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "%", with: "")
            .replacingOccurrences(of: ",", with: ".")
        guard !cleaned.isEmpty, let value = Float(cleaned), value.isFinite, value >= 0, value <= 100 else { return nil }
        return PlaybackVolume.clamped(value / 100)
    }
}

struct SkippedShowPlaybackVolumeEntry: Decodable {
    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { self.intValue = intValue; self.stringValue = String(intValue) }
    }

    init(from decoder: Decoder) throws {
        if var unkeyed = try? decoder.unkeyedContainer() {
            while !unkeyed.isAtEnd {
                _ = try unkeyed.decode(SkippedShowPlaybackVolumeEntry.self)
            }
            return
        }
        if let keyed = try? decoder.container(keyedBy: AnyKey.self) {
            for key in keyed.allKeys {
                _ = try keyed.decode(SkippedShowPlaybackVolumeEntry.self, forKey: key)
            }
            return
        }
        _ = try decoder.singleValueContainer()
    }
}

enum LibrarySnapshotShowPlaybackVolumeKeys: String, CodingKey {
    case showPlaybackVolumes
}

extension LibrarySnapshot {
    static func decodeShowPlaybackVolumes(from decoder: Decoder) -> [ShowPlaybackVolume] {
        guard let container = try? decoder.container(keyedBy: LibrarySnapshotShowPlaybackVolumeKeys.self),
              var array = try? container.nestedUnkeyedContainer(forKey: .showPlaybackVolumes) else { return [] }
        var entries: [ShowPlaybackVolume] = []
        while !array.isAtEnd {
            if let item = try? array.decode(ShowPlaybackVolume.self) {
                entries.append(item)
            } else if (try? array.decode(SkippedShowPlaybackVolumeEntry.self)) == nil {
                break
            }
        }
        return ShowPlaybackVolumeLog.normalized(entries)
    }
}
