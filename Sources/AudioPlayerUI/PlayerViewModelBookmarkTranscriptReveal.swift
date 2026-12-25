import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public func transcriptCue(forBookmark bookmark: Bookmark) -> TranscriptCue? {
        guard bookmark.trackID == currentTrack?.id else { return nil }
        return TranscriptBookmarkReveal.cue(forBookmarkTime: bookmark.time, in: currentTrackTranscriptCues)
    }

    public func canShowBookmarkInTranscript(_ bookmark: Bookmark) -> Bool {
        transcriptCue(forBookmark: bookmark) != nil
    }

    public var revealedTranscriptCueID: Int? {
        guard let reveal = transcriptReveal, reveal.trackID == currentTrack?.id else { return nil }
        guard visibleTranscriptCues.contains(where: { $0.id == reveal.cueID }) else { return nil }
        return reveal.cueID
    }

    @discardableResult
    public func showBookmarkInTranscript(_ bookmark: Bookmark) -> Bool {
        guard let track = currentTrack, let cue = transcriptCue(forBookmark: bookmark) else { return false }
        isTranscriptPanelPresented = true
        if TranscriptBookmarkReveal.searchHides(cue, query: transcriptSearchText) {
            clearTranscriptSearch()
        }
        if showsBookmarkedTranscriptLinesOnly, !bookmarkedTranscriptCueIDs.contains(cue.id) {
            showAllTranscriptLines()
        }
        transcriptMatchCursor = nil
        transcriptReveal = (track.id, cue.id)
        transcriptRevealRequest += 1
        return true
    }

    public func clearRevealedTranscriptCue() {
        transcriptReveal = nil
    }
}
