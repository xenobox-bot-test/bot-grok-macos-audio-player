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

    private func setTourNote(
        _ text: String,
        model: BookmarkTourModel,
        tourID: UUID,
        bookmarkID: UUID
    ) throws {
        XCTAssertTrue(model.update(tourID) { tour in
            let index = try XCTUnwrap(tour.items.firstIndex { $0.bookmarkID == bookmarkID })
            tour.items[index].reflection = text
        }, model.errorText ?? "")
    }

    func testRecapLinksRestoredBookmarkOnlyInSelectedToursAndPreservesTheirNotes() throws {
        let (id, sessionID, model) = try dismissedDraft("Recovered draft")
        let commute = try XCTUnwrap(model.create(
            name: "Commute", bookmarkIDs: [third.id, first.id, second.id], player: player
        ))
        let study = try XCTUnwrap(model.create(
            name: "Study", bookmarkIDs: [first.id, third.id], player: player
        ))
        let unrelated = try XCTUnwrap(model.create(
            name: "Unrelated", bookmarkIDs: [second.id], player: player
        ))
        XCTAssertTrue(model.update(commute) { tour in
            tour.items[1].reflection = "Commute thought"
            tour.items[1].status = .reviewed
            tour.items[1].listenAgain = true
            tour.items[1].autoplaySeconds = 45
            tour.currentBookmarkID = first.id
        })
        XCTAssertTrue(player.removeBookmark(id: first.id))
        let studyBefore = try tourFrom(model, study)
        let unrelatedBefore = try tourFrom(model, unrelated)
        let selectedBefore = model.saved.selectedTourID

        let editor = openEditor(sessionID, model)
        let plan = try XCTUnwrap(editor.bookmarkRecreation(player: player))
        let recap = try persisted(model, sessionID)
        let candidates = model.otherTourLinks(for: recap, plan: plan)
        XCTAssertEqual(candidates.map(\.tourID), [commute, study])
        XCTAssertEqual(candidates[0].position, 2)
        XCTAssertEqual(candidates[0].original.reflection, "Commute thought")
        XCTAssertFalse(candidates[0].mergesDuplicate)

        XCTAssertTrue(editor.recreateBookmark(
            plan,
            title: "Restored",
            restoreToTour: false,
            otherTours: [candidates[0]],
            player: player
        ), editor.errorText ?? "")

        let created = try XCTUnwrap(player.bookmarkStore.bookmark(for: daily.id, at: 20))
        let linked = try tourFrom(model, commute)
        XCTAssertEqual(linked.items.map(\.bookmarkID), [third.id, created.id, second.id])
        XCTAssertEqual(linked.items[1].savedTitle, "Restored")
        XCTAssertEqual(linked.items[1].reflection, "Commute thought")
        XCTAssertEqual(linked.items[1].status, .reviewed)
        XCTAssertEqual(linked.items[1].listenAgain, true)
        XCTAssertEqual(linked.items[1].autoplaySeconds, 45)
        XCTAssertEqual(linked.currentBookmarkID, created.id)
        XCTAssertEqual(try tourFrom(model, id).items[0].bookmarkID, first.id)
        XCTAssertEqual(try tourFrom(model, study), studyBefore)
        XCTAssertEqual(try tourFrom(model, unrelated), unrelatedBefore)
        XCTAssertEqual(model.saved.selectedTourID, selectedBefore)
        XCTAssertEqual(editor.statusText, "New bookmark created with your note. Linked in 1 other tour")
        XCTAssertEqual(try store().load()?.tour(commute), linked)
    }

    func testRecoveryBannerMergesDuplicateStopsInOtherToursAndResumes() throws {
        let id = try create()
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(2)
        autoplay.updateEditorNoteDraft(tourID: id, stopID: first.id, original: "", text: "Interrupted note")
        let model = relaunch()
        let recovered = try XCTUnwrap(model.recoveredSession)
        let draft = try XCTUnwrap(recovered.noteDraft)
        XCTAssertTrue(player.removeBookmark(id: first.id))
        let existing = Bookmark(trackID: daily.id, title: "Existing", time: 20, note: "Existing note")
        XCTAssertTrue(player.addRecreatedTourBookmark(existing))
        let other = try XCTUnwrap(model.create(
            name: "Other tour", bookmarkIDs: [second.id, third.id, existing.id], player: player
        ))
        XCTAssertTrue(model.update(other) { tour in
            tour.items.insert(BookmarkTourItem(bookmark: first), at: 1)
        })
        XCTAssertTrue(model.update(other) { tour in
            tour.items[1].reflection = "Deleted stop note"
            tour.items[1].listenAgain = true
            tour.items[1].autoplaySeconds = 60
            tour.items[3].reflection = "Existing stop note"
            tour.items[3].status = .reviewed
            tour.currentBookmarkID = first.id
        })
        XCTAssertTrue(model.change(nil) { $0.selectedTourID = id })

        let plan = try XCTUnwrap(model.bookmarkRecreation(for: recovered.recap, draft: draft, player: player))
        let candidates = model.otherTourLinks(for: recovered.recap, plan: plan)
        let candidate = try XCTUnwrap(candidates.first)
        XCTAssertEqual(candidates.count, 1)
        XCTAssertTrue(candidate.mergesDuplicate)
        XCTAssertEqual(candidate.combinedNote, "Existing stop note\n\nDeleted stop note")
        XCTAssertEqual(candidate.resultingStatus, .pending)

        XCTAssertTrue(model.recreateRecoveredBookmark(
            plan,
            action: .combineWithExisting,
            otherTours: candidates,
            player: player
        ), model.recoveredNoteError ?? "")

        let linked = try tourFrom(model, other)
        XCTAssertEqual(linked.items.map(\.bookmarkID), [second.id, existing.id, third.id])
        XCTAssertEqual(linked.items[1].reflection, "Existing stop note\n\nDeleted stop note")
        XCTAssertEqual(linked.items[1].status, .pending)
        XCTAssertEqual(linked.items[1].listenAgain, true)
        XCTAssertEqual(linked.items[1].autoplaySeconds, 60)
        XCTAssertEqual(linked.currentBookmarkID, existing.id)
        XCTAssertNoThrow(try model.saved.validate())
        XCTAssertEqual(try tourFrom(model, id).items[0].bookmarkID, existing.id)
        XCTAssertTrue(model.resumeRecoveredSession(player: player), model.autoplay.continuationError ?? "")
        XCTAssertEqual(model.autoplay.currentStopID, existing.id)
    }

    func testChangedOrDeletedOtherTourKeepsDraftUntilSelectionIsReviewed() throws {
        let (id, sessionID, model) = try dismissedDraft("Draft")
        let other = try XCTUnwrap(model.create(name: "Other", bookmarkIDs: [first.id], player: player))
        XCTAssertTrue(player.removeBookmark(id: first.id))
        let editor = openEditor(sessionID, model)
        let plan = try XCTUnwrap(editor.bookmarkRecreation(player: player))
        let recap = try persisted(model, sessionID)
        let shown = model.otherTourLinks(for: recap, plan: plan)
        var selection = BookmarkTourLinkSelection()
        selection.values[other] = try XCTUnwrap(shown.first)

        try setTourNote("Edited elsewhere", model: model, tourID: other, bookmarkID: first.id)
        let latest = model.otherTourLinks(for: recap, plan: plan)
        XCTAssertTrue(selection.isStale(latest))
        XCTAssertTrue(selection.blocksSaving(latest))
        let before = model.saved

        XCTAssertFalse(editor.recreateBookmark(plan, otherTours: shown, player: player))
        XCTAssertTrue(editor.errorText?.contains("Other changed") == true, editor.errorText ?? "")
        XCTAssertEqual(model.saved, before)
        XCTAssertNil(player.bookmarkStore.bookmark(for: daily.id, at: 20))
        XCTAssertEqual(try persisted(model, sessionID).recapNoteDraft?.text, "Draft")
        XCTAssertEqual(try tourFrom(model, id).items[0].bookmarkID, first.id)

        XCTAssertTrue(model.change(nil) { state in
            try state.delete(other)
        })
        XCTAssertTrue(selection.isStale(model.otherTourLinks(for: recap, plan: plan)))
        XCTAssertFalse(editor.recreateBookmark(plan, otherTours: shown, player: player))
        XCTAssertNil(player.bookmarkStore.bookmark(for: daily.id, at: 20))

        XCTAssertTrue(editor.recreateBookmark(plan, player: player), editor.errorText ?? "")
        XCTAssertNotNil(player.bookmarkStore.bookmark(for: daily.id, at: 20))
    }

    func testLongMergedTourNoteRequiresShorteningWithoutLosingEitherNote() throws {
        let (_, sessionID, model) = try dismissedDraft("Draft")
        XCTAssertTrue(player.removeBookmark(id: first.id))
        let existing = Bookmark(trackID: daily.id, title: "Existing", time: 20, note: "Keep bookmark note")
        XCTAssertTrue(player.addRecreatedTourBookmark(existing))
        let other = try XCTUnwrap(model.create(
            name: "Long notes", bookmarkIDs: [existing.id], player: player
        ))
        XCTAssertTrue(model.update(other) { tour in
            tour.items.append(BookmarkTourItem(bookmark: first))
        })
        let existingNote = String(repeating: "a", count: 600)
        let originalNote = String(repeating: "b", count: 600)
        try setTourNote(existingNote, model: model, tourID: other, bookmarkID: existing.id)
        try setTourNote(originalNote, model: model, tourID: other, bookmarkID: first.id)

        let editor = openEditor(sessionID, model)
        let plan = try XCTUnwrap(editor.bookmarkRecreation(player: player))
        var candidate = try XCTUnwrap(
            model.otherTourLinks(for: try persisted(model, sessionID), plan: plan).first
        )
        XCTAssertNotNil(candidate.problem)
        let before = model.saved
        XCTAssertFalse(editor.recreateBookmark(
            plan, action: .keepExisting, otherTours: [candidate], player: player
        ))
        XCTAssertEqual(model.saved, before)
        XCTAssertEqual(player.bookmarkStore.bookmark(id: existing.id), existing)

        candidate.customNote = "  Shortened summary of both notes  "
        XCTAssertNil(candidate.problem)
        XCTAssertTrue(editor.recreateBookmark(
            plan, action: .keepExisting, otherTours: [candidate], player: player
        ), editor.errorText ?? "")
        let linked = try tourFrom(model, other)
        XCTAssertEqual(linked.items.map(\.bookmarkID), [existing.id])
        XCTAssertEqual(linked.items[0].reflection, "Shortened summary of both notes")
        XCTAssertEqual(player.bookmarkStore.bookmark(id: existing.id)?.note, "Keep bookmark note")
    }

    func testFailedRecapSaveRollsBackEveryLinkedTour() throws {
        let (id, sessionID, model) = try dismissedDraft("Draft")
        XCTAssertTrue(player.removeBookmark(id: first.id))
        let existing = Bookmark(trackID: daily.id, title: "Existing", time: 20, note: "Before")
        XCTAssertTrue(player.addRecreatedTourBookmark(existing))
        let other = try XCTUnwrap(model.create(
            name: "Other", bookmarkIDs: [existing.id], player: player
        ))
        XCTAssertTrue(model.update(other) { tour in
            tour.items.insert(BookmarkTourItem(bookmark: first), at: 0)
            tour.currentBookmarkID = first.id
        })
        let another = try XCTUnwrap(model.create(
            name: "Another", bookmarkIDs: [second.id], player: player
        ))
        XCTAssertTrue(model.update(another) { tour in
            tour.items.append(BookmarkTourItem(bookmark: first))
        })
        let editor = openEditor(sessionID, model)
        let plan = try XCTUnwrap(editor.bookmarkRecreation(player: player))
        let stored = try persisted(model, sessionID)
        let links = model.otherTourLinks(for: stored, plan: plan)
        XCTAssertEqual(Set(links.map(\.tourID)), Set([other, another]))
        let before = model.saved

        XCTAssertThrowsError(try model.performBookmarkRecreation(
            plan,
            stored: stored,
            draft: plan.draft,
            action: .combineWithExisting,
            title: nil,
            restoreToTour: true,
            otherTours: links,
            player: player,
            verify: { _ in
                throw BookmarkTourError.invalid("Storage failed")
            }
        ))
        XCTAssertEqual(model.saved, before)
        XCTAssertEqual(try store().load(), before)
        XCTAssertEqual(player.bookmarkStore.bookmark(id: existing.id), existing)
        XCTAssertEqual(try tourFrom(model, id).items[0].bookmarkID, first.id)
        XCTAssertNotNil(try persisted(model, sessionID).recapNoteDraft)
    }

    func testSessionRecapLinksRemainingToursLaterAndUndoesUnchangedTours() throws {
        let (id, sessionID, model) = try dismissedDraft("Draft")
        let other = try XCTUnwrap(model.create(
            name: "Later", bookmarkIDs: [second.id, first.id], player: player
        ))
        try setTourNote("Later note", model: model, tourID: other, bookmarkID: first.id)
        XCTAssertTrue(player.removeBookmark(id: first.id))
        let editor = openEditor(sessionID, model)
        let plan = try XCTUnwrap(editor.bookmarkRecreation(player: player))
        XCTAssertTrue(editor.recreateBookmark(plan, restoreToTour: false, player: player))

        let again = relaunch()
        let recap = try persisted(again, sessionID)
        let created = try XCTUnwrap(player.bookmarkStore.bookmark(for: daily.id, at: 20))
        let remaining = again.remainingRestoredBookmarkLinks(for: recap, player: player)
        XCTAssertEqual(Set(remaining.map(\.tourID)), Set([id, other]))
        let before = again.saved

        let undo = try again.linkRemainingTours(remaining, from: recap, player: player)
        XCTAssertEqual(try tourFrom(again, other).items.map(\.bookmarkID), [second.id, created.id])
        XCTAssertEqual(try tourFrom(again, other).items[1].reflection, "Later note")
        XCTAssertEqual(try tourFrom(again, id).items[0].bookmarkID, created.id)
        XCTAssertTrue(again.remainingRestoredBookmarkLinks(for: recap, player: player).isEmpty)
        XCTAssertThrowsError(try again.linkRemainingTours(remaining, from: recap, player: player))

        XCTAssertTrue(again.canUndoRestoredBookmarkLinks(undo))
        try again.undoRestoredBookmarkLinks(undo)
        XCTAssertEqual(again.saved, before)
        XCTAssertEqual(try store().load(), before)

        let secondUndo = try again.linkRemainingTours(
            again.remainingRestoredBookmarkLinks(for: recap, player: player),
            from: recap,
            player: player
        )
        try setTourNote("New edit", model: again, tourID: other, bookmarkID: created.id)
        XCTAssertFalse(again.canUndoRestoredBookmarkLinks(secondUndo))
        XCTAssertThrowsError(try again.undoRestoredBookmarkLinks(secondUndo))
        XCTAssertEqual(try tourFrom(again, other).items[1].reflection, "New edit")
    }

    func testLaterLinkingIsBlockedDuringAutoplayAndAfterRestoredBookmarkDeletion() throws {
        let (_, sessionID, model) = try dismissedDraft("Draft")
        let other = try XCTUnwrap(model.create(
            name: "Other", bookmarkIDs: [first.id, second.id], player: player
        ))
        XCTAssertTrue(player.removeBookmark(id: first.id))
        let editor = openEditor(sessionID, model)
        let plan = try XCTUnwrap(editor.bookmarkRecreation(player: player))
        XCTAssertTrue(editor.recreateBookmark(plan, player: player))
        let recap = try persisted(model, sessionID)
        let links = model.remainingRestoredBookmarkLinks(for: recap, player: player)
        XCTAssertEqual(links.map(\.tourID), [other])

        let playing = try XCTUnwrap(model.create(
            name: "Playing", bookmarkIDs: [third.id], player: player
        ))
        XCTAssertTrue(model.autoplay.start(playing, fromBeginning: true, player: player))
        XCTAssertThrowsError(try model.linkRemainingTours(links, from: recap, player: player))
        XCTAssertEqual(try tourFrom(model, other).items[0].bookmarkID, first.id)
        model.autoplay.stop()

        let created = try XCTUnwrap(player.bookmarkStore.bookmark(for: daily.id, at: 20))
        XCTAssertTrue(player.removeBookmark(id: created.id))
        XCTAssertTrue(model.remainingRestoredBookmarkLinks(for: recap, player: player).isEmpty)
        XCTAssertThrowsError(try model.linkRemainingTours(links, from: recap, player: player))
        XCTAssertEqual(try tourFrom(model, other).items[0].bookmarkID, first.id)
    }

    func testIdenticalTourNotesAreNotRepeatedWhenMergingStops() throws {
        let (_, sessionID, model) = try dismissedDraft("Draft")
        XCTAssertTrue(player.removeBookmark(id: first.id))
        let existing = Bookmark(trackID: daily.id, title: "Existing", time: 20)
        XCTAssertTrue(player.addRecreatedTourBookmark(existing))
        let other = try XCTUnwrap(model.create(
            name: "Same notes", bookmarkIDs: [existing.id], player: player
        ))
        XCTAssertTrue(model.update(other) { tour in
            tour.items.insert(BookmarkTourItem(bookmark: first), at: 0)
            tour.currentBookmarkID = first.id
        })
        try setTourNote("Same", model: model, tourID: other, bookmarkID: first.id)
        try setTourNote("Same", model: model, tourID: other, bookmarkID: existing.id)
        XCTAssertTrue(model.update(other) { tour in
            tour.items[0].status = .skipped
            tour.items[1].status = .reviewed
        })
        let editor = openEditor(sessionID, model)
        let plan = try XCTUnwrap(editor.bookmarkRecreation(player: player))
        let links = model.otherTourLinks(for: try persisted(model, sessionID), plan: plan)
        XCTAssertTrue(editor.recreateBookmark(
            plan, action: .replaceExistingNote, otherTours: links, player: player
        ), editor.errorText ?? "")
        let linked = try tourFrom(model, other)
        XCTAssertEqual(linked.items.count, 1)
        XCTAssertEqual(linked.items[0].reflection, "Same")
        XCTAssertEqual(linked.items[0].status, .reviewed)
        XCTAssertEqual(linked.currentBookmarkID, existing.id)
    }

    private func tourFrom(_ model: BookmarkTourModel, _ id: UUID) throws -> BookmarkTour {
        try XCTUnwrap(model.saved.tour(id))
    }

    private func chainRecap(
        _ model: BookmarkTourModel,
        template: UUID,
        tourID: UUID,
        bookmark: Bookmark,
        draft: String? = nil,
        additional: [Bookmark] = []
    ) throws -> UUID {
        var recap = try persisted(model, template)
        let base = try XCTUnwrap(recap.stops.first)
        recap.id = UUID()
        recap.tourID = tourID
        recap.tourName = try tourFrom(model, tourID).name
        recap.outcome = .stopped
        recap.restoredBookmark = nil
        recap.recoveredFromCheckpoint = nil
        recap.clearRecapNoteDraft()
        recap.stops = ([bookmark] + additional).map { value in
            var stop = base
            stop.bookmarkID = value.id
            stop.title = value.title
            stop.episode = value.trackID == daily.id ? "Daily" : "Tech"
            stop.trackID = value.trackID
            stop.bookmarkTime = value.time
            stop.planned = true
            stop.playback = .notPlayed
            stop.listeningSeconds = 0
            stop.initialNote = ""
            stop.note = ""
            stop.initialBookmarkNote = value.note ?? ""
            stop.bookmarkNote = value.note ?? ""
            stop.status = .pending
            stop.pausedAtTime = nil
            stop.remainingSeconds = nil
            stop.playbackStartTime = nil
            return stop
        }
        if let draft {
            recap.unsavedNote = BookmarkTourUnsavedNote(bookmarkID: bookmark.id, text: draft)
        }
        model.recaps.record(recap)
        return try persisted(model, recap.id).id
    }

    private func restoreChainBookmark(
        _ sessionID: UUID,
        model: BookmarkTourModel,
        title: String,
        action: BookmarkTourRecreationAction = .createNew
    ) throws -> Bookmark {
        let editor = openEditor(sessionID, model)
        let plan = try XCTUnwrap(editor.bookmarkRecreation(player: player))
        XCTAssertTrue(
            editor.recreateBookmark(plan, action: action, title: title, restoreToTour: false, player: player),
            editor.errorText ?? ""
        )
        let restored = try XCTUnwrap(try persisted(model, sessionID).restoredBookmark)
        return try XCTUnwrap(player.bookmarkStore.bookmark(id: restored.bookmarkID))
    }

    func testRepeatedRestorationsReconnectOriginalAndIntermediateToursAndRecaps() throws {
        let (id, sessionID, model) = try dismissedDraft("First restoration")
        let intermediateTour = try XCTUnwrap(model.create(
            name: "Intermediate", bookmarkIDs: [second.id], player: player
        ))
        let untouched = try XCTUnwrap(model.create(
            name: "Untouched", bookmarkIDs: [first.id], player: player
        ))
        try setTourNote("Original tour note", model: model, tourID: id, bookmarkID: first.id)
        XCTAssertTrue(player.removeBookmark(id: first.id))
        let middle = try restoreChainBookmark(sessionID, model: model, title: "Middle")
        XCTAssertTrue(model.add(bookmarkIDs: [middle.id], to: intermediateTour, player: player))
        try setTourNote("Intermediate note", model: model, tourID: intermediateTour, bookmarkID: middle.id)

        let secondSession = try chainRecap(
            model, template: sessionID, tourID: intermediateTour,
            bookmark: middle, draft: "Second restoration"
        )
        let listenerSession = try chainRecap(
            model, template: sessionID, tourID: untouched, bookmark: first
        )
        XCTAssertTrue(player.removeBookmark(id: middle.id))
        let latest = try restoreChainBookmark(secondSession, model: model, title: "Latest")

        let again = relaunch()
        let original = try persisted(again, sessionID)
        XCTAssertEqual(original.stops[0].bookmarkID, middle.id)
        let plan = again.restorationChainPlan(for: original, player: player)
        XCTAssertTrue(plan.needsChainRepair)
        XCTAssertEqual(Set(plan.tours.map { $0.id }), Set([id, intermediateTour, untouched]))
        XCTAssertEqual(Set(plan.recaps.map { $0.id }), Set([sessionID, listenerSession]))
        let listener = try XCTUnwrap(plan.recaps.first { $0.id == listenerSession })
        XCTAssertEqual(listener.groups[0].paths[0].ids, [first.id, middle.id, latest.id])
        XCTAssertEqual(listener.groups[0].paths[0].description, "First → Middle → Latest")
        XCTAssertEqual(again.latestRestoredBookmark(for: first.id, player: player)?.id, latest.id)

        let beforeTours = again.saved
        let beforeOriginal = try persisted(again, sessionID)
        let undo = try again.applyRestorationChainPlan(
            plan,
            tours: plan.tours.filter { $0.id != untouched },
            recaps: plan.recaps,
            from: original,
            player: player
        )
        XCTAssertEqual(try tourFrom(again, id).items.map { $0.bookmarkID }, [latest.id, second.id, third.id])
        XCTAssertEqual(try tourFrom(again, id).items[0].reflection, "Original tour note")
        XCTAssertEqual(try tourFrom(again, intermediateTour).items.map { $0.bookmarkID }, [second.id, latest.id])
        XCTAssertEqual(try tourFrom(again, intermediateTour).items[1].reflection, "Intermediate note")
        XCTAssertEqual(try tourFrom(again, untouched).items[0].bookmarkID, first.id)
        XCTAssertEqual(try persisted(again, listenerSession).stops[0].bookmarkID, latest.id)
        XCTAssertEqual(
            try persisted(again, listenerSession).remainingStops(in: again.saved.tour(untouched)).missingStops.count,
            1
        )
        XCTAssertEqual(try persisted(again, sessionID).stops[0].bookmarkID, latest.id)
        XCTAssertFalse(
            try persisted(again, sessionID).remainingStops(in: again.saved.tour(id)).missingStops.contains {
                $0.bookmarkID == latest.id
            }
        )
        XCTAssertEqual(relaunch().recaps.allSessions.first { $0.id == listenerSession }?.stops[0].bookmarkID, latest.id)

        XCTAssertTrue(again.canUndoRestorationChains(undo))
        try again.undoRestorationChains(undo)
        XCTAssertEqual(again.saved, beforeTours)
        XCTAssertEqual(try persisted(again, sessionID), beforeOriginal)
        XCTAssertEqual(try persisted(again, listenerSession).stops[0].bookmarkID, first.id)
    }

    func testChainEndingInExistingBookmarkMergesEveryGenerationAndKeepsDraft() throws {
        let (id, sessionID, model) = try dismissedDraft("First restoration")
        XCTAssertTrue(player.removeBookmark(id: first.id))
        let middle = try restoreChainBookmark(sessionID, model: model, title: "Middle")
        let existing = Bookmark(trackID: daily.id, title: "Existing", time: 20, note: "Existing bookmark note")
        XCTAssertTrue(player.removeBookmark(id: middle.id))
        XCTAssertTrue(player.addRecreatedTourBookmark(existing))

        let secondSession = try chainRecap(
            model, template: sessionID, tourID: id, bookmark: middle, draft: "Merge this"
        )
        let merged = try restoreChainBookmark(
            secondSession, model: model, title: "Unused", action: .keepExisting
        )
        XCTAssertEqual(merged.id, existing.id)

        XCTAssertTrue(model.update(id) { tour in
            var originalItem = BookmarkTourItem(bookmark: first)
            originalItem.reflection = "Original"
            originalItem.listenAgain = true
            var middleItem = BookmarkTourItem(bookmark: middle)
            middleItem.reflection = "Middle"
            middleItem.autoplaySeconds = 45
            var existingItem = BookmarkTourItem(bookmark: existing)
            existingItem.reflection = "Existing"
            existingItem.status = .reviewed
            tour.items = [originalItem, BookmarkTourItem(bookmark: second), middleItem, existingItem]
            tour.currentBookmarkID = middle.id
        }, model.errorText ?? "")

        let draftSession = try chainRecap(
            model, template: sessionID, tourID: id, bookmark: first,
            draft: "Older unsaved draft", additional: [middle, existing]
        )
        _ = try model.recaps.updateRecoveredDraftRecap(draftSession) { recap in
            recap.stops[0].note = "First recap note"
            recap.stops[0].listeningSeconds = 4
            recap.stops[1].note = "Middle recap note"
            recap.stops[1].listeningSeconds = 6
            recap.stops[2].note = "Existing recap note"
        }

        let recap = try persisted(model, draftSession)
        let plan = model.restorationChainPlan(for: recap, player: player)
        let tourPlan = try XCTUnwrap(plan.tours.first { $0.id == id })
        XCTAssertEqual(tourPlan.groups[0].defaultNote, "Existing\n\nOriginal\n\nMiddle")
        let recapPlan = try XCTUnwrap(plan.recaps.first { $0.id == draftSession })
        XCTAssertEqual(recapPlan.groups[0].defaultNote, "Existing recap note\n\nFirst recap note\n\nMiddle recap note")

        var edited = tourPlan
        edited.groups[0].customNote = String(repeating: "x", count: 1001)
        XCTAssertThrowsError(try model.applyRestorationChainPlan(
            plan, tours: [edited], recaps: [recapPlan], from: recap, player: player
        ))
        XCTAssertEqual(try tourFrom(model, id).items.count, 4)
        edited.groups[0].customNote = "Combined listening note"

        _ = try model.applyRestorationChainPlan(
            plan, tours: [edited], recaps: [recapPlan], from: recap, player: player
        )
        let tour = try tourFrom(model, id)
        XCTAssertEqual(tour.items.map { $0.bookmarkID }, [existing.id, second.id])
        XCTAssertEqual(tour.items[0].reflection, "Combined listening note")
        XCTAssertEqual(tour.items[0].status, .pending)
        XCTAssertEqual(tour.items[0].listenAgain, true)
        XCTAssertEqual(tour.items[0].autoplaySeconds, 45)
        XCTAssertEqual(tour.currentBookmarkID, existing.id)

        let savedRecap = try persisted(model, draftSession)
        XCTAssertEqual(savedRecap.stops.map { $0.bookmarkID }, [existing.id])
        XCTAssertEqual(savedRecap.stops[0].listeningSeconds, 10)
        XCTAssertEqual(savedRecap.recapNoteDraft?.bookmarkID, existing.id)
        XCTAssertEqual(savedRecap.recapNoteDraft?.text, "Older unsaved draft")

        let editor = openEditor(draftSession, model)
        let conflict = try XCTUnwrap(editor.conflict(player: player))
        XCTAssertEqual(conflict.currentNote, "Existing bookmark note")
        XCTAssertTrue(editor.resolve(conflict, with: .combineNotes, player: player), editor.errorText ?? "")
        XCTAssertEqual(
            player.bookmarkStore.bookmark(id: existing.id)?.note,
            "Existing bookmark note Older unsaved draft"
        )
    }

    func testRestorationHistorySurvivesDeletingAndReusingSessionRecaps() throws {
        let (id, sessionID, model) = try dismissedDraft("First restoration")
        XCTAssertTrue(player.removeBookmark(id: first.id))
        let middle = try restoreChainBookmark(sessionID, model: model, title: "Middle")
        _ = try model.recaps.updateRecoveredDraftRecap(sessionID) { recap in
            recap.unsavedNote = BookmarkTourUnsavedNote(bookmarkID: middle.id, text: "Restore again")
        }
        XCTAssertTrue(player.removeBookmark(id: middle.id))
        let latest = try restoreChainBookmark(sessionID, model: model, title: "Latest")
        XCTAssertEqual(try persisted(model, sessionID).restoredBookmark?.originalBookmarkID, middle.id)

        let oldSession = try chainRecap(model, template: sessionID, tourID: id, bookmark: first)
        XCTAssertTrue(model.recaps.delete(sessionID))

        let again = relaunch()
        let old = try persisted(again, oldSession)
        let plan = again.restorationChainPlan(for: old, player: player)
        let candidate = try XCTUnwrap(plan.recaps.first { $0.id == oldSession })
        XCTAssertEqual(candidate.groups[0].paths[0].ids, [first.id, middle.id, latest.id])
        _ = try again.applyRestorationChainPlan(
            plan, tours: plan.tours, recaps: [candidate], from: old, player: player
        )
        XCTAssertEqual(try tourFrom(again, id).items[0].bookmarkID, latest.id)
    }

    func testLegacyRestorationRecordsAndRelocatedBookmarksClearOldPlaybackPositions() throws {
        let (id, sessionID, model) = try dismissedDraft("Draft")
        XCTAssertTrue(player.removeBookmark(id: first.id))
        let middle = try restoreChainBookmark(sessionID, model: model, title: "Middle")
        let relocated = Bookmark(trackID: tech.id, title: "Moved", time: 80)
        XCTAssertTrue(player.addRecreatedTourBookmark(relocated))
        XCTAssertTrue(player.removeBookmark(id: middle.id))

        let oldSession = try chainRecap(model, template: sessionID, tourID: id, bookmark: first)
        _ = try model.recaps.updateRecoveredDraftRecap(oldSession) { recap in
            recap.stops[0].playback = .interrupted
            recap.stops[0].pausedAtTime = 25
            recap.stops[0].remainingSeconds = 8
            recap.stops[0].playbackStartTime = 20
        }
        let middleSession = try chainRecap(model, template: sessionID, tourID: id, bookmark: relocated)
        _ = try model.recaps.updateRecoveredDraftRecap(middleSession) { recap in
            recap.restoredBookmark = BookmarkTourRestoredBookmark(
                originalBookmarkID: middle.id, bookmarkID: relocated.id
            )
        }

        let url = try XCTUnwrap(model.recaps.fileURL)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        json.removeValue(forKey: "restorationHistory")
        try JSONSerialization.data(withJSONObject: json).write(to: url)

        let again = relaunch()
        let old = try persisted(again, oldSession)
        let plan = again.restorationChainPlan(for: old, player: player)
        let candidate = try XCTUnwrap(plan.recaps.first { $0.id == oldSession })
        _ = try again.applyRestorationChainPlan(
            plan, tours: [], recaps: [candidate], from: old, player: player
        )
        let stop = try XCTUnwrap(try persisted(again, oldSession).stops.first)
        XCTAssertEqual(stop.bookmarkID, relocated.id)
        XCTAssertEqual(stop.trackID, tech.id)
        XCTAssertEqual(stop.episode, "Tech")
        XCTAssertEqual(stop.bookmarkTime, 80)
        XCTAssertNil(stop.pausedAtTime)
        XCTAssertNil(stop.remainingSeconds)
        XCTAssertNil(stop.playbackStartTime)
        XCTAssertEqual(try tourFrom(again, id).items[0].bookmarkID, first.id)
    }

    func testBranchedAndCyclicRestorationHistoryRequiresSafeResolution() throws {
        let a = UUID()
        let b = UUID()
        let c = UUID()
        let d = UUID()
        let liveA = Bookmark(trackID: daily.id, title: "Live A", time: 150)
        let liveB = Bookmark(trackID: daily.id, title: "Live B", time: 160)
        let edges = [
            BookmarkTourRestorationEdge(originalBookmarkID: a, bookmarkID: b, originalTitle: "A", title: "B"),
            BookmarkTourRestorationEdge(originalBookmarkID: a, bookmarkID: liveB.id, originalTitle: "A", title: "Live B"),
            BookmarkTourRestorationEdge(originalBookmarkID: b, bookmarkID: liveA.id, originalTitle: "B", title: "Live A"),
            BookmarkTourRestorationEdge(originalBookmarkID: c, bookmarkID: d, originalTitle: "C", title: "D"),
            BookmarkTourRestorationEdge(originalBookmarkID: d, bookmarkID: c, originalTitle: "D", title: "C")
        ]
        let graph = BookmarkTourRestorationGraph(stored: edges, sessions: [])
        let lookup: (UUID) -> Bookmark? = { id in
            [liveA, liveB].first { $0.id == id }
        }
        let branched = try XCTUnwrap(graph.resolve(a, bookmark: lookup))
        XCTAssertTrue(branched.isAmbiguous)
        XCTAssertNil(branched.selectedPath([:]))
        XCTAssertEqual(branched.selectedPath([a: liveA.id])?.ids, [a, b, liveA.id])
        XCTAssertEqual(branched.selectedPath([a: liveB.id])?.ids, [a, liveB.id])
        let cycle = try XCTUnwrap(graph.resolve(c, bookmark: lookup))
        XCTAssertTrue(cycle.paths.isEmpty)
        XCTAssertNotNil(cycle.problem)
        XCTAssertNil(graph.resolve(liveA.id, bookmark: lookup))

        let (id, sessionID, model) = try dismissedDraft("Draft")
        XCTAssertTrue(player.removeBookmark(id: first.id))
        let firstRestore = try restoreChainBookmark(sessionID, model: model, title: "First restore")
        let alternative = Bookmark(trackID: daily.id, title: "Alternative", time: 170)
        XCTAssertTrue(player.addRecreatedTourBookmark(alternative))
        let alternativeSession = try chainRecap(
            model, template: sessionID, tourID: id, bookmark: alternative
        )
        _ = try model.recaps.updateRecoveredDraftRecap(alternativeSession) { recap in
            recap.restoredBookmark = BookmarkTourRestoredBookmark(
                originalBookmarkID: first.id, bookmarkID: alternative.id
            )
        }
        let recap = try persisted(model, sessionID)
        let unresolved = model.restorationChainPlan(for: recap, player: player)
        XCTAssertTrue(unresolved.tours.isEmpty)
        XCTAssertTrue(unresolved.resolutions.contains { $0.id == first.id && $0.isAmbiguous })

        let choices = [first.id: alternative.id]
        let chosen = model.restorationChainPlan(for: recap, choices: choices, player: player)
        XCTAssertEqual(chosen.tours.map { $0.id }, [id])
        _ = try model.applyRestorationChainPlan(
            chosen, tours: chosen.tours, recaps: [], from: recap,
            choices: choices, player: player
        )
        XCTAssertEqual(try tourFrom(model, id).items[0].bookmarkID, alternative.id)
        XCTAssertNotNil(player.bookmarkStore.bookmark(id: firstRestore.id))
    }

    func testChainReconnectionRejectsStaleChangesAutoplayAndUnsafeUndo() throws {
        let (id, sessionID, model) = try dismissedDraft("Draft")
        XCTAssertTrue(player.removeBookmark(id: first.id))
        let middle = try restoreChainBookmark(sessionID, model: model, title: "Middle")
        let secondSession = try chainRecap(
            model, template: sessionID, tourID: id, bookmark: middle, draft: "Again"
        )
        XCTAssertTrue(player.removeBookmark(id: middle.id))
        let latest = try restoreChainBookmark(secondSession, model: model, title: "Latest")
        let recap = try persisted(model, sessionID)
        let stale = model.restorationChainPlan(for: recap, player: player)

        try setTourNote("Changed later", model: model, tourID: id, bookmarkID: first.id)
        XCTAssertThrowsError(try model.applyRestorationChainPlan(
            stale, tours: stale.tours, recaps: stale.recaps, from: recap, player: player
        ))
        XCTAssertEqual(try tourFrom(model, id).items[0].bookmarkID, first.id)

        let current = model.restorationChainPlan(for: recap, player: player)
        let playing = try XCTUnwrap(model.create(
            name: "Playing", bookmarkIDs: [third.id], player: player
        ))
        XCTAssertTrue(model.autoplay.start(playing, fromBeginning: true, player: player))
        XCTAssertThrowsError(try model.applyRestorationChainPlan(
            current, tours: current.tours, recaps: current.recaps, from: recap, player: player
        ))
        model.autoplay.stop()

        let refreshed = model.restorationChainPlan(for: recap, player: player)
        let undo = try model.applyRestorationChainPlan(
            refreshed, tours: refreshed.tours, recaps: refreshed.recaps, from: recap, player: player
        )
        XCTAssertEqual(try tourFrom(model, id).items[0].bookmarkID, latest.id)
        _ = try model.recaps.updateRecoveredDraftRecap(sessionID) { value in
            value.reason = "Edited after reconnecting"
        }
        XCTAssertFalse(model.canUndoRestorationChains(undo))
        XCTAssertThrowsError(try model.undoRestorationChains(undo))
        XCTAssertEqual(try tourFrom(model, id).items[0].bookmarkID, latest.id)
    }

    func testRecoveryBannerKeepsUnsavedDraftWhenFollowingRestorationChain() throws {
        let (id, model) = try recoverDraft("Banner draft")
        let recovered = try XCTUnwrap(model.recoveredSession)
        XCTAssertTrue(player.removeBookmark(id: first.id))
        let otherTour = try XCTUnwrap(model.create(
            name: "Other", bookmarkIDs: [second.id], player: player
        ))
        let middle = Bookmark(trackID: daily.id, title: "Middle", time: 20)
        XCTAssertTrue(player.addRecreatedTourBookmark(middle))
        let firstSession = try chainRecap(
            model, template: recovered.id, tourID: otherTour, bookmark: first, draft: "First restore"
        )
        let restoredMiddle = try restoreChainBookmark(
            firstSession, model: model, title: "Middle", action: .keepExisting
        )
        XCTAssertEqual(restoredMiddle.id, middle.id)
        let secondSession = try chainRecap(
            model, template: recovered.id, tourID: otherTour, bookmark: middle, draft: "Second restore"
        )
        XCTAssertTrue(player.removeBookmark(id: middle.id))
        let latest = try restoreChainBookmark(secondSession, model: model, title: "Latest")

        let recap = try persisted(model, recovered.id)
        let plan = model.restorationChainPlan(for: recap, player: player)
        let undo = try model.applyRestorationChainPlan(
            plan,
            tours: plan.tours.filter { $0.id == id },
            recaps: plan.recaps.filter { $0.id == recovered.id },
            from: recap,
            player: player
        )
        XCTAssertEqual(model.recoveredSession?.currentStopID, latest.id)
        XCTAssertEqual(model.recoveredSession?.noteDraft?.bookmarkID, latest.id)
        XCTAssertEqual(model.recoveredSession?.noteDraft?.text, "Banner draft")
        let reloaded = relaunch()
        XCTAssertEqual(reloaded.recoveredSession?.currentStopID, latest.id)
        XCTAssertEqual(reloaded.recoveredSession?.noteDraft?.bookmarkID, latest.id)

        try model.undoRestorationChains(undo)
        XCTAssertEqual(model.recoveredSession?.currentStopID, first.id)
        XCTAssertEqual(model.recoveredSession?.noteDraft?.bookmarkID, first.id)
    }
}
