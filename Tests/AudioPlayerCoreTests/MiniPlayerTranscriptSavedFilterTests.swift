import XCTest
@testable import AudioPlayerCore

final class MiniPlayerTranscriptSavedFilterTests: XCTestCase {
    private let rows = [
        MiniPlayerTranscriptRow(cueID: 0, startTime: 1, timeText: "0:01", text: "Welcome back to the show", isCurrent: false),
        MiniPlayerTranscriptRow(cueID: 1, startTime: 65, timeText: "1:05", text: "Today we talk about sleep", isCurrent: true),
        MiniPlayerTranscriptRow(cueID: 2, startTime: 72, timeText: "1:12", text: "Sleep helps memory", isCurrent: false),
        MiniPlayerTranscriptRow(cueID: 3, startTime: 78, timeText: "1:18", text: "Thanks for listening", isCurrent: false),
    ]

    func testFilterTitlesAndOrderMatchTheSegmentedControl() {
        XCTAssertEqual(MiniPlayerTranscriptSavedFilter.allCases, [.all, .saved, .bookmarked, .inJournal])
        XCTAssertEqual(MiniPlayerTranscriptSavedFilter.allCases.map(\.title), ["All", "Saved", "Bookmarked", "In Journal"])
        XCTAssertEqual(MiniPlayerTranscriptText.filterTitle(.saved, count: 2), "Saved (2)")
    }

    func testEachFilterKeepsOnlyTheLinesItNames() {
        let bookmarked: Set<Int> = [1]
        let journal: Set<Int> = [2, 3]
        XCTAssertEqual(MiniPlayerTranscriptList.filtered(rows: rows, filter: .all, bookmarkedCueIDs: bookmarked, journalCueIDs: journal).map(\.cueID), [0, 1, 2, 3])
        XCTAssertEqual(MiniPlayerTranscriptList.filtered(rows: rows, filter: .saved, bookmarkedCueIDs: bookmarked, journalCueIDs: journal).map(\.cueID), [1, 2, 3])
        XCTAssertEqual(MiniPlayerTranscriptList.filtered(rows: rows, filter: .bookmarked, bookmarkedCueIDs: bookmarked, journalCueIDs: journal).map(\.cueID), [1])
        XCTAssertEqual(MiniPlayerTranscriptList.filtered(rows: rows, filter: .inJournal, bookmarkedCueIDs: bookmarked, journalCueIDs: journal).map(\.cueID), [2, 3])
    }

    func testSavedFilterCountsALineSavedBothWaysOnlyOnce() {
        XCTAssertEqual(MiniPlayerTranscriptList.filterCount(rows: rows, filter: .saved, bookmarkedCueIDs: [1, 2], journalCueIDs: [2]), 2)
        XCTAssertEqual(MiniPlayerTranscriptList.filterCount(rows: rows, filter: .all, bookmarkedCueIDs: [], journalCueIDs: []), 4)
    }

    func testFilterAppliesToTheSearchResultsItReceives() {
        let searched = MiniPlayerTranscriptList.rows(
            cues: [
                TranscriptCue(id: 0, startTime: 1, endTime: 4, text: "Welcome back to the show"),
                TranscriptCue(id: 1, startTime: 65, endTime: 69, text: "Today we talk about sleep"),
                TranscriptCue(id: 2, startTime: 72, endTime: 75, text: "Sleep helps memory"),
                TranscriptCue(id: 3, startTime: 78, endTime: 81, text: "Thanks for listening"),
            ],
            search: "sleep",
            currentCueID: nil
        )
        let visible = MiniPlayerTranscriptList.filtered(rows: searched, filter: .bookmarked, bookmarkedCueIDs: [0, 2], journalCueIDs: [])
        XCTAssertEqual(visible.map(\.cueID), [2])
        XCTAssertEqual(MiniPlayerTranscriptList.copyText(rows: visible), "[1:12] Sleep helps memory")
    }

