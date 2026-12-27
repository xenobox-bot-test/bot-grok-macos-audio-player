import AppKit
import Foundation
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class ReviewRecallTestEngine: AudioEngine {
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
final class ReviewRecallModelTests: XCTestCase {
    private var directory: URL!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var player: PlayerViewModel!
    private var engine: ReviewRecallTestEngine!
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)

    private var replay: ReviewReplayModel { player.reviewReplay }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("review-recall-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        first = AudioTrack(url: directory.appendingPathComponent("first.mp3"), title: "Learning Habits", duration: 1_200, kind: .podcast)
        second = AudioTrack(url: directory.appendingPathComponent("second.mp3"), title: "Science Weekly", duration: 900, kind: .podcast)
        player = PlayerViewModel(
            library: [first, second],
            controller: PlaybackController(playlist: Playlist(tracks: [first, second], currentTrackID: first.id), engine: StubAudioEngine())
        )
        clock = Date(timeIntervalSince1970: 1_800_000_000)
        player.currentDate = { [weak self] in self?.clock ?? Date(timeIntervalSince1970: 0) }
        engine = ReviewRecallTestEngine()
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

    private func dueTitles() -> [String] {
        ReviewRecallPlanner.due(replay.recallItems(), at: clock).map { $0.clip.title }
    }

    func testRatingsPersistAcrossReloadAndBecomeDueAtScheduledTime() throws {
        let clips = try makeClips()
        let key = ReviewRecallKey(clips[0])
        XCTAssertEqual(dueTitles(), ["One", "Two"])
        XCTAssertTrue(replay.rateRecall(key, rating: .good))
        XCTAssertEqual(dueTitles(), ["Two"])
        XCTAssertEqual(replay.saved.recallSchedule(for: clips[0])?.dueAt, clock.addingTimeInterval(3 * 86_400))

        replay.attach(store())
        XCTAssertFalse(replay.loadFailed)
        XCTAssertEqual(replay.saved.recallSchedule(for: clips[0])?.reviewCount, 1)
        clock = clock.addingTimeInterval(3 * 86_400 - 1)
        XCTAssertEqual(dueTitles(), ["Two"])
        clock = clock.addingTimeInterval(1)
        XCTAssertEqual(dueTitles(), ["One", "Two"])
        XCTAssertTrue(replay.rateRecall(key, rating: .again))
        XCTAssertEqual(replay.saved.recallSchedule(for: clips[0])?.lapses, 1)
        clock = clock.addingTimeInterval(600)
        XCTAssertEqual(dueTitles(), ["One", "Two"])
    }

    func testSnoozeSuspensionAndManualReviewCanBeUndone() throws {
        let clips = try makeClips()
        let key = ReviewRecallKey(clips[0])
        XCTAssertTrue(replay.snoozeRecall(key, days: 2))
        XCTAssertEqual(dueTitles(), ["Two"])
        XCTAssertEqual(replay.saved.recallSchedule(for: clips[0])?.reviewCount, 0)
        XCTAssertTrue(replay.setRecallSuspended(key, suspended: true))
        XCTAssertFalse(replay.rateRecall(key, rating: .easy))
        XCTAssertEqual(replay.saved.recallSchedule(for: clips[0])?.suspended, true)
        XCTAssertTrue(replay.setRecallSuspended(key, suspended: false))
        XCTAssertEqual(dueTitles(), ["Two"])
        XCTAssertTrue(replay.reviewRecallNow(key))
        XCTAssertEqual(dueTitles(), ["One", "Two"])
        XCTAssertTrue(replay.undo())
        XCTAssertEqual(dueTitles(), ["Two"])
        XCTAssertTrue(replay.undo())
        XCTAssertEqual(replay.saved.recallSchedule(for: clips[0])?.suspended, true)
        XCTAssertEqual(try store().load(), replay.saved)
    }

    func testRecallPlaybackStopsAfterOneClipAndSupportsPauseAndResume() throws {
        let clips = try makeClips()
        let key = ReviewRecallKey(clips[0])
        XCTAssertTrue(replay.setPlaybackOptions(repetitions: 3, repeatsPlaylist: true, skipUnavailable: true))
        XCTAssertTrue(replay.toggleRecallPlayback(key))
        XCTAssertEqual(engine.currentTime, 10)
        engine.currentTime = 18
        XCTAssertTrue(replay.toggleRecallPlayback(key))
        XCTAssertFalse(replay.isPlaying)
        XCTAssertEqual(replay.currentClip?.position, 18)
        XCTAssertTrue(replay.toggleRecallPlayback(key))
        XCTAssertEqual(engine.currentTime, 18)

        engine.currentTime = 30
        replay.tick()
        XCTAssertFalse(replay.isPlaying)
        XCTAssertNil(replay.recallPlaybackKey)
        XCTAssertEqual(replay.currentClip?.id, clips[0].id)
        XCTAssertEqual(replay.currentClip?.status, .completed)
        XCTAssertEqual(replay.currentClip?.playCount, 1)
        XCTAssertEqual(replay.playlist?.clips[1].status, .pending)
        XCTAssertNil(replay.saved.recallSchedule(for: clips[0]))

        XCTAssertTrue(replay.setPlaybackOptions(repetitions: 1, repeatsPlaylist: false, skipUnavailable: true))
        XCTAssertTrue(replay.play(clipID: clips[0].id))
        engine.currentTime = 30
        replay.tick()
        XCTAssertTrue(replay.isPlaying)
        XCTAssertEqual(replay.currentClip?.id, clips[1].id)
    }

    func testRecallPlaybackSelectsOtherPlaylistAndDoesNotSkipUnavailableClip() throws {
        let clips = try makeClips()
        let original = try XCTUnwrap(replay.playlist).id
        XCTAssertTrue(replay.createPlaylist(title: "Evening Review"))
        XCTAssertTrue(replay.addClip(trackID: second.id, title: "Three", start: "2:00", end: "2:20"))
        let evening = try XCTUnwrap(replay.playlist).id

        XCTAssertTrue(replay.toggleRecallPlayback(ReviewRecallKey(clips[0])))
        XCTAssertEqual(replay.saved.selectedID, original)
        XCTAssertEqual(replay.currentClip?.id, clips[0].id)

        engine.unavailable.insert(second.url)
        XCTAssertFalse(replay.toggleRecallPlayback(ReviewRecallKey(clips[1])))
        XCTAssertFalse(replay.isPlaying)
        XCTAssertNotNil(replay.errorText)
        XCTAssertEqual(replay.currentClip?.id, clips[1].id)
        XCTAssertNotEqual(replay.currentClip?.status, .skipped)

        XCTAssertTrue(replay.select(evening))
        XCTAssertNil(replay.recallPlaybackKey)
        XCTAssertTrue(replay.rateRecall(ReviewRecallKey(clips[0]), rating: .easy))
        XCTAssertEqual(replay.saved.selectedID, evening)
    }

    func testDuplicatePlaylistRetainsSharedRecallAndChangedBoundsStartNewReview() throws {
        let clips = try makeClips()
        XCTAssertTrue(replay.rateRecall(ReviewRecallKey(clips[0]), rating: .easy))
        XCTAssertTrue(replay.duplicatePlaylist())
        let copied = try XCTUnwrap(replay.playlist).clips
        XCTAssertEqual(replay.recallItems().count, 2)
        XCTAssertEqual(replay.saved.recallSchedule(for: copied[0])?.reviewCount, 1)

        XCTAssertTrue(replay.beginEditing(copied[0].id))
        XCTAssertFalse(replay.rateRecall(ReviewRecallKey(copied[0]), rating: .good))
        XCTAssertTrue(replay.saveDraft(start: "0:10", end: "0:40"))
        let edited = try XCTUnwrap(replay.playlist).clips[0]
        XCTAssertNil(replay.saved.recallSchedule(for: edited))
        XCTAssertEqual(replay.saved.recallSchedule(for: clips[0])?.reviewCount, 1)
    }

    func testFailedRatingSaveKeepsScheduleAndPlayback() throws {
        let clips = try makeClips()
        let key = ReviewRecallKey(clips[0])
        XCTAssertTrue(replay.toggleRecallPlayback(key))
        let backup = directory.appendingPathComponent("replay.json.previous")
        if FileManager.default.fileExists(atPath: backup.path) {
            try FileManager.default.removeItem(at: backup)
        }
        try FileManager.default.createDirectory(at: backup, withIntermediateDirectories: true)
        XCTAssertFalse(replay.rateRecall(key, rating: .good))
        XCTAssertNil(replay.saved.recallSchedule(for: clips[0]))
        XCTAssertTrue(replay.isPlaying)
        XCTAssertEqual(replay.recallPlaybackKey, key)
        XCTAssertNil(try store().load()?.recallSchedule(for: clips[0]))
    }

    func testRecallPanelRendersForDueAndCompletedSessions() throws {
        let clips = try makeClips()
        let host = NSHostingView(rootView: ReviewRecallView(replay: replay, onClose: {}))
        host.frame = NSRect(x: 0, y: 0, width: 800, height: 650)
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.fittingSize.width, 0)

        for clip in clips {
            XCTAssertTrue(replay.rateRecall(ReviewRecallKey(clip), rating: .good))
        }
        host.layoutSubtreeIfNeeded()
        XCTAssertTrue(dueTitles().isEmpty)
        XCTAssertGreaterThan(host.fittingSize.height, 0)
    }
}
