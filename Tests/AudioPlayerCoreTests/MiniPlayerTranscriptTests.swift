import XCTest
@testable import AudioPlayerCore

final class MiniPlayerTranscriptTests: XCTestCase {
    private let cues = [
        TranscriptCue(id: 0, startTime: 1, endTime: 4, text: "Welcome back to the show"),
        TranscriptCue(id: 1, startTime: 65, endTime: 69, text: "Today we talk\nabout sleep"),
        TranscriptCue(id: 2, startTime: 3725, endTime: 3729, text: "Sleep helps memory"),
    ]

    func testRowsShowClockTimesAndMarkTheFollowedLine() {
        let rows = MiniPlayerTranscriptList.rows(cues: cues, search: "", currentCueID: 1)
        XCTAssertEqual(rows.map(\.timeText), ["0:01", "1:05", "1:02:05"])
        XCTAssertEqual(rows.map(\.isCurrent), [false, true, false])
        XCTAssertEqual(rows[1].jumpHelp, "Jump to 1:05")
    }

    func testMultiLineCuesBecomeOneLine() {
        XCTAssertEqual(MiniPlayerTranscriptList.singleLine("Today we talk\n  about sleep\n"), "Today we talk about sleep")
        let rows = MiniPlayerTranscriptList.rows(cues: cues, search: "", currentCueID: nil)
        XCTAssertEqual(rows[1].text, "Today we talk about sleep")
        XCTAssertFalse(rows.contains { $0.isCurrent })
    }

    func testSearchKeepsOnlyMatchingLinesIgnoringCase() {
        let rows = MiniPlayerTranscriptList.rows(cues: cues, search: "SLEEP", currentCueID: 2)
        XCTAssertEqual(rows.map(\.cueID), [1, 2])
        XCTAssertEqual(rows.map(\.isCurrent), [false, true])
    }

    func testCountTextShowsFilteredAndTotalLines() {
        XCTAssertEqual(MiniPlayerTranscriptText.countText(visible: 3, total: 3), "3 lines")
        XCTAssertEqual(MiniPlayerTranscriptText.countText(visible: 1, total: 1), "1 line")
        XCTAssertEqual(MiniPlayerTranscriptText.countText(visible: 2, total: 3), "2 of 3 lines")
    }

    func testEmptyTextExplainsMissingUnreadableAndEmptyTranscripts() {
        XCTAssertEqual(MiniPlayerTranscriptList.emptyText(status: .loaded, hasTrack: false, totalCount: 3, search: ""), MiniPlayerTranscriptText.noTrack)
        XCTAssertEqual(MiniPlayerTranscriptList.emptyText(status: .missing, hasTrack: true, totalCount: 0, search: ""), MiniPlayerTranscriptText.missing)
        XCTAssertEqual(MiniPlayerTranscriptList.emptyText(status: .unreadable, hasTrack: true, totalCount: 0, search: ""), MiniPlayerTranscriptText.unreadable)
        XCTAssertEqual(MiniPlayerTranscriptList.emptyText(status: .empty, hasTrack: true, totalCount: 0, search: ""), MiniPlayerTranscriptText.emptyFile)
        XCTAssertNil(MiniPlayerTranscriptList.emptyText(status: .loaded, hasTrack: true, totalCount: 3, search: "  "))
    }

    func testEmptyTextForASearchWithoutMatchesQuotesTheSearch() {
        XCTAssertEqual(
            MiniPlayerTranscriptList.emptyText(status: .loaded, hasTrack: true, totalCount: 3, search: " ocean "),
            "No transcript lines match \u{201C}ocean\u{201D}"
        )
    }

    func testCopyTextPutsEachLineAfterItsTimestamp() {
        let rows = MiniPlayerTranscriptList.rows(cues: cues, search: "sleep", currentCueID: nil)
        XCTAssertEqual(MiniPlayerTranscriptList.copyText(rows: rows), "[1:05] Today we talk about sleep\n[1:02:05] Sleep helps memory")
    }

    func testButtonHelpDependsOnTrackAndTranscript() {
        XCTAssertEqual(MiniPlayerTranscriptText.buttonHelp(hasTranscript: true, hasTrack: false), MiniPlayerTranscriptText.noTrack)
        XCTAssertEqual(MiniPlayerTranscriptText.buttonHelp(hasTranscript: false, hasTrack: true), MiniPlayerTranscriptText.missing)
        XCTAssertEqual(MiniPlayerTranscriptText.buttonHelp(hasTranscript: true, hasTrack: true), "Transcript: follow, search and jump to lines")
    }
}
