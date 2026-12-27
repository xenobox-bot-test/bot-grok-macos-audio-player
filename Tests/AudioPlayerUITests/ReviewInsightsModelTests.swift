import AppKit
import Foundation
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class ReviewInsightsTestEngine: AudioEngine {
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
final class ReviewInsightsModelTests: XCTestCase {
    private var directory: URL!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var player: PlayerViewModel!
    private var engine: ReviewInsightsTestEngine!
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)

    private var replay: ReviewReplayModel { player.reviewReplay }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("review-insights-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        first = AudioTrack(url: directory.appendingPathComponent("first.mp3"), title: "Learning Habits", duration: 1_200, kind: .podcast)
        second = AudioTrack(url: directory.appendingPathComponent("second.mp3"), title: "Science Weekly", duration: 900, kind: .podcast)
        player = PlayerViewModel(
            library: [first, second],
            controller: PlaybackController(playlist: Playlist(tracks: [first, second], currentTrackID: first.id), engine: StubAudioEngine())
        )
        clock = Date(timeIntervalSince1970: 1_800_000_000)
        player.currentDate = { [weak self] in self?.clock ?? Date(timeIntervalSince1970: 0) }
        engine = ReviewInsightsTestEngine()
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

    func testFocusedDrillPlaysRatesAndPersistsAcrossReload() throws {
        let clips = try makeDifficultClips()
        let firstKey = ReviewRecallKey(clips[0])
        let secondKey = ReviewRecallKey(clips[1])
        XCTAssertTrue(replay.startFocusedDrill())
        XCTAssertEqual(replay.saved.insights?.drill?.queue, [firstKey, secondKey])

        XCTAssertTrue(replay.toggleFocusedDrillPlayback(firstKey))
        XCTAssertTrue(replay.isPlaying)
        XCTAssertEqual(replay.recallPlaybackKey, firstKey)
        XCTAssertTrue(replay.rateFocusedDrill(firstKey, rating: .good))
        XCTAssertFalse(replay.isPlaying)
        XCTAssertNil(replay.recallPlaybackKey)

        replay.attach(store())
        XCTAssertFalse(replay.loadFailed)
        XCTAssertEqual(replay.saved.currentDrillItem()?.id, secondKey)
        XCTAssertEqual(replay.saved.insights?.drill?.answers.count, 1)

        XCTAssertTrue(replay.rateFocusedDrill(secondKey, rating: .again))
        XCTAssertEqual(replay.saved.currentDrillItem()?.id, secondKey)
        XCTAssertTrue(replay.rateFocusedDrill(secondKey, rating: .easy))
        XCTAssertNil(replay.saved.currentDrillItem())

        let report = replay.insightReport()
        XCTAssertEqual(report.total, 8)
        XCTAssertEqual(report.focused, 3)
        XCTAssertEqual(report.lapses, 2)
        XCTAssertEqual(try store().load(), replay.saved)

        XCTAssertTrue(replay.endFocusedDrill())
        XCTAssertNil(replay.saved.insights?.drill)
        XCTAssertEqual(replay.insightReport().total, 8)
    }

    func testUndoRemovesRatingsFromInsightsAndRestoresDrill() throws {
        let clips = try makeDifficultClips()
        let key = ReviewRecallKey(clips[0])
        let before = replay.saved
        XCTAssertTrue(replay.startFocusedDrill())
        XCTAssertTrue(replay.rateFocusedDrill(key, rating: .good))
        XCTAssertTrue(replay.undoFocusedDrill())
        XCTAssertEqual(replay.saved.currentDrillItem()?.id, key)
        XCTAssertEqual(replay.insightReport().focused, 0)
        XCTAssertEqual(replay.saved.recallSchedule(for: clips[0]), before.recallSchedule(for: clips[0]))

        XCTAssertTrue(replay.rateFocusedDrill(key, rating: .easy))
        XCTAssertTrue(replay.undo())
        XCTAssertEqual(replay.saved.currentDrillItem()?.id, key)
        XCTAssertEqual(replay.insightReport().total, 5)
        XCTAssertTrue(replay.undo())
        XCTAssertEqual(replay.insightReport().focused, 1)
        XCTAssertTrue(replay.undo())
        XCTAssertEqual(replay.insightReport().focused, 0)
        XCTAssertTrue(replay.undo())
        XCTAssertNil(replay.saved.insights?.drill)
        XCTAssertEqual(replay.insightReport().total, 5)
        XCTAssertEqual(try store().load(), replay.saved)
    }

    func testPreferencesPersistWithoutInterruptingPlaybackAndInvalidSettingsAreRejected() throws {
        let clips = try makeDifficultClips()
        let key = ReviewRecallKey(clips[0])
        XCTAssertTrue(replay.startFocusedDrill())
        XCTAssertTrue(replay.toggleFocusedDrillPlayback(key))

        var preferences = replay.saved.insightData().preferences
        preferences.dailyGoal = 3
        preferences.maximumClips = 1
        preferences.leechThreshold = 3
        preferences.repeatMissed = false
        XCTAssertTrue(replay.updateInsightPreferences(preferences))
        XCTAssertTrue(replay.isPlaying)

        var invalid = preferences
        invalid.maximumClips = 0
        XCTAssertFalse(replay.updateInsightPreferences(invalid))
        XCTAssertEqual(replay.saved.insights?.preferences, preferences)

        replay.attach(store())
        XCTAssertEqual(replay.saved.insights?.preferences, preferences)
        XCTAssertEqual(replay.focusedDrillPlan().items.map(\.id), [key])
        XCTAssertFalse(replay.insightReport().difficult.contains(where: \.isLeech))
        XCTAssertEqual(replay.insightReport().goalDays, 1)
    }

    func testPlaylistDrillUsesChosenPlaylistSpeedAndSkipsOtherClips() throws {
        let clips = try makeDifficultClips()
        let morning = try XCTUnwrap(replay.playlist).id
        XCTAssertTrue(replay.duplicatePlaylist())
        let evening = try XCTUnwrap(replay.playlist).id
        let copied = try XCTUnwrap(replay.playlist).clips
        XCTAssertTrue(replay.removeClip(copied[1].id))
        XCTAssertTrue(replay.setSpeed(2))
        XCTAssertTrue(replay.select(morning))

        let report = replay.insightReport(playlistID: evening)
        XCTAssertEqual(report.total, 3)
        XCTAssertEqual(report.difficult.count, 1)
        XCTAssertEqual(report.difficult.first?.item.speed, 2)

        XCTAssertTrue(replay.startFocusedDrill(playlistID: evening))
        let key = ReviewRecallKey(clips[0])
        XCTAssertEqual(replay.saved.insights?.drill?.queue, [key])
        XCTAssertTrue(replay.toggleFocusedDrillPlayback(key))
        XCTAssertEqual(replay.saved.selectedID, evening)
        XCTAssertEqual(replay.effectiveSpeed, 2)
    }

    func testSkipRemoveAndSuspendDoNotAddReviewRatings() throws {
        let clips = try makeDifficultClips()
        let firstKey = ReviewRecallKey(clips[0])
        let secondKey = ReviewRecallKey(clips[1])
        XCTAssertTrue(replay.startFocusedDrill())
        XCTAssertTrue(replay.skipFocusedDrill(firstKey))
        XCTAssertEqual(replay.saved.currentDrillItem()?.id, secondKey)
        XCTAssertTrue(replay.skipFocusedDrill(secondKey, suspend: true))
        XCTAssertEqual(replay.saved.recallSchedule(for: clips[1])?.suspended, true)
        XCTAssertFalse(replay.skipFocusedDrill(firstKey))
        XCTAssertTrue(replay.skipFocusedDrill(firstKey, remove: true))
        XCTAssertNil(replay.saved.currentDrillItem())
        XCTAssertEqual(replay.insightReport().total, 5)

        XCTAssertEqual(replay.focusedDrillPlan().suspended, 1)
        XCTAssertTrue(replay.resumeDifficultClip(secondKey))
        XCTAssertEqual(replay.focusedDrillPlan().items.count, 2)
        XCTAssertTrue(replay.startFocusedDrill(only: secondKey))
        XCTAssertEqual(replay.saved.insights?.drill?.queue, [secondKey])
    }

    func testFailedDrillSavePreservesSessionHistoryAndPlayback() throws {
        let clips = try makeDifficultClips()
        let key = ReviewRecallKey(clips[0])
        XCTAssertTrue(replay.startFocusedDrill())
        XCTAssertTrue(replay.toggleFocusedDrillPlayback(key))
        let before = replay.saved
        let backup = directory.appendingPathComponent("replay.json.previous")
        if FileManager.default.fileExists(atPath: backup.path) {
            try FileManager.default.removeItem(at: backup)
        }
        try FileManager.default.createDirectory(at: backup, withIntermediateDirectories: true)

        XCTAssertFalse(replay.rateFocusedDrill(key, rating: .good))
        XCTAssertEqual(replay.saved.insights, before.insights)
        XCTAssertEqual(replay.saved.recallRecords, before.recallRecords)
        XCTAssertTrue(replay.isPlaying)
        XCTAssertEqual(replay.recallPlaybackKey, key)
        XCTAssertEqual(try store().load()?.insights, before.insights)

        try FileManager.default.removeItem(at: backup)
        XCTAssertTrue(replay.rateFocusedDrill(key, rating: .good))
        XCTAssertEqual(replay.insightReport().focused, 1)
    }

    func testEditingBlocksDrillChangesAndDeletedHistoryRemainsInWeeklyReport() throws {
        let clips = try makeDifficultClips()
        let key = ReviewRecallKey(clips[0])
        XCTAssertTrue(replay.beginEditing(clips[0].id))
        XCTAssertFalse(replay.startFocusedDrill())
        replay.cancelDraft()
        XCTAssertTrue(replay.startFocusedDrill())

        XCTAssertTrue(replay.beginEditing(clips[0].id))
        XCTAssertFalse(replay.rateFocusedDrill(key, rating: .good))
        replay.cancelDraft()

        XCTAssertTrue(replay.deletePlaylist())
        XCTAssertNil(replay.saved.currentDrillItem())
        XCTAssertFalse(replay.rateFocusedDrill(key, rating: .good))
        XCTAssertEqual(replay.insightReport().total, 5)
        XCTAssertTrue(replay.insightReport().difficult.isEmpty)
        XCTAssertFalse(replay.startFocusedDrill())

        XCTAssertTrue(replay.undo())
        XCTAssertEqual(replay.saved.currentDrillItem()?.id, key)
    }

    func testLegacySavedReviewsArePreservedWhenFirstChangeIsSuspension() throws {
        let clips = try makeClips()
        var legacy = replay.saved
        let key = ReviewRecallKey(clips[0])
        let date = clock
        try legacy.updateRecall(key) { try $0.rated(.again, at: date) }
        try store().save(legacy)
        replay.attach(store())
        XCTAssertNil(replay.saved.insights)
        XCTAssertEqual(replay.insightReport().total, 1)

        XCTAssertTrue(replay.removeClip(clips[0].id))
        XCTAssertTrue(replay.setRecallSuspended(ReviewRecallKey(clips[1]), suspended: true))
        XCTAssertNil(replay.saved.recallSchedule(for: clips[0]))
        XCTAssertEqual(replay.insightReport().total, 1)
        replay.attach(store())
        XCTAssertEqual(replay.insightReport().total, 1)
    }

    func testInsightsPanelRendersDashboardActiveDrillAndSummary() throws {
        let host = NSHostingView(rootView: ReviewInsightsView(replay: replay, onClose: {}))
        host.frame = NSRect(x: 0, y: 0, width: 800, height: 650)
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.fittingSize.width, 0)

        let clips = try makeDifficultClips()
        host.layoutSubtreeIfNeeded()
        XCTAssertTrue(replay.startFocusedDrill(only: ReviewRecallKey(clips[0])))
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.fittingSize.height, 0)

        XCTAssertTrue(replay.rateFocusedDrill(ReviewRecallKey(clips[0]), rating: .good))
        host.layoutSubtreeIfNeeded()
        XCTAssertNil(replay.saved.currentDrillItem())
        XCTAssertGreaterThan(host.fittingSize.width, 0)
    }
}
