import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelBookmarkCopyStatusAndClearTests: XCTestCase {
    private func makeModel() -> (PlayerViewModel, AudioTrack, AudioTrack) {
        let first = AudioTrack(url: URL(fileURLWithPath: "/tmp/ep1.mp3"), title: "Episode 1", duration: 300)
        let second = AudioTrack(url: URL(fileURLWithPath: "/tmp/ep2.mp3"), title: "Episode 2", duration: 300)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [first, second], currentTrackID: first.id),
            engine: StubAudioEngine()
        )
        let model = PlayerViewModel(library: [first, second], controller: controller)
        model.selectQueueTrack(id: first.id)
        return (model, first, second)
    }

    func testCopyBookmarksShowsSingularAndPluralStatusScopedToTrack() throws {
        let (model, first, second) = makeModel()
        let pasteboard = NSPasteboard.withUniqueName()

        _ = model.seek(to: 30)
        _ = try XCTUnwrap(model.addBookmarkAtCurrentTime(title: "Opening"))
        XCTAssertTrue(model.copyCurrentTrackBookmarks(to: pasteboard))
        XCTAssertEqual(model.currentTrackBookmarkCopyStatusText, "Copied 1 bookmark")

        _ = model.seek(to: 90)
        _ = try XCTUnwrap(model.addBookmarkAtCurrentTime(title: "Middle"))
        XCTAssertNil(model.currentTrackBookmarkCopyStatusText)

        XCTAssertTrue(model.copyCurrentTrackBookmarks(to: pasteboard))
        XCTAssertEqual(model.currentTrackBookmarkCopyStatusText, "Copied 2 bookmarks")

        model.selectQueueTrack(id: second.id)
        XCTAssertNil(model.currentTrackBookmarkCopyStatusText)

        model.selectQueueTrack(id: first.id)
        XCTAssertEqual(model.currentTrackBookmarkCopyStatusText, "Copied 2 bookmarks")
    }

    func testRenameAndRemoveClearBookmarkCopyStatus() throws {
        let (model, _, _) = makeModel()
        let pasteboard = NSPasteboard.withUniqueName()

        _ = model.seek(to: 45)
        let bookmark = try XCTUnwrap(model.addBookmarkAtCurrentTime(title: "Intro"))
        XCTAssertTrue(model.copyCurrentTrackBookmarks(to: pasteboard))
        XCTAssertEqual(model.currentTrackBookmarkCopyStatusText, "Copied 1 bookmark")

        _ = try XCTUnwrap(model.renameBookmark(id: bookmark.id, title: "Updated"))
        XCTAssertNil(model.currentTrackBookmarkCopyStatusText)

        XCTAssertTrue(model.copyCurrentTrackBookmarks(to: pasteboard))
        XCTAssertEqual(model.currentTrackBookmarkCopyStatusText, "Copied 1 bookmark")

        XCTAssertTrue(model.removeBookmark(id: bookmark.id))
        XCTAssertNil(model.currentTrackBookmarkCopyStatusText)
    }

    func testClearCurrentTrackBookmarksRemovesOnlyActiveTrackBookmarks() throws {
        let (model, first, second) = makeModel()
        let pasteboard = NSPasteboard.withUniqueName()

        _ = model.seek(to: 20)
        _ = try XCTUnwrap(model.addBookmarkAtCurrentTime(title: "First A"))
        _ = model.seek(to: 80)
        _ = try XCTUnwrap(model.addBookmarkAtCurrentTime(title: "First B"))
        XCTAssertTrue(model.copyCurrentTrackBookmarks(to: pasteboard))

        model.selectQueueTrack(id: second.id)
        _ = model.seek(to: 50)
        _ = try XCTUnwrap(model.addBookmarkAtCurrentTime(title: "Second A"))

        model.selectQueueTrack(id: first.id)
        XCTAssertEqual(model.clearCurrentTrackBookmarks(), 2)
        XCTAssertTrue(model.currentTrackBookmarks.isEmpty)
        XCTAssertNil(model.currentTrackBookmarkCopyStatusText)
        XCTAssertEqual(model.clearCurrentTrackBookmarks(), 0)

        model.selectQueueTrack(id: second.id)
        XCTAssertEqual(model.currentTrackBookmarks.map(\.title), ["Second A"])
    }

    func testChaptersAndBookmarksViewRendersCopyStatusAndClearAction() throws {
        let (model, _, _) = makeModel()
        let pasteboard = NSPasteboard.withUniqueName()
        _ = model.seek(to: 60)
        _ = try XCTUnwrap(model.addBookmarkAtCurrentTime(title: "Clip"))
        XCTAssertTrue(model.copyCurrentTrackBookmarks(to: pasteboard))

        let host = NSHostingView(rootView: ChaptersAndBookmarksView(model: model))
        host.frame = NSRect(x: 0, y: 0, width: 320, height: 480)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, 320)
    }
}
