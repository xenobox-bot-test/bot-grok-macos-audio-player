import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class BookmarkTourSessionRecapTests: XCTestCase {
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

    func testCompletedSessionRecordsListeningSkippingAndReviewChanges() throws {
        let id = try create()
        try configure(id, completion: .updateReviewStatus)
        var time = Date(timeIntervalSince1970: 1_800_000_000)
        tours.now = { time }
        XCTAssertTrue(autoplay.start(id, player: player))
        XCTAssertTrue(tours.recaps.history(for: id).isEmpty)

        listen(10.4)
        listen(3)
        autoplay.skip()
        listen(4)
        autoplay.pause()
        autoplay.tick()
        autoplay.resume()
        listen(6)
        time = time.addingTimeInterval(60)

        XCTAssertEqual(autoplay.phase, .completed)
        let recap = try latest(id)
        XCTAssertEqual(recap.outcome, .completed)
        XCTAssertEqual(recap.startedAt, Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertEqual(recap.totalListeningSeconds, 23, accuracy: 0.001)
        XCTAssertEqual(recap.listenedStops.map { $0.id }, [first.id, second.id, third.id])
        XCTAssertEqual(recap.reviewedStops.map { $0.id }, [first.id, third.id])
        XCTAssertEqual(recap.skippedStops.map { $0.id }, [second.id])
        XCTAssertTrue(recap.noteChanges.isEmpty)
        XCTAssertEqual(autoplay.lastRecap, recap)

        autoplay.stop()
        XCTAssertEqual(tours.recaps.history(for: id).count, 1)
    }

    func testStoppedAndInterruptedSessionsKeepPartialListeningAndReason() throws {
        let id = try create()
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(2)
        engine.currentTime += 1
        autoplay.stop()

        let stopped = try latest(id)
        XCTAssertEqual(stopped.outcome, .stopped)
        XCTAssertEqual(stopped.reason, "You stopped autoplay")
        XCTAssertEqual(stopped.totalListeningSeconds, 3, accuracy: 0.001)
        XCTAssertEqual(stopped.stops.first?.playback, .interrupted)
        XCTAssertEqual(stopped.stops[1].playback, .notPlayed)

        XCTAssertTrue(autoplay.start(id, fromBeginning: true, player: player))
        listen(2)
        XCTAssertTrue(player.seek(to: 200))
        autoplay.tick()
        let interrupted = try latest(id)
        XCTAssertEqual(interrupted.outcome, .interrupted)
        XCTAssertEqual(interrupted.reason, "The playback position changed. Autoplay stopped")
        XCTAssertEqual(interrupted.totalListeningSeconds, 2, accuracy: 0.001)

        XCTAssertTrue(autoplay.start(id, fromBeginning: true, player: player))
        listen(1)
        XCTAssertTrue(tours.play(third.id, in: id, player: player))
        XCTAssertEqual(try latest(id).reason, "Another stop was played manually")
        XCTAssertEqual(try latest(id).totalListeningSeconds, 1, accuracy: 0.001)

        let unavailable = try create([orphan], name: "Unavailable")
        XCTAssertFalse(autoplay.start(unavailable, player: player))
        XCTAssertTrue(tours.recaps.history(for: unavailable).isEmpty)
        XCTAssertEqual(tours.recaps.history(for: id).count, 3)
    }

    func testBreakNotesAndListenAgainMarksAppearOnlyForTheirSession() throws {
        let id = try create()
        var settings = BookmarkTourAutoplaySettings()
        settings.defaultSeconds = 10
        settings.completion = .updateReviewStatus
        settings.breakDuration = 5
        XCTAssertTrue(autoplay.save(settings, durations: [:], for: try tour(id)))
        XCTAssertTrue(tours.update(id) {
            try $0.setReflection("Earlier note", for: first.id, expected: "")
            try $0.setReflection("Remove this", for: second.id, expected: "")
        })
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(10)
        autoplay.breakNote = "Changed during the break"
        autoplay.breakStatus = .pending
        autoplay.breakListenAgain = true
        XCTAssertTrue(autoplay.saveBreakReview())
        clock += 5
        autoplay.tick()
        XCTAssertEqual(autoplay.currentStopID, second.id)

        listen(10)
        autoplay.breakNote = ""
        XCTAssertNotNil(player.updateBookmarkNote(id: third.id, note: "Check this episode"))
        autoplay.stop()

        let recap = try latest(id)
        XCTAssertEqual(recap.outcome, .stopped)
        XCTAssertEqual(recap.totalListeningSeconds, 20, accuracy: 0.001)
        XCTAssertEqual(recap.noteChanges.map { $0.id }, [first.id, second.id, third.id])
        XCTAssertEqual(recap.noteChanges[0].initialNote, "Earlier note")
        XCTAssertEqual(recap.noteChanges[0].note, "Changed during the break")
        XCTAssertEqual(recap.noteChanges[1].note, "")
        XCTAssertEqual(recap.noteChanges[2].bookmarkNote, "Check this episode")
        XCTAssertEqual(recap.listenAgainStops.map { $0.id }, [first.id])
        XCTAssertEqual(recap.reviewedStops.map { $0.id }, [second.id])

        settings.breakDuration = 0
        settings.completion = .keepStatus
        XCTAssertTrue(autoplay.save(settings, durations: [:], for: try tour(id)))
        XCTAssertTrue(autoplay.start(id, fromBeginning: true, player: player))
        XCTAssertTrue(tours.update(id) {
            try $0.setReflection("External edit", for: third.id, expected: "")
        })
        let external = try latest(id)
        XCTAssertEqual(external.outcome, .interrupted)
        XCTAssertEqual(external.noteChanges.map { $0.id }, [third.id])
        XCTAssertEqual(external.noteChanges.first?.note, "External edit")
    }

    func testUnsavedBreakNoteIsRetainedAndUpdatedAfterSaving() throws {
        let id = try create([first, second])
        var settings = BookmarkTourAutoplaySettings()
        settings.defaultSeconds = 10
        settings.breakDuration = 5
        XCTAssertTrue(autoplay.save(settings, durations: [:], for: try tour(id)))
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(10)
        autoplay.breakNote = String(repeating: "a", count: 1001)
        autoplay.stop()

        let recap = try latest(id)
        XCTAssertEqual(recap.unsavedNote?.bookmarkID, first.id)
        XCTAssertEqual(recap.unsavedNote?.text.count, 1001)
        XCTAssertTrue(recap.noteChanges.isEmpty)
        XCTAssertTrue(recap.markdown().contains("Unsaved note:"))

        autoplay.breakNote = "Saved later"
        XCTAssertTrue(autoplay.saveBreakReview())
        let updated = try latest(id)
        XCTAssertEqual(updated.id, recap.id)
        XCTAssertNil(updated.unsavedNote)
        XCTAssertEqual(updated.noteChanges.first?.note, "Saved later")
        let restored = BookmarkTourModel()
        restored.attach(store())
        XCTAssertEqual(restored.recaps.history(for: id), [updated])
    }

    func testHistoryPersistsPerTourRetainsRecentSessionsAndDeletes() throws {
        let id = try create([first])
        let other = try create([second], name: "Other tour")
        XCTAssertTrue(autoplay.start(other, player: player))
        listen(2)
        autoplay.stop()
        XCTAssertTrue(tours.selectRelatedTour(id))

        var ids: [UUID] = []
        for _ in 0..<(BookmarkTourRecapHistory.retainedPerTour + 2) {
            XCTAssertTrue(autoplay.start(id, fromBeginning: true, player: player))
            listen(1)
            autoplay.stop()
            ids.append(try latest(id).id)
        }
        let expected = Array(ids.suffix(BookmarkTourRecapHistory.retainedPerTour).reversed())
        XCTAssertEqual(tours.recaps.history(for: id).map { $0.id }, expected)

        let restored = BookmarkTourModel()
        restored.attach(store())
        XCTAssertEqual(restored.recaps.history(for: id), tours.recaps.history(for: id))
        XCTAssertEqual(restored.recaps.history(for: other).count, 1)

        XCTAssertTrue(restored.recaps.delete(expected[0]))
        XCTAssertEqual(restored.recaps.history(for: id).map { $0.id }, Array(expected.dropFirst()))
        XCTAssertTrue(restored.recaps.clear(tourID: id))

        let reopened = BookmarkTourModel()
        reopened.attach(store())
        XCTAssertTrue(reopened.recaps.history(for: id).isEmpty)
        XCTAssertEqual(reopened.recaps.history(for: other).count, 1)
    }

    func testUnreadableHistoryPreservesFileAndRecoversUnsavedRecaps() throws {
        let id = try create([first])
        let broken = Data("broken history".utf8)
        try broken.write(to: recapURL)
        tours.recaps.reload()
        XCTAssertTrue(tours.recaps.loadFailed)
        XCTAssertNotNil(tours.recaps.errorText)

        XCTAssertTrue(autoplay.start(id, player: player))
        listen(3)
        autoplay.stop()
        let recap = try latest(id)
        XCTAssertEqual(tours.recaps.unsaved, [recap])
        XCTAssertEqual(try Data(contentsOf: recapURL), broken)
        XCTAssertFalse(tours.recaps.delete(recap.id))

        let export = directory.appendingPathComponent("unsaved.md")
        XCTAssertTrue(tours.exportRecap(recap, to: export, player: player))
        XCTAssertEqual(try String(contentsOf: export, encoding: .utf8), recap.markdown())

        XCTAssertTrue(tours.recaps.recover())
        XCTAssertFalse(tours.recaps.loadFailed)
        XCTAssertTrue(tours.recaps.unsaved.isEmpty)
        let backups = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("bookmark-tour-recaps-unreadable-") }
        XCTAssertEqual(backups.count, 1)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(backups.first)), broken)

        let restored = BookmarkTourModel()
        restored.attach(store())
        XCTAssertEqual(restored.recaps.history(for: id), [recap])
    }

    func testFailedHistoryWritesCanBeRetriedWithoutLosingSessions() throws {
        let id = try create([first])
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(2)
        autoplay.stop()
        let original = try latest(id)
        let data = try Data(contentsOf: recapURL)

        try FileManager.default.removeItem(at: recapURL)
        try FileManager.default.createDirectory(at: recapURL, withIntermediateDirectories: false)
        XCTAssertFalse(tours.recaps.delete(original.id))
        XCTAssertEqual(tours.recaps.history(for: id), [original])

        try FileManager.default.removeItem(at: recapURL)
        try data.write(to: recapURL)
        tours.recaps.reload()
        XCTAssertFalse(tours.recaps.loadFailed)

        try FileManager.default.removeItem(at: recapURL)
        try FileManager.default.createDirectory(at: recapURL, withIntermediateDirectories: false)
        XCTAssertTrue(autoplay.start(id, fromBeginning: true, player: player))
        listen(4)
        autoplay.stop()
        let pending = try XCTUnwrap(tours.recaps.unsaved.first)
        XCTAssertEqual(autoplay.phase, .idle)

        try FileManager.default.removeItem(at: recapURL)
        try data.write(to: recapURL)
        XCTAssertTrue(tours.recaps.retrySaving())
        XCTAssertEqual(tours.recaps.history(for: id), [pending, original])
        XCTAssertTrue(tours.recaps.unsaved.isEmpty)
    }

    func testMarkdownExportAndPlaybackAndFollowUpFromRecap() throws {
        let id = try create([first, second])
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(4)
        XCTAssertTrue(tours.update(id) {
            try $0.setReflection("First line\nSecond line", for: first.id, expected: "")
            try $0.setListenAgain(true, for: first.id)
            try $0.setListenAgain(true, for: second.id)
        })
        let recap = try latest(id)
        let markdown = recap.markdown()
        XCTAssertTrue(markdown.hasPrefix("# Session Recap: Timed review\n"))
        XCTAssertTrue(markdown.contains("- Result: Interrupted"))
        XCTAssertTrue(markdown.contains("- Total listening time: 0:04"))
        XCTAssertTrue(markdown.contains("> First line\n> Second line"))
        XCTAssertTrue(markdown.contains("## Listen again\n\n- First (Daily at 0:20)"))
        XCTAssertFalse(recap.markdown(includeNotes: false).contains("First line"))

        let destination = directory.appendingPathComponent("recap.md")
        XCTAssertTrue(tours.exportRecap(recap, to: destination, includeNotes: false, player: player))
        XCTAssertEqual(try String(contentsOf: destination, encoding: .utf8), recap.markdown(includeNotes: false))
        XCTAssertFalse(tours.exportRecap(recap, to: recapURL, player: player))
        XCTAssertFalse(tours.exportRecap(
            recap,
            to: directory.appendingPathComponent("missing/recap.md"),
            player: player
        ))

        let view = NSHostingView(rootView: BookmarkTourSessionRecapView(
            player: player,
            tours: tours,
            tourID: id,
            onClose: {},
            onFollowUpCreated: {}
        ))
        view.frame = NSRect(x: 0, y: 0, width: 720, height: 640)
        view.layoutSubtreeIfNeeded()

        XCTAssertTrue(tours.playRecapStop(second.id, from: recap, player: player))
        XCTAssertEqual(player.currentTrack?.id, tech.id)
        XCTAssertEqual(player.currentTime, 40, accuracy: 0.001)

        XCTAssertTrue(player.removeBookmark(id: second.id))
        XCTAssertFalse(tours.playRecapStop(second.id, from: recap, player: player))
        XCTAssertNil(tours.createRecapFollowUp(
            from: recap,
            name: "Unavailable follow-up",
            bookmarkIDs: [second.id],
            player: player
        ))

        XCTAssertTrue(tours.change(nil) { try $0.delete(id) })
        XCTAssertTrue(tours.playRecapStop(first.id, from: recap, player: player))
        XCTAssertEqual(player.currentTrack?.id, daily.id)
        XCTAssertEqual(player.currentTime, 20, accuracy: 0.001)

        let name = tours.suggestedRecapFollowUpName(for: recap)
        let followUp = try XCTUnwrap(tours.createRecapFollowUp(
            from: recap,
            name: name,
            bookmarkIDs: [first.id],
            player: player
        ))
        let created = try tour(followUp)
        XCTAssertEqual(created.items.map { $0.id }, [first.id])
        XCTAssertEqual(created.items.first?.reflection, "First line\nSecond line")
        XCTAssertEqual(created.followUpOf, id)
        XCTAssertEqual(tours.saved.selected?.id, followUp)
        XCTAssertEqual(tours.recaps.history(for: id), [recap])
    }

    func testEpisodeEndCountsAudioSinceLastUpdate() throws {
        let id = try create([ending])
        try configure(id, completion: .updateReviewStatus)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(3)
        engine.currentTime = 300
        player.controller.trackDidFinish()
        autoplay.tick()

        XCTAssertEqual(autoplay.phase, .completed)
        let recap = try latest(id)
        XCTAssertEqual(recap.outcome, .completed)
        XCTAssertEqual(recap.totalListeningSeconds, 8, accuracy: 0.001)
        XCTAssertEqual(recap.reviewedStops.map { $0.id }, [ending.id])
    }
}
