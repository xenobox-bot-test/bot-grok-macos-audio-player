import Foundation

public struct CustomTrackName: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var trackID: UUID
    public var title: String?
    public var artist: String?
    public var renamedAt: Date

    public var id: UUID { trackID }

    public init(trackID: UUID, title: String? = nil, artist: String? = nil, renamedAt: Date = Date()) {
        self.trackID = trackID
        self.title = CustomTrackNameLog.cleaned(title)
        self.artist = CustomTrackNameLog.cleaned(artist)
        self.renamedAt = renamedAt
    }

    public var isEmpty: Bool {
        title == nil && artist == nil
    }

    private enum CodingKeys: String, CodingKey {
        case trackID
        case title
        case artist
        case renamedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        trackID = try container.decode(UUID.self, forKey: .trackID)
        title = CustomTrackNameLog.cleaned((try? container.decodeIfPresent(String.self, forKey: .title)) ?? nil)
        artist = CustomTrackNameLog.cleaned((try? container.decodeIfPresent(String.self, forKey: .artist)) ?? nil)
        renamedAt = ((try? container.decodeIfPresent(Date.self, forKey: .renamedAt)) ?? nil) ?? Date(timeIntervalSince1970: 0)
        if isEmpty {
            throw DecodingError.dataCorruptedError(forKey: .trackID, in: container, debugDescription: "Custom name has no title or artist")
        }
    }
}

public enum CustomTrackNameError: Error, Equatable, Sendable {
    case trackMissing
    case titleTooLong
    case artistTooLong
    case unchanged
    case nothingToReset

    public var message: String {
        switch self {
        case .trackMissing: return "That track is no longer in the library"
        case .titleTooLong: return "Custom titles can be up to \(CustomTrackNameLog.maximumTitleLength) characters"
        case .artistTooLong: return "Custom artists can be up to \(CustomTrackNameLog.maximumArtistLength) characters"
        case .unchanged: return "The custom name is already set to that"
        case .nothingToReset: return "That track uses its original name"
        }
    }
}

public enum CustomTrackNameSortOrder: String, CaseIterable, Identifiable, Sendable {
    case recentlyRenamed
    case customTitle
    case originalTitle

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .recentlyRenamed: return "Recently Renamed"
        case .customTitle: return "Shown Title"
        case .originalTitle: return "Original Title"
        }
    }
}

public enum CustomTrackNameLog {
    public static let maximumTitleLength = 200
    public static let maximumArtistLength = 120

    public static func cleaned(_ value: String?) -> String? {
        guard let value else { return nil }
        let collapsed = value
            .replacingOccurrences(of: "\u{200B}", with: "")
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return collapsed.isEmpty ? nil : collapsed
    }

    public static func validationError(title: String?, artist: String?) -> CustomTrackNameError? {
        if let title = cleaned(title), title.count > maximumTitleLength { return .titleTooLong }
        if let artist = cleaned(artist), artist.count > maximumArtistLength { return .artistTooLong }
        return nil
    }

    public static func normalized(_ names: [CustomTrackName]) -> [CustomTrackName] {
        var seen = Set<UUID>()
        return names.filter { !$0.isEmpty && seen.insert($0.trackID).inserted }
    }

    public static func entry(for trackID: UUID, in names: [CustomTrackName]) -> CustomTrackName? {
        names.first { $0.trackID == trackID }
    }

    public static func setting(trackID: UUID, title: String?, artist: String?, at date: Date, in names: [CustomTrackName]) -> [CustomTrackName] {
        let cleanedTitle = cleaned(title)
        let cleanedArtist = cleaned(artist)
        var result = normalized(names).filter { $0.trackID != trackID }
        guard cleanedTitle != nil || cleanedArtist != nil else { return result }
        let entry = CustomTrackName(trackID: trackID, title: cleanedTitle, artist: cleanedArtist, renamedAt: date)
        if let index = normalized(names).firstIndex(where: { $0.trackID == trackID }) {
            result.insert(entry, at: min(index, result.count))
        } else {
            result.append(entry)
        }
        return result
    }

    public static func removing(trackIDs: Set<UUID>, from names: [CustomTrackName]) -> [CustomTrackName] {
        normalized(names).filter { !trackIDs.contains($0.trackID) }
    }

