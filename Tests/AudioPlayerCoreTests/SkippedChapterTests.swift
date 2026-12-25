import XCTest
@testable import AudioPlayerCore

final class SkippedChapterTests: XCTestCase {
    private let trackID = UUID()
    private let otherTrackID = UUID()

    private func chapter(_ title: String, _ start: TimeInterval, track: UUID? = nil) -> Chapter {
        Chapter(trackID: track ?? trackID, title: title, startTime: start)
    }

    private var episodeChapters: [Chapter] {
        [
            chapter("Intro", 0),
            chapter("Sponsor Read", 60),
            chapter("Interview", 120),
            chapter("Ad Break", 200),
            chapter("Outro Ad", 260)
        ]
    }

    func testMarkMatchesChapterAtTheSameStartOnTheSameTrack() {
        let mark = SkippedChapterMark(chapter: chapter("Sponsor Read", 60))
        XCTAssertTrue(mark.matches(chapter("Renamed", 60.01)))
        XCTAssertFalse(mark.matches(chapter("Sponsor Read", 61)))
        XCTAssertFalse(mark.matches(chapter("Sponsor Read", 60, track: otherTrackID)))
    }

    func testNegativeAndInfiniteStartTimesAreStoredAsZero() {
        XCTAssertEqual(SkippedChapterMark(trackID: trackID, startTime: -5).startTime, 0)
        XCTAssertEqual(SkippedChapterMark(trackID: trackID, startTime: .infinity).startTime, 0)
    }

    func testNormalizingDropsNearDuplicateMarksAndSortsByStart() {
        let marks = [
            SkippedChapterMark(trackID: trackID, startTime: 200),
            SkippedChapterMark(trackID: trackID, startTime: 60),
            SkippedChapterMark(trackID: trackID, startTime: 60.01)
        ]
        XCTAssertEqual(SkippedChapterLog.normalized(marks).map(\.startTime), [60, 200])
    }

    func testTogglingAddsThenRemovesTheChapterMark() {
        let sponsor = chapter("Sponsor Read", 60)
        let added = SkippedChapterLog.toggling(sponsor, in: [])
        XCTAssertTrue(SkippedChapterLog.contains(sponsor, in: added))
        let removed = SkippedChapterLog.toggling(sponsor, in: added)
        XCTAssertFalse(SkippedChapterLog.contains(sponsor, in: removed))
        XCTAssertTrue(removed.isEmpty)
    }

    func testDroppingMarksKeepsOnlyTracksStillPresent() {
        let marks = [
            SkippedChapterMark(trackID: trackID, startTime: 60),
            SkippedChapterMark(trackID: otherTrackID, startTime: 10)
        ]
        XCTAssertEqual(SkippedChapterLog.droppingMarks(notIn: [trackID], from: marks).map(\.trackID), [trackID])
    }

    func testNoTargetWhenPlayheadIsInAChapterThatIsNotSkipped() {
        let marks = [SkippedChapterMark(chapter: chapter("Sponsor Read", 60))]
        XCTAssertNil(ChapterSkipPlanner.target(at: 30, chapters: episodeChapters, trackID: trackID, marks: marks, duration: 300))
        XCTAssertNil(ChapterSkipPlanner.target(at: 150, chapters: episodeChapters, trackID: trackID, marks: marks, duration: 300))
    }

    func testNoTargetWithoutMarks() {
        XCTAssertNil(ChapterSkipPlanner.target(at: 70, chapters: episodeChapters, trackID: trackID, marks: [], duration: 300))
    }

    func testTargetInsideSkippedChapterIsTheNextChapterStart() throws {
        let marks = [SkippedChapterMark(chapter: chapter("Sponsor Read", 60))]
        let target = try XCTUnwrap(ChapterSkipPlanner.target(at: 60, chapters: episodeChapters, trackID: trackID, marks: marks, duration: 300))
        XCTAssertEqual(target.destination, 120)
        XCTAssertEqual(target.runStart, 60)
        XCTAssertFalse(target.finishesTrack)
        XCTAssertEqual(target.skippedTitles, ["Sponsor Read"])
        XCTAssertEqual(target.statusText, "Skipped Sponsor Read")
    }

    func testConsecutiveSkippedChaptersAreSkippedTogether() throws {
        let chapters = episodeChapters + [chapter("Second Ad", 230)]
        let marks = [
            SkippedChapterMark(chapter: chapter("Ad Break", 200)),
            SkippedChapterMark(chapter: chapter("Second Ad", 230))
        ]
        let target = try XCTUnwrap(ChapterSkipPlanner.target(at: 235, chapters: chapters, trackID: trackID, marks: marks, duration: 300))
        XCTAssertEqual(target.destination, 260)
        XCTAssertEqual(target.runStart, 200)
        XCTAssertEqual(target.skippedTitles, ["Ad Break", "Second Ad"])
        XCTAssertEqual(target.statusText, "Skipped Ad Break and 1 more chapter")
    }

    func testSkippedFinalChapterFinishesTheTrack() throws {
        let marks = [SkippedChapterMark(chapter: chapter("Outro Ad", 260))]
        let target = try XCTUnwrap(ChapterSkipPlanner.target(at: 280, chapters: episodeChapters, trackID: trackID, marks: marks, duration: 300))
        XCTAssertTrue(target.finishesTrack)
        XCTAssertEqual(target.destination, 300)
        XCTAssertEqual(target.statusText, "Skipped Outro Ad and finished the track")
    }

    func testMarksForAnotherTrackAreIgnored() {
        let marks = [SkippedChapterMark(trackID: otherTrackID, startTime: 60)]
        XCTAssertNil(ChapterSkipPlanner.target(at: 70, chapters: episodeChapters, trackID: trackID, marks: marks, duration: 300))
    }

    func testPlayheadBeforeTheFirstChapterHasNoTarget() {
        let chapters = [chapter("Late Start", 10), chapter("Sponsor Read", 60)]
        let marks = [SkippedChapterMark(chapter: chapter("Late Start", 10))]
        XCTAssertNil(ChapterSkipPlanner.target(at: 5, chapters: chapters, trackID: trackID, marks: marks, duration: 300))
    }

    func testMarksSurviveEncodingRoundTrip() throws {
        let marks = [SkippedChapterMark(trackID: trackID, startTime: 60)]
        let data = try JSONEncoder().encode(marks)
        XCTAssertEqual(try JSONDecoder().decode([SkippedChapterMark].self, from: data), marks)
    }
}
