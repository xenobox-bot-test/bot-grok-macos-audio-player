import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastExperimentTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: PodcastExperimentModel!

    private var storeURL: URL { directory.appendingPathComponent("podcast-experiments.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("podcast-experiments-\(UUID().uuidString)", isDirectory: true)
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
        model = PodcastExperimentModel()
        model.attach(StudyFileStore<AudioProjectState<PodcastExperimentProject>>(fileURL: storeURL))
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
        try XCTUnwrap(model.add(try PodcastExperimentProject(name: "Test episode", track: tracks[0])))
    }

    private func project() throws -> PodcastExperimentProject {
        try XCTUnwrap(model.state.selected)
    }

    func testCorruptStorageRecoveryAndPlayerPersistence() throws {
        let id = try create()
        let broken = Data("broken".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.play(id))
        XCTAssertFalse(model.edit(id) { $0.name = "Blocked" })
        XCTAssertEqual(try Data(contentsOf: storeURL), broken)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertTrue(model.state.projects.isEmpty)
        XCTAssertEqual(try Data(contentsOf: storeURL.appendingPathExtension("corrupt")), broken)

        XCTAssertThrowsError(try PodcastExperimentProject(name: "  ", track: tracks[0]))
        XCTAssertThrowsError(try PodcastExperimentProject(name: "Empty audio", track: tracks[2]))
        XCTAssertFalse(model.edit(UUID()) { $0.name = "Missing" })

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = try XCTUnwrap(player.podcastExperiments.add(
            try PodcastExperimentProject(name: "Attached", track: tracks[1])
        ))
        let saved = try StudyFileStore<AudioProjectState<PodcastExperimentProject>>(
            fileURL: directory.appendingPathComponent("chapters-podcast-experiments.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
    }

    private func experiment(_ title: String = "Morning walk", start: Double = 10, end: Double = 20) -> PodcastExperiment {
        PodcastExperiment(title: title, hypothesis: "Walking improves focus", start: start, end: end,
                          metric: "Focus", unit: "points", baseline: 2, target: 10)
    }

    func testTrialsConclusionsAndPersistence() throws {
        let id = try create()
        let first = experiment()
        let second = experiment("Reduce interruptions", start: 30, end: 40)
        XCTAssertTrue(model.edit(id) {
            try $0.save(second)
            try $0.save(first)
        })
        XCTAssertEqual(try project().experiments.map(\.id), [first.id, second.id])
        XCTAssertNil(try project().experiments[0].average)

        let later = PodcastExperimentTrial(date: Date(timeIntervalSince1970: 2000), value: 10, note: "  Good  ")
        let earlier = PodcastExperimentTrial(date: Date(timeIntervalSince1970: 1000), value: 6)
        XCTAssertTrue(model.edit(id) {
            try $0.saveTrial(later, experimentID: first.id)
            try $0.saveTrial(earlier, experimentID: first.id)
        })
        var saved = try project().experiments[0]
        XCTAssertEqual(saved.trials.map(\.id), [earlier.id, later.id])
        XCTAssertEqual(saved.trials[1].note, "Good")
        XCTAssertEqual(try XCTUnwrap(saved.average), 8, accuracy: 0.001)
        XCTAssertEqual(try XCTUnwrap(saved.progress), 1, accuracy: 0.001)
        XCTAssertTrue(saved.reachedTarget)

        var edited = later
        edited.value = 4
        XCTAssertTrue(model.edit(id) { try $0.saveTrial(edited, experimentID: first.id) })
        saved = try project().experiments[0]
        XCTAssertEqual(try XCTUnwrap(saved.progress), 0.25, accuracy: 0.001)
        XCTAssertFalse(saved.reachedTarget)

        XCTAssertTrue(model.edit(id) {
            try $0.conclude(first.id, status: .adopted, conclusion: "Keep walking")
        })
        XCTAssertEqual(try project().currentExperimentID, second.id)
        XCTAssertFalse(model.edit(id) {
            try $0.saveTrial(PodcastExperimentTrial(value: 3), experimentID: first.id)
        })

        let restored = PodcastExperimentModel()
        restored.attach(StudyFileStore<AudioProjectState<PodcastExperimentProject>>(fileURL: storeURL))
        XCTAssertEqual(restored.state, model.state)
        let markdown = String(decoding: try project().markdownData(), as: UTF8.self)
        XCTAssertTrue(markdown.contains("Keep walking"))
        XCTAssertTrue(markdown.contains("Morning walk"))

        XCTAssertTrue(model.edit(id) {
            try $0.conclude(first.id, status: .active, conclusion: "")
            try $0.removeTrial(earlier.id, experimentID: first.id)
        })
        XCTAssertEqual(try project().experiments[0].trials.map(\.id), [later.id])
    }

    func testPlaybackModesSeekingAndCompletion() throws {
        let id = try create()
        XCTAssertFalse(model.play(id))
        let first = experiment()
        let second = experiment("Second", start: 15, end: 40)
        XCTAssertTrue(model.edit(id) {
            try $0.save(first)
            try $0.save(second)
        })
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)
        engine.currentTime = 20
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(try project().currentExperimentID, second.id)

        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 15, accuracy: 0.001)
        engine.currentTime = 40
        model.check()
        XCTAssertTrue(try project().finished)
        XCTAssertFalse(model.isActive)

        XCTAssertTrue(model.edit(id) { $0.pauseAfterExperiment = false })
        XCTAssertTrue(model.play(id))
        engine.currentTime = 20
        model.check()
        XCTAssertTrue(model.isActive)
        XCTAssertEqual(player.currentTime, 15, accuracy: 0.001)
        XCTAssertFalse(model.seek(id, to: 70))

        XCTAssertTrue(model.edit(id) { try $0.setMode(.fullEpisode) })
        XCTAssertTrue(model.play(id))
        XCTAssertTrue(model.seek(id, to: 70))
        engine.currentTime = 100
        model.check()
        XCTAssertTrue(try project().finished)

        XCTAssertTrue(model.edit(id) {
            try $0.conclude(second.id, status: .inconclusive, conclusion: "Need more time")
            try $0.setMode(.concluded)
        })
        XCTAssertEqual(try project().queue.map(\.id), [second.id])
    }

    func testInvalidValuesImportsAndReplacement() throws {
        let id = try create()
        let first = experiment()
        let second = experiment("Later", start: 50, end: 60)
        XCTAssertTrue(model.edit(id) {
            try $0.save(first)
            try $0.save(second)
            try $0.saveTrial(PodcastExperimentTrial(value: -3), experimentID: first.id)
        })
        let before = try project()

        var invalid = first
        invalid.title = " "
        let emptyTitle = invalid
        XCTAssertFalse(model.edit(id) { try $0.save(emptyTitle) })
        invalid = first
        invalid.end = 101
        let outside = invalid
        XCTAssertFalse(model.edit(id) { try $0.save(outside) })
        invalid = first
        invalid.unit = "minutes"
        let changedUnit = invalid
        XCTAssertFalse(model.edit(id) { try $0.save(changedUnit) })

        for value in [Double.nan, Double.infinity, 1_000_000_001] {
            XCTAssertFalse(model.edit(id) {
                try $0.saveTrial(PodcastExperimentTrial(value: value), experimentID: first.id)
            })
        }
        XCTAssertFalse(model.edit(id) {
            try $0.conclude(second.id, status: .adopted, conclusion: "No trials")
        })
        XCTAssertFalse(model.edit(id) {
            try $0.conclude(first.id, status: .rejected, conclusion: " ")
        })
        XCTAssertFalse(model.edit(id) { try $0.select(UUID()) })
        XCTAssertEqual(try project(), before)
        for text in ["", "abc", "nan", "inf", "1000000001"] {
            XCTAssertThrowsError(try PodcastExperimentProject.parseNumber(text))
        }
        XCTAssertEqual(try PodcastExperimentProject.parseNumber(" -2.5 "), -2.5)

        let data = try before.documentData()
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: false) })
        XCTAssertEqual(try project().experiments.count, 4)
        XCTAssertEqual(Set(try project().experiments.flatMap(\.trials).map(\.id)).count, 2)
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(try project().experiments.count, 2)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("bad".utf8), replacing: true) })

        var document = try JSONDecoder().decode(PodcastExperimentDocument.self, from: data)
        document.version = 9
        let unsupported = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })

        let short = tracks[1]
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: short, removeOutOfRange: false) })
        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: short, removeOutOfRange: true) })
        XCTAssertEqual(try project().experiments.map(\.title), ["Morning walk"])

        try FileManager.default.removeItem(at: short.url)
        XCTAssertFalse(model.play(id))
        XCTAssertNotNil(model.errorText)
    }

    func testDecreasingAndMaintainingTargets() throws {
        var value = try PodcastExperimentProject(name: "Targets", track: tracks[0])
        var decreasing = experiment()
        decreasing.baseline = 10
        decreasing.target = 0
        decreasing.trials = [PodcastExperimentTrial(value: 5)]
        try value.save(decreasing)
        XCTAssertEqual(try XCTUnwrap(value.experiments[0].progress), 0.5, accuracy: 0.001)

        var maintaining = experiment("Maintain", start: 30, end: 40)
        maintaining.baseline = 3
        maintaining.target = 3
        maintaining.trials = [PodcastExperimentTrial(value: 3)]
        try value.save(maintaining)
        XCTAssertNil(value.experiments[1].progress)
        XCTAssertTrue(value.experiments[1].reachedTarget)

        try value.remove(decreasing.id)
        XCTAssertEqual(value.currentExperimentID, maintaining.id)
        try value.remove(maintaining.id)
        XCTAssertNil(value.currentExperimentID)
        XCTAssertThrowsError(try value.preparePlayback())
    }
}
