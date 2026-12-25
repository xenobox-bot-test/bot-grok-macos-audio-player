import Foundation

public enum DuplicateTrackMatch: String, Codable, CaseIterable, Identifiable, Sendable {
    case sameFile
    case sameTitleAndLength

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .sameFile: return "Same File"
        case .sameTitleAndLength: return "Same Title and Length"
        }
    }
}

public struct DuplicateTrackGroup: Equatable, Sendable, Identifiable {
    public var id: String
    public var match: DuplicateTrackMatch
    public var tracks: [AudioTrack]

    public init(id: String, match: DuplicateTrackMatch, tracks: [AudioTrack]) {
        self.id = id
        self.match = match
        self.tracks = tracks
    }

    public var keeper: AudioTrack? { tracks.first }

    public var extras: [AudioTrack] { Array(tracks.dropFirst()) }
}

public enum DuplicateTrackError: Error, Equatable, Sendable {
    case groupMissing
    case trackNotInGroup
    case keeperCannotBeHidden
    case nothingToHide

    public var message: String {
        switch self {
        case .groupMissing: return "That duplicate group is no longer in the library"
        case .trackNotInGroup: return "That track is not part of this duplicate group"
        case .keeperCannotBeHidden: return "The kept copy cannot be hidden"
        case .nothingToHide: return "Every extra copy in this group is already hidden"
        }
    }
}

public enum DuplicateTrackLog {

    public static func fileKey(for track: AudioTrack) -> String {
        "file:" + track.url.standardizedFileURL.path
    }

    public static func titleKey(for track: AudioTrack) -> String? {
        let title = track.title.trimmingCharacters(in: .whitespacesAndNewlines)
            .precomposedStringWithCanonicalMapping
            .lowercased()
        guard !title.isEmpty, track.duration > 0 else { return nil }
        let seconds = Int(track.duration.rounded())
        return "title:\(title)|\(seconds)"
    }

    public static func groups(in tracks: [AudioTrack]) -> [DuplicateTrackGroup] {
        var result: [DuplicateTrackGroup] = []
        var fileBuckets: [String: [AudioTrack]] = [:]
        var fileOrder: [String] = []
        for track in tracks {
            let key = fileKey(for: track)
            if fileBuckets[key] == nil { fileOrder.append(key) }
            fileBuckets[key, default: []].append(track)
        }
        var groupedByFile = Set<UUID>()
        for key in fileOrder {
            let bucket = fileBuckets[key] ?? []
            guard bucket.count > 1 else { continue }
            result.append(DuplicateTrackGroup(id: key, match: .sameFile, tracks: bucket))
            groupedByFile.formUnion(bucket.map(\.id))
        }

        var titleBuckets: [String: [AudioTrack]] = [:]
        var titleOrder: [String] = []
        for track in tracks where !groupedByFile.contains(track.id) {
            guard let key = titleKey(for: track) else { continue }
            if titleBuckets[key] == nil { titleOrder.append(key) }
            titleBuckets[key, default: []].append(track)
        }
        for key in titleOrder {
            let bucket = titleBuckets[key] ?? []
            let distinctFiles = Set(bucket.map { fileKey(for: $0) })
            guard bucket.count > 1, distinctFiles.count > 1 else { continue }
            result.append(DuplicateTrackGroup(id: key, match: .sameTitleAndLength, tracks: bucket))
        }
        return result
    }

    public static func normalizedIgnored(_ ids: [String]) -> [String] {
        var seen = Set<String>()
        return ids
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    public static func visibleGroups(in tracks: [AudioTrack], ignored: [String], includeIgnored: Bool) -> [DuplicateTrackGroup] {
        let all = groups(in: tracks)
        guard !includeIgnored else { return all }
        let hidden = Set(normalizedIgnored(ignored))
        return all.filter { !hidden.contains($0.id) }
    }

    public static func matching(search: String, in groups: [DuplicateTrackGroup]) -> [DuplicateTrackGroup] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return groups }
        return groups.filter { group in
            group.tracks.contains { track in
                track.title.localizedCaseInsensitiveContains(query)
                    || (track.album?.localizedCaseInsensitiveContains(query) ?? false)
                    || (track.artist?.localizedCaseInsensitiveContains(query) ?? false)
                    || track.url.lastPathComponent.localizedCaseInsensitiveContains(query)
            }
        }
    }

    public static func extraCount(in groups: [DuplicateTrackGroup]) -> Int {
        groups.reduce(0) { $0 + $1.extras.count }
    }

    public static func summaryText(groupCount: Int, extraCount: Int) -> String {
        if groupCount == 0 { return "No duplicates" }
        let groups = groupCount == 1 ? "1 duplicate group" : "\(groupCount) duplicate groups"
        let extras = extraCount == 1 ? "1 extra copy" : "\(extraCount) extra copies"
        return "\(groups), \(extras)"
    }
}

struct SkippedIgnoredDuplicateGroupEntry: Decodable {
    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { self.intValue = intValue; self.stringValue = String(intValue) }
    }

    init(from decoder: Decoder) throws {
        if var unkeyed = try? decoder.unkeyedContainer() {
            while !unkeyed.isAtEnd {
                _ = try unkeyed.decode(SkippedIgnoredDuplicateGroupEntry.self)
            }
            return
        }
        if let keyed = try? decoder.container(keyedBy: AnyKey.self) {
            for key in keyed.allKeys {
                _ = try keyed.decode(SkippedIgnoredDuplicateGroupEntry.self, forKey: key)
            }
            return
        }
        _ = try decoder.singleValueContainer()
    }
}

enum LibrarySnapshotIgnoredDuplicateKeys: String, CodingKey {
    case ignoredDuplicateGroupIDs
}

extension LibrarySnapshot {
    static func decodeIgnoredDuplicateGroupIDs(from decoder: Decoder) -> [String] {
        guard let container = try? decoder.container(keyedBy: LibrarySnapshotIgnoredDuplicateKeys.self),
              var array = try? container.nestedUnkeyedContainer(forKey: .ignoredDuplicateGroupIDs) else { return [] }
        var ids: [String] = []
        while !array.isAtEnd {
            if let item = try? array.decode(String.self) {
                ids.append(item)
            } else if (try? array.decode(SkippedIgnoredDuplicateGroupEntry.self)) == nil {
                break
            }
        }
        return DuplicateTrackLog.normalizedIgnored(ids)
    }
}
