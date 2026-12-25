import XCTest
@testable import AudioPlayerCore

final class ChapterRemainingTests: XCTestCase {
    private let trackID = UUID()
    private let otherTrackID = UUID()

    private func chapters() -> [Chapter] {
        [
            Chapter(trackID: trackID, title: "Intro", startTime: 0),
            Chapter(trackID: trackID, title: "Main Topic", startTime: 60),
            Chapter(trackID: trackID, title: "Wrap Up", startTime: 240),
            Chapter(trackID: otherTrackID, title: "Other", startTime: 10)
        ]
    }

    func testRemainingRunsUntilTheNextChapterStarts() throws {
        let remaining = try XCTUnwrap(ChapterRemaining.calculate(chapters: chapters(), trackID: trackID, position: 20, duration: 300, rate: 1))
        XCTAssertEqual(remaining.chapter.title, "Intro")
        XCTAssertEqual(remaining.chapterNumber, 1)
        XCTAssertEqual(remaining.chapterCount, 3)
        XCTAssertEqual(remaining.chapterEnd, 60)
        XCTAssertEqual(remaining.nextChapterTitle, "Main Topic")
        XCTAssertEqual(remaining.mediaSecondsLeft, 40)
        XCTAssertEqual(remaining.listeningSecondsLeft, 40)
        XCTAssertFalse(remaining.endsAtOutroSkip)
    }

    func testLastChapterRunsUntilTheTrackDuration() throws {
        let remaining = try XCTUnwrap(ChapterRemaining.calculate(chapters: chapters(), trackID: trackID, position: 270, duration: 300, rate: 1))
        XCTAssertEqual(remaining.chapter.title, "Wrap Up")
        XCTAssertEqual(remaining.chapterNumber, 3)
        XCTAssertNil(remaining.nextChapterTitle)
        XCTAssertEqual(remaining.listeningSecondsLeft, 30)
    }

    func testFasterPlaybackShortensTheListeningTimeLeft() throws {
        let remaining = try XCTUnwrap(ChapterRemaining.calculate(chapters: chapters(), trackID: trackID, position: 60, duration: 300, rate: 2))
        XCTAssertEqual(remaining.chapter.title, "Main Topic")
        XCTAssertEqual(remaining.mediaSecondsLeft, 180)
        XCTAssertEqual(remaining.listeningSecondsLeft, 90)
    }

    func testSlowerPlaybackLengthensTheListeningTimeLeft() throws {
        let remaining = try XCTUnwrap(ChapterRemaining.calculate(chapters: chapters(), trackID: trackID, position: 60, duration: 300, rate: 0.5))
        XCTAssertEqual(remaining.listeningSecondsLeft, 360)
    }

    func testSilenceInsideTheChapterIsLeftOutOnlyWhenSilenceSkippingIsOn() throws {
        let ranges = [SilenceRange(start: 80, end: 100), SilenceRange(start: 230, end: 260)]
        let on = try XCTUnwrap(ChapterRemaining.calculate(chapters: chapters(), trackID: trackID, position: 60, duration: 300, rate: 1, silenceSkippingEnabled: true, silenceRanges: ranges))
        XCTAssertEqual(on.skippedSilenceSeconds, 30)
        XCTAssertEqual(on.listeningSecondsLeft, 150)
        let off = try XCTUnwrap(ChapterRemaining.calculate(chapters: chapters(), trackID: trackID, position: 60, duration: 300, rate: 1, silenceSkippingEnabled: false, silenceRanges: ranges))
        XCTAssertEqual(off.skippedSilenceSeconds, 0)
        XCTAssertEqual(off.listeningSecondsLeft, 180)
    }

    func testSilenceAlreadyPassedAndSilenceAfterTheChapterDoNotCount() {
        let ranges = [SilenceRange(start: 10, end: 50), SilenceRange(start: 250, end: 280)]
        XCTAssertEqual(ChapterRemaining.skippedSilenceSeconds(from: 60, to: 240, ranges: ranges), 0)
    }

    func testSilenceAroundTheCurrentPositionCountsOnlyThePartStillAhead() {
        let ranges = [SilenceRange(start: 50, end: 70)]
        XCTAssertEqual(ChapterRemaining.skippedSilenceSeconds(from: 60, to: 240, ranges: ranges), 10)
    }

    func testOverlappingSilenceRangesAreCountedOnce() {
        let ranges = [SilenceRange(start: 100, end: 130), SilenceRange(start: 120, end: 140)]
        XCTAssertEqual(ChapterRemaining.skippedSilenceSeconds(from: 60, to: 240, ranges: ranges), 40)
    }

