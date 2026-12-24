import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelAddBookmarkSameTimeTests: XCTestCase {
    private func makeModel() -> (PlayerViewModel, AudioTrack, AudioTrack) {
        let first = AudioTrack(url: URL(fileURLWithPath: "/tmp/episode-1.mp3"), title: "Episode 1", duration: 600)
        let second = AudioTrack(url: URL(fileURLWithPath: "/tmp/episode-2.mp3"), title: "Episode 2", duration: 600)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [first, second], currentTrackID: first.id),
            engine: StubAudioEngine()
        )
        let model = PlayerViewModel(library: [first, second], controller: controller)
        model.selectQueueTrack(id: first.id)
        return (model, first, second)
    }

    func testAddingAgainAtSameTimeWithNoteKeepsSingleBookmarkAndStoresNote() throws {
        let (model, first, _) = makeModel()
        let original = try XCTUnwrap(model.addBookmark(forTrackID: first.id, at: 42, title: "Key point"))

        let result = try XCTUnwrap(model.addBookmark(forTrackID: first.id, at: 42, title: "", note: "  replay\nthis  "))

        XCTAssertEqual(model.currentTrackBookmarks.count, 1)
        XCTAssertEqual(result.id, original.id)
        XCTAssertEqual(result.title, "Key point")
        XCTAssertEqual(result.note, "replay this")
        XCTAssertEqual(model.currentTrackBookmarks.first?.note, "replay this")
    }

    func testAddingAgainAtSameTimeWithTitleRenamesExistingBookmarkAndKeepsNote() throws {
        let (model, first, _) = makeModel()
        let original = try XCTUnwrap(model.addBookmark(forTrackID: first.id, at: 90, note: "original note"))

        let result = try XCTUnwrap(model.addBookmark(forTrackID: first.id, at: 90, title: "Guest answer"))

        XCTAssertEqual(model.currentTrackBookmarks.count, 1)
        XCTAssertEqual(result.id, original.id)
        XCTAssertEqual(result.title, "Guest answer")
        XCTAssertEqual(result.note, "original note")
    }

    func testAddingAgainAtSameTimeWithoutDetailsLeavesExistingBookmarkUnchanged() throws {
        let (model, first, _) = makeModel()
        let original = try XCTUnwrap(model.addBookmark(forTrackID: first.id, at: 15, title: "Intro joke", note: "funny"))
        _ = model.seek(to: 15)

        let result = try XCTUnwrap(model.addBookmarkAtCurrentTime())

        XCTAssertEqual(result, original)
        XCTAssertEqual(model.currentTrackBookmarks, [original])
    }

    func testAddingAgainAtSameTimeWithDefaultTitleTextKeepsExistingTitle() throws {
        let (model, first, _) = makeModel()
        let original = try XCTUnwrap(model.addBookmark(forTrackID: first.id, at: 75, title: "Sponsor read", note: "skip"))

        let result = try XCTUnwrap(model.addBookmark(forTrackID: first.id, at: 75, title: Bookmark.defaultTitle(for: 75), note: "   "))

        XCTAssertEqual(result, original)
        XCTAssertEqual(model.currentTrackBookmarks.count, 1)
    }

    func testAddingAgainAtSameTimeWithTitleAndNoteUpdatesBoth() throws {
        let (model, first, _) = makeModel()
        let original = try XCTUnwrap(model.addBookmark(forTrackID: first.id, at: 200))

        let result = try XCTUnwrap(model.addBookmark(forTrackID: first.id, at: 200, title: "Chapter recap", note: "three takeaways"))

        XCTAssertEqual(result.id, original.id)
        XCTAssertEqual(result.title, "Chapter recap")
        XCTAssertEqual(result.note, "three takeaways")
        XCTAssertEqual(model.currentTrackBookmarks.count, 1)
    }

    func testAddingAgainAtSameTimeWithNewDetailsClearsBookmarkCopyStatus() throws {
        let (model, first, _) = makeModel()
        _ = try XCTUnwrap(model.addBookmark(forTrackID: first.id, at: 10, title: "One"))
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("same-time-bookmark-tests-\(UUID().uuidString)"))
        XCTAssertTrue(model.copyCurrentTrackBookmarks(to: pasteboard))
        XCTAssertNotNil(model.currentTrackBookmarkCopyStatusText)

        _ = model.addBookmark(forTrackID: first.id, at: 10, note: "added later")

        XCTAssertNil(model.currentTrackBookmarkCopyStatusText)
        XCTAssertEqual(model.currentTrackBookmarksExportText, "0:10 One - added later")
    }

    func testAddingAtDifferentTimeStillCreatesSeparateBookmark() throws {
        let (model, first, _) = makeModel()
        _ = model.addBookmark(forTrackID: first.id, at: 10, title: "One")
        _ = model.addBookmark(forTrackID: first.id, at: 11, title: "Two", note: "second")

        XCTAssertEqual(model.currentTrackBookmarks.map(\.title), ["One", "Two"])
    }

    func testAddingAgainAtSameTimeForOtherTrackIsStillRejected() throws {
        let (model, first, second) = makeModel()
        let original = try XCTUnwrap(model.addBookmark(forTrackID: first.id, at: 30, title: "Mine"))

        XCTAssertNil(model.addBookmark(forTrackID: second.id, at: 30, title: "Other", note: "nope"))
        XCTAssertEqual(model.currentTrackBookmarks, [original])
    }

    func testStoreFindsBookmarkByTrackAndNormalizedTime() {
        let trackID = UUID()
        let bookmark = Bookmark(trackID: trackID, title: "Found", time: 12)
        let store = BookmarkStore(bookmarks: [bookmark])

        XCTAssertEqual(store.bookmark(for: trackID, at: 12), bookmark)
        XCTAssertEqual(store.bookmark(for: trackID, at: -5), nil)
        XCTAssertNil(store.bookmark(for: trackID, at: 13))
        XCTAssertNil(store.bookmark(for: UUID(), at: 12))
    }
}
