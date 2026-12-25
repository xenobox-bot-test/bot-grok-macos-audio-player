import Foundation

public enum TranscriptBookmarkReveal {
    public static func cue(forBookmarkTime time: TimeInterval, in cues: [TranscriptCue]) -> TranscriptCue? {
        guard time.isFinite else { return nil }
        let normalized = max(0, time)
        if let exact = cues.first(where: { TranscriptCueBookmark.normalizedTime($0.startTime) == normalized }) {
            return exact
        }
        guard let index = TranscriptTimeline.activeCueIndex(in: cues, at: normalized) else { return nil }
        return cues[index]
    }

    public static func searchHides(_ cue: TranscriptCue, query: String) -> Bool {
        TranscriptSearch.matchingCues(in: [cue], query: query).isEmpty
    }
}
