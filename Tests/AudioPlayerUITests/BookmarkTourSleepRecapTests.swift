import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class BookmarkTourSleepRecapTests: XCTestCase {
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


    func testEndOfEpisodeSleepKeepsFinishedStopPlayedAndResumesNextStop() throws {
        let id = try create([ending, second, third])
        try configure(id, completion: .updateReviewStatus)
        XCTAssertTrue(autoplay.start(id, player: player))
        player.controller.startSleepTimerAtEndOfTrack()
        listen(3)
        engine.currentTime = 300
        player.controller.trackDidFinish()
        autoplay.tick()

        XCTAssertEqual(autoplay.phase, .interrupted)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(player.currentTrack?.id, daily.id)

        tours.recaps.reload()
        let recap = try latest(id)
        XCTAssertEqual(recap.outcome, .interrupted)
        XCTAssertEqual(recap.reason, "The sleep timer stopped playback. Autoplay stopped")
        XCTAssertEqual(recap.stops.map { $0.playback }, [.played, .notPlayed, .notPlayed])
        XCTAssertEqual(recap.stops[0].listeningSeconds, 8, accuracy: 0.001)
        XCTAssertEqual(recap.remainingStops(in: try tour(id)).stopIDs, [second.id, third.id])

        XCTAssertTrue(autoplay.resumeRemainingStops(from: recap, player: player))
        XCTAssertEqual(autoplay.currentStopID, second.id)
        XCTAssertEqual(player.currentTrack?.id, tech.id)
        listen(10)
        listen(10)
        let continued = try latest(id)
        XCTAssertEqual(continued.outcome, .completed)
        XCTAssertEqual(continued.resumedFromSessionID, recap.id)
    }

    func testSleepTimerPreventingEpisodeChangeKeepsFinishedStopPlayed() throws {
        let id = try create([first, second, third])
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        player.controller.startSleepTimerAtEndOfTrack()
        listen(10)

        XCTAssertEqual(autoplay.phase, .interrupted)
        XCTAssertFalse(player.isPlaying)
        let recap = try latest(id)
        XCTAssertEqual(recap.outcome, .interrupted)
        XCTAssertEqual(recap.stops.map { $0.playback }, [.played, .notPlayed, .notPlayed])
        XCTAssertEqual(recap.stops[0].listeningSeconds, 10, accuracy: 0.001)
        XCTAssertEqual(recap.remainingStops(in: try tour(id)).stopIDs, [second.id, third.id])

        player.controller.cancelSleepTimer()
        XCTAssertTrue(autoplay.resumeRemainingStops(from: recap, player: player))
        XCTAssertEqual(autoplay.currentStopID, second.id)
    }

    func testCountdownAndChapterSleepAtStopLimitDoNotReplayFinishedStop() throws {
        let id = try create([first, third, second])
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(4)
        player.controller.startSleepTimer(duration: 6)
        engine.currentTime += 6
        XCTAssertTrue(player.controller.advanceSleepTimer(by: 6))
        autoplay.tick()

        let countdown = try latest(id)
        XCTAssertEqual(countdown.outcome, .interrupted)
        XCTAssertEqual(countdown.stops[0].playback, .played)
        XCTAssertEqual(countdown.remainingStops(in: try tour(id)).stopIDs, [third.id, second.id])

        XCTAssertTrue(autoplay.resumeRemainingStops(from: countdown, player: player))
        XCTAssertEqual(autoplay.currentStopID, third.id)
        player.controller.startSleepTimerAtEndOfChapter()
        engine.currentTime += 10
        XCTAssertTrue(player.controller.expireSleepTimerAtChapterEnd())
        autoplay.tick()

        let chapter = try latest(id)
        XCTAssertEqual(chapter.resumedFromSessionID, countdown.id)
        XCTAssertEqual(chapter.stops.first { $0.id == third.id }?.playback, .played)
        XCTAssertEqual(chapter.remainingStops(in: try tour(id)).stopIDs, [second.id])
        XCTAssertFalse(player.isPlaying)
    }

    func testSleepAtEndOfFinalStopSavesCompletedRecap() throws {
        let id = try create([ending])
        try configure(id)

        for actualFinish in [true, false] {
            XCTAssertTrue(autoplay.start(id, fromBeginning: true, player: player))
            player.controller.startSleepTimerAtEndOfTrack()
            if actualFinish {
                engine.currentTime = 300
                player.controller.trackDidFinish()
            } else {
                engine.currentTime = 299.97
            }
            autoplay.tick()

            let recap = try latest(id)
            XCTAssertEqual(recap.outcome, .completed)
            XCTAssertEqual(recap.stops.map { $0.playback }, [.played])
            XCTAssertFalse(recap.remainingStops(in: try tour(id)).canResume)
            XCTAssertFalse(autoplay.resumeRemainingStops(from: recap, player: player))
            XCTAssertFalse(player.isPlaying)
            player.controller.cancelSleepTimer()
        }
        XCTAssertEqual(tours.recaps.history(for: id).count, 2)
    }

    func testSleepBeforeStopEndsKeepsPartialStopForResume() throws {
        let id = try create([first, second])
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        player.controller.startSleepTimer(duration: 5)
        engine.currentTime += 5
        XCTAssertTrue(player.controller.advanceSleepTimer(by: 5))
        autoplay.tick()

        let partial = try latest(id)
        XCTAssertEqual(partial.outcome, .interrupted)
        XCTAssertEqual(partial.stops.map { $0.playback }, [.interrupted, .notPlayed])
        XCTAssertEqual(partial.stops[0].listeningSeconds, 5, accuracy: 0.001)
        XCTAssertEqual(partial.remainingStops(in: try tour(id)).stopIDs, [first.id, second.id])

        XCTAssertTrue(autoplay.resumeRemainingStops(from: partial, player: player))
        player.controller.startSleepTimer(duration: 5)
        XCTAssertTrue(player.seek(to: 299.97))
        XCTAssertTrue(player.controller.advanceSleepTimer(by: 5))
        autoplay.tick()

        let sought = try latest(id)
        XCTAssertEqual(sought.stops[0].playback, .interrupted)
        XCTAssertEqual(sought.remainingStops(in: try tour(id)).stopIDs, [first.id, second.id])
    }

    func testSkipBlockedBySleepTimerIsRecordedAsSkipped() throws {
        let id = try create([first, second, third])
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        player.controller.startSleepTimerAtEndOfTrack()
        listen(2)
        autoplay.skip()

        XCTAssertEqual(autoplay.phase, .interrupted)
        XCTAssertFalse(player.isPlaying)
        let recap = try latest(id)
        XCTAssertEqual(recap.stops.map { $0.playback }, [.skipped, .notPlayed, .notPlayed])
        XCTAssertEqual(recap.remainingStops(in: try tour(id)).stopIDs, [second.id, third.id])
    }
}
