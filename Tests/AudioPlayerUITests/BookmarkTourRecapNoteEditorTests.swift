import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class BookmarkTourRecapNoteEditorTests: XCTestCase {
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

    private func dismissedDraft(_ text: String = "Unfinished thought") throws -> (UUID, UUID, BookmarkTourModel) {
        let (id, model) = try recoverDraft(text)
        let sessionID = try XCTUnwrap(model.recoveredSession?.id)
        model.dismissRecoveredSession()
        XCTAssertNil(model.recoveredSession)
        return (id, sessionID, model)
    }

    func testDismissedDraftCanBeEditedAndSavedFromRecapAfterRelaunch() throws {
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Original"))
        let (id, sessionID, model) = try dismissedDraft("  Keep in history  ")
        XCTAssertEqual(try persisted(model, sessionID).retainedNoteDraft?.originalBookmarkNote, "Original")

        let again = relaunch()
        XCTAssertNil(again.recoveredSession)
        let editor = BookmarkTourRecapNoteEditor()
        XCTAssertTrue(editor.open(sessionID: sessionID, tours: again), editor.errorText ?? "")
        XCTAssertEqual(editor.draft?.text, "  Keep in history  ")
        editor.edit("Edited from recap")
        XCTAssertTrue(editor.close(), editor.errorText ?? "")
        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, "Original")
        XCTAssertEqual(try persisted(again, sessionID).unsavedNote?.text, "Edited from recap")

        let latest = relaunch()
        XCTAssertNil(latest.recoveredSession)
        XCTAssertTrue(editor.open(sessionID: sessionID, tours: latest))
        XCTAssertEqual(editor.draft?.text, "Edited from recap")
        XCTAssertNil(editor.conflict(player: player))
        XCTAssertTrue(editor.save(player: player), editor.errorText ?? "")

        XCTAssertNil(editor.sessionID)
        XCTAssertEqual(editor.statusText, "Note saved to bookmark")
        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, "Edited from recap")
        XCTAssertEqual(try XCTUnwrap(latest.saved.tour(id)).items[0].reflection, "Edited from recap")
        let saved = try persisted(latest, sessionID)
        XCTAssertNil(saved.unsavedNote)
        XCTAssertNil(saved.retainedNoteDraft)
        XCTAssertNil(saved.recapNoteDraft)
        XCTAssertEqual(saved.stops[0].bookmarkNote, "Edited from recap")
        XCTAssertFalse(saved.markdown().contains("Unsaved note:"))
        XCTAssertFalse(latest.autoplay.isActive)
        XCTAssertFalse(editor.open(sessionID: sessionID, tours: latest))
    }

    func testDismissedDraftPreservesOriginalConflictBaseline() throws {
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Original"))
        _ = try startBreak()
        autoplay.breakNote = "Draft"
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Changed during break"))
        let model = relaunch()
        let sessionID = try XCTUnwrap(model.recoveredSession?.id)
        model.dismissRecoveredSession()

        let again = relaunch()
        let editor = BookmarkTourRecapNoteEditor()
        XCTAssertTrue(editor.open(sessionID: sessionID, tours: again))
        let conflict = try XCTUnwrap(editor.conflict(player: player))
        XCTAssertEqual(conflict.originalNote, "Original")
        XCTAssertEqual(conflict.currentNote, "Changed during break")
        XCTAssertEqual(conflict.draftNote, "Draft")
        XCTAssertFalse(editor.save(player: player))
        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, "Changed during break")

        XCTAssertTrue(editor.resolve(conflict, with: .combineNotes, player: player), editor.errorText ?? "")
        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, "Changed during break Draft")
        XCTAssertNil(try persisted(again, sessionID).unsavedNote)
    }

    func testRecapConflictRequiresLatestChoiceAndCanKeepCurrentNote() throws {
        let (id, sessionID, model) = try dismissedDraft("Draft")
        let editor = BookmarkTourRecapNoteEditor()
        XCTAssertTrue(editor.open(sessionID: sessionID, tours: model))
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "First change"))
        let shown = try XCTUnwrap(editor.conflict(player: player))

        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Second change"))
        for resolution in [
            BookmarkTourNoteConflictResolution.overwriteWithDraft,
            .keepCurrentNote,
            .combineNotes
        ] {
            XCTAssertFalse(editor.resolve(shown, with: resolution, player: player))
        }
        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, "Second change")
        XCTAssertEqual(try persisted(model, sessionID).unsavedNote?.text, "Draft")

        XCTAssertTrue(model.update(id) { tour in
            try tour.setReflection("Separate tour note", for: first.id, expected: "")
        })
        let latest = try XCTUnwrap(editor.conflict(player: player))
        XCTAssertTrue(editor.resolve(latest, with: .keepCurrentNote, player: player), editor.errorText ?? "")
        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, "Second change")
        XCTAssertEqual(try XCTUnwrap(model.saved.tour(id)).items[0].reflection, "Separate tour note")
        let saved = try persisted(model, sessionID)
        XCTAssertEqual(saved.stops[0].bookmarkNote, "Second change")
        XCTAssertNil(saved.unsavedNote)
    }

    func testRecapOverwritePreservesSeparatelyChangedTourNote() throws {
        let (id, sessionID, model) = try dismissedDraft("Draft")
        let editor = BookmarkTourRecapNoteEditor()
        XCTAssertTrue(editor.open(sessionID: sessionID, tours: model))
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: String(repeating: "a", count: 998)))
        let long = try XCTUnwrap(editor.conflict(player: player))
        XCTAssertFalse(editor.resolve(long, with: .combineNotes, player: player))
        XCTAssertNotNil(try persisted(model, sessionID).unsavedNote)

        XCTAssertTrue(model.update(id) { tour in
            try tour.setReflection("Separate tour note", for: first.id, expected: "")
        })
        XCTAssertTrue(editor.resolve(long, with: .overwriteWithDraft, player: player), editor.errorText ?? "")
        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, "Draft")
        XCTAssertEqual(try XCTUnwrap(model.saved.tour(id)).items[0].reflection, "Separate tour note")
    }

    func testLegacyRecapNoteCanBeSavedWithoutRecoveringBanner() throws {
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Original"))
        let (_, sessionID, model) = try dismissedDraft("Legacy draft")
        _ = try model.recaps.updateRecoveredDraftRecap(sessionID) { recap in
            recap.retainedNoteDraft = nil
        }
        let again = relaunch()
        XCTAssertNil(try persisted(again, sessionID).retainedNoteDraft)
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Changed later"))

        let editor = BookmarkTourRecapNoteEditor()
        XCTAssertTrue(editor.open(sessionID: sessionID, tours: again))
        let conflict = try XCTUnwrap(editor.conflict(player: player))
        XCTAssertEqual(conflict.originalNote, "Original")
        XCTAssertTrue(editor.resolve(conflict, with: .overwriteWithDraft, player: player), editor.errorText ?? "")
        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, "Legacy draft")
    }

    func testStoppedEditorDraftIsSavedFromRecapAndOtherBannerRemains() throws {
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Original"))
        let id = try create()
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(2)
        autoplay.updateEditorNoteDraft(tourID: id, stopID: first.id, original: "", text: "Stopped draft")
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Changed before stopping"))
        autoplay.stop()
        let stopped = try XCTUnwrap(autoplay.lastRecap)
        XCTAssertEqual(stopped.retainedNoteDraft?.originalBookmarkNote, "Original")

        let other = try create([second, third], name: "Other tour")
        try configureBreaks(other)
        XCTAssertTrue(autoplay.start(other, player: player))
        listen(10)
        autoplay.breakNote = "Other recovered draft"
        let model = relaunch()
        let banner = try XCTUnwrap(model.recoveredSession)
        XCTAssertEqual(banner.recap.tourID, other)

        let editor = BookmarkTourRecapNoteEditor()
        XCTAssertTrue(editor.open(sessionID: stopped.id, tours: model))
        let conflict = try XCTUnwrap(editor.conflict(player: player))
        XCTAssertEqual(conflict.originalNote, "Original")
        XCTAssertTrue(editor.resolve(conflict, with: .combineNotes, player: player), editor.errorText ?? "")
        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, "Changed before stopping Stopped draft")
        XCTAssertEqual(model.recoveredSession, banner)
    }

    func testRecapEditorSynchronizesWithOpenRecoveryBanner() throws {
        let (_, model) = try recoverDraft("Banner draft")
        let sessionID = try XCTUnwrap(model.recoveredSession?.id)
        let editor = BookmarkTourRecapNoteEditor()
        XCTAssertTrue(editor.open(sessionID: sessionID, tours: model))
        editor.edit("Edited in recap")
        XCTAssertEqual(model.recoveredSession?.noteDraft?.text, "Edited in recap")

        model.editRecoveredNoteDraft("Edited in banner")
        XCTAssertFalse(editor.save(player: player))
        XCTAssertTrue(editor.changedElsewhere)
        XCTAssertNil(player.bookmarkStore.bookmark(id: first.id)?.note)

        editor.discardLocalEditsAndClose()
        XCTAssertTrue(editor.open(sessionID: sessionID, tours: model))
        XCTAssertEqual(editor.draft?.text, "Edited in banner")
        XCTAssertTrue(editor.save(player: player), editor.errorText ?? "")
        XCTAssertNotNil(model.recoveredSession)
        XCTAssertNil(model.recoveredSession?.noteDraft)
        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, "Edited in banner")
    }

    func testSavingStoppedBreakNoteFromRecapClearsRetainedReview() throws {
        _ = try startBreak()
        autoplay.breakNote = String(repeating: "a", count: 1001)
        autoplay.stop()
        let recap = try XCTUnwrap(autoplay.lastRecap)
        XCTAssertTrue(autoplay.hasRetainedBreakReview)

        let editor = BookmarkTourRecapNoteEditor()
        XCTAssertTrue(editor.open(sessionID: recap.id, tours: tours))
        XCTAssertFalse(editor.save(player: player))
        XCTAssertTrue(autoplay.hasRetainedBreakReview)
        editor.edit("Shortened note")
        XCTAssertEqual(autoplay.breakNote, "Shortened note")
        XCTAssertTrue(editor.save(player: player), editor.errorText ?? "")
        XCTAssertFalse(autoplay.hasRetainedBreakReview)
        XCTAssertNil(autoplay.lastRecap?.unsavedNote)
        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, "Shortened note")
    }

    func testDeletedBookmarkAllowsDiscardingRecapDraftOnly() throws {
        let (_, sessionID, model) = try dismissedDraft("Draft for deleted bookmark")
        let editor = BookmarkTourRecapNoteEditor()
        XCTAssertTrue(editor.open(sessionID: sessionID, tours: model))
        XCTAssertTrue(player.removeBookmark(id: first.id))
        XCTAssertFalse(editor.save(player: player))
        XCTAssertNotNil(try persisted(model, sessionID).unsavedNote)
        XCTAssertTrue(editor.discard(), editor.errorText ?? "")
        XCTAssertNil(try persisted(model, sessionID).unsavedNote)
        XCTAssertNil(relaunch().recaps.allSessions.first(where: { $0.id == sessionID })?.recapNoteDraft)
    }

    func testRecapWriteFailureRollsBackNotesAndKeepsEditableDraft() throws {
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Original"))
        let (id, sessionID, model) = try dismissedDraft("Try again later")
        let editor = BookmarkTourRecapNoteEditor()
        XCTAssertTrue(editor.open(sessionID: sessionID, tours: model))
        let url = try XCTUnwrap(model.recaps.fileURL)
        let backup = try Data(contentsOf: url)
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)

        editor.edit("Edited while storage failed")
        XCTAssertNotNil(editor.errorText)
        XCTAssertFalse(editor.close())
        XCTAssertEqual(editor.draft?.text, "Edited while storage failed")
        XCTAssertFalse(editor.save(player: player))
        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, "Original")
        XCTAssertEqual(try XCTUnwrap(model.saved.tour(id)).items[0].reflection, "")

        try FileManager.default.removeItem(at: url)
        try backup.write(to: url)
        XCTAssertTrue(editor.save(player: player), editor.errorText ?? "")
        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, "Edited while storage failed")
        XCTAssertNil(try persisted(model, sessionID).unsavedNote)
    }

    func testActiveAutoplayBlocksRecapSaveUntilStopped() throws {
        let (id, sessionID, model) = try dismissedDraft("Draft")
        let editor = BookmarkTourRecapNoteEditor()
        XCTAssertTrue(editor.open(sessionID: sessionID, tours: model))
        XCTAssertTrue(model.autoplay.start(id, fromBeginning: true, player: player))
        XCTAssertFalse(editor.save(player: player))
        XCTAssertNil(player.bookmarkStore.bookmark(id: first.id)?.note)
        XCTAssertNotNil(try persisted(model, sessionID).unsavedNote)

        model.autoplay.stop()
        XCTAssertTrue(editor.save(player: player), editor.errorText ?? "")
        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, "Draft")
    }
}
