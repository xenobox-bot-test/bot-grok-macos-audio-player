import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class LoopPracticeTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var episode: AudioTrack!
    private var other: AudioTrack!
    private var model: LoopPracticeModel!
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)

    private var url: URL { directory.appendingPathComponent("practice.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("loop-practice-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        episode = AudioTrack(url: directory.appendingPathComponent("one.mp3"), title: "Language Lesson", duration: 300, kind: .podcast)
        other = AudioTrack(url: directory.appendingPathComponent("two.mp3"), title: "Second Lesson", duration: 300, kind: .podcast)
        for track in [episode!, other!] {
            try Data([1, 2, 3]).write(to: track.url)
        }
        engine = StubAudioEngine()
        player = PlayerViewModel(
            library: [episode, other],
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: engine),
            chapters: [
                Chapter(trackID: episode.id, title: "Greetings", startTime: 0),
                Chapter(trackID: episode.id, title: "Directions", startTime: 120)
            ]
        )
        player.chapterPlaylists.automaticMonitoring = false
        model = LoopPracticeModel(now: { [weak self] in self?.clock ?? Date() })
        model.attach(StudyFileStore<LoopPracticeState>(fileURL: url))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    @discardableResult
    private func add(start: Double = 10, end: Double = 20, gap: Double = 2, repetitions: Int = 3) throws -> UUID {
        var segment = LoopPracticeSegment(trackID: episode.id, episodeTitle: episode.title, title: "Phrase", start: start, end: end)
        segment.gap = gap
        segment.repetitions = repetitions
        return try XCTUnwrap(model.save(segment))
    }

    private func reachEnd() {
        guard let id = model.activeID, let segment = model.state.segments.first(where: { $0.id == id }) else {
            XCTFail("No active practice segment")
            return
        }
        engine.currentTime = segment.end
        model.check()
    }

    func testProgressiveRepetitionsAndPausesCompleteAndRestoreSpeed() throws {
        let id = try add()
        player.controller.setRate(1.25)
        XCTAssertTrue(model.start(id))
        XCTAssertEqual(engine.currentTime, 10)
        XCTAssertEqual(engine.rate, 0.75, accuracy: 0.001)

        reachEnd()
        XCTAssertEqual(model.phase, .gap)
        XCTAssertFalse(engine.isPlaying)
        clock = clock.addingTimeInterval(1)
        model.check()
        XCTAssertEqual(model.phase, .gap)
        XCTAssertEqual(model.gapRemaining, 1, accuracy: 0.001)

        model.togglePause()
        clock = clock.addingTimeInterval(10)
        model.check()
        XCTAssertEqual(model.phase, .paused)
        XCTAssertEqual(model.gapRemaining, 1, accuracy: 0.001)
        model.togglePause()
        clock = clock.addingTimeInterval(1)
        model.check()
        XCTAssertEqual(model.phase, .playing)
        XCTAssertEqual(engine.currentTime, 10)
        XCTAssertEqual(engine.rate, 0.875, accuracy: 0.001)

        reachEnd()
        model.skipGap()
        XCTAssertEqual(engine.rate, 1, accuracy: 0.001)
        reachEnd()
        XCTAssertFalse(model.isActive)
        XCTAssertFalse(engine.isPlaying)
        XCTAssertEqual(engine.rate, 1.25, accuracy: 0.001)
        let saved = try XCTUnwrap(StudyFileStore<LoopPracticeState>(fileURL: url).load()?.segments.first)
        XCTAssertTrue(saved.completed)
        XCTAssertEqual(saved.completedRepetitions, 3)
        XCTAssertEqual(saved.completedSessions, 1)
        XCTAssertEqual(saved.lastPracticed, clock)
    }

    func testEndOfEpisodeReloadsAndAdvancesToNextSegment() throws {
        let first = try add(start: 290, end: 300, gap: 0, repetitions: 2)
        let second = try add(start: 30, end: 40, gap: 0, repetitions: 1)
        model.setAdvanceAutomatically(true)
        XCTAssertTrue(model.start(first))
        engine.currentTime = 300
        player.controller.trackDidFinish()
        XCTAssertEqual(model.activeID, first)
        XCTAssertEqual(model.repetition, 1)
        XCTAssertEqual(engine.currentTime, 290)
        XCTAssertTrue(engine.isPlaying)

        engine.currentTime = 300
        player.controller.trackDidFinish()
        XCTAssertEqual(model.activeID, second)
        XCTAssertEqual(engine.currentTime, 30)
        reachEnd()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(model.state.segments.allSatisfy { $0.completed })
    }

    func testPauseResumeAndManualSeekOutsideSegment() throws {
        let id = try add(gap: 0)
        XCTAssertTrue(model.start(id))
        engine.currentTime = 14
        model.togglePause()
        XCTAssertEqual(model.phase, .paused)
        XCTAssertFalse(engine.isPlaying)
        model.togglePause()
        XCTAssertEqual(model.phase, .playing)
        XCTAssertEqual(engine.currentTime, 14)

        XCTAssertTrue(player.controller.seek(to: 17))
        model.check()
        XCTAssertTrue(model.isActive)
        XCTAssertTrue(player.controller.seek(to: 100))
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertFalse(engine.isPlaying)
        XCTAssertEqual(model.state.segments.first?.completedRepetitions, 0)

        XCTAssertTrue(model.start(id))
        engine.currentTime = 15
        _ = player.controller.pause()
        model.check()
        XCTAssertEqual(model.phase, .paused)
    }

    func testChapterPlaylistTakesOverPractice() throws {
        model = player.chapterPlaylists.loopPractice
        model.attach(StudyFileStore<LoopPracticeState>(fileURL: url))
        model.connect(player: player)
        let id = try add()
        XCTAssertTrue(model.start(id))
        let candidates = player.chapterPlaylists.candidates(for: episode.id, player: player)
        let playlist = try XCTUnwrap(player.chapterPlaylists.create(name: "Lesson", candidates: candidates))
        XCTAssertTrue(player.chapterPlaylists.start(player: player, playlistID: playlist))
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(player.chapterPlaylists.isActive)
        XCTAssertNotNil(player.controller.chapterPlaylistFinishHandler)
        XCTAssertTrue(model.start(id))
        XCTAssertFalse(player.chapterPlaylists.isActive)
        XCTAssertTrue(model.isActive)
    }

    func testBatchCreationPersistenceNotesAndDeletion() throws {
        XCTAssertEqual(model.createFromChapters(trackID: episode.id, maximumLength: 60), 5)
        XCTAssertEqual(model.state.segments.map { $0.start }, [0, 60, 120, 180, 240])
        XCTAssertEqual(model.createFromChapters(trackID: episode.id, maximumLength: 60), 0)
        let id = try XCTUnwrap(model.state.segments.first?.id)
        XCTAssertTrue(model.setNote(id, note: "Listen for the greeting"))
        XCTAssertTrue(model.setCompleted(id, completed: true))
        model.move(id, by: 1)
        XCTAssertEqual(model.state.segments[1].id, id)

        let restored = LoopPracticeModel()
        restored.attach(StudyFileStore<LoopPracticeState>(fileURL: url))
        XCTAssertEqual(restored.state, model.state)

        var changed = try XCTUnwrap(model.state.segments.first(where: { $0.id == id }))
        changed.start = 2
        XCTAssertNotNil(model.save(changed))
        XCTAssertEqual(model.state.segments.first(where: { $0.id == id })?.completed, false)

        let copy = try XCTUnwrap(model.duplicate(id))
        XCTAssertTrue(model.delete(copy))
        XCTAssertTrue(model.undoDelete())
        XCTAssertTrue(model.state.segments.contains(where: { $0.id == copy }))
    }

    func testImportExportMapsSegmentsAndRejectsInvalidFiles() throws {
        let id = try add()
        XCTAssertTrue(model.setNote(id, note: "Repeat slowly"))
        let exported = directory.appendingPathComponent("export.json")
        XCTAssertTrue(model.exportSegments(to: exported, trackID: episode.id))
        XCTAssertEqual(model.importSegments(from: exported, into: other.id), 1)
        XCTAssertEqual(model.importSegments(from: exported, into: other.id), 0)
        let imported = try XCTUnwrap(model.state.segments.first(where: { $0.trackID == other.id }))
        XCTAssertNotEqual(imported.id, id)
        XCTAssertEqual(imported.note, "Repeat slowly")

        var invalid = LoopPracticeState()
        invalid.segments = [LoopPracticeSegment(trackID: episode.id, episodeTitle: "Lesson", title: "Too late", start: 290, end: 310)]
        try JSONEncoder().encode(invalid).write(to: exported)
        let before = model.state
        XCTAssertEqual(model.importSegments(from: exported, into: other.id), 0)
        XCTAssertEqual(model.state, before)
        XCTAssertNotNil(model.errorText)
        XCTAssertFalse(model.exportSegments(to: episode.url))
        XCTAssertEqual(try Data(contentsOf: episode.url), Data([1, 2, 3]))
    }

    func testInvalidRangesMissingAudioAndRepair() throws {
        var invalid = LoopPracticeSegment(trackID: episode.id, episodeTitle: episode.title, title: "Invalid", start: 20, end: 10)
        XCTAssertNil(model.save(invalid))
        invalid.start = 0
        invalid.end = 301
        XCTAssertNil(model.save(invalid))
        invalid.end = 10
        invalid.initialRate = 1.5
        invalid.finalRate = 1
        XCTAssertNil(model.save(invalid))
        XCTAssertTrue(model.state.segments.isEmpty)

        let id = try add()
        try FileManager.default.removeItem(at: episode.url)
        XCTAssertFalse(model.start(id))
        XCTAssertFalse(model.isActive)
        try Data([1, 2, 3]).write(to: episode.url)
        engine.missingURLs.insert(episode.url)
        XCTAssertFalse(model.start(id))
        XCTAssertFalse(model.isActive)
        XCTAssertNotNil(model.errorText)
        engine.missingURLs.remove(episode.url)

        var saved = LoopPracticeState()
        saved.segments = [
            LoopPracticeSegment(trackID: episode.id, episodeTitle: episode.title, title: "Shortened", start: 290, end: 320),
            LoopPracticeSegment(trackID: episode.id, episodeTitle: episode.title, title: "Beyond", start: 400, end: 420)
        ]
        try StudyFileStore<LoopPracticeState>(fileURL: url).save(saved)
        model.reload()
        for segment in saved.segments {
            XCTAssertFalse(model.start(segment.id))
            XCTAssertTrue(model.repair(segment.id))
        }
        XCTAssertEqual(model.state.segments[0].end, 300)
        XCTAssertEqual(model.state.segments[1].start, 299.5)
        XCTAssertEqual(model.state.segments[1].end, 300)
    }

    func testSaveFailureAndCorruptStorageRecovery() throws {
        let id = try add(gap: 0)
        let before = model.state
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        XCTAssertFalse(model.setNote(id, note: "Unsaved"))
        XCTAssertEqual(model.state, before)
        XCTAssertNotNil(model.errorText)

        try FileManager.default.removeItem(at: url)
        try Data("broken".utf8).write(to: url)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.start(id))
        XCTAssertFalse(model.setCompleted(id, completed: true))
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertTrue(model.state.segments.isEmpty)
        XCTAssertEqual(try Data(contentsOf: url.appendingPathExtension("corrupt")), Data("broken".utf8))
    }

    func testTimeParsingAndFormatting() throws {
        XCTAssertEqual(try PracticeTime.parse("1:02:03.5"), 3723.5, accuracy: 0.001)
        XCTAssertEqual(try PracticeTime.parse("0:12,250"), 12.25, accuracy: 0.001)
        XCTAssertEqual(PracticeTime.format(3723.5), "1:02:03.500")
        XCTAssertEqual(PracticeTime.format(59.9996), "1:00.000")
        XCTAssertThrowsError(try PracticeTime.parse("1:75"))
        XCTAssertThrowsError(try PracticeTime.parse("-2"))
    }

    func testCompletingPracticeWithMaximumSavedCountersDoesNotOverflow() throws {
        var segment = LoopPracticeSegment(trackID: episode.id, episodeTitle: episode.title, title: "Repeated", start: 10, end: 20)
        segment.repetitions = 1
        segment.completedRepetitions = Int.max
        segment.completedSessions = Int.max
        var state = LoopPracticeState()
        state.segments = [segment]
        state.selectedID = segment.id
        try StudyFileStore<LoopPracticeState>(fileURL: url).save(state)
        model.reload()

        XCTAssertTrue(model.start(segment.id))
        reachEnd()
        XCTAssertFalse(model.isActive)
        let saved = try XCTUnwrap(StudyFileStore<LoopPracticeState>(fileURL: url).load()?.segments.first)
        XCTAssertTrue(saved.completed)
        XCTAssertEqual(saved.completedRepetitions, Int.max)
        XCTAssertEqual(saved.completedSessions, Int.max)
    }
}
