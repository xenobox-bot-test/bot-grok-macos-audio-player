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
}
