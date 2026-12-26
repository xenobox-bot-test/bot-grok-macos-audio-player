import XCTest
@testable import AudioPlayerCore

final class MiniPlayerTranscriptSavingTests: XCTestCase {
    private let trackID = UUID()
    private let otherTrackID = UUID()

    func testBookmarkLabelCollapsesLineBreaksAndWhitespace() {
        let cue = TranscriptCue(id: 0, startTime: 65, endTime: 69, text: "  Today we talk\n   about   sleep  ")
        XCTAssertEqual(MiniPlayerTranscriptSaving.bookmarkLabel(for: cue), "Today we talk about sleep")
    }

    func testBookmarkLabelTruncatesLongLinesAtAWordBoundary() {
        let text = "This sentence keeps going well past the bookmark label limit so it must be shortened"
        let cue = TranscriptCue(id: 0, startTime: 1, endTime: 4, text: text)
        let label = MiniPlayerTranscriptSaving.bookmarkLabel(for: cue)
        XCTAssertLessThanOrEqual(label.count, MiniPlayerTranscriptSaving.bookmarkLabelLimit)
        XCTAssertTrue(label.hasSuffix("\u{2026}"))
        XCTAssertTrue(text.hasPrefix(String(label.dropLast())))
        XCTAssertFalse(String(label.dropLast()).hasSuffix(" "))
        let next = text.dropFirst(label.count - 1)
        XCTAssertTrue(next.hasPrefix(" "))
    }

    func testBookmarkLabelOfAShortLineIsUnchanged() {
        XCTAssertEqual(MiniPlayerTranscriptSaving.truncated("Short line", limit: 60), "Short line")
    }

    func testBookmarkLabelOfABlankLineFallsBackToTheDefaultBookmarkTitle() {
        let cue = TranscriptCue(id: 0, startTime: 65, endTime: 69, text: " \n  ")
        XCTAssertFalse(MiniPlayerTranscriptSaving.hasSavableText(cue))
        XCTAssertEqual(MiniPlayerTranscriptSaving.bookmarkLabel(for: cue), Bookmark.defaultTitle(for: 65))
    }

    func testJournalQuoteWrapsTheCleanedLineInQuotationMarks() {
        let cue = TranscriptCue(id: 1, startTime: 65, endTime: 69, text: "Today we talk\nabout sleep")
        XCTAssertEqual(MiniPlayerTranscriptSaving.journalQuote(for: cue), "\u{201C}Today we talk about sleep\u{201D}")
    }

    func testJournalEntryMatchesOnlyTheSameTrackPositionAndQuote() {
        let cue = TranscriptCue(id: 1, startTime: 65, endTime: 69, text: "Today we talk about sleep")
        let quote = MiniPlayerTranscriptSaving.journalQuote(for: cue)
        let saved = ListeningJournalEntry(dayKey: "2026-12-27", text: quote, trackID: trackID, position: 65)
        let otherTrack = ListeningJournalEntry(dayKey: "2026-12-27", text: quote, trackID: otherTrackID, position: 65)
        let otherTime = ListeningJournalEntry(dayKey: "2026-12-27", text: quote, trackID: trackID, position: 72)
        let plainNote = ListeningJournalEntry(dayKey: "2026-12-27", text: "Today we talk about sleep", trackID: trackID, position: 65)
        XCTAssertEqual(MiniPlayerTranscriptSaving.journalEntry(for: cue, trackID: trackID, in: [otherTrack, otherTime, plainNote, saved])?.id, saved.id)
        XCTAssertNil(MiniPlayerTranscriptSaving.journalEntry(for: cue, trackID: trackID, in: [otherTrack, otherTime, plainNote]))
    }

    func testJournalSavedCueIDsMarkOnlyLinesSavedFromThisEpisode() {
        let cues = [
            TranscriptCue(id: 0, startTime: 1, endTime: 4, text: "Welcome back to the show"),
            TranscriptCue(id: 1, startTime: 65, endTime: 69, text: "Today we talk about sleep"),
            TranscriptCue(id: 2, startTime: 72, endTime: 75, text: "Sleep helps memory"),
        ]
        let entries = [
            ListeningJournalEntry(dayKey: "2026-12-27", text: MiniPlayerTranscriptSaving.journalQuote(for: cues[1]), trackID: trackID, position: 65),
            ListeningJournalEntry(dayKey: "2026-12-27", text: MiniPlayerTranscriptSaving.journalQuote(for: cues[2]), trackID: otherTrackID, position: 72),
            ListeningJournalEntry(dayKey: "2026-12-27", text: MiniPlayerTranscriptSaving.journalQuote(for: cues[0]), trackID: trackID),
        ]
        XCTAssertEqual(MiniPlayerTranscriptSaving.journalSavedCueIDs(in: cues, trackID: trackID, entries: entries), [1])
        XCTAssertEqual(MiniPlayerTranscriptSaving.journalSavedCueIDs(in: cues, trackID: nil, entries: entries), [])
    }

    func testStatusTextsNameTheSavedMoment() {
        XCTAssertEqual(MiniPlayerTranscriptText.bookmarkedStatus(timeText: "1:23"), "Bookmarked at 1:23")
        XCTAssertEqual(MiniPlayerTranscriptText.alreadyBookmarkedStatus(timeText: "1:23"), "Already bookmarked at 1:23")
        XCTAssertEqual(MiniPlayerTranscriptText.savedToJournalStatus(timeText: "1:23"), "Saved to Journal at 1:23")
        XCTAssertEqual(MiniPlayerTranscriptText.alreadyInJournalStatus(timeText: "1:23"), "Already in the Journal at 1:23")
    }
}
