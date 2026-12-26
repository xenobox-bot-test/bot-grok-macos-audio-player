import XCTest
@testable import AudioPlayerCore

final class MiniPlayerSegmentLoopTests: XCTestCase {
    func testSettingARangeStoresBothPointsForTheTrack() {
        var loop = SegmentLoop()
        let trackID = UUID()
        XCTAssertTrue(loop.setRange(start: 30, end: 45, trackID: trackID))
        XCTAssertEqual(loop.start, 30)
        XCTAssertEqual(loop.end, 45)
        XCTAssertEqual(loop.trackID, trackID)
        XCTAssertTrue(loop.isActive)
    }

    func testSettingARangeShorterThanHalfASecondIsRejected() {
        var loop = SegmentLoop()
        XCTAssertFalse(loop.setRange(start: 30, end: 30.2, trackID: UUID()))
        XCTAssertFalse(loop.hasMarks)
    }

    func testRestoringOnlyTheStartLeavesTheLoopWaitingForB() {
        var loop = SegmentLoop()
        let trackID = UUID()
        loop.restoreStart(12, trackID: trackID)
        XCTAssertEqual(loop.start, 12)
        XCTAssertNil(loop.end)
        XCTAssertEqual(loop.trackID, trackID)
        XCTAssertFalse(loop.isActive)
    }

    func testRecentRangeEndsAtThePlayheadAndStartsTheChosenSecondsEarlier() {
        let range = MiniPlayerSegmentLoopMath.recentRange(currentTime: 100, seconds: 15, duration: 240)
        XCTAssertEqual(range?.start, 85)
        XCTAssertEqual(range?.end, 100)
    }

    func testRecentRangeNearTheStartBeginsAtZero() {
        let range = MiniPlayerSegmentLoopMath.recentRange(currentTime: 8, seconds: 30, duration: 240)
        XCTAssertEqual(range?.start, 0)
        XCTAssertEqual(range?.end, 8)
    }

    func testRecentRangeIsUnavailableBeforeHalfASecondHasPlayed() {
        XCTAssertNil(MiniPlayerSegmentLoopMath.recentRange(currentTime: 0.2, seconds: 15, duration: 240))
    }

    func testChapterRangeRunsFromTheCurrentChapterToTheNextOne() {
        let trackID = UUID()
        let chapters = [
            Chapter(trackID: trackID, title: "Intro", startTime: 0),
            Chapter(trackID: trackID, title: "Interview", startTime: 60),
            Chapter(trackID: trackID, title: "Outro", startTime: 180)
        ]
        let range = MiniPlayerSegmentLoopMath.chapterRange(chapters: chapters, trackID: trackID, at: 90, duration: 240)
        XCTAssertEqual(range?.start, 60)
        XCTAssertEqual(range?.end, 180)
        XCTAssertEqual(range?.title, "Interview")
    }

    func testLastChapterRangeRunsToTheEndOfTheTrack() {
        let trackID = UUID()
        let chapters = [
            Chapter(trackID: trackID, title: "Intro", startTime: 0),
            Chapter(trackID: trackID, title: "Outro", startTime: 180)
        ]
        let range = MiniPlayerSegmentLoopMath.chapterRange(chapters: chapters, trackID: trackID, at: 200, duration: 240)
        XCTAssertEqual(range?.start, 180)
        XCTAssertEqual(range?.end, 240)
    }

    func testPlayheadBeforeTheFirstChapterLoopsFromTheTrackStart() {
        let trackID = UUID()
        let chapters = [Chapter(trackID: trackID, title: "Interview", startTime: 60)]
        let range = MiniPlayerSegmentLoopMath.chapterRange(chapters: chapters, trackID: trackID, at: 10, duration: 240)
        XCTAssertEqual(range?.start, 0)
        XCTAssertEqual(range?.end, 60)
        XCTAssertNotNil(range)
        XCTAssertNil(range?.title ?? nil)
    }

    func testChapterRangeIsUnavailableWithoutChapters() {
        XCTAssertNil(MiniPlayerSegmentLoopMath.chapterRange(chapters: [], trackID: UUID(), at: 10, duration: 240))
    }

    func testRangeTextShowsPausedMarksAndActiveMarks() {
        let paused = MiniPlayerPausedSegmentLoop(trackID: UUID(), start: 30, end: 60)
        XCTAssertEqual(MiniPlayerSegmentLoopText.rangeText(start: nil, end: nil, paused: paused), "Paused, A 0:30  B 1:00")
        XCTAssertEqual(MiniPlayerSegmentLoopText.rangeText(start: 30, end: 60, paused: nil), "A 0:30  B 1:00")
        XCTAssertEqual(MiniPlayerSegmentLoopText.rangeText(start: nil, end: nil, paused: nil), "No loop set")
    }
}
