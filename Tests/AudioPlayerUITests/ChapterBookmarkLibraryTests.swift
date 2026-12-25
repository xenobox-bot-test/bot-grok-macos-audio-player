import XCTest
@testable import AudioPlayerCore

final class ChapterBookmarkLibraryTests: XCTestCase {
    private let trackID = UUID()
    private let otherTrackID = UUID()

    private func chapter(_ title: String, _ start: TimeInterval, track: UUID? = nil) -> Chapter {
        Chapter(trackID: track ?? trackID, title: title, startTime: start)
    }

    func testChaptersForTrackAreSortedByStartTime() {
        let chapters = [chapter("C", 120), chapter("A", 0), chapter("Other", 5, track: otherTrackID), chapter("B", 60)]
        XCTAssertEqual(ChapterIndex.chapters(chapters, for: trackID).map(\.title), ["A", "B", "C"])
    }

    func testChapterTitleAndStartAreNormalized() {
        let blank = Chapter(trackID: trackID, title: "  ", startTime: -4)
        XCTAssertEqual(blank.title, "Untitled Chapter")
        XCTAssertEqual(blank.startTime, 0)
        XCTAssertEqual(Chapter(trackID: trackID, title: "X", startTime: .nan).startTime, 0)
    }

    func testActiveChapterIsLastChapterStartedBeforeTime() {
        let chapters = [chapter("A", 0), chapter("B", 60), chapter("C", 120)]
        XCTAssertEqual(ChapterIndex.activeChapter(in: chapters, trackID: trackID, at: 0)?.title, "A")
        XCTAssertEqual(ChapterIndex.activeChapter(in: chapters, trackID: trackID, at: 59.9)?.title, "A")
        XCTAssertEqual(ChapterIndex.activeChapter(in: chapters, trackID: trackID, at: 60)?.title, "B")
        XCTAssertEqual(ChapterIndex.activeChapter(in: chapters, trackID: trackID, at: 500)?.title, "C")
    }

    func testActiveChapterIsNilBeforeFirstChapterOrForOtherTrack() {
        let chapters = [chapter("B", 60)]
        XCTAssertNil(ChapterIndex.activeChapter(in: chapters, trackID: trackID, at: 10))
        XCTAssertNil(ChapterIndex.activeChapter(in: chapters, trackID: otherTrackID, at: 100))
        XCTAssertNil(ChapterIndex.activeChapter(in: chapters, trackID: trackID, at: .nan))
    }

    func testNextChapterFindsFirstChapterAfterTime() {
        let chapters = [chapter("A", 0), chapter("B", 60), chapter("C", 120)]
        XCTAssertEqual(ChapterIndex.nextChapter(in: chapters, trackID: trackID, after: 0)?.title, "B")
        XCTAssertEqual(ChapterIndex.nextChapter(in: chapters, trackID: trackID, after: 61)?.title, "C")
        XCTAssertNil(ChapterIndex.nextChapter(in: chapters, trackID: trackID, after: 120))
    }

    func testPreviousChapterRestartsCurrentUnlessNearItsStart() {
        let chapters = [chapter("A", 0), chapter("B", 60), chapter("C", 120)]
        XCTAssertEqual(ChapterIndex.previousChapter(in: chapters, trackID: trackID, before: 70)?.title, "B")
        XCTAssertEqual(ChapterIndex.previousChapter(in: chapters, trackID: trackID, before: 62)?.title, "A")
        XCTAssertEqual(ChapterIndex.previousChapter(in: chapters, trackID: trackID, before: 1)?.title, "A")
        XCTAssertNil(ChapterIndex.previousChapter(in: chapters, trackID: otherTrackID, before: 1))
    }

    func testBookmarkDefaultTitleUsesClockFormat() {
        XCTAssertEqual(Bookmark(trackID: trackID, time: 65).title, "Bookmark 1:05")
        XCTAssertEqual(Bookmark(trackID: trackID, time: 3725).title, "Bookmark 1:02:05")
        XCTAssertEqual(Bookmark(trackID: trackID, title: "  Key point ", time: 3).title, "Key point")
        XCTAssertEqual(Bookmark(trackID: trackID, time: -9).time, 0)
    }

    func testBookmarkStoreSortsByTrackThenTime() {
        let store = BookmarkStore(bookmarks: [
            Bookmark(trackID: trackID, time: 30),
            Bookmark(trackID: trackID, time: 10)
        ])
        XCTAssertEqual(store.bookmarks(for: trackID).map(\.time), [10, 30])
    }