    func testOutroSkipEndsTheLastChapterEarly() throws {
        let remaining = try XCTUnwrap(ChapterRemaining.calculate(chapters: chapters(), trackID: trackID, position: 250, duration: 300, rate: 1, outroSeconds: 30))
        XCTAssertTrue(remaining.endsAtOutroSkip)
        XCTAssertEqual(remaining.chapterEnd, 270)
        XCTAssertEqual(remaining.listeningSecondsLeft, 20)
        XCTAssertNil(remaining.nextChapterTitle)
    }

    func testPositionInsideTheOutroKeepsCountingToTheChapterEnd() throws {
        let remaining = try XCTUnwrap(ChapterRemaining.calculate(chapters: chapters(), trackID: trackID, position: 280, duration: 300, rate: 1, outroSeconds: 30, keepsPositionInsideOutro: true))
        XCTAssertFalse(remaining.endsAtOutroSkip)
        XCTAssertEqual(remaining.listeningSecondsLeft, 20)
    }

    func testIntroSkipAtTheStartMovesTheCountPastTheIntro() throws {
        let remaining = try XCTUnwrap(ChapterRemaining.calculate(chapters: chapters(), trackID: trackID, position: 0, duration: 300, rate: 1, introSeconds: 30))
        XCTAssertEqual(remaining.chapter.title, "Intro")
        XCTAssertEqual(remaining.listeningSecondsLeft, 30)
    }

    func testIntroSkipThatLandsInALaterChapterReportsThatChapter() throws {
        let remaining = try XCTUnwrap(ChapterRemaining.calculate(chapters: chapters(), trackID: trackID, position: 0, duration: 300, rate: 1, introSeconds: 90))
        XCTAssertEqual(remaining.chapter.title, "Main Topic")
        XCTAssertEqual(remaining.listeningSecondsLeft, 150)
    }

    func testNoRemainingBeforeTheFirstChapterStarts() {
        let late = [Chapter(trackID: trackID, title: "Late Start", startTime: 30)]
        XCTAssertNil(ChapterRemaining.calculate(chapters: late, trackID: trackID, position: 10, duration: 300, rate: 1))
    }

    func testNoRemainingWithoutChaptersOrDuration() {
        XCTAssertNil(ChapterRemaining.calculate(chapters: [], trackID: trackID, position: 10, duration: 300, rate: 1))
        XCTAssertNil(ChapterRemaining.calculate(chapters: chapters(), trackID: trackID, position: 10, duration: 0, rate: 1))
        XCTAssertNil(ChapterRemaining.calculate(chapters: chapters(), trackID: otherTrackID, position: 300, duration: 300, rate: 1))
    }

    func testPlayerTextShowsTimeLeftAndFinishClock() {
        XCTAssertEqual(
            ChapterRemainingFormatting.playerText(listeningSeconds: 754, finishClock: "6:10 PM", isPlaying: true),
            "12 min 34 sec left in chapter · Ends 6:10 PM"
        )
        XCTAssertEqual(
            ChapterRemainingFormatting.playerText(listeningSeconds: 754, finishClock: "6:10 PM", isPlaying: false),
            "12 min 34 sec left in chapter · Ends 6:10 PM if resumed"
        )
        XCTAssertEqual(ChapterRemainingFormatting.rowText(listeningSeconds: 45), "45 sec left")
    }

    func testDetailTextNamesTheChapterAndWhatComesNext() throws {
        let remaining = try XCTUnwrap(ChapterRemaining.calculate(chapters: chapters(), trackID: trackID, position: 60, duration: 300, rate: 1, silenceSkippingEnabled: true, silenceRanges: [SilenceRange(start: 100, end: 110)]))
        XCTAssertEqual(
            ChapterRemainingFormatting.detailText(remaining, isPlaying: false),
            "Chapter 2 of 3: Main Topic, 2 min 50 sec of listening left, then Wrap Up, 10 sec of silence skipped, counted from now as if playback resumes"
        )
        let outro = try XCTUnwrap(ChapterRemaining.calculate(chapters: chapters(), trackID: trackID, position: 250, duration: 300, rate: 1, outroSeconds: 30))
        XCTAssertEqual(
            ChapterRemainingFormatting.detailText(outro, isPlaying: true),
            "Chapter 3 of 3: Wrap Up, 20 sec of listening left, this chapter ends early at the show outro skip"
        )
    }
}
