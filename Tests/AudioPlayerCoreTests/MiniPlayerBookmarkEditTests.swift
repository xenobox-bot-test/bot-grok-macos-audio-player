import XCTest
@testable import AudioPlayerCore

final class MiniPlayerBookmarkEditTests: XCTestCase {
    private let trackID = UUID()

    private func bookmark(title: String? = "Key idea", time: TimeInterval = 65, note: String? = "Listen again") -> Bookmark {
        Bookmark(trackID: trackID, title: title, time: time, note: note)
    }

    func testSessionStartsWithTheBookmarkLabelAndNoteAsDrafts() {
        let session = MiniPlayerBookmarkEditSession(bookmark: bookmark())
        XCTAssertEqual(session.labelDraft, "Key idea")
        XCTAssertEqual(session.noteDraft, "Listen again")
        XCTAssertEqual(session.originalTitle, "Key idea")
        XCTAssertEqual(session.originalNote, "Listen again")
        XCTAssertFalse(session.hasChanges)
    }

    func testSessionWithoutANoteStartsWithAnEmptyNoteDraft() {
        let session = MiniPlayerBookmarkEditSession(bookmark: bookmark(note: nil))
        XCTAssertEqual(session.noteDraft, "")
        XCTAssertNil(session.resolvedNote)
        XCTAssertFalse(session.hasChanges)
    }

    func testChangingTheLabelCountsAsAChange() {
        var session = MiniPlayerBookmarkEditSession(bookmark: bookmark())
        session.labelDraft = "Guest story"
        XCTAssertTrue(session.hasChanges)
        XCTAssertEqual(session.resolvedTitle, "Guest story")
    }

    func testChangingOnlyTheNoteCountsAsAChange() {
        var session = MiniPlayerBookmarkEditSession(bookmark: bookmark())
        session.noteDraft = "Quote at the start"
        XCTAssertTrue(session.hasChanges)
        XCTAssertEqual(session.resolvedNote, "Quote at the start")
    }

    func testWhitespaceOnlyDifferencesAreNotChanges() {
        var session = MiniPlayerBookmarkEditSession(bookmark: bookmark())
        session.labelDraft = "  Key   idea "
        session.noteDraft = " Listen again  "
        XCTAssertFalse(session.hasChanges)
    }

    func testClearingTheLabelFallsBackToTheTimestampTitle() {
        var session = MiniPlayerBookmarkEditSession(bookmark: bookmark())
        session.labelDraft = "   "
        XCTAssertEqual(session.resolvedTitle, Bookmark.defaultTitle(for: 65))
        XCTAssertTrue(session.hasChanges)
    }

    func testClearingTheNoteRemovesIt() {
        var session = MiniPlayerBookmarkEditSession(bookmark: bookmark())
        session.noteDraft = ""
        XCTAssertNil(session.resolvedNote)
        XCTAssertTrue(session.hasChanges)
    }

    func testLabelAtTheLimitIsAcceptedAndOneMoreIsRejected() {
        let atLimit = String(repeating: "a", count: MiniPlayerBookmarkEdit.labelLimit)
        XCTAssertNil(MiniPlayerBookmarkEdit.problem(labelDraft: atLimit, noteDraft: ""))
        XCTAssertEqual(
            MiniPlayerBookmarkEdit.problem(labelDraft: atLimit + "a", noteDraft: ""),
            "Label can be up to 80 characters"
        )
    }

    func testNoteAtTheLimitIsAcceptedAndOneMoreIsRejected() {
        let atLimit = String(repeating: "b", count: MiniPlayerBookmarkEdit.noteLimit)
        XCTAssertNil(MiniPlayerBookmarkEdit.problem(labelDraft: "Fine", noteDraft: atLimit))
        XCTAssertEqual(
            MiniPlayerBookmarkEdit.problem(labelDraft: "Fine", noteDraft: atLimit + "b"),
            "Note can be up to 240 characters"
        )
    }

    func testSessionReportsItsOwnDraftProblem() {
        var session = MiniPlayerBookmarkEditSession(bookmark: bookmark())
        XCTAssertNil(session.problem)
        session.noteDraft = String(repeating: "n", count: MiniPlayerBookmarkEdit.noteLimit + 1)
        XCTAssertEqual(session.problem, MiniPlayerBookmarkText.noteTooLong)
    }

    func testSessionIsActiveOnlyOnItsOwnTrackWhileTheBookmarkExists() {
        let mark = bookmark()
        let session = MiniPlayerBookmarkEditSession(bookmark: mark)
        XCTAssertTrue(MiniPlayerBookmarkEdit.isActive(session, currentTrackID: trackID, bookmarkIDsInCurrentTrack: [mark.id]))
        XCTAssertFalse(MiniPlayerBookmarkEdit.isActive(session, currentTrackID: UUID(), bookmarkIDsInCurrentTrack: [mark.id]))
        XCTAssertFalse(MiniPlayerBookmarkEdit.isActive(session, currentTrackID: nil, bookmarkIDsInCurrentTrack: [mark.id]))
        XCTAssertFalse(MiniPlayerBookmarkEdit.isActive(session, currentTrackID: trackID, bookmarkIDsInCurrentTrack: []))
        XCTAssertFalse(MiniPlayerBookmarkEdit.isActive(nil, currentTrackID: trackID, bookmarkIDsInCurrentTrack: [mark.id]))
    }

    func testEditStatusTextsNameTheSavedBookmarkAndUnchangedBookmark() {
        XCTAssertEqual(MiniPlayerBookmarkText.savedStatus(title: "Guest story", timeText: "1:05"), "Saved Guest story at 1:05 from the Mini Player")
        XCTAssertEqual(MiniPlayerBookmarkText.unchangedStatus(title: "Key idea"), "No changes to Key idea")
        XCTAssertEqual(MiniPlayerBookmarkText.editHelp(title: "Key idea"), "Edit Key idea")
    }
}
