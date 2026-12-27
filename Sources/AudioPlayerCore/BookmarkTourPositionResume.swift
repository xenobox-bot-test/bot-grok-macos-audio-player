import Foundation

public struct BookmarkTourPositionResume: Equatable, Sendable {
    public var position: TimeInterval
    public var remainingSeconds: TimeInterval

    public var isFinished: Bool {
        remainingSeconds <= 0.001
    }
}

public extension BookmarkTourRecapStop {
    var hasSavedPosition: Bool {
        (playback == .interrupted || playback == .listening) && pausedAtTime != nil
    }

    var savedPositionDescription: String? {
        guard hasSavedPosition, let pausedAtTime else { return nil }
        let stopped = "Stopped at \(AllBookmarksLog.clock(pausedAtTime))"
        guard let remainingSeconds else { return stopped }
        let displayed = remainingSeconds.isFinite && remainingSeconds > 0 ? remainingSeconds.rounded(.up) : 0
        return stopped + ", \(AllBookmarksLog.clock(displayed)) remaining"
    }

    func positionResume(
        bookmarkTime currentBookmarkTime: TimeInterval,
        leadIn: Int,
        duration: TimeInterval,
        defaultSeconds: TimeInterval
    ) -> BookmarkTourPositionResume? {
        guard hasSavedPosition, let saved = pausedAtTime else { return nil }
        let bookmark = currentBookmarkTime.isFinite ? max(0, currentBookmarkTime) : 0
        let start = max(0, bookmark - Double(max(0, leadIn)))
        let full = defaultSeconds.isFinite ? min(600, max(0, defaultSeconds)) : 30

        guard saved.isFinite, saved >= 0,
              let left = remainingSeconds, left.isFinite else {
            return BookmarkTourPositionResume(position: start, remainingSeconds: full)
        }
        guard left > 0 else {
            return BookmarkTourPositionResume(position: start, remainingSeconds: 0)
        }

        var position = saved
        var remaining = min(left, 600)
        if let originalStart = playbackStartTime, originalStart.isFinite, originalStart >= 0 {
            let maximumEnd = originalStart + 600
            if saved >= maximumEnd {
                return BookmarkTourPositionResume(position: start, remainingSeconds: 0)
            }
            remaining = min(remaining, maximumEnd - saved)
        }
        if saved < start {
            let end = saved + remaining
            position = start
            remaining = end > start ? end - start : full
        }
        if duration.isFinite && duration > 0 {
            if position >= duration - 0.05 {
                return BookmarkTourPositionResume(position: duration, remainingSeconds: 0)
            }
            remaining = min(remaining, duration - position)
        }
        return BookmarkTourPositionResume(position: position, remainingSeconds: max(0, remaining))
    }
}
