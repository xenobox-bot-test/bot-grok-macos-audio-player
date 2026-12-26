import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    private func knownTrack(id trackID: UUID) -> AudioTrack? {
        library.first(where: { $0.id == trackID }) ?? controller.queue.first(where: { $0.id == trackID })
    }

    @discardableResult
    public func playLast(_ track: AudioTrack) -> Bool {
        let placed = controller.playLast(track)
        touch()
        return placed
    }

    @discardableResult
    public func playLastFromLibrary(trackID: UUID) -> Bool {
        guard let track = knownTrack(id: trackID) else { return false }
        return playLast(track)
    }

    public func canPlayLast(trackID: UUID) -> Bool {
        guard controller.currentTrack?.id != trackID else { return false }
        guard !controller.isLastInPlaybackOrder(trackID) else { return false }
        return knownTrack(id: trackID) != nil
    }

    public func isLastUp(trackID: UUID) -> Bool {
        controller.isLastInPlaybackOrder(trackID)
    }

    public func playLastMenuTitle(for trackID: UUID) -> String {
        isLastUp(trackID: trackID) ? "Plays Last" : "Play Last"
    }

    public var upNextTracks: [AudioTrack] {
        let byID = Dictionary(controller.queue.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return controller.upcomingTrackIDs().compactMap { byID[$0] }
    }

    public var upNextCount: Int {
        upNextTracks.count
    }

    public var canClearUpNext: Bool {
        upNextCount > 0
    }

    public var clearUpNextButtonTitle: String {
        upNextCount > 0 ? "Clear Up Next (\(upNextCount))" : "Clear Up Next"
    }

    public var upNextSummaryText: String {
        switch upNextCount {
        case 0: return "Nothing up next"
        case 1: return "1 track up next"
        default: return "\(upNextCount) tracks up next"
        }
    }

    @discardableResult
    public func clearUpNext() -> Int {
        guard canClearUpNext else { return 0 }
        let before = controller.queueArrangement()
        let removed = controller.clearUpcomingTracks()
        guard !removed.isEmpty else { return 0 }
        for track in removed {
            let index = before.tracks.firstIndex(where: { $0.id == track.id }) ?? 0
            recordRemovedTrack(track, source: .queue, index: index)
        }
        clearedUpNextSnapshot = before
        queueAfterClearingUpNext = controller.queueArrangement()
        touch()
        return removed.count
    }

    public var canUndoClearUpNext: Bool {
        guard let snapshot = clearedUpNextSnapshot, let after = queueAfterClearingUpNext else { return false }
        return controller.queueArrangement() == after && snapshot != after
    }

    public var undoClearUpNextButtonTitle: String {
        guard let snapshot = clearedUpNextSnapshot, let after = queueAfterClearingUpNext else { return "Undo Clear" }
        let restored = snapshot.tracks.count - after.tracks.count
        return restored > 0 ? "Undo Clear (\(restored))" : "Undo Clear"
    }

    @discardableResult
    public func undoClearUpNext() -> Bool {
        guard canUndoClearUpNext, let snapshot = clearedUpNextSnapshot else { return false }
        let restored = controller.restoreQueueArrangement(snapshot)
        clearedUpNextSnapshot = nil
        queueAfterClearingUpNext = nil
        touch()
        return restored
    }
}

extension PlayerViewModel {
    public typealias UpNextMove = PlaybackController.UpNextMove

    public func upNextPosition(of trackID: UUID) -> Int? {
        upNextTracks.firstIndex(where: { $0.id == trackID }).map { $0 + 1 }
    }

    public func upNextPositionText(for trackID: UUID) -> String? {
        guard let position = upNextPosition(of: trackID) else { return nil }
        return "Up Next \(position) of \(upNextCount)"
    }

    public func canMoveInUpNext(trackID: UUID, _ move: UpNextMove) -> Bool {
        controller.canMoveInUpNext(trackID, move)
    }

    @discardableResult
    public func moveInUpNext(trackID: UUID, _ move: UpNextMove) -> Bool {
        guard controller.canMoveInUpNext(trackID, move) else { return false }
        let before = controller.queueArrangement()
        guard controller.moveInUpNext(trackID, move) else { return false }
        upNextOrderBeforeLastMove = before
        upNextOrderAfterLastMove = controller.queueArrangement()
        touch()
        return true
    }

    public var canUndoUpNextMove: Bool {
        guard let before = upNextOrderBeforeLastMove, let after = upNextOrderAfterLastMove else { return false }
        return controller.queueArrangement() == after && before != after
    }

    @discardableResult
    public func undoUpNextMove() -> Bool {
        guard canUndoUpNextMove, let before = upNextOrderBeforeLastMove else { return false }
        let restored = controller.restoreQueueArrangement(before)
        upNextOrderBeforeLastMove = nil
        upNextOrderAfterLastMove = nil
        touch()
        return restored
    }
}
