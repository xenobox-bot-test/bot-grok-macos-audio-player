import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class RecordingComparisonTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var a: AudioTrack!
    private var b: AudioTrack!
    private var c: AudioTrack!
    private var model: RecordingComparisonModel!

    private var storeURL: URL { directory.appendingPathComponent("comparisons.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("recording-comparisons-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        a = AudioTrack(url: directory.appendingPathComponent("a.mp3"), title: "Original", duration: 300, kind: .podcast)
        b = AudioTrack(url: directory.appendingPathComponent("b.mp3"), title: "Edited", duration: 300, kind: .podcast)
        c = AudioTrack(url: directory.appendingPathComponent("c.mp3"), title: "Alternative", duration: 300, kind: .podcast)
        for track in [a!, b!, c!] {
            try Data([1, 2, 3]).write(to: track.url)
        }
        engine = StubAudioEngine()
        player = PlayerViewModel(
            library: [a, b, c],
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: engine),
            chapters: [
                Chapter(trackID: a.id, title: "Introduction", startTime: 10),
                Chapter(trackID: a.id, title: "Interview", startTime: 100),
                Chapter(trackID: a.id, title: "Repeated", startTime: 200),
                Chapter(trackID: a.id, title: "Repeated", startTime: 250),
                Chapter(trackID: b.id, title: "introduction", startTime: 20),
                Chapter(trackID: b.id, title: "Interview", startTime: 200),
                Chapter(trackID: b.id, title: "Repeated", startTime: 260)
            ]
        )
        player.chapterPlaylists.automaticMonitoring = false
        model = RecordingComparisonModel()
        model.attach(StudyFileStore<RecordingComparisonState>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func create() throws -> UUID {
        try XCTUnwrap(model.create(name: "Episode Versions", trackA: a.id, trackB: b.id))
    }

    func testCreationValidation() throws {
        XCTAssertNil(model.create(name: "Same", trackA: a.id, trackB: a.id))
        XCTAssertNil(model.create(name: " ", trackA: a.id, trackB: b.id))
        XCTAssertNil(model.create(name: "Missing", trackA: a.id, trackB: UUID()))
        let unknown = AudioTrack(url: directory.appendingPathComponent("unknown.mp3"), duration: 0)
        player.addToLibrary(unknown)
        XCTAssertNil(model.create(name: "Unknown", trackA: a.id, trackB: unknown.id))
        XCTAssertTrue(model.state.comparisons.isEmpty)
        let id = try create()
        XCTAssertEqual(model.state.selectedID, id)
    }

    func testPiecewiseAlignmentInBothDirections() throws {
        let id = try create()
        XCTAssertTrue(model.saveAnchor(RecordingAlignmentAnchor(timeA: 100, timeB: 160), in: id))
        XCTAssertTrue(model.saveAnchor(RecordingAlignmentAnchor(timeA: 20, timeB: 10), in: id))
        let comparison = try XCTUnwrap(model.state.selected)
        XCTAssertEqual(try comparison.mapped(20, from: .a), 10, accuracy: 0.0001)
        XCTAssertEqual(try comparison.mapped(60, from: .a), 85, accuracy: 0.0001)
        XCTAssertEqual(try comparison.mapped(85, from: .b), 60, accuracy: 0.0001)
        XCTAssertEqual(try comparison.mapped(120, from: .a), 180, accuracy: 0.0001)
        XCTAssertEqual(try comparison.mapped(15, from: .a), 5, accuracy: 0.0001)
        XCTAssertThrowsError(try comparison.mapped(5, from: .a))
        XCTAssertThrowsError(try comparison.mapped(.nan, from: .a))
        XCTAssertThrowsError(try comparison.mapped(-1, from: .b))
    }

    func testRejectsConflictingAndOutOfRangeAnchors() throws {
        let id = try create()
        let first = RecordingAlignmentAnchor(timeA: 20, timeB: 30, label: "Start")
        XCTAssertTrue(model.saveAnchor(first, in: id))
        XCTAssertFalse(model.saveAnchor(RecordingAlignmentAnchor(timeA: 30, timeB: 25), in: id))
        XCTAssertFalse(model.saveAnchor(RecordingAlignmentAnchor(timeA: 20, timeB: 40), in: id))
        XCTAssertFalse(model.saveAnchor(RecordingAlignmentAnchor(timeA: 300, timeB: 100), in: id))
        XCTAssertEqual(model.state.selected?.anchors, [first])

        var edited = first
        edited.timeB = 40
        XCTAssertTrue(model.saveAnchor(edited, in: id))
        XCTAssertEqual(model.state.selected?.anchors, [edited])
        XCTAssertTrue(model.removeAnchor(first.id, from: id))
        XCTAssertFalse(model.removeAnchor(first.id, from: id))
    }

    func testSuggestsAlignmentFromUniqueMatchingChapters() throws {
        let id = try create()
        XCTAssertTrue(model.alignFromChapters(id))
        let anchors = try XCTUnwrap(model.state.selected).anchors
        XCTAssertEqual(anchors.map(\.timeA), [10, 100])
        XCTAssertEqual(anchors.map(\.timeB), [20, 200])

        let other = try XCTUnwrap(model.create(name: "No Chapters", trackA: a.id, trackB: c.id))
        XCTAssertFalse(model.alignFromChapters(other))
        XCTAssertNotNil(model.errorText)
    }

    func testSwitchingPreservesPositionAndPauseState() throws {
        let id = try create()
        XCTAssertTrue(model.saveAnchor(RecordingAlignmentAnchor(timeA: 0, timeB: 10), in: id))
        XCTAssertTrue(model.play(id, side: .a, at: 30))
        XCTAssertEqual(player.currentTrack?.id, a.id)
        XCTAssertTrue(model.switchSide(id, to: .b))
        XCTAssertEqual(player.currentTrack?.id, b.id)
        XCTAssertEqual(player.currentTime, 40, accuracy: 0.001)
        XCTAssertTrue(player.isPlaying)

        model.togglePause()
        XCTAssertFalse(player.isPlaying)
        XCTAssertTrue(model.switchSide(id, to: .a))
        XCTAssertEqual(player.currentTrack?.id, a.id)
        XCTAssertEqual(player.currentTime, 30, accuracy: 0.001)
        XCTAssertFalse(player.isPlaying)

        XCTAssertTrue(model.switchSide(id, to: .b))
        XCTAssertTrue(model.play(id, side: .a, at: 295))
        XCTAssertFalse(model.switchSide(id, to: .b))
        XCTAssertEqual(player.currentTrack?.id, a.id)
        XCTAssertNotNil(model.errorText)
    }

    func testDifferencesPersistenceAndExport() throws {
        let id = try create()
        XCTAssertTrue(model.saveAnchor(RecordingAlignmentAnchor(timeA: 0, timeB: 5), in: id))
        let later = RecordingDifference(timeA: 80, kind: .sound, note: "Background noise\nOnly in original")
        let earlier = RecordingDifference(timeA: 20, kind: .content, note: "  Removed sentence  ")
        XCTAssertTrue(model.saveDifference(later, in: id))
        XCTAssertTrue(model.saveDifference(earlier, in: id))
        XCTAssertEqual(model.state.selected?.differences.map(\.id), [earlier.id, later.id])
        XCTAssertEqual(model.state.selected?.differences.first?.note, "Removed sentence")
        XCTAssertTrue(model.setResolved(true, differenceID: earlier.id, in: id))
        XCTAssertTrue(model.setPreference(.b, for: id))
        XCTAssertTrue(model.playDifference(later.id, in: id, side: .b))
        XCTAssertEqual(player.currentTime, 85, accuracy: 0.001)
        model.stop()

        let restored = RecordingComparisonModel()
        restored.attach(StudyFileStore<RecordingComparisonState>(fileURL: storeURL))
        restored.connect(player: player)
        XCTAssertEqual(restored.state, model.state)
        XCTAssertTrue(restored.resume(id))
        XCTAssertEqual(player.currentTrack?.id, b.id)
        XCTAssertEqual(player.currentTime, 85, accuracy: 0.001)
        restored.stop()

        let output = directory.appendingPathComponent("report.md")
        XCTAssertTrue(model.exportReport(id, to: output))
        let report = try String(contentsOf: output, encoding: .utf8)
        XCTAssertTrue(report.contains("Preferred recording: B"))
        XCTAssertTrue(report.contains("Removed sentence"))
        XCTAssertTrue(report.contains("[Sound, Open]"))
        XCTAssertFalse(model.exportReport(id, to: a.url))
        XCTAssertEqual(try Data(contentsOf: a.url), Data([1, 2, 3]))
    }

    func testInvalidDifferencesAndReplacementUndo() throws {
        let id = try create()
        XCTAssertFalse(model.saveDifference(RecordingDifference(timeA: 10, kind: .other, note: " \n "), in: id))
        XCTAssertFalse(model.saveDifference(RecordingDifference(timeA: 300, kind: .other, note: "End"), in: id))
        XCTAssertFalse(model.saveDifference(RecordingDifference(timeA: 10, kind: .other, note: String(repeating: "x", count: 2001)), in: id))
        let difference = RecordingDifference(timeA: 10, kind: .timing, note: "Delayed start")
        XCTAssertTrue(model.saveDifference(difference, in: id))
        XCTAssertFalse(model.replaceRecording(id, side: .a, with: b.id))
        XCTAssertTrue(model.replaceRecording(id, side: .b, with: c.id))
        XCTAssertEqual(model.state.selected?.trackB, c.id)
        XCTAssertEqual(model.state.selected?.differences.count, 1)
        XCTAssertTrue(model.replaceRecording(id, side: .a, with: b.id))
        XCTAssertTrue(model.state.selected?.differences.isEmpty == true)
        model.undo()
        XCTAssertEqual(model.state.selected?.trackA, a.id)
        XCTAssertEqual(model.state.selected?.differences.map(\.id), [difference.id])

        XCTAssertTrue(model.delete(id))
        XCTAssertTrue(model.state.comparisons.isEmpty)
        model.undo()
        XCTAssertEqual(model.state.selected?.id, id)
    }

    func testMissingFilesAndPlaybackInterruptions() throws {
        let id = try create()
        try FileManager.default.removeItem(at: b.url)
        XCTAssertFalse(model.play(id, side: .b, at: 0))
        XCTAssertFalse(model.isActive)
        XCTAssertNotNil(model.errorText)

        XCTAssertTrue(model.play(id, side: .a, at: 0))
        XCTAssertFalse(model.seek(to: 300))
        XCTAssertTrue(model.seek(to: 15))
        XCTAssertTrue(player.playFromLibrary(trackID: c.id))
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(player.isPlaying)

        XCTAssertTrue(model.play(id, side: .a, at: 0))
        player.controller.trackDidFinish()
        XCTAssertFalse(model.isActive)
        XCTAssertNil(player.controller.chapterPlaylistFinishHandler)

        XCTAssertTrue(model.play(id, side: .a, at: 0))
        let cue = player.chapterPlaylists.cueAlbums
        cue.connect(player: player)
        let cueID = try XCTUnwrap(cue.createFromLibrary(c.id))
        XCTAssertTrue(cue.resume(cueID))
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(model.play(id, side: .a, at: 0))
        XCTAssertFalse(cue.isActive)
    }

    func testStorageRecoveryAndFailedWrites() throws {
        let id = try create()
        let corrupt = Data("broken".utf8)
        try corrupt.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.rename(id, to: "Blocked"))
        XCTAssertEqual(try Data(contentsOf: storeURL), corrupt)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertEqual(try Data(contentsOf: storeURL.appendingPathExtension("corrupt")), corrupt)

        let blocker = directory.appendingPathComponent("blocker")
        try Data([1]).write(to: blocker)
        let failing = RecordingComparisonModel()
        failing.connect(player: player)
        failing.attach(StudyFileStore<RecordingComparisonState>(fileURL: blocker.appendingPathComponent("data.json")))
        XCTAssertNil(failing.create(name: "Cannot Save", trackA: a.id, trackB: b.id))
        XCTAssertTrue(failing.state.comparisons.isEmpty)
        XCTAssertNotNil(failing.errorText)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = player.chapterPlaylists.recordingComparisons
        attached.connect(player: player)
        let attachedID = try XCTUnwrap(attached.create(name: "Attached", trackA: a.id, trackB: b.id))
        let saved = try StudyFileStore<RecordingComparisonState>(
            fileURL: directory.appendingPathComponent("chapters-recording-comparisons.json")
        ).load()
        XCTAssertEqual(saved?.comparisons.first?.id, attachedID)
    }

    func testTimeParsingAndFormatting() throws {
        XCTAssertEqual(try RecordingComparison.parseTime("12.5"), 12.5)
        XCTAssertEqual(try RecordingComparison.parseTime("2:03"), 123)
        XCTAssertEqual(try RecordingComparison.parseTime("1:02:03.5"), 3723.5)
        XCTAssertEqual(RecordingComparison.format(3723.5), "1:02:03.5")
        XCTAssertEqual(RecordingComparison.format(0), "0:00.0")
        for invalid in ["", "-1", "1:60", "1::2", "nan", "1.2:03", "1:2:3:4", "10000001"] {
            XCTAssertThrowsError(try RecordingComparison.parseTime(invalid), invalid)
        }
    }

    func testSleepTimerStopsComparisonAndPreservesPosition() throws {
        let id = try create()
        XCTAssertTrue(model.play(id, side: .a, at: 20))
        player.controller.startSleepTimer(duration: 10)
        engine.currentTime = 30
        XCTAssertTrue(player.controller.advanceSleepTimer(by: 10))
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(model.state.selected?.position, 30)
        XCTAssertNil(player.controller.chapterPlaylistFinishHandler)

        XCTAssertTrue(model.play(id, side: .b, at: 250))
        engine.currentTime = 280
        model.check()
        player.controller.startSleepTimerAtEndOfTrack()
        player.controller.trackDidFinish()
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(model.state.selected?.side, .b)
        XCTAssertEqual(model.state.selected?.position, 280)

        let restored = RecordingComparisonModel()
        restored.attach(StudyFileStore<RecordingComparisonState>(fileURL: storeURL))
        restored.connect(player: player)
        XCTAssertEqual(restored.state, model.state)

        XCTAssertTrue(model.play(id, side: .a, at: 0))
        player.controller.trackDidFinish()
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(model.state.selected?.position, 0)
    }

    func testUnchangedEditorTimesPreserveExactAlignment() throws {
        let id = try create()
        let anchor = RecordingAlignmentAnchor(timeA: 12.3456, timeB: 22.9876)
        XCTAssertTrue(model.saveAnchor(anchor, in: id))
        let displayed = RecordingComparison.format(anchor.timeA)
        XCTAssertEqual(try recordingEditedTime(displayed, original: anchor.timeA), anchor.timeA)
        XCTAssertEqual(try recordingEditedTime("13.25", original: anchor.timeA), 13.25)
        XCTAssertEqual(try recordingEditedTime(displayed, original: nil), try RecordingComparison.parseTime(displayed))
        XCTAssertThrowsError(try recordingEditedTime("-1", original: anchor.timeA))

        XCTAssertEqual(try audioToolEditedTime(audioToolTimeField(12.3456), original: 12.3456), 12.3456)
        let original = AudioToolSegment(track: a, start: 1.2345, end: 299.9996)
        let unchanged = try audioToolEditedSegment(
            player: player, original: original, trackID: a.id,
            start: audioToolTimeField(original.start), end: audioToolTimeField(original.end)
        )
        XCTAssertEqual(unchanged, original)
        let changed = try audioToolEditedSegment(
            player: player, original: original, trackID: a.id,
            start: "5", end: audioToolTimeField(original.end)
        )
        XCTAssertEqual(changed.start, 5)
        XCTAssertEqual(changed.end, original.end)
        let replaced = try audioToolEditedSegment(
            player: player, original: original, trackID: b.id, start: "2", end: "20"
        )
        XCTAssertEqual(replaced.trackID, b.id)
        XCTAssertThrowsError(try audioToolEditedSegment(
            player: player, original: original, trackID: UUID(),
            start: audioToolTimeField(original.start), end: audioToolTimeField(original.end)
        ))
    }
}
