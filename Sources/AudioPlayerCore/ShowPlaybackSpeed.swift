import Foundation

public struct ShowPlaybackSpeed: Codable, Equatable, Sendable, Identifiable {
    public var showKey: String
    public var showName: String
    public var rate: Float

    public var id: String { showKey }

    public init(showKey: String, showName: String, rate: Float) {
        self.showKey = showKey
        self.showName = showName
        self.rate = PlaybackRate(rate).value
    }

    private enum CodingKeys: String, CodingKey {
        case showKey
        case showName
        case rate
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        showKey = try container.decodeIfPresent(String.self, forKey: .showKey) ?? ""
        showName = try container.decodeIfPresent(String.self, forKey: .showName) ?? ""
        let raw = (try? container.decodeIfPresent(Float.self, forKey: .rate)) ?? nil
        rate = PlaybackRate(raw ?? 1.0).value
    }
}

public enum ShowIdentity {
    public static func name(for track: AudioTrack) -> String? {
        track.album ?? track.artist
    }

    public static func key(for track: AudioTrack) -> String? {
        if let album = track.album {
            return "album:" + normalized(album)
        }
        if let artist = track.artist {
            return "artist:" + normalized(artist)
        }
        return nil
    }

    public static func normalized(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .precomposedStringWithCanonicalMapping
            .lowercased()
    }
}

public enum ShowPlaybackSpeedLog {
    public static func normalized(_ entries: [ShowPlaybackSpeed]) -> [ShowPlaybackSpeed] {
        var latest: [String: ShowPlaybackSpeed] = [:]
        var order: [String] = []
        for entry in entries {
            let key = entry.showKey.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = entry.showName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, !name.isEmpty, entry.rate.isFinite else { continue }
            if latest[key] == nil {
                order.append(key)
            }
            latest[key] = ShowPlaybackSpeed(showKey: key, showName: name, rate: entry.rate)
        }
        return order.compactMap { latest[$0] }
    }

    public static func entry(forShowKey key: String, in entries: [ShowPlaybackSpeed]) -> ShowPlaybackSpeed? {
        entries.last { $0.showKey == key }
    }

    public static func rate(forShowKey key: String, in entries: [ShowPlaybackSpeed]) -> PlaybackRate? {
        entry(forShowKey: key, in: entries).map { PlaybackRate($0.rate) }
    }

    public static func setting(_ rate: PlaybackRate, showKey: String, showName: String, in entries: [ShowPlaybackSpeed]) -> [ShowPlaybackSpeed] {
        var updated = normalized(entries)
        updated.removeAll { $0.showKey == showKey }
        updated.append(ShowPlaybackSpeed(showKey: showKey, showName: showName, rate: rate.value))
        return normalized(updated)
    }

    public static func removing(showKey: String, in entries: [ShowPlaybackSpeed]) -> [ShowPlaybackSpeed] {
        normalized(entries).filter { $0.showKey != showKey }
    }
}
