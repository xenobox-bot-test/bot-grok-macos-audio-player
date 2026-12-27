import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class BookmarkTourResumeRemainingTests: XCTestCase {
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

    func testStoppedSessionListsInterruptedAndUnplayedStopsInOrder() throws {
        let id = try create([first, second, third, ending])
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(10)
        autoplay.skip()
        listen(3)
        autoplay.stop()

        let recap = try latest(id)
        let plan = recap.remainingStops(in: try tour(id))
        XCTAssertEqual(recap.outcome, .stopped)
        XCTAssertEqual(plan.stopIDs, [third.id, ending.id])
        XCTAssertEqual(plan.stops.map { $0.playback }, [.interrupted, .notPlayed])
        XCTAssertTrue(plan.missingStops.isEmpty)
        XCTAssertTrue(plan.canResume)
        XCTAssertNil(plan.unavailableReason)
    }

    func testInterruptedAndSleepTimerSessionsCalculateRemainingStops() throws {
        let id = try create()
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        autoplay.skip()
        listen(2)
        XCTAssertTrue(player.seek(to: 200))
        autoplay.tick()

        let interrupted = try latest(id)
        XCTAssertEqual(interrupted.outcome, .interrupted)
        XCTAssertEqual(interrupted.remainingStops(in: try tour(id)).stopIDs, [second.id, third.id])

        XCTAssertTrue(autoplay.resumeRemainingStops(from: interrupted, player: player))
        player.controller.startSleepTimer(duration: 5)
        engine.currentTime += 3
        XCTAssertTrue(player.controller.advanceSleepTimer(by: 5))
        autoplay.tick()

        let slept = try latest(id)
        XCTAssertEqual(slept.outcome, .interrupted)
        XCTAssertEqual(slept.reason, "The sleep timer stopped playback. Autoplay stopped")
        XCTAssertEqual(slept.resumedFromSessionID, interrupted.id)
        XCTAssertEqual(slept.stops.filter { $0.planned }.map { $0.id }, [second.id, third.id])
        XCTAssertEqual(slept.remainingStops(in: try tour(id)).stopIDs, [second.id, third.id])
        XCTAssertFalse(player.isPlaying)
    }

    func testCompletedSessionHasNoRemainingStopsAndCannotResume() throws {
        let id = try create([first, second])
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(10)
        listen(10)

        let recap = try latest(id)
        XCTAssertEqual(recap.outcome, .completed)
        let plan = recap.remainingStops(in: try tour(id))
        XCTAssertTrue(plan.stops.isEmpty)
        XCTAssertFalse(plan.canResume)
        XCTAssertNotNil(plan.unavailableReason)

        XCTAssertFalse(autoplay.resumeRemainingStops(from: recap, player: player))
        XCTAssertFalse(autoplay.isActive)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(autoplay.continuationError, plan.unavailableReason)
        XCTAssertEqual(tours.recaps.history(for: id), [recap])
    }

    func testRemovedStopsAreFilteredAndRemovingAllRemainingStopsPreventsResume() throws {
        let id = try create([first, second, third, ending])
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(10)
        listen(2)
        autoplay.stop()
        let recap = try latest(id)

        XCTAssertTrue(tours.update(id) { try $0.remove([first.id, second.id]) })
        let partial = recap.remainingStops(in: try tour(id))
        XCTAssertEqual(partial.stopIDs, [third.id, ending.id])
        XCTAssertEqual(partial.missingStops.map { $0.id }, [second.id])
        XCTAssertEqual(partial.missingDescription, "1 remaining stop was removed from this tour and will not be played.")
        XCTAssertTrue(partial.canResume)

        XCTAssertFalse(autoplay.startRemaining(id, stopIDs: [second.id, third.id], player: player))
        XCTAssertFalse(autoplay.isActive)

        XCTAssertTrue(tours.update(id) { try $0.remove([third.id, ending.id]) })
        let empty = recap.remainingStops(in: try tour(id))
        XCTAssertTrue(empty.stops.isEmpty)
        XCTAssertEqual(empty.missingStops.count, 3)
        XCTAssertFalse(empty.canResume)
        XCTAssertFalse(autoplay.resumeRemainingStops(from: recap, player: player))
        XCTAssertEqual(
            autoplay.continuationError,
            "All remaining stops were removed from this tour. There is nothing to resume."
        )
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(tours.recaps.history(for: id), [recap])

        XCTAssertTrue(tours.change(nil) { try $0.delete(id) })
        XCTAssertFalse(autoplay.resumeRemainingStops(from: recap, player: player))
        XCTAssertFalse(recap.remainingStops(in: nil).canResume)
    }

    func testResumePlaysOnlyRemainingStopsAndSavesNewCompletedRecap() throws {
        let id = try create([first, second, third, ending])
        try configure(id, completion: .updateReviewStatus)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(10)
        listen(4)
        autoplay.stop()
        let original = try latest(id)
        XCTAssertTrue(tours.update(id) { try $0.remove([third.id]) })

        let other = try create([first], name: "Other tour")
        XCTAssertEqual(tours.saved.selected?.id, other)

        XCTAssertTrue(autoplay.resumeRemainingStops(from: original, player: player), autoplay.continuationError ?? "")
        XCTAssertEqual(tours.saved.selected?.id, id)
        XCTAssertEqual(autoplay.phase, .playing)
        XCTAssertEqual(autoplay.stopIDs, [second.id, ending.id])
        XCTAssertEqual(autoplay.currentStopID, second.id)
        XCTAssertEqual(autoplay.resumedFromSessionID, original.id)
        XCTAssertEqual(player.currentTrack?.id, tech.id)
        XCTAssertEqual(player.currentTime, 40, accuracy: 0.001)

        listen(10)
        XCTAssertEqual(autoplay.currentStopID, ending.id)
        listen(5)
        autoplay.skip()

        XCTAssertEqual(autoplay.phase, .completed)
        let history = tours.recaps.history(for: id)
        XCTAssertEqual(history.count, 2)
        let resumed = try XCTUnwrap(history.first)
        XCTAssertNotEqual(resumed.id, original.id)
        XCTAssertEqual(resumed.outcome, .completed)
        XCTAssertEqual(resumed.resumedFromSessionID, original.id)
        XCTAssertEqual(resumed.stops.filter { $0.planned }.map { $0.id }, [second.id, ending.id])
        XCTAssertEqual(resumed.stops.first { $0.id == second.id }?.playback, .played)
        XCTAssertEqual(resumed.stops.first { $0.id == ending.id }?.playback, .skipped)
        XCTAssertEqual(resumed.stops.first { $0.id == first.id }?.playback, .notPlayed)
        XCTAssertEqual(resumed.totalListeningSeconds, 15, accuracy: 0.001)
        XCTAssertTrue(resumed.markdown().contains("Continued from an earlier session"))
        XCTAssertEqual(history.last, original)

        let restored = BookmarkTourModel()
        restored.attach(store())
        XCTAssertEqual(restored.recaps.history(for: id), history)

        XCTAssertTrue(autoplay.start(id, fromBeginning: true, player: player))
        XCTAssertNil(autoplay.resumedFromSessionID)
        XCTAssertEqual(autoplay.stopIDs, [first.id, second.id, ending.id])
        autoplay.stop()
        XCTAssertNil(try latest(id).resumedFromSessionID)
    }

    func testStoppingDuringBreakResumesAtNextStopAndKeepsBreaks() throws {
        let id = try create()
        var settings = BookmarkTourAutoplaySettings()
        settings.defaultSeconds = 10
        settings.breakDuration = 5
        XCTAssertTrue(autoplay.save(settings, durations: [second.id: 15], for: try tour(id)))
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(10)
        XCTAssertTrue(autoplay.isOnBreak)
        autoplay.breakNote = "First stop note"
        autoplay.stop()

        let original = try latest(id)
        XCTAssertEqual(original.remainingStops(in: try tour(id)).stopIDs, [second.id, third.id])
        XCTAssertTrue(autoplay.resumeRemainingStops(from: original, player: player))
        XCTAssertEqual(autoplay.currentStopID, second.id)
        XCTAssertEqual(autoplay.limit, 15)

        listen(15)
        XCTAssertEqual(autoplay.phase, .resting)
        autoplay.breakNote = "Second stop note"
        clock += 5
        autoplay.tick()
        XCTAssertEqual(autoplay.currentStopID, third.id)
        listen(2)
        autoplay.stop()

        let continued = try latest(id)
        XCTAssertEqual(continued.outcome, .stopped)
        XCTAssertEqual(continued.resumedFromSessionID, original.id)
        XCTAssertEqual(continued.noteChanges.map { $0.id }, [second.id])
        XCTAssertEqual(continued.noteChanges.first?.note, "Second stop note")
        XCTAssertEqual(continued.remainingStops(in: try tour(id)).stopIDs, [third.id])

        XCTAssertTrue(autoplay.resumeRemainingStops(from: continued, player: player))
        XCTAssertEqual(autoplay.stopIDs, [third.id])
        listen(10)
        XCTAssertEqual(autoplay.phase, .completed)
        XCTAssertEqual(try latest(id).resumedFromSessionID, continued.id)
    }

    func testResumeKeepsOriginalPlanAndCanStartAtLaterRemainingStop() throws {
        let id = try create([first, second, third, ending])
        try configure(id, onlyUnreviewed: true)
        XCTAssertTrue(tours.update(id) {
            $0.currentBookmarkID = second.id
            $0.items[2].status = .reviewed
        })
        XCTAssertTrue(autoplay.start(id, player: player))
        XCTAssertEqual(autoplay.stopIDs, [second.id, ending.id])
        autoplay.stop()
        let recap = try latest(id)
        XCTAssertEqual(recap.remainingStops(in: try tour(id)).stopIDs, [second.id, ending.id])

        XCTAssertFalse(autoplay.resumeRemainingStops(from: recap, startingAt: first.id, player: player))
        XCTAssertTrue(autoplay.resumeRemainingStops(from: recap, startingAt: ending.id, player: player))
        XCTAssertEqual(autoplay.stopIDs, [ending.id])

        XCTAssertFalse(autoplay.resumeRemainingStops(from: recap, player: player))
        XCTAssertTrue(autoplay.isActive)
        XCTAssertEqual(autoplay.currentStopID, ending.id)
        autoplay.stop()
    }

    func testResumePreservesActiveSleepTimerAndProtectsUnsavedBreakNotes() throws {
        let id = try create()
        var settings = BookmarkTourAutoplaySettings()
        settings.defaultSeconds = 10
        settings.breakDuration = 5
        XCTAssertTrue(autoplay.save(settings, durations: [:], for: try tour(id)))
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(10)
        autoplay.breakNote = String(repeating: "a", count: 1001)
        autoplay.stop()
        let recap = try latest(id)

        XCTAssertTrue(autoplay.hasRetainedBreakReview)
        XCTAssertFalse(autoplay.resumeRemainingStops(from: recap, player: player))
        XCTAssertTrue(autoplay.hasRetainedBreakReview)
        autoplay.discardRetainedBreakReview()

        player.controller.startSleepTimer(duration: 30)
        XCTAssertTrue(autoplay.resumeRemainingStops(from: recap, player: player))
        XCTAssertTrue(player.controller.sleepTimer.isActive)
        listen(2)
        XCTAssertTrue(player.controller.advanceSleepTimer(by: 30))
        autoplay.tick()
        XCTAssertEqual(autoplay.phase, .interrupted)
        XCTAssertEqual(try latest(id).resumedFromSessionID, recap.id)
        XCTAssertEqual(try latest(id).remainingStops(in: try tour(id)).stopIDs, [second.id, third.id])
    }

    func testOlderRecapsDecodeAndResumeControlsRender() throws {
        let id = try create()
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(1)
        autoplay.stop()
        let recap = try latest(id)

        let data = try JSONEncoder().encode(recap)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "resumedFromSessionID")
        let legacy = try JSONDecoder().decode(
            BookmarkTourSessionRecap.self,
            from: JSONSerialization.data(withJSONObject: object)
        )
        XCTAssertEqual(legacy, recap)
        XCTAssertNil(legacy.resumedFromSessionID)

        let view = NSHostingView(rootView: BookmarkTourResumeRemainingView(
            player: player,
            tours: tours,
            recap: legacy,
            showsStops: true,
            onResumed: {}
        ))
        view.frame = NSRect(x: 0, y: 0, width: 680, height: 300)
        view.layoutSubtreeIfNeeded()
        XCTAssertTrue(autoplay.resumeRemainingStops(from: legacy, player: player))
    }
}
