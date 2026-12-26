import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    public var miniPlayerTranscriptBookmarkedCueIDs: Set<Int> {
        bookmarkedTranscriptCueIDs
    }

    public var miniPlayerTranscriptJournalSavedCueIDs: Set<Int> {
        MiniPlayerTranscriptSaving.journalSavedCueIDs(
            in: currentTrackTranscriptCues,
            trackID: currentTrack?.id,
            entries: listeningJournal
        )
    }

    public func isMiniPlayerTranscriptRowBookmarked(_ row: MiniPlayerTranscriptRow) -> Bool {
        miniPlayerTranscriptBookmarkedCueIDs.contains(row.cueID)
    }

    public func isMiniPlayerTranscriptRowSavedToJournal(_ row: MiniPlayerTranscriptRow) -> Bool {
        miniPlayerTranscriptJournalSavedCueIDs.contains(row.cueID)
    }

    public func canSaveMiniPlayerTranscriptRow(_ row: MiniPlayerTranscriptRow) -> Bool {
        guard let cue = currentTrackTranscriptCues.first(where: { $0.id == row.cueID }) else { return false }
        return MiniPlayerTranscriptSaving.hasSavableText(cue)
    }

    public var canSaveCurrentMiniPlayerTranscriptLine: Bool {
        guard let line = miniPlayerTranscriptCurrentLine else { return false }
        return canSaveMiniPlayerTranscriptRow(line)
    }

    public func miniPlayerTranscriptRowBookmarkTitle(_ row: MiniPlayerTranscriptRow) -> String {
        isMiniPlayerTranscriptRowBookmarked(row) ? "Bookmarked" : MiniPlayerTranscriptText.bookmarkLineTitle
    }

    public func miniPlayerTranscriptRowJournalTitle(_ row: MiniPlayerTranscriptRow) -> String {
        isMiniPlayerTranscriptRowSavedToJournal(row) ? "In Journal" : MiniPlayerTranscriptText.saveLineToJournalTitle
    }

    private func miniPlayerTranscriptCue(forSaving row: MiniPlayerTranscriptRow) -> TranscriptCue? {
        guard currentTrack != nil else {
            miniPlayerTranscriptStatusText = MiniPlayerTranscriptText.noTrack
            return nil
        }
        guard let cue = currentTrackTranscriptCues.first(where: { $0.id == row.cueID }) else {
            miniPlayerTranscriptStatusText = MiniPlayerTranscriptText.foreignLine
            return nil
        }
        guard MiniPlayerTranscriptSaving.hasSavableText(cue) else {
            miniPlayerTranscriptStatusText = MiniPlayerTranscriptText.blankLine
            return nil
        }
        return cue
    }

    @discardableResult
    public func bookmarkMiniPlayerTranscriptRow(_ row: MiniPlayerTranscriptRow) -> Bool {
        defer { touch() }
        guard let cue = miniPlayerTranscriptCue(forSaving: row), let track = currentTrack else { return false }
        let timeText = MiniPlayerTimeText.clock(cue.startTime)
        if hasBookmark(forTranscriptCue: cue) {
            miniPlayerTranscriptStatusText = MiniPlayerTranscriptText.alreadyBookmarkedStatus(timeText: timeText)
            return false
        }
        guard addBookmark(
            forTrackID: track.id,
            at: TranscriptCueBookmark.normalizedTime(cue.startTime),
            title: MiniPlayerTranscriptSaving.bookmarkLabel(for: cue)
        ) != nil else {
            miniPlayerTranscriptStatusText = MiniPlayerTranscriptText.bookmarkFailed
            return false
        }
        miniPlayerTranscriptStatusText = MiniPlayerTranscriptText.bookmarkedStatus(timeText: timeText)
        return true
    }

    @discardableResult
    public func saveMiniPlayerTranscriptRowToJournal(_ row: MiniPlayerTranscriptRow) -> Bool {
        defer { touch() }
        guard let cue = miniPlayerTranscriptCue(forSaving: row), let track = currentTrack else { return false }
        let timeText = MiniPlayerTimeText.clock(cue.startTime)
        if MiniPlayerTranscriptSaving.journalEntry(for: cue, trackID: track.id, in: listeningJournal) != nil {
            miniPlayerTranscriptStatusText = MiniPlayerTranscriptText.alreadyInJournalStatus(timeText: timeText)
            return false
        }
        guard addListeningJournalEntry(
            text: MiniPlayerTranscriptSaving.journalQuote(for: cue),
            day: currentDate(),
            trackID: track.id,
            position: TranscriptCueBookmark.normalizedTime(cue.startTime)
        ) != nil else {
            miniPlayerTranscriptStatusText = listeningJournalErrorText ?? MiniPlayerTranscriptText.blankLine
            return false
        }
        miniPlayerTranscriptStatusText = MiniPlayerTranscriptText.savedToJournalStatus(timeText: timeText)
        return true
    }

    @discardableResult
    public func bookmarkCurrentMiniPlayerTranscriptLine() -> Bool {
        guard let line = miniPlayerTranscriptCurrentLine else {
            miniPlayerTranscriptStatusText = currentTrack == nil ? MiniPlayerTranscriptText.noTrack : MiniPlayerTranscriptText.noCurrentLine
            touch()
            return false
        }
        return bookmarkMiniPlayerTranscriptRow(line)
    }

    @discardableResult
    public func saveCurrentMiniPlayerTranscriptLineToJournal() -> Bool {
        guard let line = miniPlayerTranscriptCurrentLine else {
            miniPlayerTranscriptStatusText = currentTrack == nil ? MiniPlayerTranscriptText.noTrack : MiniPlayerTranscriptText.noCurrentLine
            touch()
            return false
        }
        return saveMiniPlayerTranscriptRowToJournal(line)
    }
}
