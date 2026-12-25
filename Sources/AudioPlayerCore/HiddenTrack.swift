import Foundation

public struct HiddenTrackRecord: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var trackID: UUID
    public var hiddenAt: Date

    public var id: UUID { trackID }

    public init(trackID: UUID, hiddenAt: Date = Date()) {
        self.trackID = trackID
        self.hiddenAt = hiddenAt
    }

    private enum CodingKeys: String, CodingKey {
        case trackID
        case hiddenAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        trackID = try container.decode(UUID.self, forKey: .trackID)
        hiddenAt = ((try? container.decodeIfPresent(Date.self, forKey: .hiddenAt)) ?? nil) ?? Date(timeIntervalSince1970: 0)
    }
}

public enum HiddenTrackSortOrder: String, CaseIterable, Identifiable, Sendable {
    case recentlyHidden
    case title
    case show

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .recentlyHidden: return "Recently Hidden"
        case .title: return "Title"
        case .show: return "Show or Artist"
        }
    }
}

public enum HiddenTrackLog {
    public static func normalized(_ records: [HiddenTrackRecord]) -> [HiddenTrackRecord] {
        var seen = Set<UUID>()
        return records.filter { seen.insert($0.trackID).inserted }
    }

    public static func ids(_ records: [HiddenTrackRecord]) -> Set<UUID> {
        Set(records.map(\.trackID))
    }

    public static func contains(_ trackID: UUID, in records: [HiddenTrackRecord]) -> Bool {
        records.contains { $0.trackID == trackID }
    }

    public static func hiding(_ trackIDs: [UUID], at date: Date, in records: [HiddenTrackRecord]) -> [HiddenTrackRecord] {
        var result = normalized(records)
        for trackID in trackIDs where !contains(trackID, in: result) {
            result.append(HiddenTrackRecord(trackID: trackID, hiddenAt: date))
        }
        return result
    }

    public static func unhiding(_ trackIDs: Set<UUID>, in records: [HiddenTrackRecord]) -> [HiddenTrackRecord] {
        normalized(records).filter { !trackIDs.contains($0.trackID) }
    }

    public static func keeping(trackIDs present: Set<UUID>, in records: [HiddenTrackRecord]) -> [HiddenTrackRecord] {
        normalized(records).filter { present.contains($0.trackID) }
    }

    public static func sorted(_ tracks: [AudioTrack], by order: HiddenTrackSortOrder, records: [HiddenTrackRecord]) -> [AudioTrack] {
        var hiddenAt: [UUID: Date] = [:]
        for record in records where hiddenAt[record.trackID] == nil {
            hiddenAt[record.trackID] = record.hiddenAt
        }
        switch order {
        case .recentlyHidden:
            return tracks.sorted { lhs, rhs in
                let left = hiddenAt[lhs.id] ?? .distantPast
                let right = hiddenAt[rhs.id] ?? .distantPast
                if left != right { return left > right }
                return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
            }
        case .title:
            return tracks.sorted { lhs, rhs in
                let comparison = lhs.title.localizedStandardCompare(rhs.title)
                if comparison != .orderedSame { return comparison == .orderedAscending }
                return lhs.id.uuidString < rhs.id.uuidString
            }
        case .show:
            return tracks.sorted { lhs, rhs in
                let comparison = showName(lhs).localizedStandardCompare(showName(rhs))
                if comparison != .orderedSame { return comparison == .orderedAscending }
                let titleComparison = lhs.title.localizedStandardCompare(rhs.title)
                if titleComparison != .orderedSame { return titleComparison == .orderedAscending }
                return lhs.id.uuidString < rhs.id.uuidString
            }
        }
    }

    public static func showName(_ track: AudioTrack) -> String {
        if let album = track.album, !album.isEmpty { return album }
        if let artist = track.artist, !artist.isEmpty { return artist }
        return ""
    }

    public static func hiddenStatusText(count: Int) -> String {
        count == 1 ? "Hid 1 track" : "Hid \(count) tracks"
    }

    public static func unhiddenStatusText(count: Int) -> String {
        count == 1 ? "Unhid 1 track" : "Unhid \(count) tracks"
    }
}

struct SkippedHiddenTrackEntry: Decodable {
    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { self.intValue = intValue; self.stringValue = String(intValue) }
    }

    init(from decoder: Decoder) throws {
        if var unkeyed = try? decoder.unkeyedContainer() {
            while !unkeyed.isAtEnd {
                _ = try unkeyed.decode(SkippedHiddenTrackEntry.self)
            }
            return
        }
        if let keyed = try? decoder.container(keyedBy: AnyKey.self) {
            for key in keyed.allKeys {
                _ = try keyed.decode(SkippedHiddenTrackEntry.self, forKey: key)
            }
            return
        }
        _ = try decoder.singleValueContainer()
    }
}

enum LibrarySnapshotHiddenTrackKeys: String, CodingKey {
    case hiddenTracks
}

extension LibrarySnapshot {
    static func decodeHiddenTracks(from decoder: Decoder) -> [HiddenTrackRecord] {
        guard let container = try? decoder.container(keyedBy: LibrarySnapshotHiddenTrackKeys.self),
              var array = try? container.nestedUnkeyedContainer(forKey: .hiddenTracks) else { return [] }
        var records: [HiddenTrackRecord] = []
        while !array.isAtEnd {
            if let record = try? array.decode(HiddenTrackRecord.self) {
                records.append(record)
            } else if (try? array.decode(SkippedHiddenTrackEntry.self)) == nil {
                break
            }
        }
        return HiddenTrackLog.normalized(records)
    }
}