    public static func keeping(trackIDs present: Set<UUID>, in names: [CustomTrackName]) -> [CustomTrackName] {
        normalized(names).filter { present.contains($0.trackID) }
    }

    public static func displayTitle(for track: AudioTrack, in names: [CustomTrackName]) -> String {
        entry(for: track.id, in: names)?.title ?? track.title
    }

    public static func displayArtist(for track: AudioTrack, in names: [CustomTrackName]) -> String {
        entry(for: track.id, in: names)?.artist ?? track.displayArtist
    }

    public static func matchesSearch(_ search: String, track: AudioTrack, in names: [CustomTrackName]) -> Bool {
        guard let entry = entry(for: track.id, in: names) else { return false }
        let query = search
            .replacingOccurrences(of: "\u{200B}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .precomposedStringWithCanonicalMapping
            .lowercased()
        guard !query.isEmpty else { return false }
        return [entry.title, entry.artist].compactMap { $0 }.contains { field in
            field.precomposedStringWithCanonicalMapping.lowercased().contains(query)
        }
    }

    public static func sorted(_ tracks: [AudioTrack], by order: CustomTrackNameSortOrder, names: [CustomTrackName]) -> [AudioTrack] {
        var renamedAt: [UUID: Date] = [:]
        for name in names where renamedAt[name.trackID] == nil {
            renamedAt[name.trackID] = name.renamedAt
        }
        switch order {
        case .recentlyRenamed:
            return tracks.sorted { lhs, rhs in
                let left = renamedAt[lhs.id] ?? .distantPast
                let right = renamedAt[rhs.id] ?? .distantPast
                if left != right { return left > right }
                return lhs.id.uuidString < rhs.id.uuidString
            }
        case .customTitle:
            return tracks.sorted { lhs, rhs in
                let comparison = displayTitle(for: lhs, in: names).localizedStandardCompare(displayTitle(for: rhs, in: names))
                if comparison != .orderedSame { return comparison == .orderedAscending }
                return lhs.id.uuidString < rhs.id.uuidString
            }
        case .originalTitle:
            return tracks.sorted { lhs, rhs in
                let comparison = lhs.title.localizedStandardCompare(rhs.title)
                if comparison != .orderedSame { return comparison == .orderedAscending }
                return lhs.id.uuidString < rhs.id.uuidString
            }
        }
    }

    public static func sortedByDisplayTitle(_ tracks: [AudioTrack], ascending: Bool, names: [CustomTrackName]) -> [AudioTrack] {
        tracks.enumerated()
            .sorted { lhs, rhs in
                let comparison = displayTitle(for: lhs.element, in: names).localizedStandardCompare(displayTitle(for: rhs.element, in: names))
                if comparison != .orderedSame {
                    return ascending ? comparison == .orderedAscending : comparison == .orderedDescending
                }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }
}

struct SkippedCustomTrackNameEntry: Decodable {
    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { self.intValue = intValue; self.stringValue = String(intValue) }
    }

    init(from decoder: Decoder) throws {
        if var unkeyed = try? decoder.unkeyedContainer() {
            while !unkeyed.isAtEnd {
                _ = try unkeyed.decode(SkippedCustomTrackNameEntry.self)
            }
            return
        }
        if let keyed = try? decoder.container(keyedBy: AnyKey.self) {
            for key in keyed.allKeys {
                _ = try keyed.decode(SkippedCustomTrackNameEntry.self, forKey: key)
            }
            return
        }
        _ = try decoder.singleValueContainer()
    }
}

enum LibrarySnapshotCustomTrackNameKeys: String, CodingKey {
    case customTrackNames
}

extension LibrarySnapshot {
    static func decodeCustomTrackNames(from decoder: Decoder) -> [CustomTrackName] {
        guard let container = try? decoder.container(keyedBy: LibrarySnapshotCustomTrackNameKeys.self),
              var array = try? container.nestedUnkeyedContainer(forKey: .customTrackNames) else { return [] }
        var names: [CustomTrackName] = []
        while !array.isAtEnd {
            if let name = try? array.decode(CustomTrackName.self) {
                names.append(name)
            } else if (try? array.decode(SkippedCustomTrackNameEntry.self)) == nil {
                break
            }
        }
        return CustomTrackNameLog.normalized(names)
    }
}
