import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastTutorialTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: PodcastTutorialModel!

    private var storeURL: URL { directory.appendingPathComponent("podcast-tutorial.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("podcast-tutorial-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        tracks = [100.0, 30.0, 0.0].enumerated().map { index, duration in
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
        model = PodcastTutorialModel()
        model.attach(StudyFileStore<AudioProjectState<PodcastTutorialProject>>(fileURL: storeURL))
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
        try XCTUnwrap(model.add(try PodcastTutorialProject(name: "Tutorial", track: tracks[0])))
    }

    private func project() throws -> PodcastTutorialProject {
        try XCTUnwrap(model.state.selected)
    }

    func testPrerequisitesMaterialsAndCascadingReopen() throws {
        let id = try create()
        let first = TutorialStep(title: "Prepare", start: 0, end: 10, handsOnMinutes: 2, materials: ["Paper", " paper "])
        let second = TutorialStep(title: "Fold", start: 20, end: 30, handsOnMinutes: 3,
                                  prerequisites: [first.id], materials: ["PAPER", "Ruler"])
        let third = TutorialStep(title: "Finish", start: 40, end: 50, prerequisites: [second.id])
        XCTAssertTrue(model.edit(id) {
            try $0.save(first)
            try $0.save(second)
            try $0.save(third)
        })
        XCTAssertEqual(try project().materials.count, 2)
        XCTAssertEqual(try project().steps[0].materials, ["Paper"])
        XCTAssertTrue(try project().readySteps.isEmpty)
        XCTAssertFalse(model.play(id))
        XCTAssertFalse(model.edit(id) { try $0.complete(second.id) })

        XCTAssertTrue(model.edit(id) { try $0.setMaterial(PodcastTutorialProject.materialKey("paper"), prepared: true) })
        XCTAssertEqual(try project().readySteps.map(\.id), [first.id])
        XCTAssertTrue(model.edit(id) { try $0.complete(first.id, result: "  Cut the paper  ") })
        XCTAssertEqual(try project().steps[0].result, "Cut the paper")
        XCTAssertEqual(try project().currentStepID, second.id)
        XCTAssertTrue(model.edit(id) {
            try $0.prepareAllMaterials()
            try $0.complete(second.id)
            try $0.complete(third.id)
        })
        XCTAssertEqual(try project().progress, 1)
        XCTAssertEqual(try project().remainingMinutes, 0)
        XCTAssertTrue(try project().finished)

        XCTAssertTrue(model.edit(id) { try $0.reopen(first.id) })
        XCTAssertEqual(try project().completedCount, 0)
        XCTAssertEqual(try project().currentStepID, first.id)
        model.undo()
        XCTAssertEqual(try project().completedCount, 3)
        XCTAssertTrue(model.edit(id) { try $0.resetProgress() })
        XCTAssertEqual(try project().completedCount, 0)
        XCTAssertTrue(try project().preparedMaterials.isEmpty)
    }

    func testPlaybackPausesSkipsAndStopsAtBlockedSteps() throws {
        let id = try create()
        XCTAssertFalse(model.play(id))
        let first = TutorialStep(title: "One", start: 0, end: 10)
        let second = TutorialStep(title: "Two", start: 20, end: 30)
        let third = TutorialStep(title: "Three", start: 40, end: 50, materials: ["Glue"])
        let fourth = TutorialStep(title: "Four", start: 60, end: 70)
        XCTAssertTrue(model.edit(id) {
            try $0.save(first)
            try $0.save(second)
            try $0.save(third)
            try $0.save(fourth)
            try $0.complete(second.id)
        })
        XCTAssertTrue(model.edit(id, undo: false) { try $0.select(first.id) })
        XCTAssertTrue(model.play(id))
        engine.currentTime = 10
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(try project().currentStepID, third.id)

        XCTAssertFalse(model.play(id))
        XCTAssertTrue(model.edit(id) {
            try $0.prepareAllMaterials()
            try $0.configure(pauseAfterStep: false, skipCompleted: true)
        })
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 40, accuracy: 0.001)
        engine.currentTime = 50
        model.check()
        XCTAssertTrue(model.isActive)
        XCTAssertEqual(player.currentTime, 60, accuracy: 0.001)
        XCTAssertFalse(model.seek(id, to: 55))
        engine.currentTime = 70
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(try project().finished)

        XCTAssertTrue(model.edit(id, undo: false) { try $0.select(second.id) })
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 20, accuracy: 0.001)
    }

    func testInvalidChangesLeaveTutorialUnchanged() throws {
        let id = try create()
        let first = TutorialStep(title: "One", start: 0, end: 10)
        let second = TutorialStep(title: "Two", start: 40, end: 50, prerequisites: [first.id])
        XCTAssertTrue(model.edit(id) {
            try $0.save(first)
            try $0.save(second)
        })
        let before = model.state
        let invalid = [
            TutorialStep(title: " ", start: 0, end: 5),
            TutorialStep(title: "Outside", start: 95, end: 101),
            TutorialStep(title: "Reversed", start: 8, end: 4),
            TutorialStep(title: "NaN", start: .nan, end: 4),
            TutorialStep(title: "Long", start: 0, end: 5, handsOnMinutes: 1441),
            TutorialStep(title: "Missing", start: 0, end: 5, prerequisites: [UUID()])
        ]
        for step in invalid {
            XCTAssertFalse(model.edit(id) { try $0.save(step) })
            XCTAssertEqual(model.state, before)
        }
        XCTAssertFalse(model.edit(id) { try $0.remove(first.id) })
        XCTAssertFalse(model.edit(id) { try $0.move(second.id, by: -1) })
        XCTAssertFalse(model.edit(id) { try $0.move(first.id, by: -1) })
        XCTAssertFalse(model.edit(id) { try $0.reopen(first.id) })
        XCTAssertFalse(model.edit(id) { try $0.setMaterial("unknown", prepared: true) })
        let shorter = tracks[1]
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: shorter, removeOutOfRange: false) })
        XCTAssertEqual(model.state, before)
        XCTAssertThrowsError(try PodcastTutorialProject(name: "", track: tracks[0]))
        XCTAssertThrowsError(try PodcastTutorialProject(name: "Empty", track: tracks[2]))
        XCTAssertThrowsError(try audioProjectTrack(player, nil))

        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: shorter, removeOutOfRange: true) })
        XCTAssertEqual(try project().steps.map(\.id), [first.id])
        try FileManager.default.removeItem(at: tracks[1].url)
        XCTAssertFalse(model.play(id))
    }

    func testTransferPersistenceAndCorruptStorage() throws {
        let id = try create()
        let first = TutorialStep(title: "Cut, measure", start: 0, end: 10, materials: ["Scissors"])
        let second = TutorialStep(title: "Assemble", start: 10, end: 20, prerequisites: [first.id])
        XCTAssertTrue(model.edit(id) {
            try $0.save(first)
            try $0.save(second)
            try $0.prepareAllMaterials()
        })
        let data = try project().documentData()
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: false) })
        let imported = try project().steps
        XCTAssertEqual(imported.count, 4)
        XCTAssertEqual(Set(imported.map(\.id)).count, 4)
        XCTAssertEqual(imported[3].prerequisites, [imported[2].id])
        XCTAssertTrue(String(decoding: try project().csvData(), as: UTF8.self).contains("\"Cut, measure\""))
        XCTAssertTrue(String(decoding: try project().guideData(), as: UTF8.self).contains("Requires: Cut, measure"))

        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(try project().steps.count, 2)
        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("damaged".utf8), replacing: true) })
        var document = try JSONDecoder().decode(PodcastTutorialDocument.self, from: data)
        document.steps[1].prerequisites = [UUID()]
        let invalid = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(invalid, replacing: true) })
        document.version = 2
        let unsupported = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        XCTAssertEqual(model.state, before)

        let reloaded = PodcastTutorialModel()
        reloaded.attach(StudyFileStore<AudioProjectState<PodcastTutorialProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)

        let broken = Data("[]".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.play(id))
        XCTAssertEqual(try Data(contentsOf: storeURL), broken)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertFalse(model.loadFailed)
    }
}
