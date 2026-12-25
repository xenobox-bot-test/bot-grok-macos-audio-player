import Foundation

public enum PinnedTrackIDs {
    public static func deduplicated(_ ids: [UUID]) -> [UUID] {
        var seen = Set<UUID>()
        return ids.filter { seen.insert($0).inserted }
    }

    public static func pinning(_ id: UUID, in ids: [UUID]) -> [UUID] {
        [id] + deduplicated(ids).filter { $0 != id }
    }

    public static func unpinning(_ id: UUID, in ids: [UUID]) -> [UUID] {
        deduplicated(ids).filter { $0 != id }
    }

    public static func pinnedFirst(_ tracks: [AudioTrack], pinnedIDs: [UUID]) -> [AudioTrack] {
        let pinned = deduplicated(pinnedIDs)
        guard !pinned.isEmpty else { return tracks }
        var byID: [UUID: AudioTrack] = [:]
        for track in tracks where byID[track.id] == nil {
            byID[track.id] = track
        }
        let pinnedSet = Set(pinned)
        let top = pinned.compactMap { byID[$0] }
        let rest = tracks.filter { !pinnedSet.contains($0.id) }
        return top + rest
    }
}