    func testEmptyFilterExplainsWhichSavedLinesAreMissing() {
        XCTAssertEqual(
            MiniPlayerTranscriptList.emptyText(status: .loaded, hasTrack: true, totalCount: 4, search: "", filter: .saved, searchMatchCount: 4),
            "No saved transcript lines"
        )
        XCTAssertEqual(
            MiniPlayerTranscriptList.emptyText(status: .loaded, hasTrack: true, totalCount: 4, search: "", filter: .bookmarked, searchMatchCount: 4),
            "No bookmarked transcript lines"
        )
        XCTAssertEqual(
            MiniPlayerTranscriptList.emptyText(status: .loaded, hasTrack: true, totalCount: 4, search: "", filter: .inJournal, searchMatchCount: 4),
            "No transcript lines are in the Journal"
        )
        XCTAssertEqual(
            MiniPlayerTranscriptList.emptyText(status: .loaded, hasTrack: true, totalCount: 4, search: " sleep ", filter: .inJournal, searchMatchCount: 2),
            "No transcript lines are in the Journal match \u{201C}sleep\u{201D}"
        )
    }

    func testSearchWithNoMatchesKeepsTheSearchMessageEvenUnderAFilter() {
        XCTAssertEqual(
            MiniPlayerTranscriptList.emptyText(status: .loaded, hasTrack: true, totalCount: 4, search: "ocean", filter: .saved, searchMatchCount: 0),
            "No transcript lines match \u{201C}ocean\u{201D}"
        )
        XCTAssertNil(MiniPlayerTranscriptList.emptyText(status: .loaded, hasTrack: true, totalCount: 4, search: "", filter: .all, searchMatchCount: 4))
        XCTAssertEqual(
            MiniPlayerTranscriptList.emptyText(status: .missing, hasTrack: true, totalCount: 0, search: "", filter: .saved, searchMatchCount: 0),
            MiniPlayerTranscriptText.missing
        )
        XCTAssertEqual(
            MiniPlayerTranscriptList.emptyText(status: .loaded, hasTrack: false, totalCount: 0, search: "", filter: .bookmarked, searchMatchCount: 0),
            MiniPlayerTranscriptText.noTrack
        )
    }

    func testSaveRecordIsPresentOnlyOnItsTrackWhileTheItemExists() {
        let trackID = UUID()
        let otherTrackID = UUID()
        let bookmarkID = UUID()
        let entryID = UUID()
        let bookmark = MiniPlayerTranscriptSaveRecord(kind: .bookmark, itemID: bookmarkID, trackID: trackID, timeText: "1:05")
        let journal = MiniPlayerTranscriptSaveRecord(kind: .journal, itemID: entryID, trackID: trackID, timeText: "1:12")
        XCTAssertTrue(bookmark.isStillPresent(trackID: trackID, bookmarkIDs: [bookmarkID], journalEntryIDs: []))
        XCTAssertFalse(bookmark.isStillPresent(trackID: trackID, bookmarkIDs: [], journalEntryIDs: [bookmarkID]))
        XCTAssertFalse(bookmark.isStillPresent(trackID: otherTrackID, bookmarkIDs: [bookmarkID], journalEntryIDs: []))
        XCTAssertFalse(bookmark.isStillPresent(trackID: nil, bookmarkIDs: [bookmarkID], journalEntryIDs: []))
        XCTAssertTrue(journal.isStillPresent(trackID: trackID, bookmarkIDs: [], journalEntryIDs: [entryID]))
        XCTAssertFalse(journal.isStillPresent(trackID: trackID, bookmarkIDs: [entryID], journalEntryIDs: []))
    }

    func testUndoTextsNameTheSavedMoment() {
        XCTAssertEqual(MiniPlayerTranscriptText.undoneBookmarkStatus(timeText: "1:05"), "Removed the bookmark at 1:05")
        XCTAssertEqual(MiniPlayerTranscriptText.undoneJournalStatus(timeText: "1:12"), "Removed the Journal entry at 1:12")
        XCTAssertEqual(MiniPlayerTranscriptText.undoSaveHelp(kind: .bookmark, timeText: "1:05"), "Undo the bookmark at 1:05")
        XCTAssertEqual(MiniPlayerTranscriptText.undoSaveHelp(kind: .journal, timeText: "1:12"), "Undo saving the line at 1:12 to the Journal")
    }
}
