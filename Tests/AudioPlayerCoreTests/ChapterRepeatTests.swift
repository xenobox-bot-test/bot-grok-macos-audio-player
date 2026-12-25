import XCTest
@testable import AudioPlayerCore

final class ChapterRepeatTests: XCTestCase {
    private let trackID = UUID()

    private func chapters() -> [Chapter] {
        [
            Chapter(trackID: trackID, title: "Intro", startTime: 0),
            Chapter(trackID: trackID, title: "Interview", startTime: 60),
            Chapter(trackID: trackID, title: "Outro", startTime: 240)
        ]
    }

    func testPlannerUsesTheChapterUnderThePlayheadAndTheNextChapterStart() {
        let range = ChapterRepeatPlanner.range(chapters: chapters(), trackID: trackID, at: 90, duration: 300)
        XCTAssertEqual(range?.chapterStart, 60)
        XCTAssertEqual(range?.chapterEnd, 240)
        XCTAssertEqual(range?.chapterTitle, "Interview")
        XCTAssertEqual(range?.displayTitle, "Interview")
    }

    func testPlannerEndsTheLastChapterAtTheTrackDuration() {
        let range = ChapterRepeatPlanner.range(chapters: chapters(), trackID: trackID, at: 280, duration: 300)
        XCTAssertEqual(range?.chapterStart, 240)
        XCTAssertEqual(range?.chapterEnd, 300)
        XCTAssertEqual(range?.endsTrack(duration: 300), true)
    }

    func testPlannerNamesTheSectionBeforeTheFirstChapter() {
        let later = [Chapter(trackID: trackID, title: "News", startTime: 30)]
        let range = ChapterRepeatPlanner.range(chapters: later, trackID: trackID, at: 10, duration: 300)
        XCTAssertEqual(range?.chapterStart, 0)
        XCTAssertEqual(range?.chapterEnd, 30)
        XCTAssertNil(range?.chapterTitle)
        XCTAssertEqual(range?.displayTitle, "the start of the track")
    }

    func testPlannerReturnsNothingWithoutChaptersOrDuration() {
        XCTAssertNil(ChapterRepeatPlanner.range(chapters: [], trackID: trackID, at: 10, duration: 300))
        XCTAssertNil(ChapterRepeatPlanner.range(chapters: chapters(), trackID: trackID, at: 10, duration: 0))
        XCTAssertNil(ChapterRepeatPlanner.range(chapters: chapters(), trackID: UUID(), at: 10, duration: 300))
    }

    func testPlannerRejectsAChapterShorterThanTheMinimumLength() {
        let tiny = [
            Chapter(trackID: trackID, title: "Intro", startTime: 0),
            Chapter(trackID: trackID, title: "Blip", startTime: 100),
            Chapter(trackID: trackID, title: "Rest", startTime: 100.2)
        ]
        XCTAssertNil(ChapterRepeatPlanner.range(chapters: tiny, trackID: trackID, at: 100.1, duration: 300))
    }

    func testKeepingAChapterFollowsItsNewEndWhenTheNextChapterMoves() {
        var edited = chapters()
        edited.append(Chapter(trackID: trackID, title: "Break", startTime: 150))
        let kept = ChapterRepeatPlanner.range(chapters: edited, keepingChapterStartingAt: 60, trackID: trackID, duration: 300)
        XCTAssertEqual(kept?.chapterStart, 60)
        XCTAssertEqual(kept?.chapterEnd, 150)
    }

    func testKeepingAChapterThatWasRemovedReturnsNothing() {
        let remaining = chapters().filter { $0.title != "Interview" }
        XCTAssertNil(ChapterRepeatPlanner.range(chapters: remaining, keepingChapterStartingAt: 60, trackID: trackID, duration: 300))
    }

    func testRangeContainsTimesFromItsStartUpToButNotIncludingItsEnd() {
        let range = ChapterRepeatRange(trackID: trackID, chapterStart: 60, chapterEnd: 240, chapterTitle: "Interview")
        XCTAssertTrue(range.contains(60))
        XCTAssertTrue(range.contains(239.9))
        XCTAssertFalse(range.contains(240))
        XCTAssertFalse(range.contains(30))
        XCTAssertFalse(range.contains(.nan))
    }

    func testLoopBackTargetIsTheChapterStartOnlyOnceTheEndIsReached() {
        var repeatState = ChapterRepeat()
        let range = ChapterRepeatRange(trackID: trackID, chapterStart: 60, chapterEnd: 240, chapterTitle: "Interview")
        XCTAssertTrue(repeatState.start(range))
        XCTAssertTrue(repeatState.isActive)
        XCTAssertNil(repeatState.loopBackTarget(at: 239, trackID: trackID))
        XCTAssertEqual(repeatState.loopBackTarget(at: 240, trackID: trackID), 60)
        XCTAssertEqual(repeatState.loopBackTarget(at: 250, trackID: trackID), 60)
        XCTAssertNil(repeatState.loopBackTarget(at: 250, trackID: UUID()))
    }

    func testStartingATooShortRangeFailsAndClearingResetsTheLoopCount() {
        var repeatState = ChapterRepeat()
        XCTAssertFalse(repeatState.start(ChapterRepeatRange(trackID: trackID, chapterStart: 10, chapterEnd: 10.2, chapterTitle: nil)))
        XCTAssertFalse(repeatState.isActive)
        XCTAssertTrue(repeatState.start(ChapterRepeatRange(trackID: trackID, chapterStart: 0, chapterEnd: 60, chapterTitle: "Intro")))
        repeatState.recordLoop()
        XCTAssertEqual(repeatState.completedLoopCount, 1)
        repeatState.clear()
        XCTAssertFalse(repeatState.isActive)
        XCTAssertEqual(repeatState.completedLoopCount, 0)
    }

    func testTrackChangeClearsTheRepeatOnlyForAnotherTrack() {
        var repeatState = ChapterRepeat()
        repeatState.start(ChapterRepeatRange(trackID: trackID, chapterStart: 0, chapterEnd: 60, chapterTitle: "Intro"))
        repeatState.clearIfTrackChanged(to: trackID)
        XCTAssertTrue(repeatState.isActive)
        repeatState.clearIfTrackChanged(to: UUID())
        XCTAssertFalse(repeatState.isActive)
    }

    func testRestartAfterTrackEndOnlyAppliesWhenTheRepeatedChapterEndsTheTrack() {
        var repeatState = ChapterRepeat()
        repeatState.start(ChapterRepeatRange(trackID: trackID, chapterStart: 60, chapterEnd: 240, chapterTitle: "Interview"))
        XCTAssertFalse(repeatState.restartsAfterTrackEnd(trackID: trackID, duration: 300))
        repeatState.start(ChapterRepeatRange(trackID: trackID, chapterStart: 240, chapterEnd: 300, chapterTitle: "Outro"))
        XCTAssertTrue(repeatState.restartsAfterTrackEnd(trackID: trackID, duration: 300))
        XCTAssertFalse(repeatState.restartsAfterTrackEnd(trackID: UUID(), duration: 300))
    }
}
