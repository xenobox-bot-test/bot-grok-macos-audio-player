import XCTest
@testable import AudioPlayerCore

final class TranscriptQuoteExportTests: XCTestCase {
    private let cues = [
        TranscriptCue(id: 0, startTime: 1, endTime: 4, text: "Welcome back to the show"),
        TranscriptCue(id: 1, startTime: 65.9, endTime: 69, text: "Today we talk\nabout sleep"),
        TranscriptCue(id: 2, startTime: 3723, endTime: 3726, text: "Thanks for listening")
    ]

    func testClockShowsMinutesAndAddsHoursPastOneHour() {
        XCTAssertEqual(TranscriptQuoteExport.clock(0), "0:00")
        XCTAssertEqual(TranscriptQuoteExport.clock(65.9), "1:05")
        XCTAssertEqual(TranscriptQuoteExport.clock(3723), "1:02:03")
        XCTAssertEqual(TranscriptQuoteExport.clock(-4), "0:00")
        XCTAssertEqual(TranscriptQuoteExport.clock(.nan), "0:00")
        XCTAssertEqual(TranscriptQuoteExport.clock(.infinity), "0:00")
    }

    func testMultilineCueTextIsFlattenedIntoOneLine() {
        XCTAssertEqual(TranscriptQuoteExport.flattenedText("Today we talk\n  about sleep\n\n"), "Today we talk about sleep")
        XCTAssertEqual(TranscriptQuoteExport.flattenedText("a\r\nb"), "a b")
    }

    func testPlainExportListsTitleThenTimestampedLines() {
        XCTAssertEqual(
            TranscriptQuoteExport.export(cues: cues, trackTitle: "Episode", style: .plain),
            """
            Episode

            [0:01] Welcome back to the show
            [1:05] Today we talk about sleep
            [1:02:03] Thanks for listening
            """
        )
    }

    func testMarkdownExportBoldsTitleAndQuotesEachLine() {
        XCTAssertEqual(
            TranscriptQuoteExport.export(cues: cues, trackTitle: "Episode", style: .markdown),
            """
            **Episode**

            > [0:01] Welcome back to the show
            > [1:05] Today we talk about sleep
            > [1:02:03] Thanks for listening
            """
        )
    }

    func testExportWithoutTitleOmitsHeadingAndBlankLine() {
        XCTAssertEqual(
            TranscriptQuoteExport.export(cues: [cues[0]], trackTitle: "  ", style: .plain),
            "[0:01] Welcome back to the show"
        )
        XCTAssertEqual(
            TranscriptQuoteExport.export(cues: [cues[0]], trackTitle: nil, style: .markdown),
            "> [0:01] Welcome back to the show"
        )
    }

    func testExportOfNoCuesIsEmpty() {
        XCTAssertEqual(TranscriptQuoteExport.export(cues: [], trackTitle: "Episode", style: .plain), "")
        XCTAssertEqual(TranscriptQuoteExport.export(cues: [], trackTitle: "Episode", style: .markdown), "")
    }

    func testSingleQuoteCarriesTimestampAndEpisodeTitle() {
        XCTAssertEqual(
            TranscriptQuoteExport.quote(cue: cues[1], trackTitle: "Episode", style: .plain),
            "[1:05] Today we talk about sleep — Episode"
        )
        XCTAssertEqual(
            TranscriptQuoteExport.quote(cue: cues[1], trackTitle: "Episode", style: .markdown),
            "> [1:05] Today we talk about sleep\n> — Episode"
        )
        XCTAssertEqual(
            TranscriptQuoteExport.quote(cue: cues[0], trackTitle: nil, style: .plain),
            "[0:01] Welcome back to the show"
        )
    }

    func testCueWithoutTextKeepsOnlyItsTimestamp() {
        let blank = TranscriptCue(id: 9, startTime: 30, endTime: 31, text: "  \n ")
        XCTAssertEqual(TranscriptQuoteExport.line(for: blank, style: .plain), "[0:30]")
        XCTAssertEqual(TranscriptQuoteExport.line(for: blank, style: .markdown), "> [0:30]")
    }

    func testCopiedStatusNamesCountScopeAndFormat() {
        XCTAssertEqual(TranscriptQuoteExport.copiedLinesStatus(count: 1, matchingOnly: false, style: .plain), "Copied 1 line")
        XCTAssertEqual(TranscriptQuoteExport.copiedLinesStatus(count: 4, matchingOnly: false, style: .plain), "Copied 4 lines")
        XCTAssertEqual(TranscriptQuoteExport.copiedLinesStatus(count: 2, matchingOnly: true, style: .plain), "Copied 2 matching lines")
        XCTAssertEqual(TranscriptQuoteExport.copiedLinesStatus(count: 1, matchingOnly: true, style: .markdown), "Copied 1 matching line as Markdown")
        XCTAssertEqual(TranscriptQuoteExport.copiedLinesStatus(count: 3, matchingOnly: false, style: .markdown), "Copied 3 lines as Markdown")
    }
}
