import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelBookmarkNavigationTests: XCTestCase {
    private func makeModel() -> (PlayerViewModel, AudioTrack) {
        let track = AudioTrack(url: URL(fileURLWithPath: "/tmp/episode.mp3"), title: "Episode 1", duration: 300)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track], currentTrackID: track.id),
            engine: StubAudioEngine()
        )
        let model = PlayerViewModel(library: [track], controller: controller)
        model.selectQueueTrack(id: track.id)
        return (model, track)
    }

    private func addBookmarks(_ model: PlayerViewModel, at times: [(TimeInterval, String)]) {
        for (time, title) in times {
            _ = model.seek(to: time)
            XCTAssertNotNil(model.addBookmarkAtCurrentTime(title: title))
        }
    }

    func testNextBookmarkButtonJumpsForwardThroughBookmarks() {
        let (model, _) = makeModel()
        addBookmarks(model, at: [(30, "Intro"), (90, "Story"), (180, "Guest")])
        _ = model.seek(to: 0)

        XCTAssertTrue(model.canJumpToNextBookmark)
        XCTAssertTrue(model.jumpToNextBookmark())
        XCTAssertEqual(model.controller.currentTime, 30, accuracy: 0.01)
        XCTAssertTrue(model.jumpToNextBookmark())
        XCTAssertEqual(model.controller.currentTime, 90, accuracy: 0.01)
        XCTAssertTrue(model.jumpToNextBookmark())
        XCTAssertEqual(model.controller.currentTime, 180, accuracy: 0.01)
        XCTAssertFalse(model.canJumpToNextBookmark)
        XCTAssertFalse(model.jumpToNextBookmark())
        XCTAssertEqual(model.controller.currentTime, 180, accuracy: 0.01)
    }

    func testPreviousBookmarkRestartsThenStepsBack() {
        let (model, _) = makeModel()
        addBookmarks(model, at: [(30, "Intro"), (90, "Story"), (180, "Guest")])
        _ = model.seek(to: 200)

        XCTAssertTrue(model.jumpToPreviousBookmark())
        XCTAssertEqual(model.controller.currentTime, 180, accuracy: 0.01)
        XCTAssertTrue(model.jumpToPreviousBookmark())
        XCTAssertEqual(model.controller.currentTime, 90, accuracy: 0.01)
        XCTAssertTrue(model.jumpToPreviousBookmark())
        XCTAssertEqual(model.controller.currentTime, 30, accuracy: 0.01)
        XCTAssertFalse(model.canJumpToPreviousBookmark)
        XCTAssertFalse(model.jumpToPreviousBookmark())
    }

    func testBookmarkJumpsCanBeUndoneWithBackToPreviousPosition() {
        let (model, _) = makeModel()
        addBookmarks(model, at: [(30, "Intro"), (90, "Story")])
        _ = model.seek(to: 50)

        XCTAssertTrue(model.jumpToNextBookmark())
        XCTAssertEqual(model.controller.currentTime, 90, accuracy: 0.01)
        XCTAssertTrue(model.canReturnToPreviousSeekPosition)
        XCTAssertTrue(model.returnToPreviousSeekPosition())
        XCTAssertEqual(model.controller.currentTime, 50, accuracy: 0.01)
    }

    func testPositionTextFollowsThePlayheadBetweenBookmarks() {
        let (model, _) = makeModel()
        XCTAssertNil(model.bookmarkNavigationPositionText)
        addBookmarks(model, at: [(30, "Intro"), (90, "Story")])

        _ = model.seek(to: 10)
        XCTAssertEqual(model.bookmarkNavigationPositionText, "Before the first of 2 bookmarks")
        _ = model.seek(to: 95)
        XCTAssertEqual(model.bookmarkNavigationPositionText, "Bookmark 2 of 2: Story")
    }

    func testButtonHelpNamesTheTargetBookmark() {
        let (model, _) = makeModel()
        XCTAssertEqual(model.nextBookmarkButtonHelp, "Add a bookmark to jump between bookmarks")
        addBookmarks(model, at: [(30, "Intro"), (90, "Story")])

        _ = model.seek(to: 40)
        XCTAssertEqual(model.nextBookmarkButtonHelp, "Jump to Story at 1:30")
        XCTAssertEqual(model.previousBookmarkButtonHelp, "Jump back to Intro at 0:30")
        _ = model.seek(to: 120)
        XCTAssertEqual(model.nextBookmarkButtonHelp, "No bookmark after the current time")
        XCTAssertFalse(model.canJumpToNextBookmark)
    }

    func testBookmarkNavigationShortcutsJumpBetweenBookmarks() {
        let (model, _) = makeModel()
        addBookmarks(model, at: [(30, "Intro"), (90, "Story")])
        _ = model.seek(to: 0)

        XCTAssertEqual(model.shortcutDisplayText(for: .nextBookmark), "⌥⇧⌘→")
        XCTAssertEqual(model.shortcutDisplayText(for: .previousBookmark), "⌥⇧⌘←")
        XCTAssertTrue(model.performShortcut(.nextBookmark))
        XCTAssertEqual(model.controller.currentTime, 30, accuracy: 0.01)
        XCTAssertTrue(model.performShortcut(.nextBookmark))
        XCTAssertEqual(model.controller.currentTime, 90, accuracy: 0.01)
        XCTAssertFalse(model.performShortcut(.nextBookmark))
        XCTAssertTrue(model.performShortcut(.previousBookmark))
        XCTAssertEqual(model.controller.currentTime, 30, accuracy: 0.01)
    }

    func testNavigationIsUnavailableWithoutALoadedTrack() {
        let track = AudioTrack(url: URL(fileURLWithPath: "/tmp/episode.mp3"), title: "Episode 1", duration: 300)
        let model = PlayerViewModel(library: [track], controller: PlaybackController(playlist: Playlist(tracks: [track]), engine: StubAudioEngine()))

        XCTAssertFalse(model.canJumpToNextBookmark)
        XCTAssertFalse(model.canJumpToPreviousBookmark)
        XCTAssertFalse(model.jumpToNextBookmark())
        XCTAssertNil(model.bookmarkNavigationPositionText)
    }

    func testBookmarksViewRendersNavigationButtons() {
        let (model, _) = makeModel()
        addBookmarks(model, at: [(30, "Intro"), (90, "Story")])
        let view = ChaptersAndBookmarksView(model: model).frame(width: 360, height: 480)
        let renderer = ImageRenderer(content: view)
        XCTAssertNotNil(renderer.nsImage)
    }
}
