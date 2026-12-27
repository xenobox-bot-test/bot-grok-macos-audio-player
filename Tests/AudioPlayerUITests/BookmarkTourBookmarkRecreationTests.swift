import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class BookmarkTourBookmarkRecreationTests: XCTestCase {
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

    private func openEditor(_ sessionID: UUID, _ model: BookmarkTourModel) -> BookmarkTourRecapNoteEditor {
        let editor = BookmarkTourRecapNoteEditor()
        XCTAssertTrue(editor.open(sessionID: sessionID, tours: model), editor.errorText ?? "")
        return editor
    }

    func testRecapRecreatesDeletedBookmarkAtOriginalEpisodeAndRestoresTour() throws {
        let (id, sessionID, model) = try dismissedDraft("Lost bookmark note")
        XCTAssertEqual(try persisted(model, sessionID).stops[0].trackID, daily.id)
        XCTAssertTrue(player.removeBookmark(id: first.id))
        XCTAssertTrue(player.playFromLibrary(trackID: tech.id))
        let playingBefore = player.currentTrack?.id

        let again = relaunch()
        let editor = openEditor(sessionID, again)
        editor.edit("  Restored thought  ")
        let plan = try XCTUnwrap(editor.bookmarkRecreation(player: player))
        XCTAssertEqual(plan.trackID, daily.id)
        XCTAssertEqual(plan.time, 20)
        XCTAssertEqual(plan.episode, "Daily")
        XCTAssertNil(plan.problem)
        XCTAssertFalse(plan.requiresEpisodeSelection)

        XCTAssertTrue(
            editor.recreateBookmark(plan, title: "Restored first", restoreToTour: true, player: player),
            editor.errorText ?? ""
        )
        let created = try XCTUnwrap(player.bookmarkStore.bookmark(for: daily.id, at: 20))
        XCTAssertNotEqual(created.id, first.id)
        XCTAssertEqual(created.title, "Restored first")
        XCTAssertEqual(created.note, "Restored thought")
        XCTAssertNil(player.bookmarkStore.bookmark(id: first.id))
        XCTAssertEqual(player.currentTrack?.id, playingBefore)

        let savedTour = try XCTUnwrap(again.saved.tour(id))
        XCTAssertEqual(savedTour.items.map(\.bookmarkID), [created.id, second.id, third.id])
        XCTAssertEqual(savedTour.items[0].reflection, "Restored thought")
        let saved = try persisted(again, sessionID)
        XCTAssertEqual(saved.stops[0].bookmarkID, created.id)
        XCTAssertEqual(saved.restoredBookmark?.originalBookmarkID, first.id)
        XCTAssertEqual(saved.restoredBookmark?.bookmarkID, created.id)
        XCTAssertNil(saved.recapNoteDraft)
        XCTAssertNil(editor.sessionID)
        XCTAssertEqual(editor.statusText, "New bookmark created with your note")
        XCTAssertNil(again.recapPlaybackProblem(created.id, player: player))

        XCTAssertFalse(editor.recreateBookmark(plan, player: player))
        XCTAssertEqual(player.bookmarkStore.bookmarks(for: daily.id).filter { $0.time == 20 }.count, 1)
        XCTAssertEqual(relaunch().recaps.allSessions.first(where: { $0.id == sessionID }), saved)
    }

    func testRecoveryBannerRecreatesBookmarkAndResumesRemainingStops() throws {
        let id = try create()
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(2)
        autoplay.updateEditorNoteDraft(tourID: id, stopID: first.id, original: "", text: "Interrupted note")
        let model = relaunch()
        let recovered = try XCTUnwrap(model.recoveredSession)
        let draft = try XCTUnwrap(recovered.noteDraft)
        XCTAssertTrue(player.removeBookmark(id: first.id))

        let plan = try XCTUnwrap(model.bookmarkRecreation(for: recovered.recap, draft: draft, player: player))
        XCTAssertTrue(model.recreateRecoveredBookmark(plan, player: player), model.recoveredNoteError ?? "")
        let created = try XCTUnwrap(player.bookmarkStore.bookmark(for: daily.id, at: 20))
        XCTAssertEqual(created.title, "First")
        XCTAssertEqual(created.note, "Interrupted note")
        XCTAssertNil(model.recoveredSession?.noteDraft)
        XCTAssertEqual(model.recoveredSession?.currentStopID, created.id)

        let saved = try persisted(model, recovered.id)
        XCTAssertEqual(saved.remainingStops(in: model.saved.tour(id)).stopIDs, [created.id, second.id, third.id])
        XCTAssertTrue(model.resumeRecoveredSession(player: player), model.autoplay.continuationError ?? "")
        XCTAssertTrue(model.autoplay.isActive)
        XCTAssertEqual(model.autoplay.currentStopID, created.id)
        XCTAssertEqual(player.currentTrack?.id, daily.id)
    }

    func testExistingBookmarkAtOriginalTimeRequiresExplicitChoice() throws {
        let (id, sessionID, model) = try dismissedDraft("Draft")
        XCTAssertTrue(player.removeBookmark(id: first.id))
        let editor = openEditor(sessionID, model)
        let before = try XCTUnwrap(editor.bookmarkRecreation(player: player))
        let existing = Bookmark(trackID: daily.id, title: "Another bookmark", time: 20, note: "Existing note")
        XCTAssertTrue(player.addRecreatedTourBookmark(existing))

        XCTAssertFalse(editor.recreateBookmark(before, player: player))
        XCTAssertEqual(player.bookmarkStore.bookmark(id: existing.id), existing)
        XCTAssertNotNil(try persisted(model, sessionID).recapNoteDraft)

        let plan = try XCTUnwrap(editor.bookmarkRecreation(player: player))
        XCTAssertEqual(plan.existingBookmark, existing)
        XCTAssertFalse(editor.recreateBookmark(plan, action: .createNew, player: player))
        XCTAssertTrue(
            editor.recreateBookmark(plan, action: .combineWithExisting, player: player),
            editor.errorText ?? ""
        )
        XCTAssertEqual(player.bookmarkStore.bookmark(id: existing.id)?.title, "Another bookmark")
        XCTAssertEqual(player.bookmarkStore.bookmark(id: existing.id)?.note, "Existing note Draft")
        XCTAssertEqual(try tourFrom(model, id).items[0].bookmarkID, existing.id)
        XCTAssertEqual(try persisted(model, sessionID).stops[0].bookmarkID, existing.id)
    }

    func testExistingBookmarkAlreadyInTourAndRecapDoesNotCreateDuplicates() throws {
        let (id, sessionID, model) = try dismissedDraft("Draft")
        XCTAssertTrue(player.removeBookmark(id: first.id))
        let existing = Bookmark(trackID: daily.id, title: "Moved", time: 20, note: "Keep me")
        XCTAssertTrue(player.addRecreatedTourBookmark(existing))
        XCTAssertTrue(model.add(bookmarkIDs: [existing.id], to: id, player: player))
        _ = try model.recaps.updateRecoveredDraftRecap(sessionID) { recap in
            var extra = recap.stops[2]
            extra.bookmarkID = existing.id
            extra.title = existing.title
            recap.stops.append(extra)
        }

        let editor = openEditor(sessionID, model)
        let plan = try XCTUnwrap(editor.bookmarkRecreation(player: player))
        XCTAssertTrue(editor.recreateBookmark(plan, action: .keepExisting, player: player), editor.errorText ?? "")
        XCTAssertEqual(player.bookmarkStore.bookmark(id: existing.id)?.note, "Keep me")
        XCTAssertEqual(try tourFrom(model, id).items.map(\.bookmarkID), [second.id, third.id, existing.id])
        let saved = try persisted(model, sessionID)
        XCTAssertEqual(Set(saved.stops.map(\.id)).count, saved.stops.count)
        XCTAssertEqual(saved.restoredBookmark?.bookmarkID, existing.id)
        XCTAssertNil(saved.recapNoteDraft)
        XCTAssertNoThrow(try saved.validate())
    }

    func testLegacyRecapLetsListenerChooseEpisodeWithoutGuessingDuplicateTitles() throws {
        let (_, sessionID, model) = try dismissedDraft("Legacy note")
        XCTAssertTrue(player.removeBookmark(id: first.id))
        _ = try model.recaps.updateRecoveredDraftRecap(sessionID) { recap in
            for index in recap.stops.indices {
                recap.stops[index].trackID = nil
            }
            recap.retainedNoteDraft = nil
        }
        let duplicate = AudioTrack(
            url: directory.appendingPathComponent("daily-copy.mp3"),
            title: "Daily",
            duration: 300,
            kind: .podcast
        )
        let editor = openEditor(sessionID, model)
        let stored = try persisted(model, sessionID)
        let draft = try XCTUnwrap(editor.draft)
        XCTAssertEqual(model.suggestedRecreationEpisode(for: stored, draft: draft, player: player), daily.id)
        player.appendTracksToLibrary([duplicate])
        XCTAssertNil(model.suggestedRecreationEpisode(for: stored, draft: draft, player: player))

        let unselected = try XCTUnwrap(editor.bookmarkRecreation(player: player))
        XCTAssertTrue(unselected.requiresEpisodeSelection)
        XCTAssertNotNil(unselected.problem)
        XCTAssertFalse(editor.recreateBookmark(unselected, player: player))

        let selected = try XCTUnwrap(editor.bookmarkRecreation(player: player, selectedTrackID: tech.id))
        XCTAssertEqual(selected.time, 20)
        XCTAssertTrue(editor.recreateBookmark(selected, restoreToTour: false, player: player), editor.errorText ?? "")
        XCTAssertEqual(player.bookmarkStore.bookmark(for: tech.id, at: 20)?.note, "Legacy note")
        XCTAssertNil(player.bookmarkStore.bookmark(for: daily.id, at: 20))
        XCTAssertEqual(BookmarkTourBookmarkRecreation.parseTime("1:02:03"), 3723)
        XCTAssertNil(BookmarkTourBookmarkRecreation.parseTime("1:99"))
        XCTAssertNil(BookmarkTourBookmarkRecreation.parseTime(""))
    }

    func testMissingEpisodeKeepsDraftUntilEpisodeReturns() throws {
        let (_, sessionID, model) = try dismissedDraft("Keep this")
        XCTAssertTrue(player.removeBookmark(id: first.id))
        let editor = openEditor(sessionID, model)
        let initial = try XCTUnwrap(editor.bookmarkRecreation(player: player))
        XCTAssertTrue(player.removeFromLibrary(trackID: daily.id))
        XCTAssertTrue(player.controller.replaceQueue(with: [tech], keepingCurrent: nil))

        let missing = try XCTUnwrap(editor.bookmarkRecreation(player: player))
        XCTAssertNotNil(missing.problem)
        XCTAssertFalse(editor.recreateBookmark(initial, player: player))
        XCTAssertFalse(editor.recreateBookmark(missing, player: player))
        XCTAssertEqual(try persisted(model, sessionID).recapNoteDraft?.text, "Keep this")

        player.appendTracksToLibrary([daily])
        let restored = try XCTUnwrap(editor.bookmarkRecreation(player: player))
        XCTAssertNil(restored.problem)
        XCTAssertTrue(editor.recreateBookmark(restored, player: player), editor.errorText ?? "")
    }

    func testSavingBookmarkOnlyAndRestoringRemovedTourStop() throws {
        let (id, sessionID, model) = try dismissedDraft("Draft")
        XCTAssertTrue(player.removeBookmark(id: first.id))
        XCTAssertTrue(model.removeUnavailable(from: id, player: player))
        XCTAssertEqual(try tourFrom(model, id).items.map(\.bookmarkID), [second.id, third.id])

        let editor = openEditor(sessionID, model)
        let plan = try XCTUnwrap(editor.bookmarkRecreation(player: player))
        XCTAssertFalse(plan.tourContainsOriginalStop)
        XCTAssertFalse(editor.recreateBookmark(plan, title: "   ", player: player))
        editor.edit(String(repeating: "a", count: 1001))
        let long = try XCTUnwrap(editor.bookmarkRecreation(player: player))
        XCTAssertFalse(editor.recreateBookmark(long, player: player))
        editor.edit("Draft")

        let latest = try XCTUnwrap(editor.bookmarkRecreation(player: player))
        XCTAssertTrue(editor.recreateBookmark(latest, restoreToTour: true, player: player), editor.errorText ?? "")
        let created = try XCTUnwrap(player.bookmarkStore.bookmark(for: daily.id, at: 20))
        XCTAssertEqual(try tourFrom(model, id).items.map(\.bookmarkID), [created.id, second.id, third.id])
    }

    func testDeletedTourStillAllowsSavingNewBookmark() throws {
        let (id, sessionID, model) = try dismissedDraft("Independent note")
        XCTAssertTrue(player.removeBookmark(id: first.id))
        XCTAssertTrue(model.change("Deleted tour") { state in
            try state.delete(id)
        })
        let editor = openEditor(sessionID, model)
        let plan = try XCTUnwrap(editor.bookmarkRecreation(player: player))
        XCTAssertNil(plan.tourName)
        XCTAssertFalse(editor.recreateBookmark(plan, restoreToTour: true, player: player))
        XCTAssertTrue(editor.recreateBookmark(plan, restoreToTour: false, player: player), editor.errorText ?? "")
        XCTAssertEqual(player.bookmarkStore.bookmark(for: daily.id, at: 20)?.note, "Independent note")
    }

    func testRecreationRollsBackWhenRecapCannotBeWritten() throws {
        let (id, sessionID, model) = try dismissedDraft("Draft")
        XCTAssertTrue(player.removeBookmark(id: first.id))
        let editor = openEditor(sessionID, model)
        let plan = try XCTUnwrap(editor.bookmarkRecreation(player: player))
        let previousTour = try tourFrom(model, id)

        let stored = try persisted(model, sessionID)
        XCTAssertThrowsError(try model.performBookmarkRecreation(
            plan,
            stored: stored,
            draft: plan.draft,
            action: .createNew,
            title: nil,
            restoreToTour: true,
            player: player,
            verify: { _ in
                throw BookmarkTourError.invalid("Storage failed")
            }
        ))
        XCTAssertNil(player.bookmarkStore.bookmark(for: daily.id, at: 20))
        XCTAssertEqual(try tourFrom(model, id).items, previousTour.items)
        XCTAssertEqual(try tourFrom(model, id).currentBookmarkID, previousTour.currentBookmarkID)
        XCTAssertEqual(try persisted(model, sessionID).recapNoteDraft?.text, "Draft")

        XCTAssertTrue(editor.recreateBookmark(plan, player: player), editor.errorText ?? "")
    }

    func testStaleDraftAndActiveAutoplayPreventRecreation() throws {
        let (id, model) = try recoverDraft("Banner draft")
        let sessionID = try XCTUnwrap(model.recoveredSession?.id)
        XCTAssertTrue(player.removeBookmark(id: first.id))
        let editor = openEditor(sessionID, model)
        let plan = try XCTUnwrap(editor.bookmarkRecreation(player: player))

        model.editRecoveredNoteDraft("Changed in banner")
        XCTAssertFalse(editor.recreateBookmark(plan, player: player))
        XCTAssertTrue(editor.changedElsewhere)
        XCTAssertFalse(model.recreateRecoveredBookmark(plan, player: player))

        let other = try XCTUnwrap(model.create(name: "Other tour", bookmarkIDs: [second.id, third.id], player: player), model.errorText ?? "")
        XCTAssertTrue(model.autoplay.start(other, fromBeginning: true, player: player), model.autoplay.message ?? "")
        let recovered = try XCTUnwrap(model.recoveredSession)
        let draft = try XCTUnwrap(recovered.noteDraft)
        let latest = try XCTUnwrap(model.bookmarkRecreation(for: recovered.recap, draft: draft, player: player))
        XCTAssertFalse(model.recreateRecoveredBookmark(latest, player: player))
        XCTAssertNil(player.bookmarkStore.bookmark(for: daily.id, at: 20))
        model.autoplay.stop()

        XCTAssertTrue(model.recreateRecoveredBookmark(latest, restoreToTour: false, player: player), model.recoveredNoteError ?? "")
        XCTAssertEqual(try tourFrom(model, id).items[0].bookmarkID, first.id)
        XCTAssertEqual(player.bookmarkStore.bookmark(for: daily.id, at: 20)?.note, "Changed in banner")
    }

    private func legacyInterruptedDraft() throws -> (UUID, UUID, BookmarkTourModel) {
        let id = try create()
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(3)
        autoplay.updateEditorNoteDraft(tourID: id, stopID: first.id, original: "", text: "Move this note")
        let model = relaunch()
        let recovered = try XCTUnwrap(model.recoveredSession)
        XCTAssertEqual(recovered.noteDraft?.bookmarkID, first.id)
        XCTAssertTrue(player.removeBookmark(id: first.id))
        let legacy = try model.recaps.updateRecoveredDraftRecap(recovered.id) { recap in
            for index in recap.stops.indices {
                recap.stops[index].trackID = nil
            }
        }
        var updated = try XCTUnwrap(model.recoveredSession)
        updated.recap = legacy
        model.setRecoveredSession(updated)
        let stop = try XCTUnwrap(legacy.stops.first)
        XCTAssertTrue(stop.hasSavedPosition)
        XCTAssertEqual(stop.pausedAtTime ?? -1, 23, accuracy: 0.01)
        return (id, recovered.id, model)
    }

    func testRelocatingLegacyBookmarkResumesAtChosenTime() throws {
        let (id, sessionID, model) = try legacyInterruptedDraft()
        let recovered = try XCTUnwrap(model.recoveredSession)
        let draft = try XCTUnwrap(recovered.noteDraft)
        let plan = try XCTUnwrap(model.bookmarkRecreation(
            for: recovered.recap,
            draft: draft,
            player: player,
            selectedTrackID: daily.id,
            selectedTime: 10
        ))
        XCTAssertTrue(plan.requiresEpisodeSelection)
        XCTAssertTrue(model.recreateRecoveredBookmark(plan, player: player), model.recoveredNoteError ?? "")

        let created = try XCTUnwrap(player.bookmarkStore.bookmark(for: daily.id, at: 10))
        let saved = try persisted(model, sessionID)
        XCTAssertEqual(saved.stops[0].bookmarkID, created.id)
        XCTAssertEqual(saved.stops[0].playback, .interrupted)
        XCTAssertFalse(saved.stops[0].hasSavedPosition)
        XCTAssertNil(saved.stops[0].pausedAtTime)
        XCTAssertNil(saved.stops[0].remainingSeconds)
        XCTAssertNil(saved.stops[0].playbackStartTime)
        XCTAssertEqual(saved.stops[0].listeningSeconds, recovered.recap.stops[0].listeningSeconds)
        XCTAssertEqual(model.recoveredSession?.audioPosition, 10)
        XCTAssertEqual(model.recoveredSession?.remainingSeconds, 10)
        XCTAssertEqual(saved.remainingStops(in: model.saved.tour(id)).stopIDs, [created.id, second.id, third.id])

        XCTAssertTrue(model.resumeRecoveredSession(player: player), model.autoplay.continuationError ?? "")
        XCTAssertEqual(model.autoplay.currentStopID, created.id)
        XCTAssertEqual(player.currentTrack?.id, daily.id)
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.01)
    }

    func testRelocatingLegacyBookmarkToShorterEpisodeDoesNotSkipIt() throws {
        let (_, sessionID, model) = try legacyInterruptedDraft()
        let short = AudioTrack(
            url: directory.appendingPathComponent("short.mp3"),
            title: "Short episode",
            duration: 21,
            kind: .podcast
        )
        player.appendTracksToLibrary([short])
        let editor = openEditor(sessionID, model)
        let plan = try XCTUnwrap(editor.bookmarkRecreation(player: player, selectedTrackID: short.id))
        XCTAssertEqual(plan.time, 20)
        XCTAssertNil(plan.problem)
        XCTAssertTrue(editor.recreateBookmark(plan, player: player), editor.errorText ?? "")

        let created = try XCTUnwrap(player.bookmarkStore.bookmark(for: short.id, at: 20))
        let saved = try persisted(model, sessionID)
        XCTAssertFalse(saved.stops[0].hasSavedPosition)
        XCTAssertEqual(model.recoveredSession?.audioPosition, 20)
        XCTAssertEqual(model.recoveredSession?.remainingSeconds, 10)
        XCTAssertTrue(model.resumeRecoveredSession(player: player), model.autoplay.continuationError ?? "")
        XCTAssertEqual(model.autoplay.currentStopID, created.id)
        XCTAssertEqual(player.currentTrack?.id, short.id)
        XCTAssertEqual(player.currentTime, 20, accuracy: 0.01)
    }

    func testRestoringLegacyBookmarkAtSameLocationPreservesPlaybackPosition() throws {
        let (_, sessionID, model) = try legacyInterruptedDraft()
        let recovered = try XCTUnwrap(model.recoveredSession)
        let draft = try XCTUnwrap(recovered.noteDraft)
        let before = try XCTUnwrap(recovered.recap.stops.first)
        let plan = try XCTUnwrap(model.bookmarkRecreation(
            for: recovered.recap,
            draft: draft,
            player: player,
            selectedTrackID: daily.id,
            selectedTime: 20
        ))
        XCTAssertTrue(model.recreateRecoveredBookmark(plan, player: player), model.recoveredNoteError ?? "")
        let saved = try persisted(model, sessionID)
        XCTAssertEqual(saved.stops[0].pausedAtTime, before.pausedAtTime)
        XCTAssertEqual(saved.stops[0].remainingSeconds, before.remainingSeconds)
        XCTAssertEqual(saved.stops[0].playbackStartTime, before.playbackStartTime)
        XCTAssertEqual(model.recoveredSession?.audioPosition, recovered.audioPosition)

        XCTAssertTrue(model.resumeRecoveredSession(player: player), model.autoplay.continuationError ?? "")
        XCTAssertEqual(player.currentTrack?.id, daily.id)
        XCTAssertEqual(player.currentTime, 23, accuracy: 0.01)
    }

    func testRelocatingLegacyBookmarkIntoExistingBookmarkClearsPreviousPosition() throws {
        let (_, sessionID, model) = try legacyInterruptedDraft()
        let existing = Bookmark(trackID: tech.id, title: "Existing", time: 5, note: "Existing note")
        XCTAssertTrue(player.addRecreatedTourBookmark(existing))
        let editor = openEditor(sessionID, model)
        let plan = try XCTUnwrap(editor.bookmarkRecreation(
            player: player,
            selectedTrackID: tech.id,
            selectedTime: 5
        ))
        XCTAssertEqual(plan.existingBookmark, existing)
        XCTAssertTrue(
            editor.recreateBookmark(plan, action: .combineWithExisting, player: player),
            editor.errorText ?? ""
        )
        let saved = try persisted(model, sessionID)
        XCTAssertEqual(saved.stops[0].bookmarkID, existing.id)
        XCTAssertFalse(saved.stops[0].hasSavedPosition)
        XCTAssertEqual(player.bookmarkStore.bookmark(id: existing.id)?.note, "Existing note Move this note")
        XCTAssertTrue(model.resumeRecoveredSession(player: player), model.autoplay.continuationError ?? "")
        XCTAssertEqual(player.currentTrack?.id, tech.id)
        XCTAssertEqual(player.currentTime, 5, accuracy: 0.01)
    }

    private func tourFrom(_ model: BookmarkTourModel, _ id: UUID) throws -> BookmarkTour {
        try XCTUnwrap(model.saved.tour(id))
    }
}
