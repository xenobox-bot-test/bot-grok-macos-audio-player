import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    func reconcileMiniPlayerBookmarkEdit() {
        let currentID = currentTrack?.id
        if hasSeenMiniPlayerBookmarkEditTrack, miniPlayerBookmarkEditSeenTrackID != currentID {
            storedMiniPlayerBookmarkEdit = nil
        }
        miniPlayerBookmarkEditSeenTrackID = currentID
        hasSeenMiniPlayerBookmarkEditTrack = true
        guard let session = storedMiniPlayerBookmarkEdit else { return }
        let ids = currentTrackBookmarks.map(\.id)
        if !MiniPlayerBookmarkEdit.isActive(session, currentTrackID: currentID, bookmarkIDsInCurrentTrack: ids) {
            storedMiniPlayerBookmarkEdit = nil
        }
    }

    public var miniPlayerBookmarkEditSession: MiniPlayerBookmarkEditSession? {
        guard let session = storedMiniPlayerBookmarkEdit else { return nil }
        let ids = currentTrackBookmarks.map(\.id)
        guard MiniPlayerBookmarkEdit.isActive(session, currentTrackID: currentTrack?.id, bookmarkIDsInCurrentTrack: ids) else {
            return nil
        }
        return session
    }

    public var editingMiniPlayerBookmarkID: UUID? {
        miniPlayerBookmarkEditSession?.bookmarkID
    }

    public func isEditingMiniPlayerBookmark(_ bookmarkID: UUID) -> Bool {
        editingMiniPlayerBookmarkID == bookmarkID
    }

    public func canEditMiniPlayerBookmark(_ bookmarkID: UUID) -> Bool {
        currentTrack != nil && miniPlayerBookmarkRows.contains { $0.id == bookmarkID }
    }

    public var miniPlayerBookmarkEditLabelDraft: String {
        miniPlayerBookmarkEditSession?.labelDraft ?? ""
    }

    public var miniPlayerBookmarkEditNoteDraft: String {
        miniPlayerBookmarkEditSession?.noteDraft ?? ""
    }

    public var miniPlayerBookmarkEditTimeText: String? {
        guard let session = miniPlayerBookmarkEditSession else { return nil }
        return MiniPlayerTimeText.clock(session.time)
    }

    public var miniPlayerBookmarkEditProblemText: String? {
        miniPlayerBookmarkEditSession?.problem
    }

    public var canSaveMiniPlayerBookmarkEdit: Bool {
        guard let session = miniPlayerBookmarkEditSession else { return false }
        return session.problem == nil
    }

    public var miniPlayerBookmarkEditHasChanges: Bool {
        miniPlayerBookmarkEditSession?.hasChanges ?? false
    }

    public func setMiniPlayerBookmarkEditLabelDraft(_ text: String) {
        reconcileMiniPlayerBookmarkEdit()
        guard var session = miniPlayerBookmarkEditSession, session.labelDraft != text else { return }
        session.labelDraft = text
        storedMiniPlayerBookmarkEdit = session
    }

    public func setMiniPlayerBookmarkEditNoteDraft(_ text: String) {
        reconcileMiniPlayerBookmarkEdit()
        guard var session = miniPlayerBookmarkEditSession, session.noteDraft != text else { return }
        session.noteDraft = text
        storedMiniPlayerBookmarkEdit = session
    }

    @discardableResult
    public func beginEditingMiniPlayerBookmark(_ bookmarkID: UUID) -> Bool {
        reconcileMiniPlayerBookmarkEdit()
        guard currentTrack != nil else {
            recordMiniPlayerBookmarkStatus(MiniPlayerBookmarkText.needsTrackToEdit)
            touch()
            return false
        }
        guard let bookmark = currentTrackBookmarks.first(where: { $0.id == bookmarkID }) else {
            recordMiniPlayerBookmarkStatus(MiniPlayerBookmarkText.nothingToEdit)
            touch()
            return false
        }
        storedMiniPlayerBookmarkEdit = MiniPlayerBookmarkEditSession(bookmark: bookmark)
        touch()
        return true
    }

    @discardableResult
    public func saveMiniPlayerBookmarkEdit() -> Bool {
        reconcileMiniPlayerBookmarkEdit()
        guard let session = miniPlayerBookmarkEditSession else { return false }
        if let problem = session.problem {
            recordMiniPlayerBookmarkStatus(problem)
            touch()
            return false
        }
        guard session.hasChanges else {
            storedMiniPlayerBookmarkEdit = nil
            recordMiniPlayerBookmarkStatus(MiniPlayerBookmarkText.unchangedStatus(title: session.originalTitle))
            touch()
            return true
        }
        guard let updated = updateBookmark(id: session.bookmarkID, title: session.labelDraft, note: session.resolvedNote) else {
            storedMiniPlayerBookmarkEdit = nil
            recordMiniPlayerBookmarkStatus(MiniPlayerBookmarkText.editSaveFailed)
            touch()
            return false
        }
        storedMiniPlayerBookmarkEdit = nil
        recordMiniPlayerBookmarkStatus(MiniPlayerBookmarkText.savedStatus(
            title: updated.title,
            timeText: MiniPlayerTimeText.clock(updated.time)
        ))
        touch()
        return true
    }

    public func cancelMiniPlayerBookmarkEdit() {
        reconcileMiniPlayerBookmarkEdit()
        guard storedMiniPlayerBookmarkEdit != nil else { return }
        storedMiniPlayerBookmarkEdit = nil
        touch()
    }
}
