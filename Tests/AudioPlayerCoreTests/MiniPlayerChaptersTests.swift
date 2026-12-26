import XCTest
@testable import AudioPlayerCore

final class MiniPlayerChaptersTests: XCTestCase {
    private let trackID = UUID()

    private func chapter(_ title: String, _ start: TimeInterval, trackID: UUID? = nil) -> Chapter {
        Chapter(trackID: trackID ?? self.trackID, title: title, startTime: start)
    }

    func testRowsFollowStartOrderAndMarkTheChapterUnderThePlayhead() {
        let later = chapter("Outro", 180)
        let first = chapter("Intro", 0)
        let middle = chapter("Interview", 60)
        let other = chapter("Other Track", 0, trackID: UUID())
        let rows = MiniPlayerChapterPicker.rows(
            chapters: [later, other, middle, first],
            trackID: trackID,
            position: 90,
            duration: 240,
            skippedIDs: []
        )
        XCTAssertEqual(rows.map(\.title), ["Intro", "Interview", "Outro"])
        XCTAssertEqual(rows.map(\.isCurrent), [false, true, false])
        XCTAssertEqual(rows.map(\.startText), ["0:00", "1:00", "3:00"])
    }

    func testCurrentChapterProgressRunsUntilTheNextChapterStarts() {
        let rows = MiniPlayerChapterPicker.rows(
            chapters: [chapter("Intro", 0), chapter("Interview", 60), chapter("Outro", 180)],
            trackID: trackID,
            position: 90,
            duration: 240,
            skippedIDs: []
        )
        let current = rows[1]
        XCTAssertEqual(current.progressFraction ?? -1, 0.25, accuracy: 0.0001)
        XCTAssertEqual(current.progressText, "0:30 of 2:00")
        XCTAssertNil(rows[0].progressFraction)
        XCTAssertNil(rows[2].progressText)
    }

    func testLastChapterProgressRunsUntilTheTrackEnds() {
        let rows = MiniPlayerChapterPicker.rows(
            chapters: [chapter("Intro", 0), chapter("Outro", 180)],
            trackID: trackID,
            position: 210,
            duration: 240,
            skippedIDs: []
        )
        XCTAssertEqual(rows[1].progressFraction ?? -1, 0.5, accuracy: 0.0001)
        XCTAssertEqual(rows[1].progressText, "0:30 of 1:00")
    }

    func testUnknownTrackDurationLeavesTheLastChapterWithoutProgress() {
        let rows = MiniPlayerChapterPicker.rows(
            chapters: [chapter("Only", 0)],
            trackID: trackID,
            position: 20,
            duration: 0,
            skippedIDs: []
        )
        XCTAssertTrue(rows[0].isCurrent)
        XCTAssertNil(rows[0].progressFraction)
        XCTAssertNil(rows[0].progressText)
    }

    func testPlayheadBeforeTheFirstChapterMarksNoRowAsCurrent() {
        let rows = MiniPlayerChapterPicker.rows(
            chapters: [chapter("Opening", 30), chapter("Story", 120)],
            trackID: trackID,
            position: 10,
            duration: 200,
            skippedIDs: []
        )
        XCTAssertEqual(rows.map(\.isCurrent), [false, false])
        XCTAssertEqual(MiniPlayerChapterText.positionText(currentIndex: nil, count: rows.count), "2 chapters")
    }

    func testSkippedChaptersAreFlaggedWithoutChangingTheirOrder() {
        let intro = chapter("Intro", 0)
        let ad = chapter("Ad", 40)
        let rows = MiniPlayerChapterPicker.rows(
            chapters: [intro, ad],
            trackID: trackID,
            position: 5,
            duration: 100,
            skippedIDs: [ad.id]
        )
        XCTAssertEqual(rows.map(\.isSkipped), [false, true])
    }

    func testRowsAreEmptyWhenNoTrackIsLoaded() {
        let rows = MiniPlayerChapterPicker.rows(
            chapters: [chapter("Intro", 0)],
            trackID: nil,
            position: 0,
            duration: 100,
            skippedIDs: []
        )
        XCTAssertTrue(rows.isEmpty)
    }

    func testProgressClampsThePlayheadInsideTheChapter() {
        let before = MiniPlayerChapterPicker.progress(position: 10, start: 20, end: 60)
        XCTAssertEqual(before?.fraction ?? -1, 0, accuracy: 0.0001)
        let after = MiniPlayerChapterPicker.progress(position: 90, start: 20, end: 60)
        XCTAssertEqual(after?.fraction ?? -1, 1, accuracy: 0.0001)
        XCTAssertNil(MiniPlayerChapterPicker.progress(position: 30, start: 40, end: 40))
    }

    func testButtonHelpNamesTheCurrentChapterWhenThereIsOne() {
        XCTAssertEqual(MiniPlayerChapterText.buttonHelp(currentTitle: "Interview", hasTrack: true, hasChapters: true), "Chapters, now in Interview")
        XCTAssertEqual(MiniPlayerChapterText.buttonHelp(currentTitle: nil, hasTrack: true, hasChapters: false), "Chapters, none in this track")
        XCTAssertEqual(MiniPlayerChapterText.buttonHelp(currentTitle: "Interview", hasTrack: false, hasChapters: true), "Chapters")
        XCTAssertEqual(MiniPlayerChapterText.buttonHelp(currentTitle: nil, hasTrack: true, hasChapters: true), "Chapters")
    }

    func testPositionTextCountsTheCurrentChapter() {
        XCTAssertEqual(MiniPlayerChapterText.positionText(currentIndex: 1, count: 4), "Chapter 2 of 4")
        XCTAssertEqual(MiniPlayerChapterText.positionText(currentIndex: 0, count: 1), "Chapter 1 of 1")
        XCTAssertEqual(MiniPlayerChapterText.positionText(currentIndex: nil, count: 1), "1 chapter")
        XCTAssertNil(MiniPlayerChapterText.positionText(currentIndex: 0, count: 0))
    }

    func testJumpStatusNamesTheChapter() {
        XCTAssertEqual(MiniPlayerChapterText.jumpedStatus(title: "Outro"), "Jumped to Outro from the Mini Player")
        XCTAssertEqual(MiniPlayerChapterText.restartedStatus(title: "Intro"), "Restarted Intro from the Mini Player")
    }
}
