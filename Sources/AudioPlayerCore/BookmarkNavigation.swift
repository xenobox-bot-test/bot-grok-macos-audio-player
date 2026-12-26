import Foundation

public enum BookmarkNavigation {
    public static let restartThreshold: TimeInterval = 3
    static let landingTolerance: TimeInterval = 0.05

    public static func ordered(_ bookmarks: [Bookmark], trackID: UUID) -> [Bookmark] {
        bookmarks
            .filter { $0.trackID == trackID }
            .sorted { lhs, rhs in
                if lhs.time != rhs.time { return lhs.time < rhs.time }
                return lhs.id.uuidString < rhs.id.uuidString
            }
    }

    public static func nextBookmark(in bookmarks: [Bookmark], trackID: UUID, after time: TimeInterval) -> Bookmark? {
        let safeTime = time.isFinite ? max(0, time) : 0
        return ordered(bookmarks, trackID: trackID).first { $0.time > safeTime + landingTolerance }
    }

    public static func previousBookmark(
        in bookmarks: [Bookmark],
        trackID: UUID,
        before time: TimeInterval,
        restartThreshold: TimeInterval = restartThreshold
    ) -> Bookmark? {
        let ordered = ordered(bookmarks, trackID: trackID)
        let safeTime = time.isFinite ? max(0, time) : 0
        guard let latestPassed = ordered.last(where: { $0.time <= safeTime + landingTolerance }) else { return nil }
        if safeTime - latestPassed.time > restartThreshold {
            return latestPassed
        }
        return ordered.last { $0.time < latestPassed.time }
    }

    public static func passedBookmark(in bookmarks: [Bookmark], trackID: UUID, at time: TimeInterval) -> Bookmark? {
        let safeTime = time.isFinite ? max(0, time) : 0
        return ordered(bookmarks, trackID: trackID).last { $0.time <= safeTime + landingTolerance }
    }

    public static func positionText(in bookmarks: [Bookmark], trackID: UUID, at time: TimeInterval) -> String? {
        let ordered = ordered(bookmarks, trackID: trackID)
        guard !ordered.isEmpty else { return nil }
        guard let passed = passedBookmark(in: ordered, trackID: trackID, at: time),
              let index = ordered.firstIndex(of: passed) else {
            return "Before the first of \(ordered.count) \(ordered.count == 1 ? "bookmark" : "bookmarks")"
        }
        return "Bookmark \(index + 1) of \(ordered.count): \(passed.title)"
    }

    public static func jumpText(for bookmark: Bookmark) -> String {
        "Jumped to \(bookmark.title) at \(clock(bookmark.time))"
    }

    public static func clock(_ time: TimeInterval) -> String {
        let total = Int(max(0, time.isFinite ? time : 0).rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }
}
