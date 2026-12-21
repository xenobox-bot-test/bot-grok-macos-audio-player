import XCTest
@testable import AudioPlayerCore

final class M3ModelEdgeCaseTests: XCTestCase {
    private let trackID = UUID()
    private let otherTrackID = UUID()

    private func chapter(_ title: String, _ start: TimeInterval, id: UUID = UUID(), track: UUID? = nil) -> Chapter {
        Chapter(id: id, trackID: track ?? trackID, title: title, startTime: start)
    }

    func testChaptersWithSameStartTimeAreOrderedByIDDeterministically() {
        let low = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let high = UUID(uuidString: "FFFFFFFF-0000-0000-0000-000000000002")!
        let chapters = [chapter("High", 30, id: high), chapter("Low", 30, id: low)]
        XCTAssertEqual(ChapterIndex.chapters(chapters, for: trackID).map(\.title), ["Low", "High"])
        XCTAssertEqual(ChapterIndex.chapters(chapters.reversed(), for: trackID).map(\.title), ["Low", "High"])
    }

    func testActiveChapterAtSharedStartPicksLastTiedChapter() {
        let low = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let high = UUID(uuidString: "FFFFFFFF-0000-0000-0000-000000000002")!
        let chapters = [chapter("Low", 30, id: low), chapter("High", 30, id: high)]
        XCTAssertEqual(ChapterIndex.activeChapter(in: chapters, trackID: trackID, at: 30)?.title, "High")
    }

    func testOverlappingChapterListsFromDifferentTracksStayIsolated() {
        let chapters = [chapter("A", 0), chapter("B", 50), chapter("X", 10, track: otherTrackID), chapter("Y", 80, track: otherTrackID)]
        XCTAssertEqual(ChapterIndex.activeChapter(in: chapters, trackID: trackID, at: 90)?.title, "B")
        XCTAssertEqual(ChapterIndex.activeChapter(in: chapters, trackID: otherTrackID, at: 90)?.title, "Y")
        XCTAssertEqual(ChapterIndex.nextChapter(in: chapters, trackID: otherTrackID, after: 0)?.title, "X")
    }

    func testNegativeAndInfiniteChapterStartsAreNormalized() {
        XCTAssertEqual(chapter("Neg", -100).startTime, 0)
        XCTAssertEqual(chapter("Inf", .infinity).startTime, 0)
        XCTAssertEqual(chapter("NegInf", -.infinity).startTime, 0)
    }

    func testInfinitePlaybackTimeSelectsLastChapterAndNegativeInfinitySelectsNone() {
        let chapters = [chapter("A", 0), chapter("B", 60)]
        XCTAssertEqual(ChapterIndex.activeChapter(in: chapters, trackID: trackID, at: .infinity)?.title, "B")
        XCTAssertNil(ChapterIndex.activeChapter(in: chapters, trackID: trackID, at: -.infinity))
    }

    func testChapterLookupOnEmptyListReturnsNil() {
        XCTAssertNil(ChapterIndex.activeChapter(in: [], trackID: trackID, at: 10))
        XCTAssertNil(ChapterIndex.nextChapter(in: [], trackID: trackID, after: 10))
        XCTAssertNil(ChapterIndex.previousChapter(in: [], trackID: trackID, before: 10))
    }

    func testPreviousChapterThresholdBoundaryIsInclusive() {
        let chapters = [chapter("A", 0), chapter("B", 60)]
        XCTAssertEqual(ChapterIndex.previousChapter(in: chapters, trackID: trackID, before: 63)?.title, "A")
        XCTAssertEqual(ChapterIndex.previousChapter(in: chapters, trackID: trackID, before: 63.5)?.title, "B")
        XCTAssertEqual(ChapterIndex.previousChapter(in: chapters, trackID: trackID, before: 62, restartThreshold: 0)?.title, "B")
    }

    func testNextChapterSkipsChaptersSharingCurrentStart() {
        let chapters = [chapter("A1", 0), chapter("A2", 0), chapter("B", 60)]
        XCTAssertEqual(ChapterIndex.nextChapter(in: chapters, trackID: trackID, after: 0)?.title, "B")
    }

    func testBookmarkStoreInitDropsDuplicateIDs() {
        let id = UUID()
        let store = BookmarkStore(bookmarks: [
            Bookmark(id: id, trackID: trackID, time: 5),
            Bookmark(id: id, trackID: trackID, time: 9)
        ])
        XCTAssertEqual(store.bookmarks.count, 1)
        XCTAssertEqual(store.bookmarks.first?.time, 5)
    }

