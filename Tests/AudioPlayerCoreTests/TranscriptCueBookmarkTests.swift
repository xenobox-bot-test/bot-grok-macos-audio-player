import XCTest
@testable import AudioPlayerCore

final class TranscriptCueBookmarkTests: XCTestCase {
    private let trackID = UUID()

    private func cue(_ id: Int, _ start: TimeInterval, _ end: TimeInterval, _ text: String) -> TranscriptCue {
        TranscriptCue(id: id, startTime: start, endTime: end, text: text)
    }

    func testBookmarkTitleUsesTheCueTextOnOneLine() {
        XCTAssertEqual(TranscriptCueBookmark.title(for: cue(0, 6, 9, "Today we talk\nabout   sleep")), "Today we talk about sleep")
    }

    func testBlankCueTextFallsBackToTheDefaultBookmarkTitle() {
        XCTAssertEqual(TranscriptCueBookmark.title(for: cue(0, 65, 70, "  \n ")), "Bookmark 1:05")
    }

    func testBookmarkMatchesOnlyTheCueThatStartsAtTheBookmarkTime() {
        let bookmarks = [Bookmark(trackID: trackID, title: "Sleep", time: 6)]
        XCTAssertEqual(TranscriptCueBookmark.bookmark(for: cue(1, 6, 9, "Sleep"), in: bookmarks)?.title, "Sleep")
        XCTAssertNil(TranscriptCueBookmark.bookmark(for: cue(2, 7, 9, "Later"), in: bookmarks))
    }

    func testBookmarkedCueIDsListEveryCueStartingAtABookmark() {
        let cues = [cue(0, 1, 4, "A"), cue(1, 6, 9, "B"), cue(2, 12, 15, "C")]
        let bookmarks = [Bookmark(trackID: trackID, time: 12), Bookmark(trackID: trackID, time: 1), Bookmark(trackID: trackID, time: 30)]
        XCTAssertEqual(TranscriptCueBookmark.bookmarkedCueIDs(in: cues, bookmarks: bookmarks), [0, 2])
        XCTAssertTrue(TranscriptCueBookmark.bookmarkedCueIDs(in: cues, bookmarks: []).isEmpty)
    }

    func testNonFiniteCueStartIsTreatedAsTheBeginning() {
        let bookmarks = [Bookmark(trackID: trackID, time: 0)]
        XCTAssertNotNil(TranscriptCueBookmark.bookmark(for: cue(0, .nan, 1, "Start"), in: bookmarks))
    }

    func testBookmarkedCuesKeepTranscriptOrderOfLinesThatStartAtABookmark() {
        let cues = [cue(0, 1, 4, "A"), cue(1, 6, 9, "B"), cue(2, 12, 15, "C")]
        let bookmarks = [Bookmark(trackID: trackID, time: 12), Bookmark(trackID: trackID, time: 1)]
        XCTAssertEqual(TranscriptCueBookmark.bookmarkedCues(in: cues, bookmarks: bookmarks).map(\.id), [0, 2])
        XCTAssertTrue(TranscriptCueBookmark.bookmarkedCues(in: cues, bookmarks: []).isEmpty)
        XCTAssertTrue(TranscriptCueBookmark.bookmarkedCues(in: cues, bookmarks: [Bookmark(trackID: trackID, time: 7)]).isEmpty)
    }

    func testBookmarkedLinesSummaryCountsVisibleBookmarkedLines() {
        XCTAssertEqual(TranscriptCueBookmark.bookmarkedLinesSummary(visibleCount: 1, bookmarkedCount: 1, searchActive: false), "1 bookmarked line")
        XCTAssertEqual(TranscriptCueBookmark.bookmarkedLinesSummary(visibleCount: 3, bookmarkedCount: 3, searchActive: false), "3 bookmarked lines")
        XCTAssertEqual(TranscriptCueBookmark.bookmarkedLinesSummary(visibleCount: 2, bookmarkedCount: 3, searchActive: true), "2 matching bookmarked lines")
        XCTAssertEqual(TranscriptCueBookmark.bookmarkedLinesSummary(visibleCount: 0, bookmarkedCount: 0, searchActive: false), "No bookmarked lines")
        XCTAssertEqual(TranscriptCueBookmark.bookmarkedLinesSummary(visibleCount: 0, bookmarkedCount: 2, searchActive: true), "No bookmarked lines match")
    }

    func testNoVisibleLinesTextGuidesTheListenerToBookmarkALine() {
        XCTAssertEqual(TranscriptCueBookmark.noVisibleLinesText(bookmarkedOnly: false, bookmarkedCount: 0, searchActive: true), "No lines match")
        XCTAssertEqual(TranscriptCueBookmark.noVisibleLinesText(bookmarkedOnly: true, bookmarkedCount: 0, searchActive: false), "No bookmarked lines yet. Bookmark a transcript line to see it here")
        XCTAssertEqual(TranscriptCueBookmark.noVisibleLinesText(bookmarkedOnly: true, bookmarkedCount: 2, searchActive: true), "No bookmarked lines match this search")
    }
}
