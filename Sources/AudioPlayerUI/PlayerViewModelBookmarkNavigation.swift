import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var canJumpToNextBookmark: Bool {
        guard let track = currentTrack, controller.duration > 0 else { return false }
        return BookmarkNavigation.nextBookmark(in: currentTrackBookmarks, trackID: track.id, after: controller.currentTime) != nil
    }

    public var canJumpToPreviousBookmark: Bool {
        guard let track = currentTrack, controller.duration > 0 else { return false }
        return BookmarkNavigation.previousBookmark(in: currentTrackBookmarks, trackID: track.id, before: controller.currentTime) != nil
    }

    public var bookmarkNavigationPositionText: String? {
        guard let track = currentTrack else { return nil }
        return BookmarkNavigation.positionText(in: currentTrackBookmarks, trackID: track.id, at: controller.currentTime)
    }

    public var nextBookmarkButtonHelp: String {
        guard let track = currentTrack,
              let bookmark = BookmarkNavigation.nextBookmark(in: currentTrackBookmarks, trackID: track.id, after: controller.currentTime) else {
            return currentTrackBookmarks.isEmpty ? "Add a bookmark to jump between bookmarks" : "No bookmark after the current time"
        }
        return "Jump to \(bookmark.title) at \(TimeFormatting.clock(bookmark.time))"
    }

    public var previousBookmarkButtonHelp: String {
        guard let track = currentTrack,
              let bookmark = BookmarkNavigation.previousBookmark(in: currentTrackBookmarks, trackID: track.id, before: controller.currentTime) else {
            return currentTrackBookmarks.isEmpty ? "Add a bookmark to jump between bookmarks" : "No earlier bookmark"
        }
        return "Jump back to \(bookmark.title) at \(TimeFormatting.clock(bookmark.time))"
    }

    @discardableResult
    public func jumpToNextBookmark() -> Bool {
        guard let track = currentTrack,
              let bookmark = BookmarkNavigation.nextBookmark(in: currentTrackBookmarks, trackID: track.id, after: controller.currentTime) else {
            return false
        }
        return seek(to: bookmark.time)
    }

    @discardableResult
    public func jumpToPreviousBookmark() -> Bool {
        guard let track = currentTrack,
              let bookmark = BookmarkNavigation.previousBookmark(in: currentTrackBookmarks, trackID: track.id, before: controller.currentTime) else {
            return false
        }
        return seek(to: bookmark.time)
    }
}
