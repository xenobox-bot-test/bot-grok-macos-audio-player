import Foundation

public struct UserPlaylist: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var trackIDs: [UUID]

    public init(id: UUID = UUID(), name: String, trackIDs: [UUID] = []) {
        self.id = id
        self.name = UserPlaylist.normalizedName(name) ?? ""
        var seen = Set<UUID>()
        self.trackIDs = trackIDs.filter { seen.insert($0).inserted }
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case trackIDs
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID(),
            name: try container.decodeIfPresent(String.self, forKey: .name) ?? "",
            trackIDs: try container.decodeIfPresent([UUID].self, forKey: .trackIDs) ?? []
        )
    }

    public static func normalizedName(_ name: String) -> String? {
        let collapsed = name
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return collapsed.isEmpty ? nil : collapsed
    }

    public static func nameKey(_ name: String) -> String {
        (normalizedName(name) ?? "")
            .precomposedStringWithCanonicalMapping
            .lowercased()
    }
}

public enum UserPlaylistMoveDirection: Sendable {
    case up
    case down
}

public enum UserPlaylistCollection {
    public static func normalized(_ playlists: [UserPlaylist]) -> [UserPlaylist] {
        var seenIDs = Set<UUID>()
        var seenNames = Set<String>()
        var result: [UserPlaylist] = []
        for playlist in playlists {
            guard let name = UserPlaylist.normalizedName(playlist.name) else { continue }
            guard seenIDs.insert(playlist.id).inserted else { continue }
            guard seenNames.insert(UserPlaylist.nameKey(name)).inserted else { continue }
            result.append(UserPlaylist(id: playlist.id, name: name, trackIDs: playlist.trackIDs))
        }
        return result
    }

    public static func containsName(_ name: String, in playlists: [UserPlaylist], excluding excludedID: UUID? = nil) -> Bool {
        let key = UserPlaylist.nameKey(name)
        guard !key.isEmpty else { return false }
        return playlists.contains { $0.id != excludedID && UserPlaylist.nameKey($0.name) == key }
    }

    public static func moving(_ trackID: UUID, _ direction: UserPlaylistMoveDirection, in trackIDs: [UUID]) -> [UUID]? {
        guard let index = trackIDs.firstIndex(of: trackID) else { return nil }
        let target = direction == .up ? index - 1 : index + 1
        guard trackIDs.indices.contains(target) else { return nil }
        var moved = trackIDs
        moved.swapAt(index, target)
        return moved
    }

    public static func droppingTracks(notIn present: Set<UUID>, from playlists: [UserPlaylist]) -> [UserPlaylist] {
        playlists.map { playlist in
            var updated = playlist
            updated.trackIDs = playlist.trackIDs.filter { present.contains($0) }
            return updated
        }
    }
}
