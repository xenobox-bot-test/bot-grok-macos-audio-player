import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelBookmarkNoteTests: XCTestCase {
    private func makeModel() -> (PlayerViewModel, AudioTrack, AudioTrack) {
        let first = AudioTrack(url: URL(fileURLWithPath: "/tmp/episode-1.mp3"), title: "Episode 1", duration: 600)
        let second = AudioTrack(url: URL(fileURLWithPath: "/tmp/episode-2.mp3"), title: "Episode 2", duration: 600)
        let chapters = [
            Chapter(trackID: first.id, title: "Intro", startTime: 0),
            Chapter(trackID: first.id, title: "Guest Interview", startTime: 65)
        ]
        let controller = PlaybackController(
            playlist: Playlist(tracks: [first, second], currentTrackID: first.id),
            engine: StubAudioEngine()
        )
        let model = PlayerViewModel(library: [first, second], controller: controller, chapters: chapters)
        model.selectQueueTrack(id: first.id)
        return (model, first, second)
    }

    private func addBookmark(_ model: PlayerViewModel, at time: TimeInterval, title: String? = nil, note: String? = nil) throws -> Bookmark {
        _ = model.seek(to: time)
        return try XCTUnwrap(model.addBookmarkAtCurrentTime(title: title, note: note))
    }

    func testAddBookmarkAtCurrentTimeStoresNormalizedNote() throws {
        let (model, _, _) = makeModel()
        let bookmark = try addBookmark(model, at: 45, title: "Sponsor", note: "  skip\nthis part ")
        XCTAssertEqual(bookmark.note, "skip this part")
        XCTAssertEqual(model.currentTrackBookmarks.first?.note, "skip this part")
    }

    func testAddBookmarkForTrackAtCapturedTimeKeepsTimeAfterPlaybackMoves() throws {
        let (model, first, _) = makeModel()
        _ = model.seek(to: 30)
        let capturedTime = model.controller.currentTime
        _ = model.seek(to: 80)

        let bookmark = try XCTUnwrap(model.addBookmark(forTrackID: first.id, at: capturedTime, title: "Captured", note: "opened earlier"))
        XCTAssertEqual(bookmark.time, 30)
        XCTAssertEqual(bookmark.note, "opened earlier")
    }

    func testAddBookmarkForDifferentTrackIsRejected() throws {
        let (model, _, second) = makeModel()
        XCTAssertNil(model.addBookmark(forTrackID: second.id, at: 20, title: "Wrong track", note: "nope"))
        XCTAssertTrue(model.currentTrackBookmarks.isEmpty)
    }

    func testUpdateBookmarkNoteSetsNoteAndBumpsRevision() throws {
        let (model, _, _) = makeModel()
        let bookmark = try addBookmark(model, at: 100, title: "Quote")
        let revisionBefore = model.revision

        let updated = try XCTUnwrap(model.updateBookmarkNote(id: bookmark.id, note: "  Worth\treplaying "))
        XCTAssertEqual(updated.note, "Worth replaying")
        XCTAssertEqual(updated.title, "Quote")
        XCTAssertEqual(model.bookmarkNote(id: bookmark.id), "Worth replaying")
        XCTAssertGreaterThan(model.revision, revisionBefore)
    }

    func testUpdateBookmarkNoteWithBlankTextClearsNote() throws {
        let (model, _, _) = makeModel()
        let bookmark = try addBookmark(model, at: 120, title: "Quote", note: "temporary")
        let cleared = try XCTUnwrap(model.updateBookmarkNote(id: bookmark.id, note: " \n "))
        XCTAssertNil(cleared.note)
        XCTAssertEqual(model.bookmarkNote(id: bookmark.id), "")
    }

    func testUpdateBookmarkNoteUnknownIDReturnsNil() throws {
        let (model, _, _) = makeModel()
        _ = try addBookmark(model, at: 10, title: "Only")
        XCTAssertNil(model.updateBookmarkNote(id: UUID(), note: "missing"))
        XCTAssertEqual(model.bookmarkNote(id: UUID()), "")
    }

    func testUpdateBookmarkChangesTitleAndNoteTogether() throws {
        let (model, _, _) = makeModel()
        let bookmark = try addBookmark(model, at: 150, title: "Old title", note: "old note")

        let updated = try XCTUnwrap(model.updateBookmark(id: bookmark.id, title: " New title ", note: "new note"))
        XCTAssertEqual(updated.title, "New title")
        XCTAssertEqual(updated.note, "new note")
        XCTAssertEqual(updated.time, 150)
        XCTAssertEqual(model.currentTrackBookmarks, [updated])
    }

    func testUpdateBookmarkWithBlankNoteRemovesNote() throws {
        let (model, _, _) = makeModel()
        let bookmark = try addBookmark(model, at: 160, title: "Keep", note: "remove me")
        let updated = try XCTUnwrap(model.updateBookmark(id: bookmark.id, title: "Keep", note: ""))
        XCTAssertNil(updated.note)
    }

    func testUpdateBookmarkUnknownIDReturnsNil() throws {
        let (model, _, _) = makeModel()
        XCTAssertNil(model.updateBookmark(id: UUID(), title: "x", note: "y"))
    }

    func testRenameBookmarkKeepsItsNote() throws {
        let (model, _, _) = makeModel()
        let bookmark = try addBookmark(model, at: 170, title: "Before", note: "still here")
        let renamed = try XCTUnwrap(model.renameBookmark(id: bookmark.id, title: "After"))
        XCTAssertEqual(renamed.title, "After")
        XCTAssertEqual(renamed.note, "still here")
    }

    func testSearchMatchesBookmarkNoteText() throws {
        let (model, _, _) = makeModel()
        _ = try addBookmark(model, at: 20, title: "First", note: "Mentions the author interview")
        _ = try addBookmark(model, at: 220, title: "Second", note: "Unrelated")

        model.chapterBookmarkSearchText = "AUTHOR"
        XCTAssertEqual(model.visibleCurrentTrackBookmarks.map(\.title), ["First"])
        XCTAssertEqual(model.chapterBookmarkSearchSummaryText, "1 of 4 shown")
    }

    func testSearchByNoteDoesNotShowBookmarksWithoutMatchingNote() throws {
        let (model, _, _) = makeModel()
        _ = try addBookmark(model, at: 40, title: "Plain")
        model.chapterBookmarkSearchText = "plain note"
        XCTAssertTrue(model.visibleCurrentTrackBookmarks.isEmpty)
        XCTAssertEqual(model.bookmarksSectionEmptyText, "No matching bookmarks")
    }

    func testExportTextAppendsNotesOnlyForAnnotatedBookmarks() throws {
        let (model, _, _) = makeModel()
        _ = try addBookmark(model, at: 35, title: "Opening hook")
        _ = try addBookmark(model, at: 125, title: "Key quote", note: "use in show notes")
        XCTAssertEqual(model.currentTrackBookmarksExportText, "0:35 Opening hook\n2:05 Key quote - use in show notes")
    }

    func testUpdatingNoteClearsBookmarkCopyStatus() throws {
        let (model, _, _) = makeModel()
        let bookmark = try addBookmark(model, at: 50, title: "Copied")
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("bookmark-note-tests-\(UUID().uuidString)"))
        XCTAssertTrue(model.copyCurrentTrackBookmarks(to: pasteboard))
        XCTAssertEqual(model.currentTrackBookmarkCopyStatusText, "Copied 1 bookmark")

        _ = model.updateBookmarkNote(id: bookmark.id, note: "changed")
        XCTAssertNil(model.currentTrackBookmarkCopyStatusText)
        XCTAssertEqual(pasteboard.string(forType: .string), "0:50 Copied")
    }

    func testAddAndEditBookmarkFormsRenderWithNotes() throws {
        let (model, first, _) = makeModel()
        let bookmark = try addBookmark(model, at: 60, title: "Highlight", note: "inline note")
        var title = bookmark.title
        var note = model.bookmarkNote(id: bookmark.id)
        var newTitle = ""
        var newNote = ""

        let editHost = NSHostingView(
            rootView: RenameBookmarkForm(
                model: model,
                bookmark: bookmark,
                titleText: Binding(get: { title }, set: { title = $0 }),
                noteText: Binding(get: { note }, set: { note = $0 }),
                onFinished: {}
            )
        )
        editHost.frame = NSRect(x: 0, y: 0, width: 280, height: 200)
        editHost.layoutSubtreeIfNeeded()
        XCTAssertEqual(editHost.frame.width, 280)

        let addHost = NSHostingView(
            rootView: AddBookmarkForm(
                model: model,
                trackID: first.id,
                time: 90,
                titleText: Binding(get: { newTitle }, set: { newTitle = $0 }),
                noteText: Binding(get: { newNote }, set: { newNote = $0 }),
                onFinished: {}
            )
        )
        addHost.frame = NSRect(x: 0, y: 0, width: 300, height: 200)
        addHost.layoutSubtreeIfNeeded()
        XCTAssertEqual(addHost.frame.width, 300)

        let listHost = NSHostingView(rootView: ChaptersAndBookmarksView(model: model))
        listHost.frame = NSRect(x: 0, y: 0, width: 320, height: 480)
        listHost.layoutSubtreeIfNeeded()
        XCTAssertEqual(listHost.frame.width, 320)
    }
}
