import Foundation

public struct UserPlaylistMergeResult: Equatable, Sendable {
    public var trackIDs: [UUID]
    public var addedCount: Int
    public var alreadyPresentCount: Int

    public init(trackIDs: [UUID], addedCount: Int, alreadyPresentCount: Int) {
        self.trackIDs = trackIDs
        self.addedCount = addedCount
        self.alreadyPresentCount = alreadyPresentCount
    }
}

public enum UserPlaylistOrganizer {
    public static func duplicateName(for name: String, existing: [UserPlaylist]) -> String {
        let base = (UserPlaylist.normalizedName(name) ?? "Playlist") + " Copy"
        guard UserPlaylistCollection.containsName(base, in: existing) else { return base }
        var suffix = 2
        while UserPlaylistCollection.containsName("\(base) \(suffix)", in: existing) {
            suffix += 1
        }
        return "\(base) \(suffix)"
    }

    public static func merging(sourceTrackIDs: [UUID], into destinationTrackIDs: [UUID]) -> UserPlaylistMergeResult {
        var result = destinationTrackIDs
        var present = Set(destinationTrackIDs)
        var added = 0
        var alreadyPresent = 0
        for trackID in sourceTrackIDs {
            if present.insert(trackID).inserted {
                result.append(trackID)
                added += 1
            } else {
                alreadyPresent += 1
            }
        }
        return UserPlaylistMergeResult(trackIDs: result, addedCount: added, alreadyPresentCount: alreadyPresent)
    }

    public static func duplicateStatusText(sourceName: String, copyName: String, trackCount: Int) -> String {
        let countText = trackCount == 1 ? "1 track" : "\(trackCount) tracks"
        return "Duplicated \(sourceName) as \(copyName) with \(countText)"
    }

    public static func mergeStatusText(sourceName: String, destinationName: String, addedCount: Int, alreadyPresentCount: Int) -> String {
        guard addedCount > 0 else {
            return "Nothing merged, every track in \(sourceName) is already in \(destinationName)"
        }
        let addedText = addedCount == 1 ? "1 track" : "\(addedCount) tracks"
        var text = "Merged \(addedText) from \(sourceName) into \(destinationName)"
        if alreadyPresentCount > 0 {
            text += alreadyPresentCount == 1 ? ", 1 already there" : ", \(alreadyPresentCount) already there"
        }
        return text
    }
}
