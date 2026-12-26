import XCTest
@testable import AudioPlayerCore

final class MiniPlayerBookmarksTests: XCTestCase {
    private let trackID = UUID()

    private func bookmark(_ title: String?, _ time: TimeInterval, note: String? = nil, trackID: UUID? = nil) -> Bookmark {
        Bookmark(trackID: trackID ?? self.trackID, title: title, time: time, note: note)
    }

    func testRowsKeepOnlyTheCurrentTrackInTimeOrder() {
        let rows = MiniPlayerBookmarkList.rows(
            bookmarks: [
                bookmark("Late", 150),
                bookmark("Elsewhere", 10, trackID: UUID()),
                bookmark("Early", 20, note: "Quote"),
                bookmark("Middle", 90)
            ],
            trackID: trackID,
            position: 0
        )
        XCTAssertEqual(rows.map(\.title), ["Early", "Middle", "Late"])
        XCTAssertEqual(rows.map(\.timeText), ["0:20", "1:30", "2:30"])
        XCTAssertEqual(rows[0].note, "Quote")
        XCTAssertNil(rows[1].note)
    }

    func testRowsMarkTheBookmarkUnderThePlayheadAndThoseAhead() {
        let rows = MiniPlayerBookmarkList.rows(
            bookmarks: [bookmark("Past", 10), bookmark("Here", 60), bookmark("Ahead", 120)],
            trackID: trackID,
            position: 60.5
        )
        XCTAssertEqual(rows.map(\.isAtPlayhead), [false, true, false])
        XCTAssertEqual(rows.map(\.isAhead), [false, false, true])
    }

    func testBookmarkJustOutsideTheToleranceIsNotAtThePlayhead() {
        let rows = MiniPlayerBookmarkList.rows(
            bookmarks: [bookmark("Near", 60)],
            trackID: trackID,
            position: 61.5
        )
        XCTAssertFalse(rows[0].isAtPlayhead)
        XCTAssertFalse(rows[0].isAhead)
    }

    func testRowsAreEmptyWhenNoTrackIsLoaded() {
        let rows = MiniPlayerBookmarkList.rows(
            bookmarks: [bookmark("Early", 20)],
            trackID: nil,
            position: 0
        )
        XCTAssertTrue(rows.isEmpty)
    }

    func testHourLongTimesUseHourClockText() {
        let rows = MiniPlayerBookmarkList.rows(
            bookmarks: [bookmark(nil, 3725)],
            trackID: trackID,
            position: 0
        )
        XCTAssertEqual(rows[0].timeText, "1:02:05")
        XCTAssertEqual(rows[0].title, "Bookmark 1:02:05")
    }

    func testInvalidPlayheadIsTreatedAsTheStart() {
        let rows = MiniPlayerBookmarkList.rows(
            bookmarks: [bookmark("Start", 0), bookmark("Later", 30)],
            trackID: trackID,
            position: .nan
        )
        XCTAssertTrue(rows[0].isAtPlayhead)
        XCTAssertTrue(rows[1].isAhead)
    }

    func testEnteredTextCollapsesWhitespaceAndDropsBlankInput() {
        XCTAssertEqual(MiniPlayerBookmarkList.enteredText("  Great   point \n"), "Great point")
        XCTAssertNil(MiniPlayerBookmarkList.enteredText("   \n "))
        XCTAssertNil(MiniPlayerBookmarkList.enteredText(""))
    }

    func testCountTextUsesSingularAndPluralAndHidesZero() {
        XCTAssertNil(MiniPlayerBookmarkText.countText(0))
        XCTAssertEqual(MiniPlayerBookmarkText.countText(1), "1 bookmark")
        XCTAssertEqual(MiniPlayerBookmarkText.countText(3), "3 bookmarks")
    }

    func testButtonHelpCountsBookmarksInTheTrack() {
        XCTAssertEqual(MiniPlayerBookmarkText.buttonHelp(count: 0, hasTrack: true), "Bookmarks, none in this track")
        XCTAssertEqual(MiniPlayerBookmarkText.buttonHelp(count: 1, hasTrack: true), "Bookmarks, 1 in this track")
        XCTAssertEqual(MiniPlayerBookmarkText.buttonHelp(count: 2, hasTrack: true), "Bookmarks, 2 in this track")
        XCTAssertEqual(MiniPlayerBookmarkText.buttonHelp(count: 2, hasTrack: false), "Bookmarks")
    }

    func testAddHelpNamesTheCurrentMoment() {
        XCTAssertEqual(MiniPlayerBookmarkText.addHelp(timeText: "1:05", hasTrack: true), "Bookmark this moment at 1:05")
        XCTAssertEqual(MiniPlayerBookmarkText.addHelp(timeText: "1:05", hasTrack: false), "Play a track before bookmarking from the Mini Player")
    }

    func testStatusTextsNameTheBookmarkAndItsTime() {
        XCTAssertEqual(MiniPlayerBookmarkText.addedStatus(title: "Key idea", timeText: "1:05"), "Bookmarked Key idea at 1:05 from the Mini Player")
        XCTAssertEqual(MiniPlayerBookmarkText.updatedStatus(title: "Key idea"), "Updated Key idea at this moment from the Mini Player")
        XCTAssertEqual(MiniPlayerBookmarkText.jumpedStatus(title: "Key idea", timeText: "1:05"), "Jumped to Key idea at 1:05 from the Mini Player")
        XCTAssertEqual(MiniPlayerBookmarkText.removedStatus(title: "Key idea"), "Removed Key idea from the Mini Player")
        XCTAssertEqual(MiniPlayerBookmarkText.removeHelp(title: "Key idea"), "Remove Key idea")
        XCTAssertEqual(MiniPlayerBookmarkText.jumpHelp(title: "Key idea", timeText: "1:05"), "Jump to Key idea at 1:05")
    }
}
