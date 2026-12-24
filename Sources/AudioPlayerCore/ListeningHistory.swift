import Foundation

public struct ListeningHistoryEntry: Codable, Equatable, Sendable, Identifiable {
    public var trackID: UUID
    public var playCount: Int
    public var lastPlayedAt: Date

    public var id: UUID { trackID }

    public init(trackID: UUID, playCount: Int = 1, lastPlayedAt: Date) {
        self.trackID = trackID
        self.playCount = max(1, playCount)
        self.lastPlayedAt = lastPlayedAt
    }

    private enum CodingKeys: String, CodingKey {
        case trackID
        case playCount
        case lastPlayedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let trackID = try container.decode(UUID.self, forKey: .trackID)
        let playCount = try container.decodeIfPresent(Int.self, forKey: .playCount) ?? 1
        let lastPlayedAt = try container.decodeIfPresent(Date.self, forKey: .lastPlayedAt) ?? Date(timeIntervalSince1970: 0)
        self.init(trackID: trackID, playCount: playCount, lastPlayedAt: lastPlayedAt)
    }
}

public enum ListeningHistory {
    public static let maximumEntryCount = 200

    public static func normalized(_ entries: [ListeningHistoryEntry]) -> [ListeningHistoryEntry] {
        var merged: [UUID: ListeningHistoryEntry] = [:]
        var order: [UUID] = []
        for entry in entries {
            if var existing = merged[entry.trackID] {
                existing.playCount += entry.playCount
                existing.lastPlayedAt = max(existing.lastPlayedAt, entry.lastPlayedAt)
                merged[entry.trackID] = existing
            } else {
                merged[entry.trackID] = entry
                order.append(entry.trackID)
            }
        }
        let unique = order.compactMap { merged[$0] }
        let indexed = Array(unique.enumerated())
        let sorted = indexed.sorted { lhs, rhs in
            if lhs.element.lastPlayedAt != rhs.element.lastPlayedAt {
                return lhs.element.lastPlayedAt > rhs.element.lastPlayedAt
            }
            return lhs.offset < rhs.offset
        }.map { $0.element }
        return Array(sorted.prefix(maximumEntryCount))
    }

    public static func recordingPlay(of trackID: UUID, at date: Date, in entries: [ListeningHistoryEntry]) -> [ListeningHistoryEntry] {
        var updated = normalized(entries)
        let previousCount = updated.first { $0.trackID == trackID }?.playCount ?? 0
        updated.removeAll { $0.trackID == trackID }
        updated.insert(ListeningHistoryEntry(trackID: trackID, playCount: previousCount + 1, lastPlayedAt: date), at: 0)
        return normalized(updated)
    }

    public static func removing(trackID: UUID, from entries: [ListeningHistoryEntry]) -> [ListeningHistoryEntry] {
        normalized(entries).filter { $0.trackID != trackID }
    }

    public static func keeping(trackIDs present: Set<UUID>, in entries: [ListeningHistoryEntry]) -> [ListeningHistoryEntry] {
        normalized(entries).filter { present.contains($0.trackID) }
    }
}

public enum ListeningHistoryFormatting {
    public static func playCountText(_ count: Int) -> String {
        count == 1 ? "1 play" : "\(max(count, 0)) plays"
    }

    public static func relativeTimeText(from date: Date, to now: Date) -> String {
        let seconds = now.timeIntervalSince(date)
        guard seconds.isFinite, seconds >= 60 else { return "Just now" }
        if seconds < 3600 {
            return "\(Int(seconds / 60)) min ago"
        }
        if seconds < 86400 {
            let hours = Int(seconds / 3600)
            return hours == 1 ? "1 hour ago" : "\(hours) hours ago"
        }
        let days = Int(seconds / 86400)
        return days == 1 ? "Yesterday" : "\(days) days ago"
    }

    public static func detailText(playCount: Int, lastPlayedAt: Date, now: Date) -> String {
        "\(playCountText(playCount)), \(relativeTimeText(from: lastPlayedAt, to: now))"
    }
}
