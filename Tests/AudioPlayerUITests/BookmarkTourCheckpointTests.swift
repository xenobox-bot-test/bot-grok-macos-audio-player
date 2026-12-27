import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class BookmarkTourCheckpointTests: XCTestCase {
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

    private var checkpointURL: URL {
        directory.appendingPathComponent("bookmark-tours-autoplay-checkpoint.json")
    }

    private var checkpointExists: Bool {
        FileManager.default.fileExists(atPath: checkpointURL.path)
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

    func testPlaybackCheckpointsTrackStartsProgressPausesTransitionsAndSkips() throws {
        let id = try create()
        try configure(id)
        XCTAssertFalse(checkpointExists)
        XCTAssertTrue(autoplay.start(id, player: player))

        var saved = try checkpoint()
        XCTAssertEqual(saved.tourID, id)
        XCTAssertEqual(saved.tourName, "Timed review")
        XCTAssertEqual(saved.currentStopID, first.id)
        XCTAssertEqual(saved.phase, .playing)
        XCTAssertEqual(saved.audioPosition, 20, accuracy: 0.001)
        XCTAssertEqual(saved.remainingSeconds, 10, accuracy: 0.001)
        XCTAssertEqual(saved.settings.defaultSeconds, 10)
        let session = saved.recap.id

        listen(3.5)
        saved = try checkpoint()
        XCTAssertEqual(saved.audioPosition, 23.5, accuracy: 0.001)
        XCTAssertEqual(saved.remainingSeconds, 6.5, accuracy: 0.001)
        XCTAssertEqual(saved.recap.stops[0].listeningSeconds, 3.5, accuracy: 0.001)

        engine.currentTime += 1
        autoplay.pause()
        saved = try checkpoint()
        XCTAssertEqual(saved.phase, .paused)
        XCTAssertEqual(saved.audioPosition, 24.5, accuracy: 0.001)

        autoplay.resume()
        XCTAssertEqual(try checkpoint().phase, .playing)
        listen(5.5)
        saved = try checkpoint()
        XCTAssertEqual(saved.currentStopID, second.id)
        XCTAssertEqual(saved.audioPosition, 40, accuracy: 0.001)
        XCTAssertEqual(saved.recap.stops[0].playback, .played)

        autoplay.skip()
        saved = try checkpoint()
        XCTAssertEqual(saved.currentStopID, third.id)
        XCTAssertEqual(saved.audioPosition, 100, accuracy: 0.001)
        XCTAssertEqual(saved.recap.stops[1].playback, .skipped)
        XCTAssertEqual(saved.recap.id, session)
        XCTAssertTrue(tours.recaps.history(for: id).isEmpty)
    }

    func testNoteBreakAndNoteChangesAreSavedAndRecovered() throws {
        let id = try create()
        try configureBreaks(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(2)
        XCTAssertNotNil(player.updateBookmarkNote(id: first.id, note: "Bookmark thought"))
        XCTAssertEqual(try checkpoint().noteChanges.first?.bookmarkNote, "Bookmark thought")

        listen(8)
        XCTAssertEqual(autoplay.phase, .resting)
        var saved = try checkpoint()
        XCTAssertTrue(saved.isOnBreak)
        XCTAssertEqual(saved.phase, .resting)
        XCTAssertEqual(saved.currentStopID, first.id)
        XCTAssertEqual(saved.breakLimit, 15)

        clock += 4
        autoplay.tick()
        XCTAssertEqual(try checkpoint().breakElapsed, 4, accuracy: 0.001)

        autoplay.breakNote = "Saved review note"
        XCTAssertEqual(try checkpoint().recap.unsavedNote?.text, "Saved review note")
        XCTAssertTrue(autoplay.saveBreakReview())
        saved = try checkpoint()
        XCTAssertNil(saved.recap.unsavedNote)
        XCTAssertEqual(saved.recap.stops[0].note, "Saved review note")

        autoplay.pauseBreak()
        XCTAssertEqual(try checkpoint().phase, .restPaused)
        autoplay.breakNote = "Draft before closing"
        XCTAssertEqual(try checkpoint().breakNote, "Draft before closing")

        let model = relaunch()
        let recovered = try XCTUnwrap(model.recoveredSession)
        XCTAssertTrue(recovered.wasOnBreak)
        XCTAssertEqual(recovered.breakRemaining, 11, accuracy: 0.001)
        XCTAssertEqual(recovered.recap.outcome, .interrupted)
        XCTAssertEqual(recovered.recap.unsavedNote?.text, "Draft before closing")
        XCTAssertEqual(recovered.recap.stops[0].note, "Saved review note")
        XCTAssertEqual(recovered.recap.stops[0].bookmarkNote, "Bookmark thought")
        XCTAssertEqual(recovered.recap.stops[0].playback, .played)

        XCTAssertTrue(model.resumeRecoveredSession(player: player), model.autoplay.continuationError ?? "")
        XCTAssertEqual(model.autoplay.currentStopID, second.id)
        XCTAssertEqual(player.currentTime, 40, accuracy: 0.001)
    }

    func testEveryNormalEndRemovesCheckpointAfterSavingFinalRecap() throws {
        let id = try create([first])
        try configure(id)

        XCTAssertTrue(autoplay.start(id, player: player))
        XCTAssertTrue(checkpointExists)
        listen(10)
        XCTAssertEqual(try latest(id).outcome, .completed)
        XCTAssertFalse(checkpointExists)

        XCTAssertTrue(autoplay.start(id, fromBeginning: true, player: player))
        listen(2)
        autoplay.stop()
        XCTAssertEqual(try latest(id).outcome, .stopped)
        XCTAssertFalse(checkpointExists)

        XCTAssertTrue(autoplay.start(id, fromBeginning: true, player: player))
        listen(1)
        XCTAssertTrue(player.seek(to: 200))
        autoplay.tick()
        XCTAssertEqual(try latest(id).outcome, .interrupted)
        XCTAssertFalse(checkpointExists)

        XCTAssertTrue(autoplay.start(id, fromBeginning: true, player: player))
        player.controller.startSleepTimer(duration: 3)
        engine.currentTime += 2
        XCTAssertTrue(player.controller.advanceSleepTimer(by: 3))
        autoplay.tick()
        XCTAssertEqual(try latest(id).outcome, .interrupted)
        XCTAssertTrue(try latest(id).reason.contains("sleep timer"))
        XCTAssertFalse(checkpointExists)

        XCTAssertEqual(tours.recaps.history(for: id).count, 4)
        let model = relaunch()
        XCTAssertNil(model.recoveredSession)
        XCTAssertNil(model.checkpointError)
    }

    func testRelaunchRecoversExactPositionOnceAndResumesPlayback() throws {
        let id = try create()
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(10)
        listen(4.25)
        let saved = try checkpoint()

        tours.reload()
        XCTAssertTrue(autoplay.isActive)
        XCTAssertNil(tours.recoveredSession)
        XCTAssertTrue(checkpointExists)

        let model = relaunch()
        let recovered = try XCTUnwrap(model.recoveredSession)
        XCTAssertEqual(recovered.id, saved.recap.id)
        XCTAssertEqual(recovered.recap.tourName, "Timed review")
        XCTAssertEqual(recovered.recap.outcome, .interrupted)
        XCTAssertEqual(recovered.recap.recoveredFromCheckpoint, true)
        XCTAssertEqual(recovered.currentStopID, second.id)
        XCTAssertEqual(recovered.audioPosition, 44.25, accuracy: 0.001)
        try assertPosition(recovered.recap.stops[1], 44.25, remaining: 5.75)
        XCTAssertEqual(recovered.recap.stops[0].playback, .played)
        XCTAssertFalse(checkpointExists)
        XCTAssertEqual(model.recaps.history(for: id).map { $0.id }, [saved.recap.id])

        model.reload()
        XCTAssertEqual(model.recaps.history(for: id).count, 1)

        XCTAssertTrue(model.resumeRecoveredSession(player: player), model.autoplay.continuationError ?? "")
        XCTAssertNil(model.recoveredSession)
        XCTAssertEqual(model.autoplay.phase, .playing)
        XCTAssertEqual(model.autoplay.currentStopID, second.id)
        XCTAssertEqual(model.autoplay.resumedFromSessionID, saved.recap.id)
        XCTAssertEqual(player.currentTime, 44.25, accuracy: 0.001)
        XCTAssertEqual(model.autoplay.limit, 5.75, accuracy: 0.001)
        XCTAssertEqual(try checkpoint().recap.resumedFromSessionID, saved.recap.id)

        engine.currentTime += 5.75
        model.autoplay.tick()
        XCTAssertEqual(model.autoplay.currentStopID, third.id)
        model.autoplay.stop()
        XCTAssertFalse(checkpointExists)
    }

    func testReloadRecoversCheckpointAndDismissKeepsRecapInHistory() throws {
        let id = try create()
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(2)
        let data = try Data(contentsOf: checkpointURL)
        let saved = try checkpoint()
        autoplay.stop()

        var next = saved
        let nextID = UUID()
        next.recap.id = nextID
        try JSONEncoder().encode(next).write(to: checkpointURL, options: .atomic)

        tours.reload()
        XCTAssertEqual(tours.recoveredSession?.id, nextID)
        XCTAssertFalse(checkpointExists)
        tours.dismissRecoveredSession()
        XCTAssertNil(tours.recoveredSession)
        XCTAssertTrue(tours.recaps.history(for: id).contains { $0.id == nextID })
        XCTAssertFalse(tours.resumeRecoveredSession(player: player))

        try data.write(to: checkpointURL, options: .atomic)
        tours.reload()
        XCTAssertNil(tours.recoveredSession)
        XCTAssertFalse(checkpointExists)
        XCTAssertEqual(tours.recaps.history(for: id).first { $0.id == saved.recap.id }?.outcome, .stopped)
        XCTAssertEqual(tours.recaps.history(for: id).count, 2)
    }

    func testCorruptAndInvalidCheckpointsShowErrorsAndCanBeCleared() throws {
        let id = try create()
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(2)
        let valid = try checkpoint()
        autoplay.stop()

        try Data("{broken".utf8).write(to: checkpointURL)
        let model = relaunch()
        XCTAssertNil(model.recoveredSession)
        XCTAssertNotNil(model.checkpointError)
        XCTAssertTrue(model.canClearCheckpoint)
        XCTAssertFalse(model.loadFailed)
        XCTAssertNotNil(model.saved.tour(id))
        XCTAssertFalse(model.autoplay.start(id, player: player))
        XCTAssertTrue(checkpointExists)
        XCTAssertTrue(model.clearCheckpoint())
        XCTAssertNil(model.checkpointError)
        XCTAssertFalse(checkpointExists)

        var invalid: [BookmarkTourCheckpoint] = []
        var value = valid
        value.index = 99
        invalid.append(value)
        value = valid
        value.audioPosition = -1
        invalid.append(value)
        value = valid
        value.version = 2
        invalid.append(value)
        value = valid
        value.tourID = UUID()
        invalid.append(value)
        value = valid
        value.recap.stops[0].pausedAtTime = 1e100
        invalid.append(value)

        for item in invalid {
            try JSONEncoder().encode(item).write(to: checkpointURL, options: .atomic)
            model.reload()
            XCTAssertNil(model.recoveredSession)
            XCTAssertNotNil(model.checkpointError)
            XCTAssertTrue(model.clearCheckpoint())
        }

        try FileManager.default.createDirectory(at: checkpointURL, withIntermediateDirectories: false)
        model.reload()
        XCTAssertNotNil(model.checkpointError)
        XCTAssertTrue(model.clearCheckpoint())

        XCTAssertEqual(model.recaps.history(for: id).count, 1)
        XCTAssertTrue(model.autoplay.start(id, player: player))
        XCTAssertTrue(checkpointExists)
        model.autoplay.stop()
        XCTAssertFalse(checkpointExists)
    }

    func testUnreadableHistoryKeepsCheckpointUntilRecoveryCanSaveRecap() throws {
        let id = try create()
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(3)
        let saved = try checkpoint()
        try Data("broken history".utf8).write(to: recapURL)

        let model = relaunch()
        XCTAssertNotNil(model.checkpointError)
        XCTAssertNil(model.recoveredSession)
        XCTAssertTrue(checkpointExists)

        try FileManager.default.removeItem(at: recapURL)
        XCTAssertTrue(model.retryCheckpointRecovery())
        XCTAssertNil(model.checkpointError)
        XCTAssertEqual(model.recoveredSession?.id, saved.recap.id)
        XCTAssertFalse(checkpointExists)
        XCTAssertEqual(model.recaps.history(for: id).map { $0.id }, [saved.recap.id])
    }

    func testRecoveredDeletedTourCanBeDismissedButCannotResume() throws {
        let id = try create()
        try configure(id)
        XCTAssertTrue(autoplay.start(id, player: player))
        listen(2)
        let data = try Data(contentsOf: checkpointURL)
        autoplay.stop()

        var saved = try JSONDecoder().decode(BookmarkTourCheckpoint.self, from: data)
        saved.recap.id = UUID()
        XCTAssertTrue(tours.change(nil) { try $0.delete(id) })
        try JSONEncoder().encode(saved).write(to: checkpointURL, options: .atomic)

        let model = relaunch()
        XCTAssertEqual(model.recoveredSession?.recap.tourName, "Timed review")
        XCTAssertFalse(model.resumeRecoveredSession(player: player))
        XCTAssertNotNil(model.recoveredSession)
        model.dismissRecoveredSession()
        XCTAssertNil(model.recoveredSession)
        XCTAssertTrue(model.recaps.history(for: id).contains { $0.id == saved.recap.id })
    }
}
