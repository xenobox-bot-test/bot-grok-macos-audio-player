import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class MiniPlayerBookmarkEditStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1

    func load(url: URL) throws {
        isLoaded = true
        duration = 240
        currentTime = 0
    }

    func play() -> Bool {
        isPlaying = true
        return true
    }

    func pause() { isPlaying = false }

    func stop() {
        isPlaying = false
        currentTime = 0
    }

    func seek(to time: TimeInterval) {
        currentTime = min(max(time, 0), duration)
    }
}

@MainActor
final class PlayerViewModelMiniPlayerBookmarkEditTests: XCTestCase {
    private var track: AudioTrack!
    private var other: AudioTrack!
    private var model: PlayerViewModel!

    private func makeModel(withCurrentTrack: Bool = true) {
        track = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", duration: 240, kind: .podcast)
        other = AudioTrack(url: URL(fileURLWithPath: "/lib/other.m4a"), title: "Other", duration: 240, kind: .podcast)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track, other], currentTrackID: withCurrentTrack ? track.id : nil),
            engine: MiniPlayerBookmarkEditStubEngine()
        )
        model = PlayerViewModel(library: [track, other], controller: controller)
        if withCurrentTrack {
            model.selectQueueTrack(id: track.id)
        }
    }

    @discardableResult
    private func addBookmark(at time: TimeInterval, label: String, note: String = "") -> UUID {
        XCTAssertTrue(model.seek(to: time))
        XCTAssertTrue(model.addMiniPlayerBookmark(label: label, note: note))
        guard let row = model.miniPlayerBookmarkRows.first(where: { abs($0.time - time) < 0.001 }) else {
            XCTFail("Missing bookmark at \(time)")
            return UUID()
        }
        return row.id
    }

    override func setUp() async throws {
        makeModel()
    }

    func testBeginningAnEditPrefillsTheLabelAndNote() {
        let id = addBookmark(at: 65, label: "Key idea", note: "Listen again")
        XCTAssertTrue(model.canEditMiniPlayerBookmark(id))
        XCTAssertTrue(model.beginEditingMiniPlayerBookmark(id))
        XCTAssertEqual(model.editingMiniPlayerBookmarkID, id)
        XCTAssertTrue(model.isEditingMiniPlayerBookmark(id))
        XCTAssertEqual(model.miniPlayerBookmarkEditLabelDraft, "Key idea")
        XCTAssertEqual(model.miniPlayerBookmarkEditNoteDraft, "Listen again")
        XCTAssertEqual(model.miniPlayerBookmarkEditTimeText, "1:05")
        XCTAssertFalse(model.miniPlayerBookmarkEditHasChanges)
        XCTAssertTrue(model.canSaveMiniPlayerBookmarkEdit)
    }

    func testSavingANewLabelAndNoteUpdatesTheRowAndReportsIt() {
        let id = addBookmark(at: 65, label: "Key idea", note: "Listen again")
        XCTAssertTrue(model.beginEditingMiniPlayerBookmark(id))
        model.setMiniPlayerBookmarkEditLabelDraft("Guest story")
        model.setMiniPlayerBookmarkEditNoteDraft("  Quote   at the start ")
        XCTAssertTrue(model.miniPlayerBookmarkEditHasChanges)
        XCTAssertTrue(model.saveMiniPlayerBookmarkEdit())
        XCTAssertNil(model.editingMiniPlayerBookmarkID)
        let row = model.miniPlayerBookmarkRows.first { $0.id == id }
        XCTAssertEqual(row?.title, "Guest story")
        XCTAssertEqual(row?.note, "Quote at the start")
        XCTAssertEqual(row?.time, 65)
        XCTAssertEqual(model.miniPlayerBookmarkStatusText, "Saved Guest story at 1:05 from the Mini Player")
    }

    func testSavingAClearedLabelUsesTheTimestampTitleAndAClearedNoteIsRemoved() {
        let id = addBookmark(at: 30, label: "Early", note: "Intro")
        XCTAssertTrue(model.beginEditingMiniPlayerBookmark(id))
        model.setMiniPlayerBookmarkEditLabelDraft("")
        model.setMiniPlayerBookmarkEditNoteDraft("")
        XCTAssertTrue(model.saveMiniPlayerBookmarkEdit())
        let row = model.miniPlayerBookmarkRows.first { $0.id == id }
        XCTAssertEqual(row?.title, Bookmark.defaultTitle(for: 30))
        XCTAssertNil(row?.note)
    }

    func testSavingWithoutChangesClosesTheEditAndSaysSo() {
        let id = addBookmark(at: 65, label: "Key idea")
        XCTAssertTrue(model.beginEditingMiniPlayerBookmark(id))
        model.setMiniPlayerBookmarkEditLabelDraft(" Key  idea ")
        XCTAssertTrue(model.saveMiniPlayerBookmarkEdit())
        XCTAssertNil(model.editingMiniPlayerBookmarkID)
        XCTAssertEqual(model.miniPlayerBookmarkRows.first { $0.id == id }?.title, "Key idea")
        XCTAssertEqual(model.miniPlayerBookmarkStatusText, "No changes to Key idea")
    }

    func testCancelDiscardsTheDraftsAndKeepsTheBookmark() {
        let id = addBookmark(at: 65, label: "Key idea", note: "Listen again")
        XCTAssertTrue(model.beginEditingMiniPlayerBookmark(id))
        model.setMiniPlayerBookmarkEditLabelDraft("Changed")
        model.setMiniPlayerBookmarkEditNoteDraft("Changed note")
        model.cancelMiniPlayerBookmarkEdit()
        XCTAssertNil(model.editingMiniPlayerBookmarkID)
        XCTAssertEqual(model.miniPlayerBookmarkEditLabelDraft, "")
        let row = model.miniPlayerBookmarkRows.first { $0.id == id }
        XCTAssertEqual(row?.title, "Key idea")
        XCTAssertEqual(row?.note, "Listen again")
    }

    func testTooLongLabelBlocksSavingUntilItIsShortened() {
        let id = addBookmark(at: 65, label: "Key idea")
        XCTAssertTrue(model.beginEditingMiniPlayerBookmark(id))
        model.setMiniPlayerBookmarkEditLabelDraft(String(repeating: "a", count: MiniPlayerBookmarkEdit.labelLimit + 1))
        XCTAssertEqual(model.miniPlayerBookmarkEditProblemText, "Label can be up to 80 characters")
        XCTAssertFalse(model.canSaveMiniPlayerBookmarkEdit)
        XCTAssertFalse(model.saveMiniPlayerBookmarkEdit())
        XCTAssertEqual(model.editingMiniPlayerBookmarkID, id)
        XCTAssertEqual(model.miniPlayerBookmarkRows.first { $0.id == id }?.title, "Key idea")
        XCTAssertEqual(model.miniPlayerBookmarkStatusText, "Label can be up to 80 characters")
        model.setMiniPlayerBookmarkEditLabelDraft("Short enough")
        XCTAssertNil(model.miniPlayerBookmarkEditProblemText)
        XCTAssertTrue(model.saveMiniPlayerBookmarkEdit())
        XCTAssertEqual(model.miniPlayerBookmarkRows.first { $0.id == id }?.title, "Short enough")
    }

    func testTooLongNoteBlocksSaving() {
        let id = addBookmark(at: 65, label: "Key idea")
        XCTAssertTrue(model.beginEditingMiniPlayerBookmark(id))
        model.setMiniPlayerBookmarkEditNoteDraft(String(repeating: "n", count: MiniPlayerBookmarkEdit.noteLimit + 1))
        XCTAssertEqual(model.miniPlayerBookmarkEditProblemText, "Note can be up to 240 characters")
        XCTAssertFalse(model.saveMiniPlayerBookmarkEdit())
        XCTAssertNil(model.miniPlayerBookmarkRows.first { $0.id == id }?.note)
    }

    func testEditingAnotherBookmarkSwitchesTheEditorToIt() {
        let first = addBookmark(at: 20, label: "First")
        let second = addBookmark(at: 90, label: "Second", note: "Later")
        XCTAssertTrue(model.beginEditingMiniPlayerBookmark(first))
        model.setMiniPlayerBookmarkEditLabelDraft("Draft for first")
        XCTAssertTrue(model.beginEditingMiniPlayerBookmark(second))
        XCTAssertEqual(model.editingMiniPlayerBookmarkID, second)
        XCTAssertFalse(model.isEditingMiniPlayerBookmark(first))
        XCTAssertEqual(model.miniPlayerBookmarkEditLabelDraft, "Second")
        XCTAssertEqual(model.miniPlayerBookmarkEditNoteDraft, "Later")
        XCTAssertEqual(model.miniPlayerBookmarkRows.first { $0.id == first }?.title, "First")
    }

    func testSwitchingTracksEndsTheEditAndItDoesNotComeBack() {
        let id = addBookmark(at: 65, label: "Key idea")
        XCTAssertTrue(model.beginEditingMiniPlayerBookmark(id))
        model.setMiniPlayerBookmarkEditLabelDraft("Unsaved")
        XCTAssertTrue(model.selectQueueTrack(id: other.id))
        XCTAssertNil(model.editingMiniPlayerBookmarkID)
        XCTAssertTrue(model.selectQueueTrack(id: track.id))
        XCTAssertNil(model.editingMiniPlayerBookmarkID)
        XCTAssertEqual(model.miniPlayerBookmarkRows.first { $0.id == id }?.title, "Key idea")
    }

    func testMovingToTheNextTrackEndsTheEdit() {
        let id = addBookmark(at: 65, label: "Key idea")
        XCTAssertTrue(model.beginEditingMiniPlayerBookmark(id))
        XCTAssertEqual(model.next(), .moved(other))
        XCTAssertNil(model.miniPlayerBookmarkEditSession)
        XCTAssertFalse(model.saveMiniPlayerBookmarkEdit())
    }

    func testRemovingTheEditedBookmarkEndsTheEdit() {
        let id = addBookmark(at: 65, label: "Key idea")
        let kept = addBookmark(at: 120, label: "Kept")
        XCTAssertTrue(model.beginEditingMiniPlayerBookmark(id))
        XCTAssertTrue(model.removeMiniPlayerBookmark(id))
        XCTAssertNil(model.editingMiniPlayerBookmarkID)
        XCTAssertEqual(model.miniPlayerBookmarkStatusText, "Removed Key idea from the Mini Player")
        XCTAssertTrue(model.beginEditingMiniPlayerBookmark(kept))
        XCTAssertTrue(model.removeMiniPlayerBookmark(id) == false)
        XCTAssertEqual(model.editingMiniPlayerBookmarkID, kept)
    }

    func testRemovingTheEditedBookmarkElsewhereEndsTheEdit() {
        let id = addBookmark(at: 65, label: "Key idea")
        XCTAssertTrue(model.beginEditingMiniPlayerBookmark(id))
        XCTAssertTrue(model.removeBookmark(id: id))
        XCTAssertNil(model.editingMiniPlayerBookmarkID)
        XCTAssertFalse(model.saveMiniPlayerBookmarkEdit())
    }

    func testUnknownBookmarkCannotBeEdited() {
        addBookmark(at: 65, label: "Key idea")
        XCTAssertFalse(model.canEditMiniPlayerBookmark(UUID()))
        XCTAssertFalse(model.beginEditingMiniPlayerBookmark(UUID()))
        XCTAssertNil(model.editingMiniPlayerBookmarkID)
        XCTAssertEqual(model.miniPlayerBookmarkStatusText, "That bookmark is not in this track")
    }

    func testBookmarkOfAnotherTrackCannotBeEdited() {
        let id = addBookmark(at: 65, label: "Key idea")
        XCTAssertTrue(model.selectQueueTrack(id: other.id))
        XCTAssertFalse(model.beginEditingMiniPlayerBookmark(id))
        XCTAssertNil(model.editingMiniPlayerBookmarkID)
    }

    func testWithoutATrackEditingAsksToPlayOne() {
        makeModel(withCurrentTrack: false)
        XCTAssertFalse(model.beginEditingMiniPlayerBookmark(UUID()))
        XCTAssertEqual(model.miniPlayerBookmarkStatusText, "Play a track before editing a bookmark from the Mini Player")
    }

    func testDraftsTypedWithoutAnEditAreIgnored() {
        model.setMiniPlayerBookmarkEditLabelDraft("Loose")
        model.setMiniPlayerBookmarkEditNoteDraft("Loose note")
        XCTAssertEqual(model.miniPlayerBookmarkEditLabelDraft, "")
        XCTAssertEqual(model.miniPlayerBookmarkEditNoteDraft, "")
        XCTAssertNil(model.miniPlayerBookmarkEditTimeText)
        XCTAssertFalse(model.canSaveMiniPlayerBookmarkEdit)
        model.cancelMiniPlayerBookmarkEdit()
        XCTAssertNil(model.editingMiniPlayerBookmarkID)
    }

    func testSavedEditStatusHidesAfterSwitchingTracks() {
        let id = addBookmark(at: 65, label: "Key idea")
        XCTAssertTrue(model.beginEditingMiniPlayerBookmark(id))
        model.setMiniPlayerBookmarkEditLabelDraft("Guest story")
        XCTAssertTrue(model.saveMiniPlayerBookmarkEdit())
        XCTAssertTrue(model.selectQueueTrack(id: other.id))
        XCTAssertNil(model.miniPlayerBookmarkStatusText)
    }
}
