import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class BookmarkTourEditorDraftTransitionTests: XCTestCase {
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

    func testOpenEditorDraftSurvivesAutomaticAdvanceAndCrash() throws {
        let id = try create()
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(3)
        autoplay.updateEditorNoteDraft(tourID: id, stopID: first.id, original: "", text: "Still writing this note")

        listen(7)
        XCTAssertEqual(autoplay.currentStopID, second.id)
        let expected = BookmarkTourCheckpointNoteDraft(
            stopID: first.id,
            bookmarkID: first.id,
            text: "Still writing this note",
            originalTourNote: "",
            originalBookmarkNote: ""
        )
        XCTAssertEqual(try checkpoint().noteDraft, expected)
        listen(2)
        XCTAssertEqual(try checkpoint().noteDraft, expected)

        let model = relaunch()
        let recovered = try XCTUnwrap(model.recoveredSession, model.checkpointError ?? "")
        XCTAssertEqual(recovered.currentStopID, second.id)
        XCTAssertEqual(recovered.noteDraft, expected)
        XCTAssertTrue(model.saveRecoveredNoteDraftAndResume(player: player), model.recoveredNoteError ?? "")
        XCTAssertEqual(player.bookmarkStore.bookmark(id: first.id)?.note, "Still writing this note")
        XCTAssertEqual(model.saved.tour(id)?.items[0].reflection, "Still writing this note")
        XCTAssertNil(player.bookmarkStore.bookmark(id: second.id)?.note)
        XCTAssertEqual(model.autoplay.currentStopID, second.id)
    }

    func testDraftForLaterStopSurvivesMultipleAdvancesAndBreaks() throws {
        let id = try create()
        try configureBreaks(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        autoplay.updateEditorNoteDraft(tourID: id, stopID: third.id, original: "", text: "  Future stop draft  ")

        listen(10)
        XCTAssertEqual(autoplay.phase, .resting)
        XCTAssertEqual(try checkpoint().noteDraft?.stopID, third.id)
        autoplay.continueAfterBreak()
        XCTAssertEqual(autoplay.currentStopID, second.id)
        XCTAssertEqual(try checkpoint().noteDraft?.text, "  Future stop draft  ")

        listen(10)
        XCTAssertEqual(autoplay.phase, .resting)
        autoplay.continueAfterBreak()
        XCTAssertEqual(autoplay.currentStopID, third.id)
        XCTAssertEqual(try checkpoint().noteDraft?.stopID, third.id)

        let model = relaunch()
        XCTAssertEqual(model.recoveredSession?.noteDraft?.stopID, third.id)
        XCTAssertEqual(model.recoveredSession?.noteDraft?.text, "  Future stop draft  ")
        XCTAssertEqual(model.recoveredSession?.recap.unsavedNote?.text, "Future stop draft")
    }

    func testStoppingAfterAdvanceKeepsOpenEditorDraftInFinalRecap() throws {
        let id = try create()
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        autoplay.updateEditorNoteDraft(tourID: id, stopID: second.id, original: "", text: "Keep after stopping")
        listen(10)
        XCTAssertEqual(autoplay.currentStopID, second.id)

        autoplay.stop()
        let recap = try XCTUnwrap(autoplay.lastRecap)
        XCTAssertEqual(recap.unsavedNote, BookmarkTourUnsavedNote(bookmarkID: second.id, text: "Keep after stopping"))
        XCTAssertEqual(try persisted(tours, recap.id).unsavedNote?.text, "Keep after stopping")

        XCTAssertTrue(autoplay.start(id, fromBeginning: true, player: player))
        XCTAssertNil(try checkpoint().noteDraft)
    }

    func testCompletingTourKeepsOpenEditorDraftFromEarlierStop() throws {
        let id = try create([first, second])
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        autoplay.updateEditorNoteDraft(tourID: id, stopID: first.id, original: "", text: "Remember at the end")
        listen(10)
        XCTAssertEqual(autoplay.currentStopID, second.id)
        listen(10)

        XCTAssertEqual(autoplay.phase, .completed)
        let recap = try XCTUnwrap(autoplay.lastRecap)
        XCTAssertEqual(recap.outcome, .completed)
        XCTAssertEqual(recap.unsavedNote, BookmarkTourUnsavedNote(bookmarkID: first.id, text: "Remember at the end"))
        XCTAssertEqual(try persisted(tours, recap.id).unsavedNote?.text, "Remember at the end")
    }

    func testClosingEditorAfterAdvanceRemovesPreservedDraft() throws {
        let id = try create()
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        autoplay.updateEditorNoteDraft(tourID: id, stopID: first.id, original: "", text: "Cancel later")
        listen(10)
        XCTAssertNotNil(try checkpoint().noteDraft)

        autoplay.clearEditorNoteDraft(stopID: first.id)
        XCTAssertNil(try checkpoint().noteDraft)
        XCTAssertNil(try checkpoint().recap.unsavedNote)

        autoplay.updateEditorNoteDraft(tourID: id, stopID: third.id, original: "", text: "Revert later")
        autoplay.skip()
        XCTAssertEqual(autoplay.currentStopID, third.id)
        XCTAssertEqual(try checkpoint().noteDraft?.text, "Revert later")
        autoplay.updateEditorNoteDraft(tourID: id, stopID: third.id, original: "", text: "   ")
        XCTAssertNil(try checkpoint().noteDraft)

        let model = relaunch()
        XCTAssertNotNil(model.recoveredSession)
        XCTAssertNil(model.recoveredSession?.noteDraft)
    }

    func testLaterBreakNoteTakesPriorityAndEditorDraftReturnsAfterBreak() throws {
        let id = try create()
        try configureBreaks(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        autoplay.updateEditorNoteDraft(tourID: id, stopID: third.id, original: "", text: "Editor draft for third")
        listen(10)
        XCTAssertEqual(autoplay.phase, .resting)

        autoplay.breakNote = "Break note for first"
        XCTAssertEqual(try checkpoint().noteDraft?.stopID, first.id)
        XCTAssertEqual(try checkpoint().noteDraft?.text, "Break note for first")

        autoplay.continueAfterBreak()
        XCTAssertEqual(try tour(id).items[0].reflection, "Break note for first")
        XCTAssertEqual(autoplay.currentStopID, second.id)
        XCTAssertEqual(try checkpoint().noteDraft?.stopID, third.id)
        XCTAssertEqual(try checkpoint().noteDraft?.text, "Editor draft for third")

        let model = relaunch()
        XCTAssertEqual(model.recoveredSession?.noteDraft?.bookmarkID, third.id)
        XCTAssertEqual(model.saved.tour(id)?.items[0].reflection, "Break note for first")
    }
}
