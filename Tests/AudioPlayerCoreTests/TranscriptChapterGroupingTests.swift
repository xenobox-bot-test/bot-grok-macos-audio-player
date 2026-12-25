import XCTest
@testable import AudioPlayerCore

final class TranscriptChapterGroupingTests: XCTestCase {
    private let trackID = UUID()

    private func chapter(_ title: String, at start: TimeInterval) -> Chapter {
        Chapter(trackID: trackID, title: title, startTime: start)
    }

    private func cue(_ id: Int, at start: TimeInterval) -> TranscriptCue {
        TranscriptCue(id: id, startTime: start, endTime: start + 3, text: "Line \(id)")
    }

    private var cues: [TranscriptCue] {
        [cue(0, at: 1), cue(1, at: 6), cue(2, at: 12), cue(3, at: 18)]
    }

    func testChapterStartingAtALinePutsItsHeaderAboveThatLine() {
        let intro = chapter("Intro", at: 1)
        let sleep = chapter("Sleep", at: 12)
        let layout = TranscriptChapterGrouping.layout(visibleCues: cues, chapters: [sleep, intro])
        XCTAssertEqual(layout.headers(beforeCueID: 0).map(\.title), ["Intro"])
        XCTAssertEqual(layout.headers(beforeCueID: 1), [])
        XCTAssertEqual(layout.headers(beforeCueID: 2).map(\.title), ["Sleep"])
        XCTAssertEqual(layout.headers(beforeCueID: 3), [])
        XCTAssertTrue(layout.trailingHeaders.isEmpty)
        XCTAssertEqual(layout.headerCount, 2)
    }

    func testChapterStartingBetweenLinesPutsItsHeaderAboveTheNextLine() {
        let middle = chapter("Middle", at: 9)
        let layout = TranscriptChapterGrouping.layout(visibleCues: cues, chapters: [middle])
        XCTAssertEqual(layout.headers(beforeCueID: 2).map(\.title), ["Middle"])
        XCTAssertEqual(layout.headerCount, 1)
    }

    func testChapterStartingBeforeTheFirstLinePutsItsHeaderAboveTheFirstLine() {
        let opening = chapter("Opening", at: 0)
        let layout = TranscriptChapterGrouping.layout(visibleCues: cues, chapters: [opening])
        XCTAssertEqual(layout.headers(beforeCueID: 0).map(\.chapterID), [opening.id])
    }

    func testSeveralChaptersBetweenTwoVisibleLinesStackAboveTheNextVisibleLine() {
        let visible = [cue(0, at: 1), cue(3, at: 18)]
        let chapters = [chapter("One", at: 6), chapter("Two", at: 12), chapter("Three", at: 15)]
        let layout = TranscriptChapterGrouping.layout(visibleCues: visible, chapters: chapters)
        XCTAssertEqual(layout.headers(beforeCueID: 3).map(\.title), ["One", "Two", "Three"])
        XCTAssertEqual(layout.headers(beforeCueID: 0), [])
    }

    func testChapterStartingAfterTheLastVisibleLineGoesBelowTheList() {
        let outro = chapter("Outro", at: 25)
        let layout = TranscriptChapterGrouping.layout(visibleCues: cues, chapters: [outro])
        XCTAssertEqual(layout.trailingHeaders.map(\.title), ["Outro"])
        XCTAssertTrue(layout.headersBeforeCueID.isEmpty)
    }

    func testChaptersSharingAStartTimeKeepTheirListedOrder() {
        let first = chapter("First", at: 6)
        let second = chapter("Second", at: 6)
        let layout = TranscriptChapterGrouping.layout(visibleCues: cues, chapters: [first, second])
        XCTAssertEqual(layout.headers(beforeCueID: 1).map(\.chapterID), [first.id, second.id])
    }

    func testNoChaptersOrNoVisibleLinesGivesNoHeaders() {
        XCTAssertEqual(TranscriptChapterGrouping.layout(visibleCues: cues, chapters: []), .empty)
        XCTAssertEqual(TranscriptChapterGrouping.layout(visibleCues: [], chapters: [chapter("Intro", at: 0)]), .empty)
    }

    func testChapterTitleForALineIsTheChapterPlayingWhenTheLineStarts() {
        let chapters = [chapter("Intro", at: 0), chapter("Sleep", at: 10)]
        XCTAssertEqual(TranscriptChapterGrouping.chapterTitle(for: cue(0, at: 1), chapters: chapters), "Intro")
        XCTAssertEqual(TranscriptChapterGrouping.chapterTitle(for: cue(2, at: 12), chapters: chapters), "Sleep")
        XCTAssertNil(TranscriptChapterGrouping.chapterTitle(for: cue(0, at: 1), chapters: [chapter("Late", at: 5)]))
    }

    func testTrailingChaptersAreOmittedWhenTheLastTranscriptLineIsNotVisible() {
        let outro = chapter("Outro", at: 25)
        let layout = TranscriptChapterGrouping.layout(visibleCues: [cue(0, at: 1)], chapters: [outro], includesTrailingChapters: false)
        XCTAssertTrue(layout.trailingHeaders.isEmpty)
        XCTAssertEqual(layout.headerCount, 0)
    }

    func testOmittingTrailingChaptersKeepsHeadersAboveVisibleLines() {
        let intro = chapter("Intro", at: 0)
        let outro = chapter("Outro", at: 25)
        let layout = TranscriptChapterGrouping.layout(visibleCues: [cue(0, at: 1)], chapters: [intro, outro], includesTrailingChapters: false)
        XCTAssertEqual(layout.headers(beforeCueID: 0).map(\.title), ["Intro"])
        XCTAssertTrue(layout.trailingHeaders.isEmpty)
    }
}