    func testAddingBookmarkWithExistingIDIsRejected() {
        var store = BookmarkStore()
        let id = UUID()
        XCTAssertTrue(store.add(Bookmark(id: id, trackID: trackID, time: 1)))
        XCTAssertFalse(store.add(Bookmark(id: id, trackID: trackID, time: 2)))
        XCTAssertEqual(store.bookmarks.count, 1)
    }

    func testBookmarkCanBeReaddedAfterDeletion() {
        var store = BookmarkStore()
        let first = store.addBookmark(trackID: trackID, at: 15)!
        XCTAssertNotNil(store.remove(id: first.id))
        let second = store.addBookmark(trackID: trackID, at: 15)
        XCTAssertNotNil(second)
        XCTAssertNotEqual(second?.id, first.id)
        XCTAssertEqual(store.bookmarks.count, 1)
    }

    func testBookmarksAreIsolatedPerTrack() {
        var store = BookmarkStore()
        store.addBookmark(trackID: trackID, at: 20)
        store.addBookmark(trackID: otherTrackID, at: 10)
        store.addBookmark(trackID: trackID, at: 5)
        XCTAssertEqual(store.bookmarks(for: trackID).map(\.time), [5, 20])
        XCTAssertEqual(store.bookmarks(for: otherTrackID).map(\.time), [10])
        XCTAssertTrue(store.bookmarks(for: UUID()).isEmpty)
    }

    func testRemovingBookmarksForUnknownTrackChangesNothing() {
        var store = BookmarkStore()
        store.addBookmark(trackID: trackID, at: 1)
        store.removeAll(for: UUID())
        XCTAssertEqual(store.bookmarks.count, 1)
    }

    func testBookmarkNonFiniteTimesBecomeZeroAndTitlesAreGenerated() {
        XCTAssertEqual(Bookmark(trackID: trackID, time: .nan).time, 0)
        XCTAssertEqual(Bookmark(trackID: trackID, time: .infinity).title, "Bookmark 0:00")
        XCTAssertEqual(Bookmark(trackID: trackID, title: "\n\t", time: 3600).title, "Bookmark 1:00:00")
    }

    private var library: [AudioTrack] {
        [
            AudioTrack(url: URL(fileURLWithPath: "/1.mp3"), title: "Alpha", artist: "Zed", kind: .music),
            AudioTrack(url: URL(fileURLWithPath: "/2.m4a"), title: "Beta Podcast", artist: "Alpha Host", kind: .podcast),
            AudioTrack(url: URL(fileURLWithPath: "/3.m4a"), title: "Gamma", album: "Alpha Show", kind: .podcast)
        ]
    }

    func testSearchMatchesAcrossTitleArtistAndAlbum() {
        let tracks = library
        XCTAssertEqual(LibrarySection.allTracks.tracks(library: tracks, queue: [], search: "alpha").map(\.title), ["Alpha", "Beta Podcast", "Gamma"])
    }

    func testWhitespaceAndNewlineOnlyQueriesReturnEverything() {
        let tracks = library
        XCTAssertEqual(LibrarySection.allTracks.tracks(library: tracks, queue: [], search: "\n\t  ").count, 3)
        XCTAssertEqual(LibrarySection.allTracks.tracks(library: tracks, queue: [], search: "").count, 3)
    }

    func testSearchCombinesWithSectionFilter() {
        let tracks = library
        XCTAssertEqual(LibrarySection.podcasts.tracks(library: tracks, queue: [], search: "alpha").map(\.title), ["Beta Podcast", "Gamma"])
        XCTAssertEqual(LibrarySection.music.tracks(library: tracks, queue: [], search: "podcast").count, 0)
    }

    func testSearchOnQueueSectionKeepsQueueOrder() {
        let tracks = library
        let queue = [tracks[2], tracks[0], tracks[1]]
        XCTAssertEqual(LibrarySection.queue.tracks(library: tracks, queue: queue, search: "a").map(\.id), queue.map(\.id))
        XCTAssertEqual(LibrarySection.queue.tracks(library: tracks, queue: queue, search: "gamma").map(\.id), [tracks[2].id])
    }

    func testSearchWithNoMatchReturnsEmpty() {
        XCTAssertTrue(LibrarySection.allTracks.tracks(library: library, queue: [], search: "nothing here").isEmpty)
    }

    func testFilterOnEmptyLibraryReturnsEmpty() {
        for section in LibrarySection.allCases {
            XCTAssertTrue(section.tracks(library: [], queue: [], search: "x").isEmpty)
        }
    }
}
