import Foundation

public enum QueuePlayedRemoval {
    public static func trackIDsToRemove(
        queueTrackIDs: [UUID],
        currentTrackID: UUID?,
        isPlayed: (UUID) -> Bool
    ) -> [UUID] {
        var seen = Set<UUID>()
        return queueTrackIDs.filter { id in
            guard id != currentTrackID, isPlayed(id) else { return false }
            return seen.insert(id).inserted
        }
    }

    public static func removedText(count: Int) -> String {
        count == 1 ? "Removed 1 played track from the queue" : "Removed \(count) played tracks from the queue"
    }

    public static func buttonTitle(count: Int) -> String {
        count > 0 ? "Remove Played (\(count))" : "Remove Played"
    }

    public static func undoTitle(count: Int) -> String {
        count > 0 ? "Undo Remove Played (\(count))" : "Undo Remove Played"
    }
}
