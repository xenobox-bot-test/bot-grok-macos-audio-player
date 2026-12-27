import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class BookmarkTourBreakTests: XCTestCase {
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

    private func listen(_ seconds: TimeInterval) {
        engine.currentTime += seconds
        autoplay.tick()
    }

    private func configureBreaks(
        _ id: UUID,
        seconds: Int = 5,
        completion: BookmarkTourAutoplayCompletion = .updateReviewStatus
    ) throws {
        var settings = try tour(id).autoplaySettings
        settings.defaultSeconds = 10
        settings.completion = completion
        settings.breakDuration = seconds
        XCTAssertTrue(autoplay.save(settings, durations: [:], for: try tour(id)), tours.errorText ?? "")
    }

    private func wait(_ seconds: TimeInterval) {
        clock += seconds
        autoplay.tick()
    }

    func testBreakDurationPersistsAndOlderSettingsDefaultToNoBreak() throws {
        let id = try create()
        var legacySettings = BookmarkTourAutoplaySettings()
        legacySettings.defaultSeconds = 10
        XCTAssertTrue(tours.update(id) { $0.autoplay = legacySettings })
        let legacy = try Data(contentsOf: store().fileURL)
        XCTAssertFalse(String(decoding: legacy, as: UTF8.self).contains("\"breakSeconds\""))
        tours.reload()
        XCTAssertEqual(try tour(id).autoplaySettings.breakDuration, 0)

        try configureBreaks(id, seconds: 15)
        let reloaded = BookmarkTourModel()
        reloaded.attach(store())
        XCTAssertEqual(reloaded.saved.tour(id)?.autoplaySettings.breakDuration, 15)

        let before = tours.saved
        for invalid in [-1, 301] {
            var settings = try tour(id).autoplaySettings
            settings.breakSeconds = invalid
            XCTAssertFalse(autoplay.save(settings, durations: [:], for: try tour(id)))
        }
        XCTAssertEqual(tours.saved, before)

        XCTAssertTrue(autoplay.start(id, player: player))
        var changed = try tour(id).autoplaySettings
        changed.breakDuration = 0
        XCTAssertFalse(autoplay.save(changed, durations: [:], for: try tour(id)))
        autoplay.stop()

        try configureBreaks(id, seconds: 0)
        XCTAssertTrue(autoplay.start(id, fromBeginning: true, player: player))
        listen(10)
        XCTAssertEqual(autoplay.phase, .playing)
        XCTAssertEqual(autoplay.currentStopID, second.id)
    }

    func testBreakPausesAudioAndCountsDownBetweenStopsOnly() throws {
        let id = try create([first, second])
        try configureBreaks(id)
        XCTAssertTrue(autoplay.start(id, player: player))

        listen(10.2)
        XCTAssertEqual(autoplay.phase, .resting)
        XCTAssertTrue(autoplay.isActive)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(player.currentTrack?.id, daily.id)
        XCTAssertEqual(player.currentTime, 30, accuracy: 0.001)
        XCTAssertEqual(autoplay.currentStopID, first.id)
        XCTAssertEqual(autoplay.nextStopID, second.id)
        XCTAssertEqual(autoplay.remaining, 5, accuracy: 0.001)
        XCTAssertEqual(try tour(id).items[0].status, .reviewed)

        let view = NSHostingView(rootView: BookmarkTourAutoplayView(
            player: player, tours: tours, tour: try tour(id)
        ))
        view.frame = NSRect(x: 0, y: 0, width: 720, height: 640)
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(autoplay.phase, .resting)

        wait(4)
        XCTAssertEqual(autoplay.phase, .resting)
        XCTAssertEqual(autoplay.remaining, 1, accuracy: 0.001)
        XCTAssertFalse(player.isPlaying)

        wait(1)
        XCTAssertEqual(autoplay.phase, .playing)
        XCTAssertEqual(autoplay.currentStopID, second.id)
        XCTAssertEqual(player.currentTrack?.id, tech.id)
        XCTAssertTrue(player.isPlaying)

        listen(10)
        XCTAssertEqual(autoplay.phase, .completed)
        XCTAssertFalse(player.isPlaying)
    }

    func testPauseResumeExtendAndContinueBreak() throws {
        let id = try create()
        try configureBreaks(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(10)

        wait(2)
        autoplay.pauseBreak()
        XCTAssertEqual(autoplay.phase, .restPaused)
        wait(100)
        XCTAssertEqual(autoplay.remaining, 3, accuracy: 0.001)
        XCTAssertFalse(player.isPlaying)

        XCTAssertTrue(autoplay.extendBreak(by: 10))
        XCTAssertEqual(autoplay.phase, .restPaused)
        XCTAssertEqual(autoplay.remaining, 13, accuracy: 0.001)
        XCTAssertFalse(autoplay.extendBreak(by: 0))
        XCTAssertEqual(try tour(id).autoplaySettings.breakDuration, 5)

        autoplay.resumeBreak()
        XCTAssertEqual(autoplay.phase, .resting)
        XCTAssertFalse(player.isPlaying)
        wait(12)
        XCTAssertEqual(autoplay.phase, .resting)
        wait(1)
        XCTAssertEqual(autoplay.currentStopID, second.id)
        XCTAssertEqual(autoplay.phase, .playing)

        listen(10)
        XCTAssertEqual(autoplay.phase, .resting)
        autoplay.continueAfterBreak()
        XCTAssertEqual(autoplay.currentStopID, third.id)
        XCTAssertEqual(autoplay.phase, .playing)
        XCTAssertTrue(player.isPlaying)
        XCTAssertEqual(try tour(id).items.map { $0.status }, [.reviewed, .reviewed, .pending])
    }

    func testBreakSavesNotesAndReviewStatusWithoutChangingNextStop() throws {
        let id = try create()
        try configureBreaks(id)
        XCTAssertTrue(tours.update(id) {
            try $0.setReflection("Earlier note", for: first.id, expected: "")
        })
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(10)
        XCTAssertEqual(autoplay.breakNote, "Earlier note")

        autoplay.breakNote = "  Remember this point  "
        autoplay.breakStatus = .pending
        autoplay.breakListenAgain = true
        XCTAssertTrue(autoplay.saveBreakReview(), autoplay.breakReviewError ?? "")
        XCTAssertEqual(autoplay.phase, .resting)
        XCTAssertFalse(autoplay.hasUnsavedBreakReview)
        XCTAssertEqual(try tour(id).items[0].reflection, "Remember this point")
        XCTAssertEqual(try tour(id).items[0].status, .pending)
        XCTAssertEqual(try tour(id).items[0].listenAgain, true)
        XCTAssertEqual(try tour(id).currentBookmarkID, second.id)

        autoplay.breakNote = "Updated before the countdown ended"
        autoplay.breakStatus = .skipped
        wait(5)
        XCTAssertEqual(autoplay.currentStopID, second.id)
        XCTAssertEqual(autoplay.phase, .playing)

        let reloaded = BookmarkTourModel()
        reloaded.attach(store())
        let saved = try XCTUnwrap(reloaded.saved.tour(id))
        XCTAssertEqual(saved.items[0].reflection, "Updated before the countdown ended")
        XCTAssertEqual(saved.items[0].status, .skipped)
        XCTAssertEqual(saved.items[0].listenAgain, true)
        XCTAssertEqual(saved.items[1].reflection, "")

        listen(10)
        autoplay.breakNote = "Saved when stopping"
        autoplay.stop()
        XCTAssertEqual(autoplay.phase, .idle)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(try tour(id).items[1].reflection, "Saved when stopping")
        XCTAssertEqual(try tour(id).currentBookmarkID, third.id)
    }

    func testOverlongBreakNotePausesCountdownUntilCorrected() throws {
        let id = try create()
        try configureBreaks(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(10)
        autoplay.breakNote = String(repeating: "a", count: 1001)

        XCTAssertFalse(autoplay.saveBreakReview())
        wait(5)
        XCTAssertEqual(autoplay.phase, .restPaused)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(try tour(id).items[0].reflection, "")
        XCTAssertEqual(autoplay.breakNote.count, 1001)

        autoplay.breakNote = "Short note"
        autoplay.continueAfterBreak()
        XCTAssertEqual(autoplay.phase, .playing)
        XCTAssertEqual(autoplay.currentStopID, second.id)
        XCTAssertEqual(try tour(id).items[0].reflection, "Short note")
    }

    func testTourChangesAndDeletedBookmarksInterruptBreak() throws {
        let id = try create()
        try configureBreaks(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(10)
        autoplay.breakNote = "Unsaved thought"

        XCTAssertTrue(tours.update(id) { try $0.move(third.id, by: -1) })
        XCTAssertEqual(autoplay.phase, .interrupted)
        XCTAssertTrue(autoplay.hasRetainedBreakReview)
        wait(10)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(player.currentTrack?.id, daily.id)
        XCTAssertFalse(autoplay.start(id, fromBeginning: true, player: player))

        XCTAssertTrue(autoplay.saveBreakReview())
        XCTAssertEqual(try tour(id).items.first(where: { $0.id == first.id })?.reflection, "Unsaved thought")
        XCTAssertFalse(autoplay.hasRetainedBreakReview)

        XCTAssertTrue(autoplay.start(id, fromBeginning: true, player: player))
        listen(10)
        autoplay.pauseBreak()
        let next = try XCTUnwrap(autoplay.nextStopID)
        XCTAssertTrue(player.removeBookmark(id: next))
        autoplay.resumeBreak()
        XCTAssertEqual(autoplay.phase, .interrupted)
        XCTAssertFalse(player.isPlaying)
    }

    func testBreakSaveFailureRetainsNoteAndStopsAutoplay() throws {
        let id = try create()
        try configureBreaks(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(10)
        autoplay.breakNote = "Keep this note"
        let before = tours.saved
        let url = store().fileURL
        let data = try Data(contentsOf: url)
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)

        wait(5)
        XCTAssertEqual(autoplay.phase, .interrupted)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(tours.saved, before)
        XCTAssertTrue(autoplay.hasRetainedBreakReview)
        XCTAssertEqual(autoplay.breakNote, "Keep this note")

        try FileManager.default.removeItem(at: url)
        try data.write(to: url)
        XCTAssertTrue(autoplay.saveBreakReview())
        XCTAssertEqual(try tour(id).items[0].reflection, "Keep this note")
        XCTAssertFalse(player.isPlaying)
    }

    func testMissingNextEpisodeAndPlaybackChangesInterruptBreak() throws {
        let id = try create()
        try configureBreaks(id)
        engine.missingURLs.insert(tech.url)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(10)
        XCTAssertEqual(autoplay.phase, .resting)
        wait(5)
        XCTAssertEqual(autoplay.phase, .interrupted)
        XCTAssertFalse(player.isPlaying)

        engine.missingURLs.removeAll()
        XCTAssertTrue(autoplay.start(id, fromBeginning: true, player: player))
        listen(10)
        XCTAssertTrue(player.seek(to: 200))
        autoplay.continueAfterBreak()
        XCTAssertEqual(autoplay.phase, .interrupted)
        XCTAssertFalse(player.isPlaying)

        XCTAssertTrue(autoplay.start(id, fromBeginning: true, player: player))
        listen(10)
        XCTAssertTrue(player.controller.play())
        autoplay.tick()
        XCTAssertEqual(autoplay.phase, .interrupted)
        XCTAssertFalse(player.isPlaying)

        XCTAssertTrue(autoplay.start(id, fromBeginning: true, player: player))
        listen(10)
        XCTAssertTrue(tours.play(third.id, in: id, player: player))
        XCTAssertEqual(autoplay.phase, .idle)
        wait(10)
        XCTAssertTrue(player.isPlaying)
        XCTAssertEqual(player.currentTime, 100, accuracy: 0.001)
    }

    func testEpisodeEndStartsBreakUnlessSleepTimerStopsPlayback() throws {
        let id = try create([ending, second])
        try configureBreaks(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        engine.currentTime = 300
        player.controller.trackDidFinish()
        autoplay.tick()
        XCTAssertEqual(autoplay.phase, .resting)
        XCTAssertFalse(player.isPlaying)
        wait(5)
        XCTAssertEqual(autoplay.currentStopID, second.id)
        XCTAssertTrue(player.isPlaying)
        autoplay.stop()

        XCTAssertTrue(autoplay.start(id, fromBeginning: true, player: player))
        player.controller.startSleepTimerAtEndOfTrack()
        engine.currentTime = 300
        player.controller.trackDidFinish()
        autoplay.tick()
        XCTAssertEqual(autoplay.phase, .interrupted)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(autoplay.currentStopID, ending.id)

        for breakSeconds in [0, 5] {
            try configureBreaks(id, seconds: breakSeconds)
            XCTAssertTrue(autoplay.start(id, fromBeginning: true, player: player))
            player.controller.startSleepTimerAtEndOfTrack()
            let before = try tour(id)
            engine.currentTime = 299.97
            autoplay.tick()
            XCTAssertEqual(autoplay.phase, .interrupted)
            XCTAssertFalse(player.isPlaying)
            XCTAssertEqual(autoplay.currentStopID, ending.id)
            XCTAssertEqual(try tour(id), before)
            player.controller.cancelSleepTimer()
        }
    }

    func testSleepTimersDuringBreakPreventNextStop() throws {
        let id = try create()
        try configureBreaks(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(10)
        player.controller.startSleepTimer(duration: 3)
        XCTAssertTrue(player.controller.advanceSleepTimer(by: 3))
        autoplay.breakNote = "Note before sleeping"
        wait(5)
        XCTAssertEqual(autoplay.phase, .interrupted)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(player.currentTrack?.id, daily.id)
        XCTAssertTrue(autoplay.hasRetainedBreakReview)
        autoplay.discardRetainedBreakReview()

        XCTAssertTrue(autoplay.start(id, fromBeginning: true, player: player))
        listen(10)
        player.controller.startSleepTimerAtEndOfTrack()
        autoplay.pauseBreak()
        autoplay.resumeBreak()
        wait(5)
        XCTAssertEqual(autoplay.phase, .interrupted)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(player.currentTrack?.id, daily.id)
        player.controller.cancelSleepTimer()

        let sameEpisode = try create([first, third], name: "Same episode")
        try configureBreaks(sameEpisode)
        XCTAssertTrue(autoplay.start(sameEpisode, player: player))
        listen(10)
        player.controller.startSleepTimerAtEndOfTrack()
        wait(5)
        XCTAssertEqual(autoplay.phase, .playing)
        XCTAssertEqual(autoplay.currentStopID, third.id)
    }
}
