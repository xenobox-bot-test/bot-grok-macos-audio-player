import Foundation

public struct SavedQueuePlan: Equatable, Sendable {
    public var tracks: [AudioTrack]
    public var keptCurrentTrackOutsidePlaylist: Bool

    public init(tracks: [AudioTrack], keptCurrentTrackOutsidePlaylist: Bool) {
        self.tracks = tracks
        self.keptCurrentTrackOutsidePlaylist = keptCurrentTrackOutsidePlaylist
    }
}

public enum SavedQueuePlaylist {
    public static let defaultBaseName = "Queue"

    public static func suggestedName(existing: [UserPlaylist]) -> String {
        SavedQueuePlaylist.availableName(base: defaultBaseName, existing: existing)
    }

    static func availableName(base: String, existing: [UserPlaylist]) -> String {
        guard UserPlaylistCollection.containsName(base, in: existing) else { return base }
        var suffix = 2
        while UserPlaylistCollection.containsName("\(base) \(suffix)", in: existing) {
            suffix += 1
        }
        return "\(base) \(suffix)"
    }

    public static func savedStatusText(name: String, trackCount: Int) -> String {
        let countText = trackCount == 1 ? "1 track" : "\(trackCount) tracks"
        return "Saved the queue as \(name) with \(countText)"
    }

    public static func plan(playlistTracks: [AudioTrack], currentTrack: AudioTrack?) -> SavedQueuePlan {
        var seen = Set<UUID>()
        let unique = playlistTracks.filter { seen.insert($0.id).inserted }
        guard let currentTrack, !unique.contains(where: { $0.id == currentTrack.id }) else {
            return SavedQueuePlan(tracks: unique, keptCurrentTrackOutsidePlaylist: false)
        }
        return SavedQueuePlan(tracks: [currentTrack] + unique, keptCurrentTrackOutsidePlaylist: true)
    }

    public static func restoredStatusText(name: String, playlistTrackCount: Int, keptCurrentTrackOutsidePlaylist: Bool) -> String {
        let countText = playlistTrackCount == 1 ? "1 track" : "\(playlistTrackCount) tracks"
        let base = "Loaded \(name) into the queue with \(countText)"
        return keptCurrentTrackOutsidePlaylist ? base + ", keeping the playing track first" : base
    }

    public static func appendedStatusText(name: String, addedCount: Int, alreadyQueuedCount: Int) -> String {
        guard addedCount > 0 else {
            return "Every track in \(name) is already in the queue"
        }
        let addedText = addedCount == 1 ? "1 track" : "\(addedCount) tracks"
        var text = "Added \(addedText) from \(name) to the end of the queue"
        if alreadyQueuedCount > 0 {
            text += alreadyQueuedCount == 1 ? ", 1 already queued" : ", \(alreadyQueuedCount) already queued"
        }
        return text
    }
}
