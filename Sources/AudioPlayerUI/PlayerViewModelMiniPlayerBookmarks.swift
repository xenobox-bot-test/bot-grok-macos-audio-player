import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    public var miniPlayerBookmarkStatusText: String? {
        guard let status = storedMiniPlayerBookmarkStatus, status.trackID == currentTrack?.id else { return nil }
        return status.text
    }

    private func recordMiniPlayerBookmarkStatus(_ text: String) {
        storedMiniPlayerBookmarkStatus = (currentTrack?.id, text)
    }

    public var miniPlayerBookmarkRows: [MiniPlayerBookmarkRow] {
        MiniPlayerBookmarkList.rows(
            bookmarks: bookmarkStore.bookmarks,
            trackID: currentTrack?.id,
            position: controller.currentTime
        )
    }

    public var miniPlayerHasBookmarks: Bool {
        !miniPlayerBookmarkRows.isEmpty
    }

    public var miniPlayerBookmarkCountText: String? {
        MiniPlayerBookmarkText.countText(miniPlayerBookmarkRows.count)
    }

    public var miniPlayerBookmarkEmptyText: String? {
        if currentTrack == nil { return MiniPlayerBookmarkText.noTrack }
        if miniPlayerBookmarkRows.isEmpty { return MiniPlayerBookmarkText.noBookmarks }
        return nil
    }

    public var miniPlayerBookmarkButtonHelp: String {
        MiniPlayerBookmarkText.buttonHelp(count: miniPlayerBookmarkRows.count, hasTrack: currentTrack != nil)
    }

    public var miniPlayerBookmarkButtonSymbolName: String {
        miniPlayerHasBookmarks ? "bookmark.fill" : "bookmark"
    }

    public var miniPlayerBookmarkMomentText: String {
        MiniPlayerTimeText.clock(controller.currentTime)
    }

    public var miniPlayerBookmarkAddHelp: String {
        MiniPlayerBookmarkText.addHelp(timeText: miniPlayerBookmarkMomentText, hasTrack: currentTrack != nil)
    }

    public var canAddMiniPlayerBookmark: Bool {
        currentTrack != nil
    }

    public var isCurrentMomentBookmarkedInMiniPlayer: Bool {
        guard let track = currentTrack else { return false }
        return bookmarkStore.bookmark(for: track.id, at: controller.currentTime) != nil
    }

    public func canJumpToMiniPlayerBookmark(_ bookmarkID: UUID) -> Bool {
        miniPlayerCanSeek && miniPlayerBookmarkRows.contains { $0.id == bookmarkID }
    }

    public func canRemoveMiniPlayerBookmark(_ bookmarkID: UUID) -> Bool {
        miniPlayerBookmarkRows.contains { $0.id == bookmarkID }
    }

    @discardableResult
    public func addMiniPlayerBookmark(label: String = "", note: String = "") -> Bool {
        guard let track = currentTrack else {
            recordMiniPlayerBookmarkStatus(MiniPlayerBookmarkText.needsTrackToAdd)
            touch()
            return false
        }
        let enteredLabel = MiniPlayerBookmarkList.enteredText(label)
        let enteredNote = MiniPlayerBookmarkList.enteredText(note)
        let existing = bookmarkStore.bookmark(for: track.id, at: controller.currentTime)
        guard let bookmark = addBookmarkAtCurrentTime(title: enteredLabel, note: enteredNote) else {
            recordMiniPlayerBookmarkStatus(MiniPlayerBookmarkText.alreadyBookmarked)
            touch()
            return false
        }
        if let existing {
            guard bookmark != existing else {
                recordMiniPlayerBookmarkStatus(MiniPlayerBookmarkText.alreadyBookmarked)
                touch()
                return false
            }
            recordMiniPlayerBookmarkStatus(MiniPlayerBookmarkText.updatedStatus(title: bookmark.title))
            touch()
            return true
        }
        recordMiniPlayerBookmarkStatus(MiniPlayerBookmarkText.addedStatus(
            title: bookmark.title,
            timeText: MiniPlayerTimeText.clock(bookmark.time)
        ))
        touch()
        return true
    }

    @discardableResult
    public func jumpToMiniPlayerBookmark(_ bookmarkID: UUID) -> Bool {
        guard currentTrack != nil else {
            recordMiniPlayerBookmarkStatus(MiniPlayerBookmarkText.needsTrackToJump)
            touch()
            return false
        }
        guard let bookmark = currentTrackBookmarks.first(where: { $0.id == bookmarkID }) else {
            recordMiniPlayerBookmarkStatus(MiniPlayerBookmarkText.missingBookmark)
            touch()
            return false
        }
        guard miniPlayerCanSeek, seek(to: bookmark.time) else {
            recordMiniPlayerBookmarkStatus(MiniPlayerBookmarkText.jumpFailed)
            touch()
            return false
        }
        recordMiniPlayerBookmarkStatus(MiniPlayerBookmarkText.jumpedStatus(
            title: bookmark.title,
            timeText: MiniPlayerTimeText.clock(bookmark.time)
        ))
        touch()
        return true
    }

    @discardableResult
    public func removeMiniPlayerBookmark(_ bookmarkID: UUID) -> Bool {
        guard let bookmark = currentTrackBookmarks.first(where: { $0.id == bookmarkID }) else {
            recordMiniPlayerBookmarkStatus(MiniPlayerBookmarkText.missingBookmark)
            touch()
            return false
        }
        guard removeBookmark(id: bookmark.id) else {
            recordMiniPlayerBookmarkStatus(MiniPlayerBookmarkText.removeFailed)
            touch()
            return false
        }
        recordMiniPlayerBookmarkStatus(MiniPlayerBookmarkText.removedStatus(title: bookmark.title))
        touch()
        return true
    }

    public func dismissMiniPlayerBookmarkStatus() {
        guard miniPlayerBookmarkStatusText != nil else { return }
        storedMiniPlayerBookmarkStatus = nil
        touch()
    }
}
