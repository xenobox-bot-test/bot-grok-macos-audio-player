import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var currentTrackTranscript: TranscriptDocument {
        guard let track = currentTrack else { return .missing }
        if let cached = transcriptsByTrackID[track.id] { return cached }
        let loaded = TranscriptSidecarLoader.load(beside: track.url)
        transcriptsByTrackID[track.id] = loaded
        return loaded
    }

    public var currentTrackTranscriptCues: [TranscriptCue] {
        currentTrackTranscript.cues
    }

    public var hasTranscriptForCurrentTrack: Bool {
        !currentTrackTranscriptCues.isEmpty
    }

    @discardableResult
    public func reloadTranscriptForCurrentTrack() -> TranscriptDocument {
        guard let track = currentTrack else { return .missing }
        transcriptsByTrackID[track.id] = nil
        transcriptMatchCursor = nil
        transcriptCopyRecord = nil
        let loaded = currentTrackTranscript
        touch()
        return loaded
    }

    public var activeTranscriptCue: TranscriptCue? {
        let cues = currentTrackTranscriptCues
        guard let index = TranscriptTimeline.activeCueIndex(in: cues, at: transcriptLookupTime) else { return nil }
        return cues[index]
    }

    public var followedTranscriptCueID: Int? {
        let cues = currentTrackTranscriptCues
        guard let index = TranscriptTimeline.cueIndexToFollow(in: cues, at: transcriptLookupTime) else { return nil }
        return cues[index].id
    }

    public var liveTranscriptCaptionText: String? {
        guard let cue = activeTranscriptCue else { return nil }
        return cue.text.replacingOccurrences(of: "\n", with: " ")
    }

    public var isTranscriptSearchActive: Bool {
        !TranscriptSearch.normalized(transcriptSearchText).isEmpty
    }

    public var visibleTranscriptCues: [TranscriptCue] {
        let matches = TranscriptSearch.matchingCues(in: currentTrackTranscriptCues, query: transcriptSearchText)
        guard showsBookmarkedTranscriptLinesOnly else { return matches }
        return TranscriptCueBookmark.bookmarkedCues(in: matches, bookmarks: currentTrackBookmarks)
    }

    public var canShowBookmarkedTranscriptLinesOnly: Bool {
        hasTranscriptForCurrentTrack
    }

    public var bookmarkedTranscriptLinesOnlyButtonTitle: String {
        showsBookmarkedTranscriptLinesOnly ? "Show All Transcript Lines" : "Show Bookmarked Lines Only"
    }

    public var isTranscriptLineFilterActive: Bool {
        isTranscriptSearchActive || showsBookmarkedTranscriptLinesOnly
    }

    public func toggleBookmarkedTranscriptLinesOnly() {
        showsBookmarkedTranscriptLinesOnly.toggle()
        transcriptMatchCursor = nil
    }

    public func showAllTranscriptLines() {
        showsBookmarkedTranscriptLinesOnly = false
        transcriptMatchCursor = nil
    }

    public var transcriptSearchSummaryText: String? {
        guard hasTranscriptForCurrentTrack else { return nil }
        let count = visibleTranscriptCues.count
        if showsBookmarkedTranscriptLinesOnly {
            if count > 0, let cursor = transcriptMatchCursor, cursor < count {
                return "Match \(cursor + 1) of \(count)"
            }
            return TranscriptCueBookmark.bookmarkedLinesSummary(
                visibleCount: count,
                bookmarkedCount: bookmarkedTranscriptCueIDs.count,
                searchActive: isTranscriptSearchActive
            )
        }
        guard isTranscriptSearchActive else { return nil }
        if count == 0 { return "No lines match" }
        if let cursor = transcriptMatchCursor, cursor < count {
            return "Match \(cursor + 1) of \(count)"
        }
        return count == 1 ? "1 matching line" : "\(count) matching lines"
    }

    public var transcriptPanelStatusText: String? {
        guard let track = currentTrack else { return "Play a track to see its transcript" }
        let document = currentTrackTranscript
        switch document.status {
        case .loaded:
            return nil
        case .missing:
            let stem = track.url.deletingPathExtension().lastPathComponent
            return "No transcript found. Put \(stem).srt or \(stem).vtt next to the audio file, then reload"
        case .unreadable:
            return "Could not read \(document.sourceFileName ?? "the transcript file")"
        case .empty:
            return "\(document.sourceFileName ?? "The transcript file") has no timed lines"
        }
    }

    public var transcriptSourceText: String? {
        let document = currentTrackTranscript
        guard document.status == .loaded, let name = document.sourceFileName else { return nil }
        let count = document.cues.count
        return "\(name), \(count) \(count == 1 ? "line" : "lines")"
    }

    public var transcriptNoVisibleLinesText: String {
        TranscriptCueBookmark.noVisibleLinesText(
            bookmarkedOnly: showsBookmarkedTranscriptLinesOnly,
            bookmarkedCount: bookmarkedTranscriptCueIDs.count,
            searchActive: isTranscriptSearchActive
        )
    }

    public func transcriptMatchRanges(in cue: TranscriptCue) -> [Range<String.Index>] {
        TranscriptSearch.matchRanges(in: cue.text, query: transcriptSearchText)
    }

    @discardableResult
    public func seek(toTranscriptCue cue: TranscriptCue) -> Bool {
        guard currentTrackTranscriptCues.contains(cue) else { return false }
        return seek(to: transcriptPlaybackTime(forCueTime: cue.startTime))
    }

    public var canJumpToNextTranscriptCue: Bool {
        TranscriptTimeline.nextCueStart(in: currentTrackTranscriptCues, after: transcriptLookupTime) != nil && canSeekWithinCurrentTrack
    }

    public var canJumpToPreviousTranscriptCue: Bool {
        TranscriptTimeline.previousCueStart(in: currentTrackTranscriptCues, before: transcriptLookupTime) != nil && canSeekWithinCurrentTrack
    }

    private var canSeekWithinCurrentTrack: Bool {
        switch state {
        case .playing, .paused, .stopped: return currentTrack != nil
        case .idle, .loading, .failed: return false
        }
    }

    @discardableResult
    public func jumpToNextTranscriptCue() -> Bool {
        guard canSeekWithinCurrentTrack,
              let start = TranscriptTimeline.nextCueStart(in: currentTrackTranscriptCues, after: transcriptLookupTime) else { return false }
        return seek(to: transcriptPlaybackTime(forCueTime: start))
    }

    @discardableResult
    public func jumpToPreviousTranscriptCue() -> Bool {
        guard canSeekWithinCurrentTrack,
              let start = TranscriptTimeline.previousCueStart(in: currentTrackTranscriptCues, before: transcriptLookupTime) else { return false }
        return seek(to: transcriptPlaybackTime(forCueTime: start))
    }

    public var canStepThroughTranscriptMatches: Bool {
        isTranscriptLineFilterActive && !visibleTranscriptCues.isEmpty
    }

    @discardableResult
    public func jumpToNextTranscriptMatch() -> Bool {
        stepTranscriptMatch(by: 1)
    }

    @discardableResult
    public func jumpToPreviousTranscriptMatch() -> Bool {
        stepTranscriptMatch(by: -1)
    }

    private func stepTranscriptMatch(by step: Int) -> Bool {
        let matches = visibleTranscriptCues
        guard isTranscriptLineFilterActive, !matches.isEmpty else { return false }
        let next: Int
        if let cursor = transcriptMatchCursor, cursor < matches.count {
            next = (cursor + step + matches.count) % matches.count
        } else if step > 0 {
            next = matches.firstIndex(where: { $0.endTime > transcriptLookupTime }) ?? 0
        } else {
            next = matches.lastIndex(where: { $0.startTime < transcriptLookupTime }) ?? matches.count - 1
        }
        transcriptMatchCursor = next
        guard canSeekWithinCurrentTrack else { return false }
        return seek(to: transcriptPlaybackTime(forCueTime: matches[next].startTime))
    }

    public var focusedTranscriptMatchCueID: Int? {
        guard canStepThroughTranscriptMatches, let cursor = transcriptMatchCursor else { return nil }
        let matches = visibleTranscriptCues
        guard cursor < matches.count else { return nil }
        return matches[cursor].id
    }

    public func clearTranscriptSearch() {
        transcriptSearchText = ""
        transcriptMatchCursor = nil
    }

    public func toggleTranscriptPanel() {
        isTranscriptPanelPresented.toggle()
    }
}
