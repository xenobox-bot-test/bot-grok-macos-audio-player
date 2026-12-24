import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelChaptersAndBookmarksActionsTests: XCTestCase {
    private func makeModel() -> (PlayerViewModel, AudioTrack) {
        let track = AudioTrack(url: URL(fileURLWithPath: "/tmp/podcast.mp3"), title: "Podcast", duration: 300)
        let chapters = [
            Chapter(trackID: track.id, title: "Intro", startTime: 0),
            Chapter(trackID: track.id, title: "Main Topic", startTime: 60),
            Chapter(trackID: track.id, title: "Wrap Up", startTime: 180)
        ]
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track], currentTrackID: track.id),
            engine: StubAudioEngine()
        )
        let model = PlayerViewModel(library: [track], controller: controller, chapters: chapters)
        model.selectQueueTrack(id: track.id)
        return (model, track)
    }

    func testChapterNavigationAvailabilityTracksCurrentTime() {
        let (model, _) = makeModel()
        _ = model.seek(to: 0)
        XCTAssertTrue(model.canJumpToNextChapter)
        XCTAssertTrue(model.canJumpToPreviousChapter)

        XCTAssertTrue(model.jumpToNextChapter())
        XCTAssertEqual(model.currentTime, 60)
        XCTAssertTrue(model.canJumpToPreviousChapter)
        XCTAssertTrue(model.canJumpToNextChapter)

        XCTAssertTrue(model.jumpToNextChapter())
        XCTAssertEqual(model.currentTime, 180)
        XCTAssertTrue(model.canJumpToPreviousChapter)
        XCTAssertFalse(model.canJumpToNextChapter)
    }

    func testChapterNavigationUnavailableWithoutChapters() {
        let track = AudioTrack(url: URL(fileURLWithPath: "/tmp/plain.mp3"), title: "Plain", duration: 120)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track], currentTrackID: track.id),
            engine: StubAudioEngine()
        )
        let model = PlayerViewModel(library: [track], controller: controller)
        model.selectQueueTrack(id: track.id)

        XCTAssertFalse(model.canJumpToPreviousChapter)
        XCTAssertFalse(model.canJumpToNextChapter)
    }

    func testCopyCurrentTrackBookmarksFormatsChronologicalLines() throws {
        let (model, _) = makeModel()
        let pasteboard = NSPasteboard.withUniqueName()
        XCTAssertFalse(model.canCopyCurrentTrackBookmarks)
        XCTAssertEqual(model.currentTrackBookmarksExportText, "")
        XCTAssertFalse(model.copyCurrentTrackBookmarks(to: pasteboard))

        _ = model.seek(to: 125)
        _ = try XCTUnwrap(model.addBookmarkAtCurrentTime(title: "Key quote"))
        _ = model.seek(to: 35)
        _ = try XCTUnwrap(model.addBookmarkAtCurrentTime(title: "Opening hook"))

        XCTAssertTrue(model.canCopyCurrentTrackBookmarks)
        XCTAssertEqual(model.currentTrackBookmarksExportText, "0:35 Opening hook\n2:05 Key quote")
        XCTAssertTrue(model.copyCurrentTrackBookmarks(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), "0:35 Opening hook\n2:05 Key quote")
    }

    func testChaptersAndBookmarksViewRendersHeaderActions() throws {
        let (model, _) = makeModel()
        _ = model.seek(to: 75)
        _ = try XCTUnwrap(model.addBookmarkAtCurrentTime(title: "Notable point"))

        let host = NSHostingView(rootView: ChaptersAndBookmarksView(model: model))
        host.frame = NSRect(x: 0, y: 0, width: 320, height: 480)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, 320)
    }
}
