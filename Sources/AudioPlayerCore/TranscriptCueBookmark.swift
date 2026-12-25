import Foundation

public enum TranscriptCueBookmark {
    public static func title(for cue: TranscriptCue) -> String {
        Bookmark.normalizedTitle(cue.text, for: cue.startTime)
    }

    public static func normalizedTime(_ time: TimeInterval) -> TimeInterval {
        time.isFinite ? max(0, time) : 0
    }

    public static func bookmark(for cue: TranscriptCue, in bookmarks: [Bookmark]) -> Bookmark? {
        let time = normalizedTime(cue.startTime)
        return bookmarks.first { $0.time == time }
    }

    public static func bookmarkedCueIDs(in cues: [TranscriptCue], bookmarks: [Bookmark]) -> Set<Int> {
        let times = Set(bookmarks.map(\.time))
        guard !times.isEmpty else { return [] }
        return Set(cues.filter { times.contains(normalizedTime($0.startTime)) }.map(\.id))
    }

    public static func bookmarkedCues(in cues: [TranscriptCue], bookmarks: [Bookmark]) -> [TranscriptCue] {
        let ids = bookmarkedCueIDs(in: cues, bookmarks: bookmarks)
        guard !ids.isEmpty else { return [] }
        return cues.filter { ids.contains($0.id) }
    }

    public static func bookmarkedLinesSummary(visibleCount: Int, bookmarkedCount: Int, searchActive: Bool) -> String {
        if visibleCount == 0 {
            if bookmarkedCount == 0 { return "No bookmarked lines" }
            return searchActive ? "No bookmarked lines match" : "No bookmarked lines"
        }
        let noun = visibleCount == 1 ? "bookmarked line" : "bookmarked lines"
        if searchActive { return "\(visibleCount) matching \(noun)" }
        return "\(visibleCount) \(noun)"
    }

    public static func noVisibleLinesText(bookmarkedOnly: Bool, bookmarkedCount: Int, searchActive: Bool) -> String {
        guard bookmarkedOnly else { return "No lines match" }
        if bookmarkedCount == 0 { return "No bookmarked lines yet. Bookmark a transcript line to see it here" }
        if searchActive { return "No bookmarked lines match this search" }
        return "No bookmarked lines yet. Bookmark a transcript line to see it here"
    }
}
