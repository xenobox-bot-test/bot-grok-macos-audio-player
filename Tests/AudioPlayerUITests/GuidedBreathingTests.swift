import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class GuidedBreathingTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: GuidedBreathingModel!

    private var storeURL: URL { directory.appendingPathComponent("guided-breathing.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("guided-breathing-\(UUID().uuidString)", isDirectory: true)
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
        model = GuidedBreathingModel()
        model.attach(StudyFileStore<AudioProjectState<GuidedBreathingProject>>(fileURL: storeURL))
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
        try XCTUnwrap(model.add(try GuidedBreathingProject(name: "Test episode", track: tracks[0])))
    }

    private func project() throws -> GuidedBreathingProject {
        try XCTUnwrap(model.state.selected)
    }

    func testPhasesPauseBetweenCyclesAndRecordCompletion() throws {
        let id = try create()
        XCTAssertTrue(model.edit(id) {
            try $0.configure(pattern: BreathingPattern(inhale: 2, holdFull: 1, exhale: 3, holdEmpty: 0),
                             cycles: 2, audioStart: 10, pauseBetweenCycles: true, intention: " Relax ")
        })
        XCTAssertEqual(try project().intention, "Relax")
        XCTAssertEqual(try project().steps.count, 6)
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)

        engine.currentTime = 11
        model.check()
        XCTAssertEqual(try project().breathSize, 0.5, accuracy: 0.001)

        engine.currentTime = 12
        model.check()
        XCTAssertEqual(try project().currentStep?.kind, .holdFull)
        XCTAssertEqual(try project().breathSize, 1, accuracy: 0.001)

        engine.currentTime = 13
        model.check()
        XCTAssertEqual(try project().currentStep?.kind, .exhale)

        engine.currentTime = 16
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(try project().currentStep?.cycle, 2)
        XCTAssertTrue(try project().history.isEmpty)

        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 16, accuracy: 0.001)
        for end in [18.0, 19.0, 22.0] {
            engine.currentTime = end
            model.check()
        }
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(try project().finished)
        XCTAssertEqual(try project().history.count, 1)
        XCTAssertEqual(try project().history.first?.duration, 12)

        let restored = GuidedBreathingModel()
        restored.attach(StudyFileStore<AudioProjectState<GuidedBreathingProject>>(fileURL: storeURL))
        XCTAssertEqual(restored.state, model.state)

        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)
        XCTAssertFalse(try project().finished)
        XCTAssertEqual(try project().history.count, 1)
    }

    func testAudioRepeatsAtPhaseBoundaryAndSeekingChangesCycles() throws {
        let short = tracks[1]
        let id = try XCTUnwrap(model.add(try GuidedBreathingProject(name: "Short", track: short)))
        XCTAssertTrue(model.edit(id) {
            try $0.configure(pattern: BreathingPreset.box.pattern, cycles: 2,
                             audioStart: 22, pauseBetweenCycles: false, intention: "")
        })
        let steps = try project().steps
        XCTAssertEqual(steps.map(\.start), [22, 26, 22, 26, 22, 26, 22, 26])
        XCTAssertEqual(steps.map(\.end), [26, 30, 26, 30, 26, 30, 26, 30])

        XCTAssertTrue(model.play(id))
        engine.currentTime = 26
        model.check()
        engine.currentTime = 30
        model.check()
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(player.currentTime, 22, accuracy: 0.001)
        XCTAssertEqual(try project().currentStep?.kind, .exhale)

        XCTAssertTrue(model.seek(id, to: 23))
        XCTAssertEqual(try project().currentStep?.kind, .exhale)
        XCTAssertTrue(model.edit(id) { try $0.move(toCycle: 2) })
        XCTAssertEqual(try project().currentStep?.cycle, 2)
        XCTAssertFalse(model.edit(id) { try $0.move(toCycle: 3) })

        for invalid in [-1.0, 30.0, 5.0, Double.nan, Double.infinity] {
            XCTAssertFalse(model.seek(id, to: invalid))
        }
    }

    func testValidationFittingAndReplacement() throws {
        let id = try create()
        let before = try project()
        let invalidPatterns = [
            BreathingPattern(inhale: 0, holdFull: 0, exhale: 4, holdEmpty: 0),
            BreathingPattern(inhale: 4, holdFull: 0.5, exhale: 4, holdEmpty: 0),
            BreathingPattern(inhale: 4, holdFull: 0, exhale: 31, holdEmpty: 0),
            BreathingPattern(inhale: .nan, holdFull: 0, exhale: 4, holdEmpty: 0)
        ]
        for pattern in invalidPatterns {
            XCTAssertFalse(model.edit(id) {
                try $0.configure(pattern: pattern, cycles: 1, audioStart: 0,
                                 pauseBetweenCycles: false, intention: "")
            })
        }
        XCTAssertFalse(model.edit(id) {
            try $0.configure(pattern: BreathingPreset.box.pattern, cycles: 0, audioStart: 0,
                             pauseBetweenCycles: false, intention: "")
        })
        XCTAssertEqual(try project(), before)

        XCTAssertTrue(model.edit(id) {
            try $0.configure(pattern: BreathingPreset.relaxing.pattern, cycles: 10,
                             audioStart: 25, pauseBetweenCycles: false, intention: "")
        })
        let short = tracks[1]
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: short, removeOutOfRange: false) })
        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: short, removeOutOfRange: true) })
        XCTAssertEqual(try project().audioStart, 0)
        XCTAssertTrue(model.edit(id) { try $0.fitCyclesToAudio() })
        XCTAssertEqual(try project().cycles, 3)
        model.undo()
        XCTAssertEqual(try project().cycles, 10)

        let tiny = AudioTrack(url: directory.appendingPathComponent("tiny.mp3"),
                              title: "Tiny", duration: 1, kind: .podcast)
        XCTAssertThrowsError(try GuidedBreathingProject(name: "Tiny", track: tiny))
    }

    func testHistoryReviewAndTransfer() throws {
        let id = try create()
        XCTAssertTrue(model.edit(id) {
            try $0.importText(Data("1 | 0 | 1 | 0 | 1".utf8))
        })
        XCTAssertTrue(model.play(id))
        engine.currentTime = 1
        model.check()
        engine.currentTime = 2
        model.check()
        let record = try XCTUnwrap(try project().history.first)
        XCTAssertTrue(model.edit(id) { try $0.review(record.id, comfort: 4, reflection: "=Calm") })
        XCTAssertFalse(model.edit(id) { try $0.review(record.id, comfort: 6, reflection: "") })

        let csv = String(decoding: try project().csvData(), as: UTF8.self)
        XCTAssertTrue(csv.contains("\"'=Calm\""))
        let json = try project().documentData()

        XCTAssertTrue(model.edit(id) { try $0.importDocument(json, mergingHistory: true) })
        XCTAssertEqual(try project().history.count, 1)
        XCTAssertTrue(model.edit(id) { try $0.removeHistory(record.id) })
        XCTAssertTrue(try project().history.isEmpty)
        XCTAssertTrue(model.edit(id) { try $0.importDocument(json, mergingHistory: false) })
        XCTAssertEqual(try project().history.first?.comfort, 4)

        var copy = try GuidedBreathingProject(name: "Copy", track: tracks[0])
        try copy.importText(try project().textData())
        XCTAssertEqual(copy.pattern, try project().pattern)
        XCTAssertEqual(copy.cycles, 1)

        let before = try project()
        var document = try JSONDecoder().decode(GuidedBreathingDocument.self, from: json)
        document.version = 2
        let future = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(future, mergingHistory: false) })
        XCTAssertFalse(model.edit(id) { try $0.importText(Data("4 | 0 | 6 | 0 | 101".utf8)) })
        XCTAssertFalse(model.edit(id) { try $0.importText(Data([0xFF])) })
        XCTAssertEqual(try project(), before)
        XCTAssertFalse(model.export(id, to: storeURL) { try $0.documentData() })
    }

    func testRecoveryPersistenceAndMutualExclusion() throws {
        let id = try create()
        let otherModel = player.contentWarnings
        otherModel.connect(player: player)
        let other = try XCTUnwrap(otherModel.add(try ContentWarningProject(name: "Warnings", track: tracks[1])))
        XCTAssertTrue(model.play(id))
        engine.currentTime = 3
        model.check()
        XCTAssertTrue(otherModel.play(other))
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(try project().position, 3, accuracy: 0.001)

        XCTAssertTrue(model.play(id))
        XCTAssertFalse(otherModel.isActive)
        model.togglePause()
        XCTAssertTrue(model.isActive)
        XCTAssertFalse(model.isPlaying)
        model.togglePause()
        XCTAssertTrue(model.isPlaying)
        model.stop()

        let restored = GuidedBreathingModel()
        restored.attach(StudyFileStore<AudioProjectState<GuidedBreathingProject>>(fileURL: storeURL))
        XCTAssertEqual(restored.state, model.state)

        try FileManager.default.removeItem(at: tracks[0].url)
        XCTAssertFalse(model.play(id))
        XCTAssertNotNil(model.errorText)
        try Data([1, 2, 3]).write(to: tracks[0].url)

        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: storeURL)) as? [String: Any])
        var projects = try XCTUnwrap(object["projects"] as? [Any])
        projects.append(projects[0])
        projects.append(["damaged": true])
        object["projects"] = projects
        let partial = try JSONSerialization.data(withJSONObject: object)
        try partial.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.play(id))
        XCTAssertFalse(model.edit(id) { $0.name = "Blocked" })
        XCTAssertTrue(model.salvageUnreadableData())
        XCTAssertEqual(model.state.projects.map(\.id), [id])
        XCTAssertEqual(try Data(contentsOf: storeURL.appendingPathExtension("corrupt")), partial)

        let broken = Data("broken".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.salvageUnreadableData())
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertTrue(model.state.projects.isEmpty)
        XCTAssertEqual(try Data(contentsOf: storeURL.appendingPathExtension("corrupt")), broken)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attachedID = try XCTUnwrap(player.guidedBreathing.add(
            try GuidedBreathingProject(name: "Attached", track: tracks[1])
        ))
        let saved = try StudyFileStore<AudioProjectState<GuidedBreathingProject>>(
            fileURL: directory.appendingPathComponent("chapters-guided-breathing.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attachedID)
    }
}
