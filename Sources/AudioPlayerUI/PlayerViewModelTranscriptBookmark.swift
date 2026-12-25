import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public func bookmark(forTranscriptCue cue: TranscriptCue) -> Bookmark? {
        guard currentTrackTranscriptCues.contains(cue) else { return nil }
        return TranscriptCueBookmark.bookmark(for: cue, in: currentTrackBookmarks)
    }

    public func hasBookmark(forTranscriptCue cue: TranscriptCue) -> Bool {
        bookmark(forTranscriptCue: cue) != nil
    }

    public var bookmarkedTranscriptCueIDs: Set<Int> {
        TranscriptCueBookmark.bookmarkedCueIDs(in: currentTrackTranscriptCues, bookmarks: currentTrackBookmarks)
    }

    public func transcriptCueBookmarkActionTitle(for cue: TranscriptCue) -> String {
        hasBookmark(forTranscriptCue: cue) ? "Remove Bookmark from This Line" : "Bookmark This Line"
    }

    public var canBookmarkCurrentTranscriptLine: Bool {
        activeTranscriptCue != nil
    }

    public var currentTranscriptLineBookmarkActionTitle: String {
        guard let cue = activeTranscriptCue else { return "Bookmark Current Line" }
        return hasBookmark(forTranscriptCue: cue) ? "Remove Bookmark from Current Line" : "Bookmark Current Line"
    }

    @discardableResult
    public func bookmarkTranscriptCue(_ cue: TranscriptCue) -> Bookmark? {
        guard let track = currentTrack, currentTrackTranscriptCues.contains(cue) else { return nil }
        if let existing = bookmark(forTranscriptCue: cue) { return existing }
        return addBookmark(forTrackID: track.id, at: TranscriptCueBookmark.normalizedTime(cue.startTime), title: TranscriptCueBookmark.title(for: cue))
    }

    @discardableResult
    public func toggleBookmark(forTranscriptCue cue: TranscriptCue) -> Bool {
        guard currentTrackTranscriptCues.contains(cue) else { return false }
        if let existing = bookmark(forTranscriptCue: cue) {
            return removeBookmark(id: existing.id)
        }
        return bookmarkTranscriptCue(cue) != nil
    }

    @discardableResult
    public func toggleBookmarkForCurrentTranscriptLine() -> Bool {
        guard let cue = activeTranscriptCue else { return false }
        return toggleBookmark(forTranscriptCue: cue)
    }
}
