import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class AudioIntervalTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: AudioIntervalModel!

    private var storeURL: URL { directory.appendingPathComponent("intervals.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("audio-intervals-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        tracks = [100.0, 30.0].enumerated().map { index, duration in
            AudioTrack(url: directory.appendingPathComponent("\(index).mp3"),
                       title: "Episode \(index + 1)", duration: duration, kind: .podcast)
        }
        for track in tracks { try Data([1, 2, 3]).write(to: track.url) }
        engine = StubAudioEngine()
        player = PlayerViewModel(
            library: tracks,
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: engine)
        )
        player.chapterPlaylists.automaticMonitoring = false
        model = AudioIntervalModel()
        model.attach(StudyFileStore<AudioProjectState<AudioIntervalProgram>>(fileURL: storeURL))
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
        var program = try AudioIntervalProgram(name: "Morning Intervals", track: tracks[0])
        try program.configure(.warmup, phase: AudioIntervalPhase(
            enabled: true, audio: AudioToolSegment(track: tracks[0], start: 0, end: 5),
            duration: 5, instruction: "Warm up"))
        try program.configure(.work, phase: AudioIntervalPhase(
            enabled: true, audio: AudioToolSegment(track: tracks[0], start: 10, end: 20),
            duration: 25, instruction: "Move"))
        try program.configure(.rest, phase: AudioIntervalPhase(
            enabled: true, audio: AudioToolSegment(track: tracks[1], start: 0, end: 10),
            duration: 10, instruction: "Breathe"))
        try program.configure(.cooldown, phase: AudioIntervalPhase(
            enabled: true, audio: AudioToolSegment(track: tracks[1], start: 20, end: 30),
            duration: 10, instruction: "Relax"))
        try program.setRounds(2, skipFinalRest: true)
        return try XCTUnwrap(model.add(program))
    }

    private func program() throws -> AudioIntervalProgram {
        try XCTUnwrap(model.state.selected)
    }

    private func finishCurrentSegment() {
        guard let value = model.state.selected, let cursor = try? value.playbackCursor() else {
            XCTFail("No current interval")
            return
        }
        engine.currentTime = cursor.segment.end
        model.check()
    }

    func testScheduleAndRepeatedAudio() throws {
        let id = try create()
        let initial = try program()
        XCTAssertEqual(initial.steps.map(\.kind), [.warmup, .work, .rest, .work, .cooldown])
        XCTAssertEqual(initial.totalDuration, 75, accuracy: 0.001)
        XCTAssertEqual(initial.work.cycleCount, 3)
        XCTAssertEqual(initial.work.segment(cycle: 2).end, 15, accuracy: 0.001)

        XCTAssertTrue(model.play(id))
        finishCurrentSegment()
        XCTAssertEqual(try program().currentStep?.kind, .work)
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)
        finishCurrentSegment()
        XCTAssertEqual(try program().cycleIndex, 1)
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)
        finishCurrentSegment()
        XCTAssertEqual(try program().cycleIndex, 2)
        finishCurrentSegment()
        XCTAssertEqual(try program().currentStep?.kind, .rest)
        XCTAssertEqual(player.currentTrack?.id, tracks[1].id)
        XCTAssertEqual(try program().elapsedDuration, 30, accuracy: 0.001)

        finishCurrentSegment()
        finishCurrentSegment()
        finishCurrentSegment()
        finishCurrentSegment()
        XCTAssertEqual(try program().currentStep?.kind, .cooldown)
        finishCurrentSegment()

        let finished = try program()
        XCTAssertTrue(finished.finished)
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(finished.history.count, 1)
        XCTAssertEqual(finished.history.first?.completedSteps, 5)
        XCTAssertEqual(finished.remainingDuration, 0, accuracy: 0.001)
        XCTAssertFalse(model.seek(id, to: 21))

        XCTAssertTrue(model.play(id))
        XCTAssertEqual(try program().stepIndex, 0)
        XCTAssertEqual(try program().history.count, 1)
    }

    func testPauseSkipAndRestore() throws {
        let id = try create()
        XCTAssertTrue(model.edit(id) { $0.pauseBetweenSteps = true })
        XCTAssertTrue(model.play(id))
        finishCurrentSegment()
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(try program().stepIndex, 1)

        XCTAssertTrue(model.play(id))
        engine.currentTime = 14
        model.check()
        model.togglePause()
        XCTAssertFalse(model.isPlaying)
        model.stop()

        let restored = AudioIntervalModel()
        restored.attach(StudyFileStore<AudioProjectState<AudioIntervalProgram>>(fileURL: storeURL))
        restored.connect(player: player)
        XCTAssertEqual(restored.state, model.state)
        XCTAssertFalse(restored.isActive)

        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 14, accuracy: 0.001)
        XCTAssertFalse(model.seek(id, to: 20))
        XCTAssertTrue(model.seek(id, to: 16))
        model.stop()

        XCTAssertTrue(model.edit(id) { try $0.jump(to: 3) })
        XCTAssertTrue(model.edit(id) { try $0.skipCurrent() })
        XCTAssertEqual(try program().currentStep?.kind, .cooldown)
        XCTAssertTrue(model.edit(id) { try $0.skipCurrent() })
        let finished = try program()
        XCTAssertTrue(finished.finished)
        XCTAssertEqual(finished.history.last?.skippedSteps, 5)
        XCTAssertFalse(model.edit(id) { try $0.skipCurrent() })

        let record = try XCTUnwrap(finished.history.last)
        XCTAssertFalse(model.edit(id) { try $0.rate(record.id, effort: 0) })
        XCTAssertFalse(model.edit(id) { try $0.rate(record.id, effort: 11) })
        XCTAssertTrue(model.edit(id) { try $0.rate(record.id, effort: 7) })
        XCTAssertEqual(try program().history.last?.effort, 7)
        XCTAssertTrue(model.edit(id) { try $0.removeHistory(record.id) })
        XCTAssertTrue(try program().history.isEmpty)
    }

    func testConfigurationValidationAndScaling() throws {
        let id = try create()
        let before = try program()
        XCTAssertFalse(model.edit(id) { try $0.setRounds(0, skipFinalRest: true) })
        XCTAssertFalse(model.edit(id) { try $0.setRounds(51, skipFinalRest: true) })
        XCTAssertFalse(model.edit(id) { try $0.jump(to: 99) })
        XCTAssertFalse(model.edit(id) { try $0.scaleDurations(to: .infinity) })

        var disabled = before.work
        disabled.enabled = false
        let disabledWork = disabled
        XCTAssertFalse(model.edit(id) { try $0.configure(.work, phase: disabledWork) })

        var tiny = before.work
        tiny.duration = 10.05
        let tinyWork = tiny
        XCTAssertFalse(model.edit(id) { try $0.configure(.work, phase: tinyWork) })

        var tooMany = before.work
        tooMany.audio = AudioToolSegment(track: tracks[0], start: 0, end: 1)
        tooMany.duration = 201
        let repeated = tooMany
        XCTAssertFalse(model.edit(id) { try $0.configure(.work, phase: repeated) })
        XCTAssertEqual(try program(), before)

        XCTAssertTrue(model.edit(id) { try $0.scaleDurations(to: 150) })
        XCTAssertEqual(try program().totalDuration, 150, accuracy: 0.001)
        XCTAssertTrue(model.edit(id) { try $0.setRounds(1, skipFinalRest: false) })
        XCTAssertEqual(try program().steps.map(\.kind), [.warmup, .work, .rest, .cooldown])

        let summary = String(decoding: try program().summaryData(), as: UTF8.self)
        XCTAssertTrue(summary.contains("Morning Intervals"))
        XCTAssertTrue(summary.contains("Breathe"))
        model.undo()
        XCTAssertEqual(try program().rounds, 2)
    }

    func testMissingAudioRepairExportAndRecovery() throws {
        let id = try create()
        try FileManager.default.removeItem(at: tracks[0].url)
        XCTAssertFalse(model.play(id))
        XCTAssertNotNil(model.errorText)
        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(trackID: self.tracks[0].id, with: self.tracks[1]) })
        XCTAssertTrue(try program().steps.allSatisfy { $0.phase.audio.trackID == tracks[1].id })
        XCTAssertTrue(model.play(id))
        model.stop()

        let output = directory.appendingPathComponent("program.txt")
        XCTAssertTrue(model.export(id, to: output) { $0.summaryData() })
        XCTAssertFalse(model.export(id, to: storeURL) { $0.summaryData() })

        let corrupt = Data("broken".utf8)
        try corrupt.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.play(id))
        XCTAssertEqual(try Data(contentsOf: storeURL), corrupt)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertTrue(model.state.projects.isEmpty)
        XCTAssertEqual(try Data(contentsOf: storeURL.appendingPathExtension("corrupt")), corrupt)

        let blocker = directory.appendingPathComponent("blocker")
        try Data([1]).write(to: blocker)
        let failing = AudioIntervalModel()
        failing.attach(StudyFileStore<AudioProjectState<AudioIntervalProgram>>(
            fileURL: blocker.appendingPathComponent("data.json")
        ))
        XCTAssertNil(failing.add(try AudioIntervalProgram(name: "Cannot Save", track: tracks[1])))
        XCTAssertTrue(failing.state.projects.isEmpty)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = player.audioIntervals
        attached.connect(player: player)
        let attachedID = try XCTUnwrap(attached.add(try AudioIntervalProgram(name: "Attached", track: tracks[1])))
        let saved = try StudyFileStore<AudioProjectState<AudioIntervalProgram>>(
            fileURL: directory.appendingPathComponent("chapters-audio-intervals.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attachedID)
    }

    func testMutualExclusion() throws {
        let id = try create()
        let errata = player.podcastErrata
        errata.connect(player: player)
        let errataID = try XCTUnwrap(errata.add(try PodcastErrataProject(name: "Episode", track: tracks[1])))
        XCTAssertTrue(model.play(id))
        XCTAssertTrue(errata.play(errataID))
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(model.play(id))
        XCTAssertFalse(errata.isActive)
        XCTAssertTrue(player.playFromLibrary(trackID: tracks[1].id))
        XCTAssertFalse(model.isActive)
    }

    func testOverflowingSavedProgressFailsLoadingAndCanBeRecovered() throws {
        _ = try create()
        let original = try Data(contentsOf: storeURL)
        for key in ["completedSteps", "skippedSteps"] {
            var object = try XCTUnwrap(JSONSerialization.jsonObject(with: original) as? [String: Any])
            var projects = try XCTUnwrap(object["projects"] as? [[String: Any]])
            projects[0][key] = Int.max
            projects[0][key == "completedSteps" ? "skippedSteps" : "completedSteps"] = 1
            object["projects"] = projects
            let corrupt = try JSONSerialization.data(withJSONObject: object)
            try corrupt.write(to: storeURL)
            model.reload()
            XCTAssertTrue(model.loadFailed)
            XCTAssertEqual(try Data(contentsOf: storeURL), corrupt)
        }
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertTrue(model.state.projects.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: storeURL.appendingPathExtension("corrupt").path))
    }
}
