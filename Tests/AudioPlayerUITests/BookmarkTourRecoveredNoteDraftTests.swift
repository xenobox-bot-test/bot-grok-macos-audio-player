import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class BookmarkTourRecoveredNoteDraftTests: XCTestCase {
    private var directory: URL!
    private var engine: StubAudioEngine!
    private var daily: AudioTrack!
    private var tech: AudioTrack!
    private var first: Bookmark!
    private var second: Bookmark!
    private var third: Bookmark!
    private var ending: Bookmark!
    private var orphan: Bookmark!
    private var player: PlayerViewModel!
    private var tours: BookmarkTourModel!
    private var autoplay: BookmarkTourAutoplayModel!
    private var clock: TimeInterval = 0

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("bookmark-autoplay-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        engine = StubAudioEngine()
        daily = AudioTrack(url: directory.appendingPathComponent("daily.mp3"), title: "Daily", duration: 300, kind: .podcast)
        tech = AudioTrack(url: directory.appendingPathComponent("tech.mp3"), title: "Tech", duration: 300, kind: .podcast)
        first = Bookmark(trackID: daily.id, title: "First", time: 20)
        second = Bookmark(trackID: tech.id, title: "Second", time: 40)
        third = Bookmark(trackID: daily.id, title: "Third", time: 100)
        ending = Bookmark(trackID: daily.id, title: "Ending", time: 292)
        orphan = Bookmark(trackID: UUID(), title: "Missing", time: 10)
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: engine)
        controller.analyzesSilenceOnLoad = false
        player = PlayerViewModel(
            library: [daily, tech],
            controller: controller,
            bookmarks: [first, second, third, ending, orphan],
            libraryStore: InMemoryLibraryStore(tracks: [daily, tech])
        )
        tours = player.bookmarkTours
        tours.attach(store())
        autoplay = tours.autoplay
        autoplay.automaticTimer = false
        clock = 0
        autoplay.breakClock = { [weak self] in self?.clock ?? 0 }
    }

    private var restored: [BookmarkTourModel] = []

    override func tearDown() async throws {
        for model in restored {
            model.autoplay.stop()
        }
        autoplay?.stop()
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> MiniPlayerJSONFileStore<BookmarkTourState> {
        MiniPlayerJSONFileStore(fileURL: directory.appendingPathComponent("bookmark-tours.json"))
    }

    private func create(_ bookmarks: [Bookmark]? = nil, name: String = "Timed review") throws -> UUID {
        let ids = (bookmarks ?? [first, second, third]).map { $0.id }
        return try XCTUnwrap(tours.create(name: name, bookmarkIDs: ids, player: player), tours.errorText ?? "")
    }

    private func tour(_ id: UUID) throws -> BookmarkTour {
        try XCTUnwrap(tours.saved.tour(id))
    }

    private func configure(
        _ id: UUID,
        completion: BookmarkTourAutoplayCompletion = .keepStatus,
        onlyUnreviewed: Bool = false
    ) throws {
        var settings = BookmarkTourAutoplaySettings()
        settings.defaultSeconds = 10
        settings.completion = completion
        settings.onlyUnreviewed = onlyUnreviewed
        XCTAssertTrue(autoplay.save(settings, durations: [:], for: try tour(id)), tours.errorText ?? "")
    }

    private func listen(_ seconds: TimeInterval) {
        engine.currentTime += seconds
        autoplay.tick()
    }

    private var checkpointURL: URL {
        directory.appendingPathComponent("bookmark-tours-autoplay-checkpoint.json")
    }

    private func checkpoint() throws -> BookmarkTourCheckpoint {
        try JSONDecoder().decode(BookmarkTourCheckpoint.self, from: Data(contentsOf: checkpointURL))
    }

    private func relaunch() -> BookmarkTourModel {
        let model = BookmarkTourModel()
        model.attach(store())
        model.autoplay.automaticTimer = false
        model.autoplay.breakClock = { [weak self] in self?.clock ?? 0 }
        restored.append(model)
        return model
    }

    private func configureBreaks(_ id: UUID) throws {
        var settings = try tour(id).autoplaySettings
        settings.defaultSeconds = 10
        settings.breakDuration = 15
        XCTAssertTrue(autoplay.save(settings, durations: [:], for: try tour(id)), tours.errorText ?? "")
    }

    private func startBreak() throws -> UUID {
        let id = try create()
        try configureBreaks(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(10)
        XCTAssertEqual(autoplay.phase, .resting)
        return id
    }

    private func recoverDraft(_ text: String = "Unfinished thought") throws -> (UUID, BookmarkTourModel) {
        let id = try startBreak()
        autoplay.breakNote = text
        let model = relaunch()
        XCTAssertNotNil(model.recoveredSession?.noteDraft, model.checkpointError ?? "")
        return (id, model)
    }

    private func persisted(_ model: BookmarkTourModel, _ id: UUID) throws -> BookmarkTourSessionRecap {
        try XCTUnwrap(model.recaps.persistedSession(id))
    }

    func testBreakDraftIsCheckpointedUpdatedAndClearedAfterSaving() throws {
        let id = try startBreak()
        XCTAssertNil(try checkpoint().noteDraft)

        autoplay.breakNote = "First draft"
        XCTAssertEqual(
            try checkpoint().noteDraft,
            BookmarkTourCheckpointNoteDraft(
                stopID: first.id,
                bookmarkID: first.id,
                text: "First draft",
                originalTourNote: "",
                originalBookmarkNote: ""
            )
        )

        autoplay.breakNote = "Updated draft\nwith another line "
        XCTAssertEqual(try checkpoint().noteDraft?.text, "Updated draft\nwith another line ")
        XCTAssertEqual(try tour(id).items[0].reflection, "")

        XCTAssertTrue(autoplay.saveBreakReview())
        XCTAssertNil(try checkpoint().noteDraft)
        XCTAssertNil(try checkpoint().recap.unsavedNote)
        XCTAssertEqual(try tour(id).items[0].reflection, "Updated draft\nwith another line")

        autoplay.breakNote = "Another change"
        XCTAssertNotNil(try checkpoint().noteDraft)
        autoplay.breakNote = "Updated draft\nwith another line"
        XCTAssertNil(try checkpoint().noteDraft)
    }

    func testAdvancingToNextStopClearsCheckpointDraft() throws {
        let id = try startBreak()
        autoplay.breakNote = "Saved when moving on"
        XCTAssertNotNil(try checkpoint().noteDraft)

        autoplay.continueAfterBreak()
        XCTAssertEqual(autoplay.currentStopID, second.id)
        let saved = try checkpoint()
        XCTAssertNil(saved.noteDraft)
        XCTAssertNil(saved.recap.unsavedNote)
        XCTAssertEqual(try tour(id).items[0].reflection, "Saved when moving on")

        let model = relaunch()
        XCTAssertNotNil(model.recoveredSession)
        XCTAssertNil(model.recoveredSession?.noteDraft)
    }

    func testUnexpectedExitRecoversLatestDraftAndLaterEdits() throws {
        let id = try startBreak()
        autoplay.breakNote = "Before pausing"
        autoplay.pauseBreak()
        autoplay.breakNote = "  Draft before crash  "
        XCTAssertEqual(try checkpoint().phase, .restPaused)

        let model = relaunch()
        let recovered = try XCTUnwrap(model.recoveredSession)
        XCTAssertTrue(recovered.wasOnBreak)
        XCTAssertEqual(recovered.noteDraft?.stopID, first.id)
        XCTAssertEqual(recovered.noteDraft?.bookmarkID, first.id)
        XCTAssertEqual(recovered.noteDraft?.text, "  Draft before crash  ")
        XCTAssertFalse(FileManager.default.fileExists(atPath: checkpointURL.path))
        XCTAssertNil(player.bookmarkStore.bookmark(id: first.id)?.note)
        XCTAssertEqual(try XCTUnwrap(model.saved.tour(id)).items[0].reflection, "")

        model.editRecoveredNoteDraft("Edited after recovery")
        let again = relaunch()
        XCTAssertEqual(again.recoveredSession?.id, recovered.id)
        XCTAssertEqual(again.recoveredSession?.noteDraft?.text, "Edited after recovery")
        XCTAssertEqual(again.recoveredSession?.wasOnBreak, true)
    }

    func testEditedRecoveredDraftUpdatesBookmarkTourAndRecap() throws {
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Original bookmark note"))
        let (id, model) = try recoverDraft()
        let sessionID = try XCTUnwrap(model.recoveredSession?.id)

        model.editRecoveredNoteDraft("  Revised recovered note  ")
        XCTAssertTrue(model.saveRecoveredNoteDraft(player: player), model.recoveredNoteError ?? "")

        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, "Revised recovered note")
        XCTAssertNil(player.bookmarkStore.bookmark(id: second.id)?.note)
        XCTAssertEqual(try XCTUnwrap(model.saved.tour(id)).items[0].reflection, "Revised recovered note")

        let recap = try persisted(model, sessionID)
        XCTAssertEqual(recap.stops[0].bookmarkNote, "Revised recovered note")
        XCTAssertEqual(recap.stops[0].initialBookmarkNote, "Original bookmark note")
        XCTAssertEqual(recap.stops[0].note, "Revised recovered note")
        XCTAssertNil(recap.unsavedNote)
        XCTAssertNil(recap.recoveredNoteDraft)
        XCTAssertTrue(recap.markdown().contains("Revised recovered note"))
        XCTAssertFalse(recap.markdown().contains("Unsaved note:"))
        XCTAssertEqual(model.recoveredSession?.recap, recap)
        XCTAssertNil(model.recoveredSession?.noteDraft)
        XCTAssertFalse(model.autoplay.isActive)
        if FileManager.default.fileExists(atPath: checkpointURL.path) {
            XCTAssertEqual(try checkpoint().recap.id, sessionID)
            try FileManager.default.removeItem(at: checkpointURL)
        }
        XCTAssertNil(relaunch().recoveredSession)
    }

    func testSaveAndResumeSavesDraftAndPlaysNextStop() throws {
        let (id, model) = try recoverDraft("Save this and continue")
        let sessionID = try XCTUnwrap(model.recoveredSession?.id)

        model.editRecoveredNoteDraft("Continue with this note")
        XCTAssertTrue(
            model.saveRecoveredNoteDraftAndResume(player: player),
            model.recoveredNoteError ?? model.autoplay.continuationError ?? ""
        )
        XCTAssertNil(model.recoveredSession)
        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, "Continue with this note")
        XCTAssertEqual(try persisted(model, sessionID).stops[0].bookmarkNote, "Continue with this note")
        XCTAssertEqual(model.autoplay.phase, .playing)
        XCTAssertEqual(model.autoplay.tourID, id)
        XCTAssertEqual(model.autoplay.currentStopID, second.id)
        XCTAssertEqual(player.currentTime, 40, accuracy: 0.001)
        XCTAssertNil(try checkpoint().noteDraft)
    }

    func testDiscardRecoveredDraftKeepsExistingNotes() throws {
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Keep this"))
        let (id, model) = try recoverDraft("Throw this away")
        let sessionID = try XCTUnwrap(model.recoveredSession?.id)

        XCTAssertTrue(model.discardRecoveredNoteDraft(), model.recoveredNoteError ?? "")
        XCTAssertNil(model.recoveredSession?.noteDraft)
        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, "Keep this")
        XCTAssertEqual(try XCTUnwrap(model.saved.tour(id)).items[0].reflection, "")
        let recap = try persisted(model, sessionID)
        XCTAssertNil(recap.unsavedNote)
        XCTAssertNil(recap.recoveredNoteDraft)
        XCTAssertEqual(recap.stops[0].bookmarkNote, "Keep this")
        XCTAssertFalse(recap.markdown().contains("Throw this away"))
        XCTAssertNil(relaunch().recoveredSession)

        XCTAssertTrue(model.resumeRecoveredSession(player: player), model.autoplay.continuationError ?? "")
        XCTAssertEqual(model.autoplay.currentStopID, second.id)
    }

    func testDeletedBookmarkShowsErrorAndKeepsDraftWithoutResuming() throws {
        let (_, model) = try recoverDraft("Note for deleted bookmark")
        let sessionID = try XCTUnwrap(model.recoveredSession?.id)
        XCTAssertTrue(player.removeBookmark(id: first.id))

        XCTAssertFalse(model.saveRecoveredNoteDraft(player: player))
        let error = try XCTUnwrap(model.recoveredNoteError)
        XCTAssertTrue(error.contains("deleted"))
        XCTAssertTrue(error.contains("First"))
        XCTAssertEqual(model.recoveredSession?.noteDraft?.text, "Note for deleted bookmark")

        XCTAssertFalse(model.saveRecoveredNoteDraftAndResume(player: player))
        XCTAssertFalse(model.autoplay.isActive)
        XCTAssertNil(player.bookmarkStore.bookmark(id: first.id))
        XCTAssertEqual(try persisted(model, sessionID).recoveredNoteDraft?.text, "Note for deleted bookmark")

        XCTAssertTrue(model.discardRecoveredNoteDraft())
        XCTAssertNil(model.recoveredNoteError)
        XCTAssertNil(model.recoveredSession?.noteDraft)
    }

    func testLegacyCheckpointWithoutDraftFieldStillRecovers() throws {
        let id = try startBreak()
        autoplay.breakNote = "Legacy unsaved note"
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: checkpointURL)) as? [String: Any]
        )
        object.removeValue(forKey: "noteDraft")
        var recap = try XCTUnwrap(object["recap"] as? [String: Any])
        recap.removeValue(forKey: "recoveredNoteDraft")
        recap.removeValue(forKey: "recoveredDraftContext")
        object["recap"] = recap
        let legacy = try JSONSerialization.data(withJSONObject: object)
        try legacy.write(to: checkpointURL, options: .atomic)

        let decoded = try JSONDecoder().decode(BookmarkTourCheckpoint.self, from: legacy)
        XCTAssertNil(decoded.noteDraft)
        XCTAssertNoThrow(try decoded.validate())

        let model = relaunch()
        XCTAssertNil(model.checkpointError)
        let recovered = try XCTUnwrap(model.recoveredSession)
        XCTAssertEqual(recovered.recap.tourID, id)
        XCTAssertNil(recovered.noteDraft)
        XCTAssertEqual(recovered.recap.unsavedNote?.text, "Legacy unsaved note")
        XCTAssertTrue(model.resumeRecoveredSession(player: player), model.autoplay.continuationError ?? "")
    }

    func testStopNoteEditorDraftIsRecoveredDuringPlayback() throws {
        let id = try create()
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(3)

        autoplay.updateEditorNoteDraft(tourID: id, stopID: first.id, original: "", text: "Editor draft")
        XCTAssertEqual(try checkpoint().noteDraft?.text, "Editor draft")
        autoplay.clearEditorNoteDraft(stopID: first.id)
        XCTAssertNil(try checkpoint().noteDraft)

        autoplay.updateEditorNoteDraft(tourID: id, stopID: first.id, original: "", text: "Editor draft before skip")
        autoplay.skip()
        XCTAssertEqual(autoplay.currentStopID, second.id)
        XCTAssertEqual(try checkpoint().noteDraft?.stopID, first.id)
        XCTAssertEqual(try checkpoint().noteDraft?.text, "Editor draft before skip")
        autoplay.clearEditorNoteDraft(stopID: first.id)
        XCTAssertNil(try checkpoint().noteDraft)

        listen(2)
        autoplay.updateEditorNoteDraft(tourID: id, stopID: second.id, original: "", text: "Second stop draft")
        let model = relaunch()
        let recovered = try XCTUnwrap(model.recoveredSession)
        XCTAssertFalse(recovered.wasOnBreak)
        XCTAssertEqual(recovered.noteDraft?.stopID, second.id)
        XCTAssertTrue(model.saveRecoveredNoteDraftAndResume(player: player), model.recoveredNoteError ?? "")
        XCTAssertEqual(player.bookmarkStore.bookmark(id: second.id)?.note, "Second stop draft")
        XCTAssertEqual(model.autoplay.currentStopID, second.id)
        XCTAssertEqual(player.currentTime, 42, accuracy: 0.001)
    }

    func testRecapWriteFailureRollsBackAndKeepsRecoveredDraft() throws {
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Original"))
        let (id, model) = try recoverDraft("Try again later")
        let url = try XCTUnwrap(model.recaps.fileURL)
        let backup = try Data(contentsOf: url)
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)

        XCTAssertFalse(model.saveRecoveredNoteDraftAndResume(player: player))
        XCTAssertNotNil(model.recoveredNoteError)
        XCTAssertEqual(model.recoveredSession?.noteDraft?.text, "Try again later")
        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, "Original")
        XCTAssertEqual(try XCTUnwrap(model.saved.tour(id)).items[0].reflection, "")
        XCTAssertFalse(model.autoplay.isActive)

        try FileManager.default.removeItem(at: url)
        try backup.write(to: url)
        XCTAssertTrue(model.saveRecoveredNoteDraft(player: player), model.recoveredNoteError ?? "")
        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, "Try again later")
    }

    func testDismissKeepsUnsavedDraftInRecapWithoutShowingItAgain() throws {
        let (_, model) = try recoverDraft("Keep in history")
        let sessionID = try XCTUnwrap(model.recoveredSession?.id)
        model.dismissRecoveredSession()
        XCTAssertNil(model.recoveredSession)
        XCTAssertEqual(try persisted(model, sessionID).unsavedNote?.text, "Keep in history")
        XCTAssertNil(relaunch().recoveredSession)
    }
    func testResumeWithoutSavingKeepsDraftAsUnsavedNoteInRecap() throws {
        let (_, model) = try recoverDraft("Unsaved before resuming")
        let sessionID = try XCTUnwrap(model.recoveredSession?.id)
        XCTAssertTrue(model.resumeRecoveredSession(player: player), model.autoplay.continuationError ?? "")
        XCTAssertNil(model.recoveredSession)
        XCTAssertEqual(model.autoplay.currentStopID, second.id)
        let recap = try persisted(model, sessionID)
        XCTAssertNil(recap.recoveredNoteDraft)
        XCTAssertEqual(recap.unsavedNote?.text, "Unsaved before resuming")
        XCTAssertNil(player.bookmarkStore.bookmark(id: first.id)?.note)
    }
}
