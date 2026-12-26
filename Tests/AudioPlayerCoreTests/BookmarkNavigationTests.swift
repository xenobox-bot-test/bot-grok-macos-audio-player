import XCTest
@testable import AudioPlayerCore

final class BookmarkNavigationTests: XCTestCase {
    private let trackID = UUID()
    private let otherTrackID = UUID()

    private func bookmark(_ time: TimeInterval, _ title: String, trackID: UUID? = nil) -> Bookmark {
        Bookmark(trackID: trackID ?? self.trackID, title: title, time: time)
    }

    private var episodeBookmarks: [Bookmark] {
        [bookmark(180, "Guest"), bookmark(30, "Intro"), bookmark(90, "Story")]
    }

    func testOrderedKeepsOnlyTrackBookmarksSortedByTime() {
        let mixed = episodeBookmarks + [bookmark(10, "Other", trackID: otherTrackID)]
        XCTAssertEqual(BookmarkNavigation.ordered(mixed, trackID: trackID).map(\.title), ["Intro", "Story", "Guest"])
    }

    func testNextBookmarkIsTheFirstBookmarkAfterThePlayhead() {
        XCTAssertEqual(BookmarkNavigation.nextBookmark(in: episodeBookmarks, trackID: trackID, after: 0)?.title, "Intro")
        XCTAssertEqual(BookmarkNavigation.nextBookmark(in: episodeBookmarks, trackID: trackID, after: 45)?.title, "Story")
        XCTAssertEqual(BookmarkNavigation.nextBookmark(in: episodeBookmarks, trackID: trackID, after: 90)?.title, "Guest")
    }

    func testNextBookmarkIsNilAfterTheLastBookmark() {
        XCTAssertNil(BookmarkNavigation.nextBookmark(in: episodeBookmarks, trackID: trackID, after: 180))
        XCTAssertNil(BookmarkNavigation.nextBookmark(in: episodeBookmarks, trackID: trackID, after: 250))
        XCTAssertNil(BookmarkNavigation.nextBookmark(in: [], trackID: trackID, after: 0))
    }

    func testNextBookmarkIgnoresTinyLandingErrorJustBeforeTheBookmark() {
        XCTAssertEqual(BookmarkNavigation.nextBookmark(in: episodeBookmarks, trackID: trackID, after: 89.98)?.title, "Guest")
    }

    func testPreviousBookmarkRestartsThePassedBookmarkAfterTheThreshold() {
        XCTAssertEqual(BookmarkNavigation.previousBookmark(in: episodeBookmarks, trackID: trackID, before: 120)?.title, "Story")
        XCTAssertEqual(BookmarkNavigation.previousBookmark(in: episodeBookmarks, trackID: trackID, before: 93.5)?.title, "Story")
    }

    func testPreviousBookmarkGoesToTheEarlierBookmarkNearThePassedBookmark() {
        XCTAssertEqual(BookmarkNavigation.previousBookmark(in: episodeBookmarks, trackID: trackID, before: 92)?.title, "Intro")
        XCTAssertEqual(BookmarkNavigation.previousBookmark(in: episodeBookmarks, trackID: trackID, before: 180)?.title, "Story")
    }

    func testPreviousBookmarkIsNilBeforeOrAtTheFirstBookmark() {
        XCTAssertNil(BookmarkNavigation.previousBookmark(in: episodeBookmarks, trackID: trackID, before: 10))
        XCTAssertNil(BookmarkNavigation.previousBookmark(in: episodeBookmarks, trackID: trackID, before: 31))
        XCTAssertNil(BookmarkNavigation.previousBookmark(in: [], trackID: trackID, before: 50))
    }

    func testPreviousBookmarkSkipsPastBookmarksSharingTheSameTime() {
        let shared = [bookmark(60, "A"), bookmark(60, "B"), bookmark(120, "C")]
        XCTAssertEqual(BookmarkNavigation.previousBookmark(in: shared, trackID: trackID, before: 121)?.time, 60)
    }

    func testPositionTextNamesTheBookmarkThePlayheadHasPassed() {
        XCTAssertEqual(BookmarkNavigation.positionText(in: episodeBookmarks, trackID: trackID, at: 100), "Bookmark 2 of 3: Story")
        XCTAssertEqual(BookmarkNavigation.positionText(in: episodeBookmarks, trackID: trackID, at: 200), "Bookmark 3 of 3: Guest")
    }

    func testPositionTextSaysBeforeTheFirstBookmarkAndIsNilWithoutBookmarks() {
        XCTAssertEqual(BookmarkNavigation.positionText(in: episodeBookmarks, trackID: trackID, at: 5), "Before the first of 3 bookmarks")
        XCTAssertEqual(BookmarkNavigation.positionText(in: [bookmark(30, "Intro")], trackID: trackID, at: 5), "Before the first of 1 bookmark")
        XCTAssertNil(BookmarkNavigation.positionText(in: [], trackID: trackID, at: 5))
    }

    func testNonFiniteTimeIsTreatedAsTheStart() {
        XCTAssertEqual(BookmarkNavigation.nextBookmark(in: episodeBookmarks, trackID: trackID, after: .nan)?.title, "Intro")
        XCTAssertNil(BookmarkNavigation.previousBookmark(in: episodeBookmarks, trackID: trackID, before: .nan))
    }

    func testJumpTextShowsTitleAndClock() {
        XCTAssertEqual(BookmarkNavigation.jumpText(for: bookmark(3725, "Late")), "Jumped to Late at 1:02:05")
        XCTAssertEqual(BookmarkNavigation.clock(90), "1:30")
    }
}
