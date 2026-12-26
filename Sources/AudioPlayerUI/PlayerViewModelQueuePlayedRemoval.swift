import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var playedQueueTrackIDs: [UUID] {
        QueuePlayedRemoval.trackIDsToRemove(
            queueTrackIDs: controller.queue.map(\.id),
            currentTrackID: controller.currentTrack?.id,
            isPlayed: { listeningStatus(for: $0) == .played }
        )
    }

    public var playedQueueTrackCount: Int {
        playedQueueTrackIDs.count
    }

    public var canRemovePlayedTracksFromQueue: Bool {
        playedQueueTrackCount > 0
    }

    public var removePlayedFromQueueButtonTitle: String {
        QueuePlayedRemoval.buttonTitle(count: playedQueueTrackCount)
    }

    public var removePlayedFromQueueHelp: String {
        let count = playedQueueTrackCount
        if count == 0 {
            return "There are no played tracks in the queue besides the one playing"
        }
        return count == 1 ? "Remove 1 played track from the queue and keep the track playing" : "Remove \(count) played tracks from the queue and keep the track playing"
    }

    @discardableResult
    public func removePlayedTracksFromQueue() -> Int {
        let ids = playedQueueTrackIDs
        guard !ids.isEmpty else {
            queuePlayedRemovalStatusText = "There are no played tracks to remove from the queue"
            touch()
            return 0
        }
        let before = controller.queueArrangement()
        var removed = 0
        for id in ids {
            if removeFromQueue(trackID: id) {
                removed += 1
            }
        }
        guard removed > 0 else { return 0 }
        queueBeforePlayedRemoval = before
        queueAfterPlayedRemoval = controller.queueArrangement()
        removedPlayedQueueCount = removed
        queuePlayedRemovalStatusText = QueuePlayedRemoval.removedText(count: removed)
        touch()
        return removed
    }

    public var canUndoRemovePlayedTracksFromQueue: Bool {
        guard let before = queueBeforePlayedRemoval, let after = queueAfterPlayedRemoval else { return false }
        return before.currentTrackID == controller.currentTrack?.id
            && controller.queueArrangement() == after
            && before != after
    }

    public var undoRemovePlayedFromQueueButtonTitle: String {
        QueuePlayedRemoval.undoTitle(count: canUndoRemovePlayedTracksFromQueue ? removedPlayedQueueCount : 0)
    }

    @discardableResult
    public func undoRemovePlayedTracksFromQueue() -> Bool {
        guard canUndoRemovePlayedTracksFromQueue, let before = queueBeforePlayedRemoval else { return false }
        let restoredIDs = Set(before.tracks.map(\.id)).subtracting(controller.queue.map(\.id))
        guard controller.restoreQueueArrangement(before) else { return false }
        for track in before.tracks where restoredIDs.contains(track.id) {
            _ = markPlayed(trackID: track.id)
        }
        let restored = restoredIDs.count
        queueBeforePlayedRemoval = nil
        queueAfterPlayedRemoval = nil
        removedPlayedQueueCount = 0
        queuePlayedRemovalStatusText = restored == 1 ? "Restored 1 played track to the queue" : "Restored \(restored) played tracks to the queue"
        touch()
        return true
    }
}
