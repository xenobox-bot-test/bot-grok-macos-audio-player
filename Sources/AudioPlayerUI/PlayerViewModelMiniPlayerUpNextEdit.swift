import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    private func isShownInMiniPlayerUpNext(_ trackID: UUID) -> Bool {
        miniPlayerUpNextTracks.contains { $0.id == trackID }
    }

    private func miniPlayerUpNextTitle(of trackID: UUID) -> String {
        upNextTracks.first(where: { $0.id == trackID })?.title ?? "Track"
    }

    public func canEditMiniPlayerUpNext(trackID: UUID, _ edit: MiniPlayerUpNextEdit) -> Bool {
        guard isShownInMiniPlayerUpNext(trackID) else { return false }
        if let move = edit.upNextMove {
            return canMoveInUpNext(trackID: trackID, move)
        }
        return true
    }

    @discardableResult
    public func editMiniPlayerUpNext(trackID: UUID, _ edit: MiniPlayerUpNextEdit) -> Bool {
        guard canEditMiniPlayerUpNext(trackID: trackID, edit) else { return false }
        let title = miniPlayerUpNextTitle(of: trackID)
        let before = controller.queueArrangement()
        let removedLogBefore = removedTracksLog
        let changed: Bool
        if let move = edit.upNextMove {
            changed = moveInUpNext(trackID: trackID, move)
        } else {
            changed = removeFromQueue(trackID: trackID)
        }
        guard changed else { return false }
        miniPlayerUpNextEditBefore = before
        miniPlayerUpNextEditAfter = controller.queueArrangement()
        miniPlayerRemovedTracksLogBeforeEdit = removedLogBefore
        storedMiniPlayerUpNextEditStatusText = edit.statusText(trackTitle: title)
        touch()
        return true
    }

    public var miniPlayerUpNextEditStatusText: String? {
        guard let after = miniPlayerUpNextEditAfter, controller.queueArrangement() == after else { return nil }
        return storedMiniPlayerUpNextEditStatusText
    }

    public var canUndoMiniPlayerUpNextEdit: Bool {
        guard let before = miniPlayerUpNextEditBefore, let after = miniPlayerUpNextEditAfter else { return false }
        return controller.queueArrangement() == after && before != after
    }

    @discardableResult
    public func undoMiniPlayerUpNextEdit() -> Bool {
        guard canUndoMiniPlayerUpNextEdit, let before = miniPlayerUpNextEditBefore else { return false }
        let restored = controller.restoreQueueArrangement(before)
        if restored, let logBefore = miniPlayerRemovedTracksLogBeforeEdit, logBefore != removedTracksLog {
            restoreRemovedTracksLogAfterMiniPlayerUndo(logBefore)
        }
        clearMiniPlayerUpNextEdit()
        if restored {
            miniPlayerStatusText = "Undid the last Mini Player Up Next change"
        }
        touch()
        return restored
    }

    public func dismissMiniPlayerUpNextEditStatus() {
        clearMiniPlayerUpNextEdit()
    }

    private func clearMiniPlayerUpNextEdit() {
        miniPlayerUpNextEditBefore = nil
        miniPlayerUpNextEditAfter = nil
        miniPlayerRemovedTracksLogBeforeEdit = nil
        storedMiniPlayerUpNextEditStatusText = nil
    }

    public func miniPlayerUpNextPositionText(for trackID: UUID) -> String? {
        guard let position = upNextPosition(of: trackID) else { return nil }
        return "\(position)"
    }
}
