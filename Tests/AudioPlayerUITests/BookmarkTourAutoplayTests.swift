import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class BookmarkTourAutoplayTests: XCTestCase {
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
        let durations = try tour(id).items.contains(where: { $0.id == second.id }) ? [second.id: 15] : [:]
        XCTAssertTrue(
            autoplay.save(settings, durations: durations, for: try tour(id)),
            tours.errorText ?? ""
        )
    }

    private func listen(_ seconds: TimeInterval) {
        engine.currentTime += seconds
        autoplay.tick()
    }

    func testPerStopDurationsPersistAndLoadOlderTours() throws {
        let id = try create()
        let legacy = try JSONEncoder().encode(tours.saved)
        let legacyText = String(decoding: legacy, as: UTF8.self)
        XCTAssertFalse(legacyText.contains("\"autoplay\""))
        XCTAssertFalse(legacyText.contains("\"autoplaySeconds\""))
        try legacy.write(to: store().fileURL)
        tours.reload()
        XCTAssertFalse(tours.loadFailed)
        XCTAssertEqual(try tour(id).autoplaySeconds(for: first.id), 30)

        try configure(id, completion: .updateReviewStatus)
        let reloaded = BookmarkTourModel()
        reloaded.attach(store())
        let saved = try XCTUnwrap(reloaded.saved.tour(id))
        XCTAssertEqual(saved.autoplaySeconds(for: first.id), 10)
        XCTAssertEqual(saved.autoplaySeconds(for: second.id), 15)
        XCTAssertEqual(saved.autoplaySeconds(for: third.id), 10)
        XCTAssertEqual(saved.autoplaySettings.completion, .updateReviewStatus)

        let before = tours.saved
        var invalid = saved.autoplaySettings
        invalid.defaultSeconds = 0
        XCTAssertFalse(autoplay.save(invalid, durations: [:], for: try tour(id)))
        XCTAssertFalse(autoplay.save(saved.autoplaySettings, durations: [first.id: 601], for: try tour(id)))
        XCTAssertFalse(autoplay.save(saved.autoplaySettings, durations: [UUID(): 20], for: try tour(id)))
        XCTAssertEqual(tours.saved, before)

        let stale = try tour(id)
        XCTAssertTrue(tours.update(id) { try $0.move(second.id, by: -1) })
        XCTAssertFalse(autoplay.save(saved.autoplaySettings, durations: [:], for: stale))
        XCTAssertEqual(try tour(id).autoplaySeconds(for: second.id), 15)

        XCTAssertTrue(autoplay.save(saved.autoplaySettings, durations: [:], for: try tour(id)))
        XCTAssertEqual(try tour(id).autoplaySeconds(for: second.id), 10)
        XCTAssertNil(try tour(id).items.first(where: { $0.id == second.id })?.autoplaySeconds)

        let view = NSHostingView(rootView: BookmarkTourAutoplayView(
            player: player, tours: tours, tour: try tour(id)
        ))
        view.frame = NSRect(x: 0, y: 0, width: 720, height: 560)
        view.layoutSubtreeIfNeeded()
    }

    func testAutoplayAdvancesAcrossEpisodesAndMarksCompletedStops() throws {
        let id = try create()
        try configure(id, completion: .updateReviewStatus)
        XCTAssertTrue(tours.update(id) {
            $0.leadIn = 5
            try $0.setListenAgain(true, for: first.id)
        })

        XCTAssertTrue(autoplay.start(id, player: player), autoplay.message ?? "")
        XCTAssertEqual(player.currentTrack?.id, daily.id)
        XCTAssertEqual(player.currentTime, 15, accuracy: 0.001)

        listen(9)
        XCTAssertEqual(autoplay.currentStopID, first.id)
        XCTAssertEqual(autoplay.remaining, 1, accuracy: 0.001)

        listen(1)
        XCTAssertEqual(autoplay.currentStopID, second.id)
        XCTAssertEqual(player.currentTrack?.id, tech.id)
        XCTAssertEqual(player.currentTime, 35, accuracy: 0.001)
        XCTAssertEqual(try tour(id).items[0].status, .reviewed)
        XCTAssertNil(try tour(id).items[0].listenAgain)

        listen(14)
        XCTAssertEqual(autoplay.currentStopID, second.id)
        listen(1)
        XCTAssertEqual(autoplay.currentStopID, third.id)
        XCTAssertEqual(player.currentTime, 95, accuracy: 0.001)

        listen(10.2)
        XCTAssertEqual(autoplay.phase, .completed)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(player.currentTime, 105, accuracy: 0.001)
        XCTAssertEqual(try tour(id).items.map { $0.status }, [.reviewed, .reviewed, .reviewed])

        let reloaded = BookmarkTourModel()
        reloaded.attach(store())
        XCTAssertEqual(reloaded.saved, tours.saved)
    }

    func testPauseResumeExtendAndSkip() throws {
        let id = try create()
        try configure(id, completion: .updateReviewStatus)
        XCTAssertTrue(autoplay.start(id, player: player))

        listen(4)
        autoplay.pause()
        XCTAssertEqual(autoplay.phase, .paused)
        XCTAssertFalse(player.isPlaying)
        autoplay.tick()
        XCTAssertEqual(autoplay.elapsed, 4, accuracy: 0.001)

        XCTAssertTrue(autoplay.extend(by: 10))
        XCTAssertEqual(autoplay.phase, .paused)
        XCTAssertEqual(autoplay.remaining, 16, accuracy: 0.001)

        player.controller.setResumeRewind(seconds: 5)
        autoplay.resume()
        XCTAssertEqual(autoplay.phase, .playing)
        XCTAssertTrue(player.isPlaying)
        XCTAssertEqual(player.currentTime, 24, accuracy: 0.001)

        listen(15)
        XCTAssertEqual(autoplay.currentStopID, first.id)
        listen(1)
        XCTAssertEqual(autoplay.currentStopID, second.id)
        XCTAssertEqual(autoplay.limit, 15, accuracy: 0.001)
        XCTAssertEqual(try tour(id).autoplaySeconds(for: first.id), 10)

        autoplay.skip()
        XCTAssertEqual(autoplay.currentStopID, third.id)
        XCTAssertEqual(try tour(id).items.map { $0.status }, [.reviewed, .skipped, .pending])

        autoplay.pause()
        autoplay.skip()
        XCTAssertEqual(autoplay.phase, .completed)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(try tour(id).items.map { $0.status }, [.reviewed, .skipped, .skipped])
    }

    func testKeepingReviewStatusAndPlayingOnlyUnreviewedStops() throws {
        let id = try create()
        try configure(id)
        XCTAssertTrue(tours.update(id) {
            try $0.setStatus(.reviewed, for: first.id)
            $0.currentBookmarkID = first.id
        })
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(10)
        autoplay.skip()
        XCTAssertEqual(autoplay.currentStopID, third.id)
        autoplay.stop()
        XCTAssertEqual(autoplay.phase, .idle)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(try tour(id).items.map { $0.status }, [.reviewed, .pending, .pending])

        try configure(id, onlyUnreviewed: true)
        XCTAssertTrue(autoplay.start(id, fromBeginning: true, player: player))
        XCTAssertEqual(autoplay.stopIDs, [second.id, third.id])
        XCTAssertEqual(player.currentTrack?.id, tech.id)

        XCTAssertTrue(tours.play(first.id, in: id, player: player))
        XCTAssertEqual(autoplay.phase, .idle)
        XCTAssertTrue(player.isPlaying)
        listen(30)
        XCTAssertEqual(player.currentTrack?.id, daily.id)
        XCTAssertEqual(player.currentTime, 50, accuracy: 0.001)
    }

    func testUnavailableStopsAndPlaybackErrorsInterruptAutoplay() throws {
        let unavailable = try create([first, orphan], name: "Unavailable")
        XCTAssertFalse(autoplay.start(unavailable, player: player))
        XCTAssertEqual(autoplay.phase, .interrupted)
        XCTAssertFalse(player.isPlaying)

        let id = try create()
        try configure(id, completion: .updateReviewStatus)
        engine.missingURLs.insert(tech.url)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(10)
        XCTAssertEqual(autoplay.phase, .interrupted)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(try tour(id).items.map { $0.status }, [.reviewed, .pending, .pending])

        engine.missingURLs.removeAll()
        XCTAssertTrue(autoplay.start(id, fromBeginning: true, player: player))
        XCTAssertTrue(player.removeBookmark(id: third.id))
        autoplay.tick()
        XCTAssertEqual(autoplay.phase, .interrupted)
        XCTAssertFalse(player.isPlaying)
        XCTAssertTrue(autoplay.message?.contains("Third") == true)

        XCTAssertTrue(tours.update(id) { try $0.remove([third.id]) })
        XCTAssertTrue(autoplay.start(id, fromBeginning: true, player: player))
        XCTAssertTrue(player.seek(to: 200))
        autoplay.tick()
        XCTAssertEqual(autoplay.phase, .interrupted)
        XCTAssertFalse(player.isPlaying)

        XCTAssertTrue(autoplay.start(id, fromBeginning: true, player: player))
        XCTAssertTrue(player.controller.stop())
        autoplay.tick()
        XCTAssertEqual(autoplay.phase, .interrupted)
        XCTAssertFalse(player.isPlaying)
    }

    func testTourChangesStopAutoplayImmediately() throws {
        let id = try create()
        try configure(id, completion: .updateReviewStatus)
        XCTAssertTrue(autoplay.start(id, player: player))

        XCTAssertTrue(tours.update(id) { $0.filter = .pending })
        XCTAssertEqual(autoplay.phase, .playing)

        XCTAssertTrue(tours.update(id) { try $0.move(third.id, by: -1) })
        XCTAssertEqual(autoplay.phase, .interrupted)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(try tour(id).items.map { $0.status }, [.pending, .pending, .pending])

        XCTAssertTrue(autoplay.start(id, fromBeginning: true, player: player))
        autoplay.pause()
        let other = try create([first], name: "Another tour")
        XCTAssertEqual(autoplay.phase, .interrupted)
        XCTAssertFalse(player.isPlaying)

        XCTAssertTrue(tours.selectRelatedTour(id))
        XCTAssertTrue(autoplay.start(id, fromBeginning: true, player: player))
        XCTAssertTrue(tours.change(nil) { try $0.delete(id) })
        XCTAssertEqual(autoplay.phase, .interrupted)
        XCTAssertFalse(player.isPlaying)

        XCTAssertEqual(tours.saved.selected?.id, other)
        XCTAssertTrue(autoplay.start(other, player: player))
        try Data("broken".utf8).write(to: store().fileURL)
        tours.reload()
        XCTAssertTrue(tours.loadFailed)
        XCTAssertEqual(autoplay.phase, .interrupted)
        XCTAssertFalse(player.isPlaying)
    }

    func testEpisodeEndAdvancesAndExtensionStopsAtEpisodeEnd() throws {
        let id = try create([ending, second])
        try configure(id, completion: .updateReviewStatus)
        XCTAssertTrue(autoplay.start(id, player: player))
        XCTAssertEqual(autoplay.remaining, 8, accuracy: 0.001)
        XCTAssertFalse(autoplay.canExtend)
        XCTAssertFalse(autoplay.extend())

        engine.currentTime = 300
        player.controller.trackDidFinish()
        autoplay.tick()
        XCTAssertEqual(autoplay.currentStopID, second.id)
        XCTAssertEqual(player.currentTrack?.id, tech.id)
        XCTAssertTrue(player.isPlaying)

        XCTAssertTrue(player.controller.pause())
        autoplay.tick()
        XCTAssertEqual(autoplay.phase, .paused)
        autoplay.resume()
        XCTAssertEqual(autoplay.phase, .playing)

        listen(15)
        XCTAssertEqual(autoplay.phase, .completed)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(try tour(id).items.map { $0.status }, [.reviewed, .reviewed])
    }

    func testSaveFailureStopsAutoplayWithoutLosingProgress() throws {
        let id = try create()
        try configure(id, completion: .updateReviewStatus)
        XCTAssertTrue(autoplay.start(id, player: player))
        let before = tours.saved
        let url = store().fileURL
        let data = try Data(contentsOf: url)
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)

        listen(10)
        XCTAssertEqual(autoplay.phase, .interrupted)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(tours.saved, before)
        XCTAssertEqual(player.currentTrack?.id, daily.id)

        XCTAssertFalse(autoplay.save(
            BookmarkTourAutoplaySettings(), durations: [:], for: try tour(id)
        ))
        XCTAssertEqual(tours.saved, before)

        try FileManager.default.removeItem(at: url)
        try data.write(to: url)
        tours.reload()
        XCTAssertTrue(autoplay.start(id, player: player))
    }

    func testSleepTimerAtStopBoundaryDoesNotStartNextStop() throws {
        let id = try create()
        try configure(id, completion: .updateReviewStatus)
        XCTAssertTrue(autoplay.start(id, player: player))
        let before = try tour(id)

        player.controller.startSleepTimer(duration: 10)
        engine.currentTime += 10
        XCTAssertTrue(player.controller.tick(elapsed: 10))
        XCTAssertFalse(player.isPlaying)

        autoplay.tick()
        XCTAssertEqual(autoplay.phase, .interrupted)
        XCTAssertEqual(autoplay.message, "The sleep timer stopped playback. Autoplay stopped")
        XCTAssertEqual(autoplay.currentStopID, first.id)
        XCTAssertEqual(player.currentTrack?.id, daily.id)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(try tour(id), before)

        XCTAssertTrue(autoplay.start(id, player: player))
        listen(10)
        XCTAssertEqual(autoplay.currentStopID, second.id)
        XCTAssertTrue(player.isPlaying)
    }

    func testSleepTimerNearEpisodeEndDoesNotAdvanceTour() throws {
        let id = try create([ending, second])
        try configure(id, completion: .updateReviewStatus)
        XCTAssertTrue(autoplay.start(id, player: player))

        player.controller.startSleepTimer(duration: 8)
        engine.currentTime = 299.97
        XCTAssertTrue(player.controller.advanceSleepTimer(by: 8))
        autoplay.tick()

        XCTAssertEqual(autoplay.phase, .interrupted)
        XCTAssertEqual(autoplay.currentStopID, ending.id)
        XCTAssertEqual(player.currentTrack?.id, daily.id)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(try tour(id).items.map { $0.status }, [.pending, .pending])
    }

    func testSleepTimerDuringPausedTourPreventsResume() throws {
        let id = try create()
        try configure(id, completion: .updateReviewStatus)
        XCTAssertTrue(autoplay.start(id, player: player))
        player.controller.startSleepTimer(duration: 10)
        listen(4)
        autoplay.pause()
        XCTAssertEqual(autoplay.phase, .paused)

        XCTAssertTrue(player.controller.advanceSleepTimer(by: 10))
        autoplay.resume()

        XCTAssertEqual(autoplay.phase, .interrupted)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(try tour(id).currentBookmarkID, first.id)
    }

    func testChapterSleepTimerAndCancelledSleepTimerDuringTour() throws {
        let id = try create()
        try configure(id, completion: .updateReviewStatus)
        XCTAssertTrue(autoplay.start(id, player: player))

        player.controller.startSleepTimer(duration: 5)
        player.controller.cancelSleepTimer()
        XCTAssertFalse(player.controller.advanceSleepTimer(by: 5))
        listen(4)
        XCTAssertEqual(autoplay.phase, .playing)

        player.controller.startSleepTimerAtEndOfChapter()
        XCTAssertTrue(player.controller.expireSleepTimerAtChapterEnd())
        autoplay.skip()

        XCTAssertEqual(autoplay.phase, .interrupted)
        XCTAssertEqual(autoplay.currentStopID, first.id)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(try tour(id).items.map { $0.status }, [.pending, .pending, .pending])
    }
}
