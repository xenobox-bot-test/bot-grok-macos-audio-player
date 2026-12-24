import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelChapterBookmarkSearchTests: XCTestCase {
    private func makeModel(withChapters: Bool = true) -> (PlayerViewModel, AudioTrack, AudioTrack) {
        let first = AudioTrack(url: URL(fileURLWithPath: "/tmp/episode-1.mp3"), title: "Episode 1", duration: 600)
        let second = AudioTrack(url: URL(fileURLWithPath: "/tmp/episode-2.mp3"), title: "Episode 2", duration: 600)
        let chapters = withChapters ? [
            Chapter(trackID: first.id, title: "Intro", startTime: 0),
            Chapter(trackID: first.id, title: "Guest Interview", startTime: 65),
            Chapter(trackID: first.id, title: "Listener Questions", startTime: 300),
            Chapter(trackID: first.id, title: "Wrap Up", startTime: 540),
            Chapter(trackID: second.id, title: "Interview Recap", startTime: 10)
        ] : []
        let controller = PlaybackController(
            playlist: Playlist(tracks: [first, second], currentTrackID: first.id),
            engine: StubAudioEngine()
        )
        let model = PlayerViewModel(library: [first, second], controller: controller, chapters: chapters)
        model.selectQueueTrack(id: first.id)
        return (model, first, second)
    }

    private func addBookmark(_ model: PlayerViewModel, at time: TimeInterval, title: String? = nil) throws -> Bookmark {
        _ = model.seek(to: time)
        return try XCTUnwrap(model.addBookmarkAtCurrentTime(title: title))
    }

    func testInactiveSearchShowsAllChaptersAndBookmarks() throws {
        let (model, _, _) = makeModel()
        _ = try addBookmark(model, at: 30, title: "Opening joke")

        XCTAssertFalse(model.isChapterBookmarkSearchActive)
        XCTAssertEqual(model.visibleCurrentTrackChapters.count, 4)
        XCTAssertEqual(model.visibleCurrentTrackBookmarks.count, 1)
        XCTAssertNil(model.chapterBookmarkSearchSummaryText)
        XCTAssertFalse(model.hasNoChapterBookmarkSearchMatches)
        XCTAssertNil(model.chaptersSectionEmptyText)
        XCTAssertNil(model.bookmarksSectionEmptyText)
    }

    func testSearchFiltersChaptersByTitleCaseInsensitively() {
        let (model, _, _) = makeModel()
        model.chapterBookmarkSearchText = "  INTERVIEW "

        XCTAssertTrue(model.isChapterBookmarkSearchActive)
        XCTAssertEqual(model.visibleCurrentTrackChapters.map(\.title), ["Guest Interview"])
        XCTAssertTrue(model.visibleCurrentTrackBookmarks.isEmpty)
        XCTAssertEqual(model.chapterBookmarkSearchSummaryText, "1 of 4 shown")
        XCTAssertEqual(model.bookmarksSectionEmptyText, "No bookmarks")
    }

    func testSearchFiltersBookmarksByTitle() throws {
        let (model, _, _) = makeModel()
        _ = try addBookmark(model, at: 40, title: "Sponsor read")
        _ = try addBookmark(model, at: 200, title: "Best quote")
        _ = try addBookmark(model, at: 410, title: "Sponsor outro")

        model.chapterBookmarkSearchText = "sponsor"

        XCTAssertEqual(model.visibleCurrentTrackBookmarks.map(\.title), ["Sponsor read", "Sponsor outro"])
        XCTAssertTrue(model.visibleCurrentTrackChapters.isEmpty)
        XCTAssertEqual(model.chaptersSectionEmptyText, "No matching chapters")
        XCTAssertEqual(model.chapterBookmarkSearchSummaryText, "2 of 7 shown")
    }

    func testSearchMatchesClockTimeOfChaptersAndBookmarks() throws {
        let (model, _, _) = makeModel()
        _ = try addBookmark(model, at: 65, title: "Same moment")

        model.chapterBookmarkSearchText = "1:05"

        XCTAssertEqual(model.visibleCurrentTrackChapters.map(\.title), ["Guest Interview"])
        XCTAssertEqual(model.visibleCurrentTrackBookmarks.map(\.title), ["Same moment"])
    }

    func testSearchMatchesDefaultBookmarkTitleByTime() throws {
        let (model, _, _) = makeModel()
        let bookmark = try addBookmark(model, at: 125)
        XCTAssertEqual(bookmark.title, "Bookmark 2:05")

        model.chapterBookmarkSearchText = "bookmark 2:05"

        XCTAssertEqual(model.visibleCurrentTrackBookmarks.map(\.id), [bookmark.id])
    }

    func testSearchIgnoresWhitespaceAndZeroWidthOnlyQueries() {
        let (model, _, _) = makeModel()
        model.chapterBookmarkSearchText = " \u{200B}\n "

        XCTAssertFalse(model.isChapterBookmarkSearchActive)
        XCTAssertTrue(model.canClearChapterBookmarkSearch)
        XCTAssertEqual(model.visibleCurrentTrackChapters.count, 4)
        XCTAssertNil(model.chapterBookmarkSearchSummaryText)
    }

    func testSearchMatchesCanonicallyEquivalentUnicode() {
        let track = AudioTrack(url: URL(fileURLWithPath: "/tmp/unicode.mp3"), title: "Unicode", duration: 100)
        let chapters = [Chapter(trackID: track.id, title: "Caf\u{00E9} Talk", startTime: 0)]
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track], currentTrackID: track.id),
            engine: StubAudioEngine()
        )
        let model = PlayerViewModel(library: [track], controller: controller, chapters: chapters)
        model.selectQueueTrack(id: track.id)

        model.chapterBookmarkSearchText = "cafe\u{0301}"

        XCTAssertEqual(model.visibleCurrentTrackChapters.map(\.title), ["Caf\u{00E9} Talk"])
    }

    func testNoMatchesReportsEmptyStatesAndZeroSummary() throws {
        let (model, _, _) = makeModel()
        _ = try addBookmark(model, at: 50, title: "Note")

        model.chapterBookmarkSearchText = "zzz-nothing"

        XCTAssertTrue(model.hasNoChapterBookmarkSearchMatches)
        XCTAssertEqual(model.chaptersSectionEmptyText, "No matching chapters")
        XCTAssertEqual(model.bookmarksSectionEmptyText, "No matching bookmarks")
        XCTAssertEqual(model.chapterBookmarkSearchSummaryText, "0 of 5 shown")
    }

    func testNoMatchesOnTrackWithoutChaptersOrBookmarksKeepsOriginalEmptyText() {
        let (model, _, _) = makeModel(withChapters: false)
        model.chapterBookmarkSearchText = "intro"

        XCTAssertEqual(model.chaptersSectionEmptyText, "No chapters")
        XCTAssertEqual(model.bookmarksSectionEmptyText, "No bookmarks")
        XCTAssertEqual(model.chapterBookmarkSearchSummaryText, "0 of 0 shown")
    }

    func testClearSearchRestoresFullLists() throws {
        let (model, _, _) = makeModel()
        _ = try addBookmark(model, at: 70, title: "Guest point")
        model.chapterBookmarkSearchText = "wrap"
        XCTAssertEqual(model.visibleCurrentTrackChapters.map(\.title), ["Wrap Up"])

        XCTAssertTrue(model.clearChapterBookmarkSearch())

        XCTAssertEqual(model.chapterBookmarkSearchText, "")
        XCTAssertFalse(model.clearChapterBookmarkSearch())
        XCTAssertEqual(model.visibleCurrentTrackChapters.count, 4)
        XCTAssertEqual(model.visibleCurrentTrackBookmarks.count, 1)
    }

    func testSearchFollowsCurrentTrackWhenSwitchingTracks() {
        let (model, first, second) = makeModel()
        model.chapterBookmarkSearchText = "interview"
        XCTAssertEqual(model.visibleCurrentTrackChapters.map(\.title), ["Guest Interview"])

        model.selectQueueTrack(id: second.id)
        XCTAssertEqual(model.visibleCurrentTrackChapters.map(\.title), ["Interview Recap"])
        XCTAssertEqual(model.chapterBookmarkSearchSummaryText, "1 of 1 shown")

        model.selectQueueTrack(id: first.id)
        XCTAssertEqual(model.visibleCurrentTrackChapters.map(\.title), ["Guest Interview"])
    }

    func testRenamedBookmarkAppearsInSearchByNewTitle() throws {
        let (model, _, _) = makeModel()
        let bookmark = try addBookmark(model, at: 90, title: "Old name")
        model.chapterBookmarkSearchText = "fresh"

        XCTAssertTrue(model.visibleCurrentTrackBookmarks.isEmpty)
        _ = try XCTUnwrap(model.renameBookmark(id: bookmark.id, title: "Fresh name"))
        XCTAssertEqual(model.visibleCurrentTrackBookmarks.map(\.id), [bookmark.id])
    }

    func testSearchDoesNotChangeBookmarkExportOrChapterNavigation() throws {
        let (model, _, _) = makeModel()
        _ = try addBookmark(model, at: 20, title: "First")
        _ = try addBookmark(model, at: 80, title: "Second")
        model.chapterBookmarkSearchText = "second"

        XCTAssertEqual(model.currentTrackBookmarksExportText, "0:20 First\n1:20 Second")
        XCTAssertTrue(model.canCopyCurrentTrackBookmarks)
        _ = model.seek(to: 0)
        XCTAssertTrue(model.canJumpToNextChapter)
    }

    func testSearchBarAndFilteredListRenderInChaptersAndBookmarksView() throws {
        let (model, _, _) = makeModel()
        _ = try addBookmark(model, at: 45, title: "Bookmark one")
        model.chapterBookmarkSearchText = "interview"

        let host = NSHostingView(rootView: ChaptersAndBookmarksView(model: model))
        host.frame = NSRect(x: 0, y: 0, width: 340, height: 520)
        host.layoutSubtreeIfNeeded()

        model.chapterBookmarkSearchText = "no-match-here"
        host.layoutSubtreeIfNeeded()
        XCTAssertTrue(model.hasNoChapterBookmarkSearchMatches)

        let bar = NSHostingView(rootView: ChapterBookmarkSearchBar(model: model))
        bar.frame = NSRect(x: 0, y: 0, width: 340, height: 60)
        bar.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(bar.fittingSize.height, 0)
    }
}
