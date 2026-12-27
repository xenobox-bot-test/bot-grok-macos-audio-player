import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class BookmarkTourPositionResumeTests: XCTestCase {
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

    override func tearDown() async throws {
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

    private var recapURL: URL {
        directory.appendingPathComponent("bookmark-tours-session-recaps.json")
    }

    private func latest(_ id: UUID) throws -> BookmarkTourSessionRecap {
        try XCTUnwrap(tours.recaps.history(for: id).first)
    }

    private func assertPosition(
        _ stop: BookmarkTourRecapStop,
        _ position: TimeInterval,
        remaining: TimeInterval,
        file: StaticString = #filePath,
        line: UInt = #line
    ) throws {
        XCTAssertEqual(stop.playback, .interrupted, file: file, line: line)
        XCTAssertEqual(try XCTUnwrap(stop.pausedAtTime, file: file, line: line), position, accuracy: 0.001, file: file, line: line)
        XCTAssertEqual(try XCTUnwrap(stop.remainingSeconds, file: file, line: line), remaining, accuracy: 0.001, file: file, line: line)
    }

    func testManualStopSavesExactPositionIncludingAudioSinceLastTick() throws {
        let id = try create()
        try configure(id)
        XCTAssertTrue(tours.update(id) { $0.leadIn = 5 })
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(2)
        engine.currentTime += 1.5
        autoplay.stop()

        let recap = try latest(id)
        try assertPosition(recap.stops[0], 18.5, remaining: 6.5)
        XCTAssertNil(recap.stops[1].pausedAtTime)
        XCTAssertNil(recap.stops[1].remainingSeconds)
        XCTAssertTrue(recap.markdown().contains("## Stopped positions"))
        XCTAssertTrue(recap.markdown().contains("Stopped at 0:18, 0:07 remaining"))
        XCTAssertTrue(recap.markdown(includeNotes: false).contains("Stopped at 0:18"))

        XCTAssertTrue(autoplay.resumeRemainingStops(from: recap, player: player))
        XCTAssertEqual(player.currentTime, 18.5, accuracy: 0.001)
        XCTAssertEqual(autoplay.limit, 6.5, accuracy: 0.001)
        autoplay.pause()
        autoplay.stop()
        try assertPosition(try latest(id).stops[0], 18.5, remaining: 6.5)
    }

    func testSleepTimerSavesPositionAndRemainingTime() throws {
        let id = try create([first, ending])
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(10)
        XCTAssertEqual(autoplay.currentStopID, ending.id)
        player.controller.startSleepTimer(duration: 3)
        engine.currentTime += 3
        XCTAssertTrue(player.controller.advanceSleepTimer(by: 3))
        autoplay.tick()

        let recap = try latest(id)
        XCTAssertEqual(recap.outcome, .interrupted)
        XCTAssertEqual(recap.stops[0].playback, .played)
        XCTAssertNil(recap.stops[0].pausedAtTime)
        try assertPosition(recap.stops[1], 295, remaining: 5)

        XCTAssertTrue(autoplay.resumeRemainingStops(from: recap, player: player))
        XCTAssertEqual(player.currentTime, 295, accuracy: 0.001)
        XCTAssertEqual(autoplay.limit, 5, accuracy: 0.001)
        listen(5)
        XCTAssertEqual(autoplay.phase, .completed)
        XCTAssertNil(try latest(id).stops[1].pausedAtTime)
    }

    func testInterruptionsKeepLastTourPositionAndIgnoreExternalSeeks() throws {
        let id = try create()
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(3)
        XCTAssertTrue(player.seek(to: 200))
        autoplay.tick()
        try assertPosition(try latest(id).stops[0], 23, remaining: 7)

        XCTAssertTrue(autoplay.resumeRemainingStops(from: try latest(id), player: player))
        XCTAssertEqual(player.currentTime, 23, accuracy: 0.001)
        listen(2)
        XCTAssertTrue(tours.update(id) { $0.name = "Renamed review" })
        autoplay.tick()
        XCTAssertEqual(autoplay.phase, .interrupted)
        try assertPosition(try latest(id).stops[0], 25, remaining: 5)

        XCTAssertTrue(autoplay.resumeRemainingStops(from: try latest(id), player: player))
        XCTAssertEqual(player.currentTime, 25, accuracy: 0.001)
        engine.currentTime += 1
        XCTAssertTrue(tours.play(third.id, in: id, player: player))
        try assertPosition(try latest(id).stops[0], 26, remaining: 4)
    }

    func testPersistedPositionResumesAndAdvancesToNextStopAfterRemainingTime() throws {
        let id = try create()
        try configure(id, completion: .updateReviewStatus)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(4)
        autoplay.stop()
        let original = try latest(id)

        let restored = BookmarkTourModel()
        restored.attach(store())
        let loaded = try XCTUnwrap(restored.recaps.history(for: id).first)
        XCTAssertEqual(loaded, original)
        try assertPosition(loaded.stops[0], 24, remaining: 6)

        restored.autoplay.automaticTimer = false
        XCTAssertTrue(restored.autoplay.resumeRemainingStops(from: loaded, player: player), restored.autoplay.continuationError ?? "")
        XCTAssertEqual(player.currentTime, 24, accuracy: 0.001)
        engine.currentTime += 5
        restored.autoplay.tick()
        XCTAssertEqual(restored.autoplay.currentStopID, first.id)
        XCTAssertEqual(restored.autoplay.remaining, 1, accuracy: 0.001)
        engine.currentTime += 1
        restored.autoplay.tick()
        XCTAssertEqual(restored.autoplay.currentStopID, second.id)
        XCTAssertEqual(player.currentTrack?.id, tech.id)
        XCTAssertEqual(player.currentTime, 40, accuracy: 0.001)
        XCTAssertEqual(restored.autoplay.limit, 10, accuracy: 0.001)

        engine.currentTime += 10
        restored.autoplay.tick()
        engine.currentTime += 10
        restored.autoplay.tick()
        XCTAssertEqual(restored.autoplay.phase, .completed)
        let completed = try XCTUnwrap(restored.recaps.history(for: id).first)
        XCTAssertEqual(completed.outcome, .completed)
        XCTAssertEqual(completed.resumedFromSessionID, original.id)
        XCTAssertEqual(completed.stops[0].listeningSeconds, 6, accuracy: 0.001)
        XCTAssertTrue(completed.stops.allSatisfy { $0.pausedAtTime == nil && $0.remainingSeconds == nil })
    }

    func testRestartFromBeginningPlaysFullStopAndContinuesTour() throws {
        let id = try create()
        try configure(id)
        XCTAssertTrue(tours.update(id) { $0.leadIn = 3 })
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(4)
        autoplay.stop()
        let recap = try latest(id)

        let view = NSHostingView(rootView: BookmarkTourSessionRecapView(
            player: player,
            tours: tours,
            tourID: id,
            onClose: {},
            onFollowUpCreated: {}
        ))
        view.frame = NSRect(x: 0, y: 0, width: 720, height: 640)
        view.layoutSubtreeIfNeeded()

        XCTAssertTrue(autoplay.resumeRemainingStops(
            from: recap,
            startingAt: first.id,
            restartFromBeginning: true,
            player: player
        ))
        XCTAssertEqual(player.currentTime, 17, accuracy: 0.001)
        XCTAssertEqual(autoplay.limit, 10, accuracy: 0.001)
        listen(9)
        XCTAssertEqual(autoplay.currentStopID, first.id)
        listen(1)
        XCTAssertEqual(autoplay.currentStopID, second.id)
        XCTAssertEqual(player.currentTime, 37, accuracy: 0.001)
    }

    func testLegacyRecapsLoadAndInvalidSavedPositionsAreRejected() throws {
        let id = try create()
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(4)
        autoplay.stop()
        let recap = try latest(id)

        let data = try Data(contentsOf: recapURL)
        var history = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var sessions = try XCTUnwrap(history["sessions"] as? [[String: Any]])
        var stops = try XCTUnwrap(sessions[0]["stops"] as? [[String: Any]])
        stops[0].removeValue(forKey: "pausedAtTime")
        stops[0].removeValue(forKey: "remainingSeconds")
        stops[0].removeValue(forKey: "playbackStartTime")
        sessions[0]["stops"] = stops
        history["sessions"] = sessions
        try JSONSerialization.data(withJSONObject: history).write(to: recapURL)

        tours.recaps.reload()
        XCTAssertFalse(tours.recaps.loadFailed)
        let legacy = try latest(id)
        XCTAssertNil(legacy.stops[0].pausedAtTime)
        XCTAssertNil(legacy.stops[0].remainingSeconds)
        XCTAssertFalse(legacy.markdown().contains("## Stopped positions"))
        XCTAssertTrue(autoplay.resumeRemainingStops(from: legacy, player: player))
        XCTAssertEqual(player.currentTime, 20, accuracy: 0.001)
        XCTAssertEqual(autoplay.limit, 10, accuracy: 0.001)
        autoplay.stop()

        let paths: [WritableKeyPath<BookmarkTourRecapStop, TimeInterval?>] = [
            \.pausedAtTime, \.remainingSeconds, \.playbackStartTime
        ]
        for path in paths {
            for value in [-1, Double.nan, Double.infinity, -Double.infinity] {
                var invalid = recap
                invalid.stops[0][keyPath: path] = value
                XCTAssertThrowsError(try invalid.validate())
            }
        }

        var negative = recap
        negative.stops[0].pausedAtTime = -2
        var negativeHistory = BookmarkTourRecapHistory()
        negativeHistory.sessions = [negative]
        try JSONEncoder().encode(negativeHistory).write(to: recapURL)
        tours.recaps.reload()
        XCTAssertTrue(tours.recaps.loadFailed)
    }

    func testOutOfRangePositionsAndExhaustedTimeAreCorrected() throws {
        let id = try create()
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(4)
        autoplay.stop()
        let recap = try latest(id)

        var before = recap
        before.stops[0].pausedAtTime = 5
        XCTAssertTrue(autoplay.resumeRemainingStops(from: before, player: player))
        XCTAssertEqual(player.currentTime, 20, accuracy: 0.001)
        XCTAssertEqual(autoplay.limit, 10, accuracy: 0.001)
        autoplay.stop()

        var beyond = recap
        beyond.stops[0].pausedAtTime = 900
        XCTAssertTrue(autoplay.resumeRemainingStops(from: beyond, player: player))
        XCTAssertEqual(autoplay.currentStopID, second.id)
        XCTAssertEqual(player.currentTime, 40, accuracy: 0.001)
        autoplay.stop()
        XCTAssertEqual(try latest(id).stops[0].playback, .played)

        var exhausted = recap
        exhausted.stops[0].remainingSeconds = 0
        XCTAssertTrue(autoplay.resumeRemainingStops(from: exhausted, player: player))
        XCTAssertEqual(autoplay.currentStopID, second.id)
        autoplay.stop()

        var negative = recap
        negative.stops[0].remainingSeconds = -3
        XCTAssertTrue(autoplay.resumeRemainingStops(from: negative, player: player))
        XCTAssertEqual(autoplay.currentStopID, second.id)
        autoplay.stop()

        let single = try create([third], name: "Single stop")
        try configure(single)
        XCTAssertTrue(autoplay.start(single, player: player))
        listen(2)
        autoplay.stop()
        var final = try latest(single)
        final.stops[0].pausedAtTime = 300
        XCTAssertTrue(autoplay.resumeRemainingStops(from: final, player: player))
        XCTAssertEqual(autoplay.phase, .completed)
        XCTAssertEqual(try latest(single).outcome, .completed)
        XCTAssertFalse(player.isPlaying)
    }

    func testExtendedStopKeepsExtendedRemainingTimeAcrossRepeatedStops() throws {
        let id = try create([first, second])
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(8)
        XCTAssertTrue(autoplay.extend(by: 10))
        autoplay.stop()
        try assertPosition(try latest(id).stops[0], 28, remaining: 12)

        XCTAssertTrue(autoplay.resumeRemainingStops(from: try latest(id), player: player))
        listen(7)
        autoplay.stop()
        try assertPosition(try latest(id).stops[0], 35, remaining: 5)

        XCTAssertTrue(autoplay.resumeRemainingStops(from: try latest(id), player: player))
        XCTAssertEqual(player.currentTime, 35, accuracy: 0.001)
        listen(5)
        XCTAssertEqual(autoplay.currentStopID, second.id)
        XCTAssertEqual(player.currentTime, 40, accuracy: 0.001)
    }
}