    func testAddingBookmarkRejectsSameTrackAndTime() {
        var store = BookmarkStore()
        XCTAssertNotNil(store.addBookmark(trackID: trackID, at: 12))
        XCTAssertNil(store.addBookmark(trackID: trackID, at: 12))
        XCTAssertNotNil(store.addBookmark(trackID: otherTrackID, at: 12))
        XCTAssertEqual(store.bookmarks.count, 2)
    }

    func testRemovingBookmarkByID() {
        var store = BookmarkStore()
        let bookmark = store.addBookmark(trackID: trackID, at: 5)!
        XCTAssertEqual(store.bookmark(id: bookmark.id), bookmark)
        XCTAssertEqual(store.remove(id: bookmark.id), bookmark)
        XCTAssertNil(store.remove(id: bookmark.id))
        XCTAssertTrue(store.bookmarks.isEmpty)
    }

    func testRemoveAllForTrackKeepsOtherTracks() {
        var store = BookmarkStore()
        store.addBookmark(trackID: trackID, at: 1)
        store.addBookmark(trackID: trackID, at: 2)
        store.addBookmark(trackID: otherTrackID, at: 1)
        store.removeAll(for: trackID)
        XCTAssertEqual(store.bookmarks.map(\.trackID), [otherTrackID])
    }

    private var library: [AudioTrack] {
        [
            AudioTrack(url: URL(fileURLWithPath: "/a.mp3"), title: "Night Drive", artist: "Band", kind: .music),
            AudioTrack(url: URL(fileURLWithPath: "/b.m4a"), title: "서울 산책", artist: "Host", album: "Daily", kind: .podcast),
            AudioTrack(url: URL(fileURLWithPath: "/c.m4a"), title: "Morning News", album: "Daily", kind: .podcast)
        ]
    }

    func testSectionsFilterByKind() {
        XCTAssertEqual(LibrarySection.allTracks.tracks(library: library, queue: [], search: "").count, 3)
        XCTAssertEqual(LibrarySection.podcasts.tracks(library: library, queue: [], search: "").map(\.title), ["서울 산책", "Morning News"])
        XCTAssertEqual(LibrarySection.music.tracks(library: library, queue: [], search: "").map(\.title), ["Night Drive"])
    }

    func testQueueSectionShowsQueueOrder() {
        let tracks = library
        let queue = [tracks[2], tracks[0]]
        XCTAssertEqual(LibrarySection.queue.tracks(library: library, queue: queue, search: "").map(\.id), [tracks[2].id, tracks[0].id])
    }

    func testSearchMatchesTitleArtistAndAlbumCaseInsensitively() {
        XCTAssertEqual(LibrarySection.allTracks.tracks(library: library, queue: [], search: "night").map(\.title), ["Night Drive"])
        XCTAssertEqual(LibrarySection.allTracks.tracks(library: library, queue: [], search: "BAND").map(\.title), ["Night Drive"])
        XCTAssertEqual(LibrarySection.allTracks.tracks(library: library, queue: [], search: "daily").count, 2)
        XCTAssertEqual(LibrarySection.podcasts.tracks(library: library, queue: [], search: "night").count, 0)
    }

    func testSearchNormalizesDecomposedKoreanAndIgnoresZeroWidthSpace() {
        let decomposed = "\u{1109}\u{1165}\u{110B}\u{116E}\u{11AF}"
        XCTAssertEqual(LibrarySection.allTracks.tracks(library: library, queue: [], search: decomposed).map(\.title), ["서울 산책"])
        XCTAssertEqual(LibrarySection.allTracks.tracks(library: library, queue: [], search: " \u{200B} ").count, 3)
    }

    func testSectionMetadata() {
        XCTAssertEqual(LibrarySection.allCases.map(\.title), ["All Tracks", "Podcasts", "Music", "Favorites", "Recently Played", "Unplayed", "In Progress", "Up Next", "Failed"])
        XCTAssertEqual(LibrarySection.podcasts.id, "podcasts")
        XCTAssertFalse(LibrarySection.queue.systemImage.isEmpty)
    }

    func testTrackKindDefaultsToMusic() {
        XCTAssertEqual(AudioTrack(url: URL(fileURLWithPath: "/x.mp3")).kind, .music)
    }
}
