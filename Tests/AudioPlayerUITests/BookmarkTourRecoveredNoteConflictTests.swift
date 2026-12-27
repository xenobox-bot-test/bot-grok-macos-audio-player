import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class BookmarkTourRecoveredNoteConflictTests: XCTestCase {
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
    func testConflictBlocksSavingAndResumingUntilUserChooses() throws {
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Original"))
        let (id, model) = try recoverDraft("Recovered draft")
        let sessionID = try XCTUnwrap(model.recoveredSession?.id)
        XCTAssertNil(model.recoveredNoteConflict(player: player))

        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Edited elsewhere"))
        let conflict = try XCTUnwrap(model.recoveredNoteConflict(player: player))
        XCTAssertEqual(conflict.originalNote, "Original")
        XCTAssertEqual(conflict.currentNote, "Edited elsewhere")
        XCTAssertEqual(conflict.draftNote, "Recovered draft")
        XCTAssertEqual(conflict.sessionID, sessionID)

        XCTAssertFalse(model.saveRecoveredNoteDraft(player: player))
        XCTAssertEqual(model.recoveredNoteError, BookmarkTourModel.recoveredNoteConflictMessage)
        XCTAssertFalse(model.saveRecoveredNoteDraftAndResume(player: player))
        XCTAssertFalse(model.autoplay.isActive)
        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, "Edited elsewhere")
        XCTAssertEqual(try XCTUnwrap(model.saved.tour(id)).items[0].reflection, "")
        XCTAssertEqual(try persisted(model, sessionID).recoveredNoteDraft?.text, "Recovered draft")
    }

    func testOverwriteReplacesCurrentNoteAndUpdatesTourAndRecap() throws {
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Original"))
        let (id, model) = try recoverDraft("Recovered draft")
        let sessionID = try XCTUnwrap(model.recoveredSession?.id)
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Newer note"))
        let conflict = try XCTUnwrap(model.recoveredNoteConflict(player: player))

        XCTAssertTrue(
            model.resolveRecoveredNoteConflict(conflict, with: .overwriteWithDraft, player: player),
            model.recoveredNoteError ?? ""
        )
        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, "Recovered draft")
        XCTAssertEqual(try XCTUnwrap(model.saved.tour(id)).items[0].reflection, "Recovered draft")
        let recap = try persisted(model, sessionID)
        XCTAssertEqual(recap.stops[0].bookmarkNote, "Recovered draft")
        XCTAssertNil(recap.recoveredNoteDraft)
        XCTAssertNil(recap.unsavedNote)
        XCTAssertNil(model.recoveredSession?.noteDraft)
        XCTAssertNil(model.recoveredNoteError)
        XCTAssertNil(relaunch().recoveredSession)
    }

    func testKeepCurrentNotePreservesNewerBookmarkAndTourNotes() throws {
        let (id, model) = try recoverDraft("Discard this recovered draft")
        let sessionID = try XCTUnwrap(model.recoveredSession?.id)
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Keep the newer note"))
        XCTAssertTrue(model.update(id) { tour in
            try tour.setReflection("Newer tour note", for: first.id, expected: "")
        })
        let conflict = try XCTUnwrap(model.recoveredNoteConflict(player: player))

        XCTAssertTrue(
            model.resolveRecoveredNoteConflict(conflict, with: .keepCurrentNote, player: player),
            model.recoveredNoteError ?? ""
        )
        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, "Keep the newer note")
        XCTAssertEqual(try XCTUnwrap(model.saved.tour(id)).items[0].reflection, "Newer tour note")
        let recap = try persisted(model, sessionID)
        XCTAssertEqual(recap.stops[0].bookmarkNote, "Keep the newer note")
        XCTAssertNil(recap.recoveredNoteDraft)
        XCTAssertNil(recap.recoveredDraftContext)
        XCTAssertNil(recap.unsavedNote)
        XCTAssertNil(model.recoveredSession?.noteDraft)
        XCTAssertNil(relaunch().recoveredSession)

        XCTAssertTrue(model.resumeRecoveredSession(player: player), model.autoplay.continuationError ?? "")
        XCTAssertEqual(model.autoplay.currentStopID, second.id)
    }

    func testCombineKeepsBothNotesAndRejectsCombinedTextOverLimit() throws {
        let (id, model) = try recoverDraft("Recovered idea")
        let sessionID = try XCTUnwrap(model.recoveredSession?.id)
        let longNote = String(repeating: "a", count: 995)
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: longNote))
        let tooLong = try XCTUnwrap(model.recoveredNoteConflict(player: player))
        XCTAssertFalse(tooLong.canCombine)
        XCTAssertFalse(model.resolveRecoveredNoteConflict(tooLong, with: .combineNotes, player: player))
        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, longNote)
        XCTAssertEqual(model.recoveredSession?.noteDraft?.text, "Recovered idea")

        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Current idea"))
        let conflict = try XCTUnwrap(model.recoveredNoteConflict(player: player))
        XCTAssertTrue(conflict.canCombine)
        XCTAssertTrue(
            model.resolveRecoveredNoteConflict(conflict, with: .combineNotes, player: player),
            model.recoveredNoteError ?? ""
        )
        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, "Current idea Recovered idea")
        XCTAssertEqual(try XCTUnwrap(model.saved.tour(id)).items[0].reflection, "Current idea\n\nRecovered idea")
        XCTAssertEqual(try persisted(model, sessionID).stops[0].bookmarkNote, "Current idea Recovered idea")
    }

    func testStaleResolutionCannotOverwriteAnotherChangeOrEditedDraft() throws {
        let (_, model) = try recoverDraft("Draft")
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Second version"))
        let shown = try XCTUnwrap(model.recoveredNoteConflict(player: player))

        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Third version"))
        for resolution in [
            BookmarkTourNoteConflictResolution.overwriteWithDraft,
            .keepCurrentNote,
            .combineNotes
        ] {
            XCTAssertFalse(model.resolveRecoveredNoteConflict(shown, with: resolution, player: player))
        }
        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, "Third version")
        XCTAssertEqual(model.recoveredSession?.noteDraft?.text, "Draft")

        let latest = try XCTUnwrap(model.recoveredNoteConflict(player: player))
        model.editRecoveredNoteDraft("Changed draft")
        XCTAssertFalse(model.resolveRecoveredNoteConflict(latest, with: .overwriteWithDraft, player: player))
        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, "Third version")

        let final = try XCTUnwrap(model.recoveredNoteConflict(player: player))
        XCTAssertTrue(model.resolveRecoveredNoteConflict(final, with: .overwriteWithDraft, player: player))
        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, "Changed draft")
    }

    func testBookmarkChangeDuringBreakDraftSurvivesFurtherTypingAndRelaunch() throws {
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Before break"))
        _ = try startBreak()
        autoplay.breakNote = "Typing"
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Changed during break"))
        autoplay.breakNote = "Typing more"
        XCTAssertEqual(try checkpoint().noteDraft?.originalBookmarkNote, "Before break")
        XCTAssertEqual(try checkpoint().recap.stops[0].bookmarkNote, "Changed during break")

        let model = relaunch()
        model.editRecoveredNoteDraft("Edited after relaunch")
        let again = relaunch()
        let conflict = try XCTUnwrap(again.recoveredNoteConflict(player: player))
        XCTAssertEqual(conflict.originalNote, "Before break")
        XCTAssertEqual(conflict.currentNote, "Changed during break")
        XCTAssertEqual(conflict.draftNote, "Edited after relaunch")
    }

    func testEditorDraftCapturesBaselineAndDetectsClearedBookmarkNote() throws {
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Initial"))
        let id = try create()
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(2)
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Before editing"))
        autoplay.updateEditorNoteDraft(tourID: id, stopID: first.id, original: "", text: "Editor")
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: nil))
        autoplay.updateEditorNoteDraft(tourID: id, stopID: first.id, original: "", text: "Editor continued")
        autoplay.skip()

        let model = relaunch()
        let conflict = try XCTUnwrap(model.recoveredNoteConflict(player: player))
        XCTAssertEqual(conflict.originalNote, "Before editing")
        XCTAssertEqual(conflict.currentNote, "")
        XCTAssertEqual(conflict.draftNote, "Editor continued")
        XCTAssertFalse(model.saveRecoveredNoteDraft(player: player))
        XCTAssertNil(player.bookmarkStore.bookmark(id: first.id)?.note)
        XCTAssertTrue(model.resolveRecoveredNoteConflict(conflict, with: .keepCurrentNote, player: player))
        XCTAssertNil(player.bookmarkStore.bookmark(id: first.id)?.note)
    }

    func testEquivalentNotesAndRevertedChangesDoNotConflict() throws {
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Original note"))
        let (_, model) = try recoverDraft("Recovered note")

        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "  Original   note  "))
        XCTAssertNil(model.recoveredNoteConflict(player: player))

        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Temporary"))
        XCTAssertNotNil(model.recoveredNoteConflict(player: player))
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Original note"))
        XCTAssertNil(model.recoveredNoteConflict(player: player))

        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Recovered note"))
        XCTAssertNil(model.recoveredNoteConflict(player: player))
        XCTAssertTrue(model.saveRecoveredNoteDraft(player: player), model.recoveredNoteError ?? "")
        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, "Recovered note")
    }

    func testLegacyDraftWithoutBaselineUsesCheckpointBookmarkNote() throws {
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Legacy original"))
        _ = try startBreak()
        autoplay.breakNote = "Legacy draft"
        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: checkpointURL)) as? [String: Any]
        )
        var draft = try XCTUnwrap(object["noteDraft"] as? [String: Any])
        draft.removeValue(forKey: "originalBookmarkNote")
        object["noteDraft"] = draft
        try JSONSerialization.data(withJSONObject: object).write(to: checkpointURL, options: .atomic)

        let model = relaunch()
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Changed after checkpoint"))
        XCTAssertNil(model.checkpointError)
        XCTAssertNil(model.recoveredSession?.noteDraft?.originalBookmarkNote)
        let conflict = try XCTUnwrap(model.recoveredNoteConflict(player: player))
        XCTAssertEqual(conflict.originalNote, "Legacy original")
        XCTAssertEqual(conflict.currentNote, "Changed after checkpoint")
        XCTAssertFalse(model.saveRecoveredNoteDraft(player: player))
    }

    func testFailedConflictResolutionKeepsDraftAndCurrentNote() throws {
        let (id, model) = try recoverDraft("Recovered draft")
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Current note"))
        let conflict = try XCTUnwrap(model.recoveredNoteConflict(player: player))
        let url = try XCTUnwrap(model.recaps.fileURL)
        let backup = try Data(contentsOf: url)
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)

        XCTAssertFalse(model.resolveRecoveredNoteConflict(conflict, with: .keepCurrentNote, player: player))
        XCTAssertFalse(model.resolveRecoveredNoteConflict(conflict, with: .overwriteWithDraft, player: player))
        XCTAssertNotNil(model.recoveredNoteError)
        XCTAssertEqual(model.recoveredSession?.noteDraft?.text, "Recovered draft")
        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, "Current note")
        XCTAssertEqual(try XCTUnwrap(model.saved.tour(id)).items[0].reflection, "")

        try FileManager.default.removeItem(at: url)
        try backup.write(to: url)
        XCTAssertTrue(
            model.resolveRecoveredNoteConflict(conflict, with: .keepCurrentNote, player: player),
            model.recoveredNoteError ?? ""
        )
        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, "Current note")
    }

    func testDeletedBookmarkRejectsConflictResolutionAndKeepsDraft() throws {
        let (_, model) = try recoverDraft("Draft for deleted bookmark")
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Changed"))
        let conflict = try XCTUnwrap(model.recoveredNoteConflict(player: player))
        XCTAssertTrue(player.removeBookmark(id: first.id))

        XCTAssertNil(model.recoveredNoteConflict(player: player))
        XCTAssertFalse(model.resolveRecoveredNoteConflict(conflict, with: .keepCurrentNote, player: player))
        XCTAssertFalse(model.resolveRecoveredNoteConflict(conflict, with: .overwriteWithDraft, player: player))
        XCTAssertEqual(model.recoveredSession?.noteDraft?.text, "Draft for deleted bookmark")
    }
}
