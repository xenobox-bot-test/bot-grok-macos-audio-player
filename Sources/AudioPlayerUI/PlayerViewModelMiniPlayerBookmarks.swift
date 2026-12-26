import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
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
            miniPlayerBookmarkStatusText = MiniPlayerBookmarkText.needsTrackToAdd
            touch()
            return false
        }
        let enteredLabel = MiniPlayerBookmarkList.enteredText(label)
        let enteredNote = MiniPlayerBookmarkList.enteredText(note)
        let existing = bookmarkStore.bookmark(for: track.id, at: controller.currentTime)
        guard let bookmark = addBookmarkAtCurrentTime(title: enteredLabel, note: enteredNote) else {
            miniPlayerBookmarkStatusText = MiniPlayerBookmarkText.alreadyBookmarked
            touch()
            return false
        }
        if let existing {
            guard bookmark != existing else {
                miniPlayerBookmarkStatusText = MiniPlayerBookmarkText.alreadyBookmarked
                touch()
                return false
            }
            miniPlayerBookmarkStatusText = MiniPlayerBookmarkText.updatedStatus(title: bookmark.title)
            touch()
            return true
        }
        miniPlayerBookmarkStatusText = MiniPlayerBookmarkText.addedStatus(
            title: bookmark.title,
            timeText: MiniPlayerTimeText.clock(bookmark.time)
        )
        touch()
        return true
    }

    @discardableResult
    public func jumpToMiniPlayerBookmark(_ bookmarkID: UUID) -> Bool {
        guard currentTrack != nil else {
            miniPlayerBookmarkStatusText = MiniPlayerBookmarkText.needsTrackToJump
            touch()
            return false
        }
        guard let bookmark = currentTrackBookmarks.first(where: { $0.id == bookmarkID }) else {
            miniPlayerBookmarkStatusText = MiniPlayerBookmarkText.missingBookmark
            touch()
            return false
        }
        guard miniPlayerCanSeek, seek(to: bookmark.time) else {
            miniPlayerBookmarkStatusText = MiniPlayerBookmarkText.jumpFailed
            touch()
            return false
        }
        miniPlayerBookmarkStatusText = MiniPlayerBookmarkText.jumpedStatus(
            title: bookmark.title,
            timeText: MiniPlayerTimeText.clock(bookmark.time)
        )
        touch()
        return true
    }

    @discardableResult
    public func removeMiniPlayerBookmark(_ bookmarkID: UUID) -> Bool {
        guard let bookmark = currentTrackBookmarks.first(where: { $0.id == bookmarkID }) else {
            miniPlayerBookmarkStatusText = MiniPlayerBookmarkText.missingBookmark
            touch()
            return false
        }
        guard removeBookmark(id: bookmark.id) else {
            miniPlayerBookmarkStatusText = MiniPlayerBookmarkText.removeFailed
            touch()
            return false
        }
        miniPlayerBookmarkStatusText = MiniPlayerBookmarkText.removedStatus(title: bookmark.title)
        touch()
        return true
    }

    public func dismissMiniPlayerBookmarkStatus() {
        guard miniPlayerBookmarkStatusText != nil else { return }
        miniPlayerBookmarkStatusText = nil
        touch()
    }
}
