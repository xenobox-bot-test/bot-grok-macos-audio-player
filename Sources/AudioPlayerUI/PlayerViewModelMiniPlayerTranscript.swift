import AppKit
import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    public var miniPlayerTranscriptPlaybackTime: TimeInterval {
        guard state == .stopped, currentTime <= 0, let trackID = currentTrack?.id else { return currentTime }
        return controller.resumeStore?.position(for: trackID) ?? currentTime
    }

    public var miniPlayerTranscriptLookupTime: TimeInterval {
        TranscriptTimingOffset.transcriptTime(playbackTime: miniPlayerTranscriptPlaybackTime, offset: currentTranscriptTimingOffset)
    }

    public var miniPlayerFollowedTranscriptCueID: Int? {
        let cues = currentTrackTranscriptCues
        guard let index = TranscriptTimeline.cueIndexToFollow(in: cues, at: miniPlayerTranscriptLookupTime) else { return nil }
        return cues[index].id
    }

    public var miniPlayerTranscriptSearchRows: [MiniPlayerTranscriptRow] {
        MiniPlayerTranscriptList.rows(
            cues: currentTrackTranscriptCues,
            search: miniPlayerTranscriptSearchText,
            currentCueID: miniPlayerFollowedTranscriptCueID
        )
    }

    public var miniPlayerTranscriptRows: [MiniPlayerTranscriptRow] {
        MiniPlayerTranscriptList.filtered(
            rows: miniPlayerTranscriptSearchRows,
            filter: miniPlayerTranscriptSavedFilter,
            bookmarkedCueIDs: miniPlayerTranscriptBookmarkedCueIDs,
            journalCueIDs: miniPlayerTranscriptJournalSavedCueIDs
        )
    }

    public func miniPlayerTranscriptFilterCount(_ filter: MiniPlayerTranscriptSavedFilter) -> Int {
        MiniPlayerTranscriptList.filterCount(
            rows: miniPlayerTranscriptSearchRows,
            filter: filter,
            bookmarkedCueIDs: miniPlayerTranscriptBookmarkedCueIDs,
            journalCueIDs: miniPlayerTranscriptJournalSavedCueIDs
        )
    }

    public func miniPlayerTranscriptFilterTitle(_ filter: MiniPlayerTranscriptSavedFilter) -> String {
        MiniPlayerTranscriptText.filterTitle(filter, count: miniPlayerTranscriptFilterCount(filter))
    }

    public var canShowAllMiniPlayerTranscriptLines: Bool {
        miniPlayerTranscriptSavedFilter != .all || !miniPlayerTranscriptSearchText.isEmpty
    }

    public func showAllMiniPlayerTranscriptLines() {
        miniPlayerTranscriptSavedFilter = .all
        miniPlayerTranscriptSearchText = ""
        touch()
    }

    public var miniPlayerTranscriptHasLines: Bool {
        currentTrack != nil && hasTranscriptForCurrentTrack
    }

    public var miniPlayerTranscriptIsHighlighted: Bool {
        miniPlayerTranscriptHasLines
    }

    public var miniPlayerTranscriptButtonHelp: String {
        MiniPlayerTranscriptText.buttonHelp(hasTranscript: hasTranscriptForCurrentTrack, hasTrack: currentTrack != nil)
    }

    public var miniPlayerTranscriptEpisodeText: String {
        guard let track = currentTrack else { return MiniPlayerTranscriptText.noTrack }
        return displayTitle(for: track)
    }

    public var miniPlayerTranscriptCountText: String {
        MiniPlayerTranscriptText.countText(visible: miniPlayerTranscriptRows.count, total: currentTrackTranscriptCues.count)
    }

    public var miniPlayerTranscriptEmptyText: String? {
        let rows = miniPlayerTranscriptRows
        guard rows.isEmpty else { return nil }
        return MiniPlayerTranscriptList.emptyText(
            status: currentTrackTranscript.status,
            hasTrack: currentTrack != nil,
            totalCount: currentTrackTranscriptCues.count,
            search: miniPlayerTranscriptSearchText,
            filter: miniPlayerTranscriptSavedFilter,
            searchMatchCount: miniPlayerTranscriptSearchRows.count
        )
    }

    public var miniPlayerTranscriptCurrentLine: MiniPlayerTranscriptRow? {
        guard let id = miniPlayerFollowedTranscriptCueID else { return nil }
        return MiniPlayerTranscriptList.rows(cues: currentTrackTranscriptCues, search: "", currentCueID: id).first { $0.cueID == id }
    }

    public var miniPlayerTranscriptCurrentLineText: String {
        guard miniPlayerTranscriptHasLines else { return "" }
        guard let line = miniPlayerTranscriptCurrentLine else { return MiniPlayerTranscriptText.noCurrentLine }
        return "\(line.timeText)  \(line.text)"
    }

    public var canJumpToCurrentMiniPlayerTranscriptLine: Bool {
        miniPlayerTranscriptCurrentLine != nil && canSeekWithinMiniPlayerTranscript
    }

    public var canCopyCurrentMiniPlayerTranscriptLine: Bool {
        miniPlayerTranscriptCurrentLine != nil
    }

    public var canCopyVisibleMiniPlayerTranscriptLines: Bool {
        !miniPlayerTranscriptRows.isEmpty
    }

    public var canReloadMiniPlayerTranscript: Bool {
        currentTrack != nil
    }

    private var canSeekWithinMiniPlayerTranscript: Bool {
        guard currentTrack != nil else { return false }
        switch state {
        case .playing, .paused, .stopped: return true
        case .idle, .loading, .failed: return false
        }
    }

    public var canJumpToNextMiniPlayerTranscriptLine: Bool {
        miniPlayerTranscriptHasLines && canSeekWithinMiniPlayerTranscript
            && TranscriptTimeline.nextCueStart(in: currentTrackTranscriptCues, after: miniPlayerTranscriptLookupTime) != nil
    }

    public var canJumpToPreviousMiniPlayerTranscriptLine: Bool {
        miniPlayerTranscriptHasLines && canSeekWithinMiniPlayerTranscript
            && TranscriptTimeline.previousCueStart(in: currentTrackTranscriptCues, before: miniPlayerTranscriptLookupTime) != nil
    }

    public func canJumpToMiniPlayerTranscriptRow(_ row: MiniPlayerTranscriptRow) -> Bool {
        canSeekWithinMiniPlayerTranscript && currentTrackTranscriptCues.contains { $0.id == row.cueID }
    }

    @discardableResult
    public func jumpToMiniPlayerTranscriptRow(_ row: MiniPlayerTranscriptRow) -> Bool {
        defer { touch() }
        guard let cue = currentTrackTranscriptCues.first(where: { $0.id == row.cueID }),
              canSeekWithinMiniPlayerTranscript,
              seek(toTranscriptCue: cue) else {
            miniPlayerTranscriptStatusText = MiniPlayerTranscriptText.jumpFailed
            return false
        }
        miniPlayerTranscriptStatusText = MiniPlayerTranscriptText.jumpedStatus(timeText: MiniPlayerTimeText.clock(cue.startTime))
        return true
    }

    @discardableResult
    public func jumpToCurrentMiniPlayerTranscriptLine() -> Bool {
        guard let line = miniPlayerTranscriptCurrentLine else {
            miniPlayerTranscriptStatusText = MiniPlayerTranscriptText.noCurrentLine
            touch()
            return false
        }
        return jumpToMiniPlayerTranscriptRow(line)
    }

    @discardableResult
    public func jumpToNextMiniPlayerTranscriptLine() -> Bool {
        defer { touch() }
        guard canJumpToNextMiniPlayerTranscriptLine,
              let start = TranscriptTimeline.nextCueStart(in: currentTrackTranscriptCues, after: miniPlayerTranscriptLookupTime),
              seek(to: transcriptPlaybackTime(forCueTime: start)) else {
            miniPlayerTranscriptStatusText = MiniPlayerTranscriptText.noNextLine
            return false
        }
        miniPlayerTranscriptStatusText = MiniPlayerTranscriptText.jumpedStatus(timeText: MiniPlayerTimeText.clock(currentTime))
        return true
    }

    @discardableResult
    public func jumpToPreviousMiniPlayerTranscriptLine() -> Bool {
        defer { touch() }
        guard canJumpToPreviousMiniPlayerTranscriptLine,
              let start = TranscriptTimeline.previousCueStart(in: currentTrackTranscriptCues, before: miniPlayerTranscriptLookupTime),
              seek(to: transcriptPlaybackTime(forCueTime: start)) else {
            miniPlayerTranscriptStatusText = MiniPlayerTranscriptText.noPreviousLine
            return false
        }
        miniPlayerTranscriptStatusText = MiniPlayerTranscriptText.jumpedStatus(timeText: MiniPlayerTimeText.clock(currentTime))
        return true
    }

    @discardableResult
    public func copyCurrentMiniPlayerTranscriptLine(to pasteboard: NSPasteboard = .general) -> Bool {
        defer { touch() }
        guard let line = miniPlayerTranscriptCurrentLine else {
            miniPlayerTranscriptStatusText = MiniPlayerTranscriptText.noCurrentLine
            return false
        }
        guard writeMiniPlayerTranscriptText(MiniPlayerTranscriptList.copyText(rows: [line]), to: pasteboard) else {
            miniPlayerTranscriptStatusText = MiniPlayerTranscriptText.copyFailed
            return false
        }
        miniPlayerTranscriptStatusText = MiniPlayerTranscriptText.copiedLineStatus(timeText: line.timeText)
        return true
    }

    @discardableResult
    public func copyVisibleMiniPlayerTranscriptLines(to pasteboard: NSPasteboard = .general) -> Bool {
        defer { touch() }
        let rows = miniPlayerTranscriptRows
        guard !rows.isEmpty else {
            miniPlayerTranscriptStatusText = MiniPlayerTranscriptText.noVisibleLines
            return false
        }
        guard writeMiniPlayerTranscriptText(MiniPlayerTranscriptList.copyText(rows: rows), to: pasteboard) else {
            miniPlayerTranscriptStatusText = MiniPlayerTranscriptText.copyFailed
            return false
        }
        miniPlayerTranscriptStatusText = MiniPlayerTranscriptText.copiedVisibleStatus(count: rows.count)
        return true
    }

    private func writeMiniPlayerTranscriptText(_ text: String, to pasteboard: NSPasteboard) -> Bool {
        pasteboard.clearContents()
        return pasteboard.setString(text, forType: .string)
    }

    @discardableResult
    public func reloadMiniPlayerTranscript() -> Bool {
        guard currentTrack != nil else {
            miniPlayerTranscriptStatusText = MiniPlayerTranscriptText.noTrack
            touch()
            return false
        }
        let loaded = reloadTranscriptForCurrentTrack()
        miniPlayerTranscriptStatusText = loaded.status == .loaded
            ? MiniPlayerTranscriptText.reloadedStatus(lineCount: loaded.cues.count)
            : MiniPlayerTranscriptList.emptyText(status: loaded.status, hasTrack: true, totalCount: loaded.cues.count, search: "")
        touch()
        return loaded.status == .loaded
    }

    public func clearMiniPlayerTranscriptSearch() {
        miniPlayerTranscriptSearchText = ""
    }

    public func dismissMiniPlayerTranscriptStatus() {
        miniPlayerTranscriptStatusText = nil
    }
}
