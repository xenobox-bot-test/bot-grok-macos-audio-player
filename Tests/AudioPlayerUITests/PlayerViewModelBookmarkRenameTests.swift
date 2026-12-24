import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelBookmarkRenameTests: XCTestCase {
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

    func testRenameBookmarkUpdatesCurrentTrackBookmarksAndRevision() throws {
        let (model, track) = makeModel()
        _ = model.seek(to: 95)
        let bookmark = try XCTUnwrap(model.addBookmarkAtCurrentTime())
        XCTAssertEqual(bookmark.title, "Bookmark 1:35")
        let revisionBefore = model.revision

        let updated = try XCTUnwrap(model.renameBookmark(id: bookmark.id, title: "  Sponsor note "))
        XCTAssertEqual(updated.id, bookmark.id)
        XCTAssertEqual(updated.trackID, track.id)
        XCTAssertEqual(updated.time, 95)
        XCTAssertEqual(updated.title, "Sponsor note")
        XCTAssertEqual(model.currentTrackBookmarks.map(\.title), ["Sponsor note"])
        XCTAssertGreaterThan(model.revision, revisionBefore)
    }

    func testRenameBookmarkWithWhitespaceRestoresTimestampTitle() throws {
        let (model, _) = makeModel()
        _ = model.seek(to: 125)
        let bookmark = try XCTUnwrap(model.addBookmarkAtCurrentTime(title: "Quote"))

        let updated = try XCTUnwrap(model.renameBookmark(id: bookmark.id, title: "   "))
        XCTAssertEqual(updated.title, "Bookmark 2:05")
        XCTAssertEqual(model.currentTrackBookmarks.first?.title, "Bookmark 2:05")
    }

    func testRenameUnknownBookmarkReturnsNilWithoutTouchingRevision() throws {
        let (model, _) = makeModel()
        _ = model.seek(to: 40)
        let bookmark = try XCTUnwrap(model.addBookmarkAtCurrentTime(title: "Intro"))
        let revisionBefore = model.revision

        XCTAssertNil(model.renameBookmark(id: UUID(), title: "Changed"))
        XCTAssertEqual(model.currentTrackBookmarks, [bookmark])
        XCTAssertEqual(model.revision, revisionBefore)
    }

    func testRenameBookmarkFormAndBookmarksViewRender() throws {
        let (model, _) = makeModel()
        _ = model.seek(to: 60)
        let bookmark = try XCTUnwrap(model.addBookmarkAtCurrentTime(title: "Highlight"))
        var draft = bookmark.title
        var draftNote = ""

        let formHost = NSHostingView(
            rootView: RenameBookmarkForm(
                model: model,
                bookmark: bookmark,
                titleText: Binding(get: { draft }, set: { draft = $0 }),
                noteText: Binding(get: { draftNote }, set: { draftNote = $0 }),
                onFinished: {}
            )
        )
        formHost.frame = NSRect(x: 0, y: 0, width: 280, height: 140)
        formHost.layoutSubtreeIfNeeded()
        XCTAssertEqual(formHost.frame.width, 280)

        let listHost = NSHostingView(rootView: ChaptersAndBookmarksView(model: model))
        listHost.frame = NSRect(x: 0, y: 0, width: 320, height: 480)
        listHost.layoutSubtreeIfNeeded()
        XCTAssertEqual(listHost.frame.width, 320)
    }

    func testRenameBookmarkNormalizesMultilinePastedTitle() throws {
        let (model, _) = makeModel()
        _ = model.seek(to: 110)
        let bookmark = try XCTUnwrap(model.addBookmarkAtCurrentTime(title: "Note"))

        let updated = try XCTUnwrap(model.renameBookmark(id: bookmark.id, title: "Line one\n\tLine two\r\nLine three"))
        XCTAssertEqual(updated.title, "Line one Line two Line three")
        XCTAssertEqual(model.currentTrackBookmarks.first?.title, "Line one Line two Line three")
    }
}
