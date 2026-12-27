import AppKit
import Foundation
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class ReviewMemoryCueTestEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1
    var volume: Float = 1
    var unavailable = Set<URL>()

    func load(url: URL) throws {
        if unavailable.contains(url) { throw AudioEngineError.fileNotFound }
        isLoaded = true
        isPlaying = false
        duration = 1_200
        currentTime = 0
    }

    func play() -> Bool {
        guard isLoaded else { return false }
        isPlaying = true
        return true
    }

    func pause() { isPlaying = false }

    func stop() {
        isPlaying = false
        currentTime = 0
    }
}

@MainActor
final class ReviewMemoryCueModelTests: XCTestCase {
    private var directory: URL!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var player: PlayerViewModel!
    private var engine: ReviewMemoryCueTestEngine!
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)

    private var replay: ReviewReplayModel { player.reviewReplay }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("review-memory-cues-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        first = AudioTrack(url: directory.appendingPathComponent("first.mp3"), title: "Learning Habits", duration: 1_200, kind: .podcast)
        second = AudioTrack(url: directory.appendingPathComponent("second.mp3"), title: "Science Weekly", duration: 900, kind: .podcast)
        player = PlayerViewModel(
            library: [first, second],
            controller: PlaybackController(playlist: Playlist(tracks: [first, second], currentTrackID: first.id), engine: StubAudioEngine())
        )
        clock = Date(timeIntervalSince1970: 1_800_000_000)
        player.currentDate = { [weak self] in self?.clock ?? Date(timeIntervalSince1970: 0) }
        engine = ReviewMemoryCueTestEngine()
        replay.configureEngine(engine, automaticTimer: false)
        replay.attach(store())
        replay.open(player: player)
    }

    override func tearDown() async throws {
        replay.pause()
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> StudyFileStore<ReviewReplayState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("replay.json"))
    }


    private func makeClips() throws -> [ReviewReplayClip] {
        XCTAssertTrue(replay.createPlaylist(title: "Morning Review"))
        XCTAssertTrue(replay.addClip(trackID: first.id, title: "One", start: "0:10", end: "0:30", notes: "Practice recall"))
        XCTAssertTrue(replay.addClip(trackID: second.id, title: "Two", start: "1:00", end: "1:30"))
        return try XCTUnwrap(replay.playlist).clips
    }

    private func makeDifficultClips() throws -> [ReviewReplayClip] {
        let clips = try makeClips()
        let firstKey = ReviewRecallKey(clips[0])
        let secondKey = ReviewRecallKey(clips[1])
        XCTAssertTrue(replay.rateRecall(firstKey, rating: .good))
        XCTAssertTrue(replay.rateRecall(firstKey, rating: .again))
        XCTAssertTrue(replay.rateRecall(firstKey, rating: .again))
        XCTAssertTrue(replay.rateRecall(secondKey, rating: .again))
        XCTAssertTrue(replay.rateRecall(secondKey, rating: .hard))
        return clips
    }

    private func item(_ key: ReviewRecallKey) throws -> ReviewRecallItem {
        try XCTUnwrap(replay.recallItems().first(where: { $0.id == key }))
    }

    private func edit(_ key: ReviewRecallKey, cue: String? = nil, notes: String? = nil) throws {
        let current = try item(key)
        XCTAssertTrue(replay.beginAnnotation(current))
        if let cue { replay.annotationDraft?.cue = cue }
        if let notes { replay.annotationDraft?.notes = notes }
        XCTAssertTrue(replay.saveAnnotation())
    }

    func testInlineEditDuringPlaybackPersistsAndUndoSurvivesReload() throws {
        let clips = try makeClips()
        let key = ReviewRecallKey(clips[0])
        XCTAssertTrue(replay.toggleRecallPlayback(key))
        XCTAssertTrue(replay.isPlaying)

        try edit(key, cue: "Think of breakfast", notes: "Recall before rereading")

        XCTAssertTrue(replay.isPlaying)
        XCTAssertEqual(replay.recallPlaybackKey, key)
        XCTAssertNil(replay.annotationDraft)
        XCTAssertEqual(replay.currentClip?.notes, "Recall before rereading")
        XCTAssertEqual(try store().load(), replay.saved)

        replay.attach(store())
        XCTAssertFalse(replay.loadFailed)
        XCTAssertEqual(replay.saved.memoryCue(for: key)?.text, "Think of breakfast")
        XCTAssertTrue(replay.undoAnnotation(key))
        XCTAssertNil(replay.saved.memoryCue(for: key))
        XCTAssertEqual(replay.playlist?.clips[0].notes, "Practice recall")

        replay.attach(store())
        XCTAssertTrue(replay.redoAnnotation(key))
        XCTAssertEqual(replay.saved.memoryCue(for: key)?.text, "Think of breakfast")
        XCTAssertEqual(replay.playlist?.clips[0].notes, "Recall before rereading")
    }

    func testCancelAndInvalidSaveKeepDraftAndOriginalContent() throws {
        let clips = try makeClips()
        let key = ReviewRecallKey(clips[0])
        let secondKey = ReviewRecallKey(clips[1])
        let before = replay.saved
        let firstItem = try item(key)
        let secondItem = try item(secondKey)

        XCTAssertTrue(replay.beginAnnotation(firstItem))
        XCTAssertFalse(replay.beginAnnotation(secondItem))
        replay.annotationDraft?.cue = String(repeating: "a", count: 161)
        XCTAssertFalse(replay.saveAnnotation())
        XCTAssertNotNil(replay.annotationDraft)
        XCTAssertNotNil(replay.errorText)
        XCTAssertEqual(replay.saved, before)
        XCTAssertFalse(replay.rateRecall(key, rating: .good))
        XCTAssertEqual(replay.saved, before)

        replay.cancelAnnotation()
        XCTAssertNil(replay.annotationDraft)
        XCTAssertNil(replay.errorText)
        XCTAssertEqual(replay.saved, before)
        XCTAssertTrue(replay.rateRecall(key, rating: .good))
    }

    func testManualHintIsRecordedOnlyForReviewBeforeRevealing() throws {
        let clips = try makeClips()
        let key = ReviewRecallKey(clips[0])
        let secondKey = ReviewRecallKey(clips[1])
        try edit(key, cue: "Breakfast")
        try edit(secondKey, cue: "Evening")

        XCTAssertFalse(replay.hintPresentation(for: key).visible)
        replay.setMemoryHintVisible(key, visible: true)
        XCTAssertTrue(replay.hintPresentation(for: key).visible)
        replay.setMemoryHintVisible(key, visible: false)
        XCTAssertFalse(replay.hintPresentation(for: key).visible)
        XCTAssertTrue(replay.rateRecall(key, rating: .good))

        replay.setMemoryHintVisible(secondKey, visible: true, revealed: true)
        XCTAssertTrue(replay.rateRecall(secondKey, rating: .again))

        let coverage = replay.cueCoverage()
        XCTAssertEqual(coverage.hintedReviews, 1)
        XCTAssertEqual(coverage.hintedRemembered, 1)
        XCTAssertEqual(coverage.unhintedReviews, 1)
        XCTAssertFalse(replay.seenMemoryHints.contains(key))
        XCTAssertNil(replay.hintOverrides[key])

        XCTAssertTrue(replay.reviewRecallNow(key))
        XCTAssertTrue(replay.rateRecall(key, rating: .easy))
        XCTAssertEqual(replay.cueCoverage().hintedReviews, 1)
        XCTAssertEqual(replay.cueCoverage().unhintedReviews, 2)
    }

    func testFocusedDrillEditsAndAutomaticHintsPersistAcrossRetries() throws {
        let clips = try makeDifficultClips()
        let key = ReviewRecallKey(clips[0])
        XCTAssertTrue(replay.startFocusedDrill(only: key))

        try edit(key, cue: "Start with the first step", notes: "Updated during drill")
        XCTAssertEqual(replay.saved.currentDrillItem()?.id, key)
        XCTAssertTrue(replay.hintPresentation(for: key).automatic)
        replay.recordAutomaticHintExposure(key, revealed: false)
        XCTAssertTrue(replay.rateFocusedDrill(key, rating: .again))
        XCTAssertEqual(replay.saved.currentDrillItem()?.id, key)
        XCTAssertEqual(replay.cueCoverage().hintedReviews, 1)

        try edit(key, notes: "Changed after rating")
        XCTAssertTrue(replay.undoFocusedDrill())
        XCTAssertEqual(replay.cueCoverage().hintedReviews, 0)
        XCTAssertEqual(replay.saved.currentDrillItem()?.clip.notes, "Changed after rating")

        XCTAssertTrue(replay.undoAnnotation(key))
        XCTAssertEqual(replay.saved.currentDrillItem()?.clip.notes, "Updated during drill")

        replay.attach(store())
        XCTAssertEqual(replay.saved.currentDrillItem()?.id, key)
        XCTAssertEqual(replay.saved.memoryCue(for: key)?.text, "Start with the first step")
        XCTAssertTrue(replay.hintPresentation(for: key).visible)
    }

    func testDraftBlocksDrillRatingAndDrillUndo() throws {
        let clips = try makeDifficultClips()
        let key = ReviewRecallKey(clips[0])
        XCTAssertTrue(replay.startFocusedDrill())
        XCTAssertTrue(replay.rateFocusedDrill(key, rating: .good))
        let current = try XCTUnwrap(replay.saved.currentDrillItem())
        XCTAssertTrue(replay.beginAnnotation(current))
        let before = replay.saved

        XCTAssertFalse(replay.rateFocusedDrill(current.id, rating: .good))
        XCTAssertFalse(replay.undoFocusedDrill())
        XCTAssertFalse(replay.undoAnnotation(current.id))
        XCTAssertEqual(replay.saved, before)

        replay.cancelAnnotation()
        XCTAssertTrue(replay.undoFocusedDrill())
    }

    func testPreferencesPersistWithoutInterruptingPlayback() throws {
        let clips = try makeDifficultClips()
        let key = ReviewRecallKey(clips[0])
        try edit(key, cue: "Breakfast")
        XCTAssertTrue(replay.toggleRecallPlayback(key))

        var preferences = replay.saved.hintPreferences
        preferences.mode = .manual
        XCTAssertTrue(replay.updateHintPreferences(preferences))
        XCTAssertTrue(replay.isPlaying)
        XCTAssertFalse(replay.hintPresentation(for: key).visible)

        var invalid = preferences
        invalid.difficultyThreshold = 11
        XCTAssertFalse(replay.updateHintPreferences(invalid))
        XCTAssertEqual(replay.saved.hintPreferences, preferences)

        replay.attach(store())
        XCTAssertEqual(replay.saved.hintPreferences, preferences)
    }

    func testFailedSaveKeepsDraftPlaybackAndSavedContent() throws {
        let clips = try makeClips()
        let key = ReviewRecallKey(clips[0])
        try edit(key, cue: "Initial cue")
        XCTAssertTrue(replay.toggleRecallPlayback(key))
        let current = try item(key)
        XCTAssertTrue(replay.beginAnnotation(current))
        replay.annotationDraft?.cue = "Unsaved cue"
        replay.annotationDraft?.notes = "Unsaved notes"

        let backup = directory.appendingPathComponent("replay.json.previous")
        if FileManager.default.fileExists(atPath: backup.path) {
            try FileManager.default.removeItem(at: backup)
        }
        try FileManager.default.createDirectory(at: backup, withIntermediateDirectories: true)

        XCTAssertFalse(replay.saveAnnotation())
        XCTAssertEqual(replay.annotationDraft?.cue, "Unsaved cue")
        XCTAssertEqual(replay.saved.memoryCue(for: key)?.text, "Initial cue")
        XCTAssertEqual(try store().load()?.memoryCue(for: key)?.text, "Initial cue")
        XCTAssertTrue(replay.isPlaying)

        try FileManager.default.removeItem(at: backup)
        XCTAssertTrue(replay.saveAnnotation())
        XCTAssertEqual(replay.saved.memoryCue(for: key)?.text, "Unsaved cue")
        XCTAssertNil(replay.annotationDraft)
    }

    func testRemovingCueCanBeUndoneAndDuplicatedPlaylistSharesCue() throws {
        let clips = try makeClips()
        let key = ReviewRecallKey(clips[0])
        try edit(key, cue: "Breakfast")
        XCTAssertTrue(replay.duplicatePlaylist())
        let current = try item(key)

        XCTAssertEqual(replay.cueCoverage().total, 2)
        XCTAssertEqual(replay.cueCoverage().withCue, 1)
        XCTAssertTrue(replay.removeMemoryCue(current))
        XCTAssertEqual(replay.cueCoverage().withCue, 0)
        XCTAssertTrue(replay.undoAnnotation(key))
        XCTAssertEqual(replay.cueCoverage().withCue, 1)

        XCTAssertTrue(replay.deletePlaylist())
        XCTAssertEqual(replay.saved.memoryCue(for: key)?.text, "Breakfast")
        XCTAssertTrue(replay.deletePlaylist())
        XCTAssertEqual(replay.cueCoverage().total, 0)
        XCTAssertTrue(replay.undo())
        XCTAssertEqual(replay.cueCoverage().withCue, 1)
    }

    func testChangingClipRangeInPlaylistEditorMovesMemoryCue() throws {
        let clips = try makeClips()
        let key = ReviewRecallKey(clips[0])
        try edit(key, cue: "Breakfast")

        XCTAssertTrue(replay.beginEditing(clips[0].id))
        XCTAssertTrue(replay.saveDraft(start: "0:10", end: "0:40"))
        let changed = try XCTUnwrap(replay.playlist?.clips.first)
        let newKey = ReviewRecallKey(changed)
        XCTAssertNotEqual(newKey, key)
        XCTAssertNil(replay.saved.memoryCue(for: key))
        XCTAssertEqual(replay.saved.memoryCue(for: newKey)?.text, "Breakfast")

        XCTAssertTrue(replay.undo())
        XCTAssertEqual(replay.saved.memoryCue(for: key)?.text, "Breakfast")
    }

    func testPlaylistEditorPreventsInlineEditing() throws {
        let clips = try makeClips()
        let key = ReviewRecallKey(clips[0])
        let current = try item(key)
        XCTAssertTrue(replay.beginEditing(clips[0].id))
        XCTAssertFalse(replay.beginAnnotation(current))
        XCTAssertNil(replay.annotationDraft)
        replay.cancelDraft()
        XCTAssertTrue(replay.beginAnnotation(current))
    }

    func testReviewAndDrillViewsRenderHintsAndInlineEditor() throws {
        let clips = try makeDifficultClips()
        let key = ReviewRecallKey(clips[0])
        try edit(key, cue: "Breakfast")
        let current = try item(key)

        let recall = NSHostingView(rootView: ReviewRecallView(replay: replay, onClose: {}))
        recall.frame = NSRect(x: 0, y: 0, width: 800, height: 650)
        recall.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(recall.fittingSize.width, 0)

        let insights = NSHostingView(rootView: ReviewInsightsView(replay: replay, onClose: {}))
        insights.frame = NSRect(x: 0, y: 0, width: 800, height: 650)
        insights.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(insights.fittingSize.height, 0)

        XCTAssertTrue(replay.beginAnnotation(current))
        let editor = NSHostingView(rootView: ReviewAnnotationPanel(replay: replay, item: current))
        editor.frame = NSRect(x: 0, y: 0, width: 800, height: 400)
        editor.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(editor.fittingSize.height, 0)
        insights.layoutSubtreeIfNeeded()
        replay.cancelAnnotation()

        XCTAssertTrue(replay.startFocusedDrill(only: key))
        insights.layoutSubtreeIfNeeded()
        let hint = NSHostingView(rootView: ReviewMemoryHintView(replay: replay, item: current, revealed: false))
        hint.frame = NSRect(x: 0, y: 0, width: 800, height: 200)
        hint.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(hint.fittingSize.height, 0)
    }
}
