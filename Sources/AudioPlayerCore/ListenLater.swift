import Foundation

public struct ListenLaterEntry: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var trackID: UUID
    public var addedAt: Date

    public var id: UUID { trackID }

    public init(trackID: UUID, addedAt: Date = Date()) {
        self.trackID = trackID
        self.addedAt = addedAt
    }

    private enum CodingKeys: String, CodingKey {
        case trackID
        case addedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        trackID = try container.decode(UUID.self, forKey: .trackID)
        addedAt = ((try? container.decodeIfPresent(Date.self, forKey: .addedAt)) ?? nil) ?? Date(timeIntervalSince1970: 0)
    }
}

public enum ListenLaterError: Error, Equatable, Sendable {
    case trackMissing
    case alreadyListed
    case notListed
    case listFull
    case cannotMove

    public var message: String {
        switch self {
        case .trackMissing: return "That track is no longer in the library"
        case .alreadyListed: return "That track is already in Listen Later"
        case .notListed: return "That track is not in Listen Later"
        case .listFull: return "Listen Later can hold up to \(ListenLaterLog.maximumCount) tracks"
        case .cannotMove: return "That track cannot move any further"
        }
    }
}

public enum ListenLaterMove: String, CaseIterable, Sendable {
    case top
    case up
    case down
    case bottom
}

public enum ListenLaterLog {
    public static let maximumCount = 500

    public static func normalized(_ entries: [ListenLaterEntry]) -> [ListenLaterEntry] {
        var seen = Set<UUID>()
        return Array(entries.filter { seen.insert($0.trackID).inserted }.prefix(maximumCount))
    }

    public static func contains(_ trackID: UUID, in entries: [ListenLaterEntry]) -> Bool {
        entries.contains { $0.trackID == trackID }
    }

    public static func adding(_ trackIDs: [UUID], at date: Date, to entries: [ListenLaterEntry]) -> [ListenLaterEntry] {
        var result = normalized(entries)
        for trackID in trackIDs where !contains(trackID, in: result) && result.count < maximumCount {
            result.append(ListenLaterEntry(trackID: trackID, addedAt: date))
        }
        return result
    }

    public static func removing(_ trackIDs: Set<UUID>, from entries: [ListenLaterEntry]) -> [ListenLaterEntry] {
        normalized(entries).filter { !trackIDs.contains($0.trackID) }
    }

    public static func keeping(trackIDs present: Set<UUID>, in entries: [ListenLaterEntry]) -> [ListenLaterEntry] {
        normalized(entries).filter { present.contains($0.trackID) }
    }

    public static func canMove(_ trackID: UUID, _ move: ListenLaterMove, in entries: [ListenLaterEntry]) -> Bool {
        let list = normalized(entries)
        guard let index = list.firstIndex(where: { $0.trackID == trackID }) else { return false }
        switch move {
        case .top, .up: return index > 0
        case .down, .bottom: return index < list.count - 1
        }
    }

    public static func moving(_ trackID: UUID, _ move: ListenLaterMove, in entries: [ListenLaterEntry]) -> [ListenLaterEntry] {
        var list = normalized(entries)
        guard canMove(trackID, move, in: list), let index = list.firstIndex(where: { $0.trackID == trackID }) else { return list }
        let entry = list.remove(at: index)
        switch move {
        case .top: list.insert(entry, at: 0)
        case .up: list.insert(entry, at: index - 1)
        case .down: list.insert(entry, at: index + 1)
        case .bottom: list.append(entry)
        }
        return list
    }

    public static func moving(fromOffsets offsets: IndexSet, toOffset destination: Int, in entries: [ListenLaterEntry]) -> [ListenLaterEntry] {
        var list = normalized(entries)
        let valid = offsets.filter { list.indices.contains($0) }.sorted()
        guard !valid.isEmpty else { return list }
        let moving = valid.map { list[$0] }
        let removedBefore = valid.filter { $0 < destination }.count
        for index in valid.reversed() {
            list.remove(at: index)
        }
        let insertion = min(max(0, destination - removedBefore), list.count)
        list.insert(contentsOf: moving, at: insertion)
        return list
    }

    public static func tracks(for entries: [ListenLaterEntry], known: [AudioTrack]) -> [AudioTrack] {
        var byID: [UUID: AudioTrack] = [:]
        for track in known where byID[track.id] == nil {
            byID[track.id] = track
        }
        return normalized(entries).compactMap { byID[$0.trackID] }
    }

    public static func addedStatusText(count: Int) -> String {
        count == 1 ? "Added 1 track to Listen Later" : "Added \(count) tracks to Listen Later"
    }

    public static func removedStatusText(count: Int) -> String {
        count == 1 ? "Removed 1 track from Listen Later" : "Removed \(count) tracks from Listen Later"
    }

    public static func totalDurationText(_ tracks: [AudioTrack]) -> String {
        let total = tracks.reduce(0.0) { $0 + max(0, $1.duration) }
        let minutes = Int((total / 60).rounded(.down))
        if minutes < 60 {
            return "\(minutes) min"
        }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }
}

struct SkippedListenLaterEntry: Decodable {
    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { self.intValue = intValue; self.stringValue = String(intValue) }
    }

    init(from decoder: Decoder) throws {
        if var unkeyed = try? decoder.unkeyedContainer() {
            while !unkeyed.isAtEnd {
                _ = try unkeyed.decode(SkippedListenLaterEntry.self)
            }
            return
        }
        if let keyed = try? decoder.container(keyedBy: AnyKey.self) {
            for key in keyed.allKeys {
                _ = try keyed.decode(SkippedListenLaterEntry.self, forKey: key)
            }
            return
        }
        _ = try decoder.singleValueContainer()
    }
}

enum LibrarySnapshotListenLaterKeys: String, CodingKey {
    case listenLater
}

extension LibrarySnapshot {
    static func decodeListenLater(from decoder: Decoder) -> [ListenLaterEntry] {
        guard let container = try? decoder.container(keyedBy: LibrarySnapshotListenLaterKeys.self),
              var array = try? container.nestedUnkeyedContainer(forKey: .listenLater) else { return [] }
        var entries: [ListenLaterEntry] = []
        while !array.isAtEnd {
            if let entry = try? array.decode(ListenLaterEntry.self) {
                entries.append(entry)
            } else if (try? array.decode(SkippedListenLaterEntry.self)) == nil {
                break
            }
        }
        return ListenLaterLog.normalized(entries)
    }
}
