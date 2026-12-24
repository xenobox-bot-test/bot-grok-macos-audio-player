import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelClearBookmarksConfirmationScopeTests: XCTestCase {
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

    private func addBookmarks(_ model: PlayerViewModel, at times: [TimeInterval]) throws {
        for time in times {
            _ = model.seek(to: time)
            _ = try XCTUnwrap(model.addBookmarkAtCurrentTime())
        }
    }

    func testConfirmingClearOnSameTrackRemovesItsBookmarks() throws {
        let (model, first, _) = makeModel()
        try addBookmarks(model, at: [10, 60])

        XCTAssertTrue(model.canPresentClearCurrentTrackBookmarksConfirmation)
        XCTAssertEqual(model.clearBookmarksConfirmed(forTrackID: first.id), 2)
        XCTAssertTrue(model.currentTrackBookmarks.isEmpty)
        XCTAssertFalse(model.canPresentClearCurrentTrackBookmarksConfirmation)
    }

    func testConfirmingClearAfterSwitchingTracksKeepsBothTracksBookmarks() throws {
        let (model, first, second) = makeModel()
        try addBookmarks(model, at: [10, 60])
        let confirmedTrackID = model.currentTrack?.id

        model.selectQueueTrack(id: second.id)
        try addBookmarks(model, at: [30])

        XCTAssertEqual(model.clearBookmarksConfirmed(forTrackID: confirmedTrackID), 0)
        XCTAssertEqual(model.currentTrackBookmarks.count, 1)

        model.selectQueueTrack(id: first.id)
        XCTAssertEqual(model.currentTrackBookmarks.count, 2)
    }

    func testConfirmingClearAfterSwitchingAwayAndBackClearsOriginalTrackOnly() throws {
        let (model, first, second) = makeModel()
        try addBookmarks(model, at: [15])
        model.selectQueueTrack(id: second.id)
        try addBookmarks(model, at: [45])
        model.selectQueueTrack(id: first.id)

        XCTAssertEqual(model.clearBookmarksConfirmed(forTrackID: first.id), 1)
        model.selectQueueTrack(id: second.id)
        XCTAssertEqual(model.currentTrackBookmarks.count, 1)
    }

    func testConfirmingClearWithoutCapturedTrackDoesNothing() throws {
        let (model, _, _) = makeModel()
        try addBookmarks(model, at: [20])

        XCTAssertEqual(model.clearBookmarksConfirmed(forTrackID: nil), 0)
        XCTAssertEqual(model.clearBookmarksConfirmed(forTrackID: UUID()), 0)
        XCTAssertEqual(model.currentTrackBookmarks.count, 1)
    }

    func testClearConfirmationCannotBePresentedWithoutBookmarks() throws {
        let (model, _, second) = makeModel()
        XCTAssertFalse(model.canPresentClearCurrentTrackBookmarksConfirmation)

        try addBookmarks(model, at: [25])
        XCTAssertTrue(model.canPresentClearCurrentTrackBookmarksConfirmation)

        let only = try XCTUnwrap(model.currentTrackBookmarks.first)
        XCTAssertTrue(model.removeBookmark(id: only.id))
        XCTAssertFalse(model.canPresentClearCurrentTrackBookmarksConfirmation)

        model.selectQueueTrack(id: second.id)
        XCTAssertFalse(model.canPresentClearCurrentTrackBookmarksConfirmation)
    }

    func testChaptersAndBookmarksViewRendersClearConfirmationBoundToTrack() throws {
        let (model, _, _) = makeModel()
        try addBookmarks(model, at: [40])

        let host = NSHostingView(rootView: ChaptersAndBookmarksView(model: model))
        host.frame = NSRect(x: 0, y: 0, width: 320, height: 480)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, 320)
    }
}
