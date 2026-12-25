import Foundation

public enum RandomTrackSelection {
    public static func candidates(
        from tracks: [AudioTrack],
        failedIDs: Set<UUID>,
        currentID: UUID?
    ) -> [AudioTrack] {
        var seen = Set<UUID>()
        let playable = tracks.filter { seen.insert($0.id).inserted && !failedIDs.contains($0.id) }
        let others = playable.filter { $0.id != currentID }
        return others.isEmpty ? playable : others
    }

    public static func track(in candidates: [AudioTrack], at index: Int) -> AudioTrack? {
        guard !candidates.isEmpty else { return nil }
        let count = candidates.count
        let normalized = ((index % count) + count) % count
        return candidates[normalized]
    }

    public static func randomTrack(
        in candidates: [AudioTrack],
        using generator: inout some RandomNumberGenerator
    ) -> AudioTrack? {
        guard !candidates.isEmpty else { return nil }
        let index = Int.random(in: 0..<candidates.count, using: &generator)
        return candidates[index]
    }
}
