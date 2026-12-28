import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class EpisodePreviewSamplerTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: EpisodePreviewSamplerModel!

    private var storeURL: URL { directory.appendingPathComponent("episode-preview-sampler.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("episode-preview-sampler-\(UUID().uuidString)", isDirectory: true)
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
        model = EpisodePreviewSamplerModel()
        model.attach(StudyFileStore<AudioProjectState<EpisodePreviewProject>>(fileURL: storeURL))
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
        try XCTUnwrap(model.add(try EpisodePreviewProject(name: "Test episode", track: tracks[0])))
    }

    private func project() throws -> EpisodePreviewProject {
        try XCTUnwrap(model.state.selected)
    }

    func testGeneratedSamplesPlayWithPausesAndFinish() throws {
        let id = try create()
        XCTAssertEqual(try project().samples.map(\.start), [0, 22.5, 45, 67.5, 90])
        XCTAssertEqual(try project().samples.last?.end, 100)
        XCTAssertTrue(model.edit(id) {
            try $0.regenerate(count: 2, length: 10, from: 10, to: 50)
            $0.setPauseAfterSample(true)
        })
        XCTAssertEqual(try project().samples.map(\.start), [10, 40])
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)

        engine.currentTime = 20
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(try project().samples.map(\.heard), [true, false])
        XCTAssertEqual(try project().position, 40)

        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 40, accuracy: 0.001)
        engine.currentTime = 50
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(try project().finished)
        XCTAssertEqual(try project().samples.map(\.heard), [true, true])

        let restored = EpisodePreviewSamplerModel()
        restored.attach(StudyFileStore<AudioProjectState<EpisodePreviewProject>>(fileURL: storeURL))
        XCTAssertEqual(restored.state, model.state)

        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)
    }

    func testFavoritesAndContinuingFullEpisode() throws {
        let id = try create()
        let samples = try project().samples
        XCTAssertTrue(model.edit(id) { try $0.setMode(.favorites) })
        XCTAssertFalse(model.play(id))

        XCTAssertTrue(model.edit(id) {
            try $0.rate(samples[1].id, rating: 5)
            try $0.rate(samples[3].id, rating: 4)
            try $0.rate(samples[0].id, rating: 2)
        })
        XCTAssertEqual(try project().bestSample?.id, samples[1].id)
        XCTAssertEqual(try XCTUnwrap(try project().averageRating), 11.0 / 3.0, accuracy: 0.001)
        XCTAssertEqual(try project().suggestedDecision, .later)

        XCTAssertTrue(model.edit(id) { try $0.selectSample(samples[1].id) })
        XCTAssertTrue(model.play(id))
        engine.currentTime = 32.5
        model.check()
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(player.currentTime, 67.5, accuracy: 0.001)

        XCTAssertFalse(model.seek(id, to: 50))
        XCTAssertTrue(model.seek(id, to: 70))

        XCTAssertTrue(model.edit(id) { try $0.continueEpisode(from: samples[1].id) })
        XCTAssertEqual(try project().mode, .fullEpisode)
        XCTAssertEqual(try project().decision, .listen)
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 22.5, accuracy: 0.001)
        XCTAssertTrue(model.seek(id, to: 50))
        engine.currentTime = 100
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(try project().finished)
    }

    func testEditingDeletingAndBoundaries() throws {
        let id = try create()
        let samples = try project().samples
        let before = try project()
        XCTAssertFalse(model.edit(id) {
            try $0.save(EpisodePreviewSample(start: 5, end: 15))
        })
        XCTAssertFalse(model.edit(id) { try $0.rate(samples[0].id, rating: 6) })
        XCTAssertFalse(model.edit(id) { try $0.regenerate(count: 0, length: 10, from: 0, to: 100) })
        XCTAssertFalse(model.edit(id) { try $0.regenerate(count: 3, length: 40, from: 0, to: 100) })
        XCTAssertFalse(model.edit(id) { try $0.regenerate(count: 1, length: .nan, from: 0, to: 100) })
        XCTAssertFalse(model.edit(id) { try $0.moveSample(by: -1) })
        for invalid in [-1.0, 100.0, Double.nan, Double.infinity] {
            XCTAssertFalse(model.seek(id, to: invalid))
        }
        XCTAssertEqual(try project(), before)

        XCTAssertTrue(model.edit(id) {
            try $0.save(EpisodePreviewSample(start: 10, end: 20, rating: 3, note: "  Adjacent  "))
        })
        XCTAssertEqual(try project().samples[1].note, "Adjacent")
        XCTAssertTrue(model.edit(id) { try $0.remove(samples[0].id) })
        XCTAssertEqual(try project().position, 10)

        let short = tracks[1]
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: short, removeOutOfRange: false) })
        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: short, removeOutOfRange: true) })
        XCTAssertEqual(try project().samples.map(\.start), [10])

        let remaining = try project().samples.map(\.id)
        XCTAssertTrue(model.edit(id) { value in
            for sampleID in remaining { try value.remove(sampleID) }
        })
        XCTAssertTrue(try project().samples.isEmpty)
        XCTAssertFalse(model.play(id))
        model.undo()
        XCTAssertEqual(try project().samples.count, 1)

        let single = try EpisodePreviewProject.generate(audio: AudioToolSegment(track: short),
                                                        count: 1, length: 30, from: 0, to: 30)
        XCTAssertEqual(single.first?.start, 0)
        XCTAssertEqual(single.first?.end, 30)
    }

    func testImportExportAndDecision() throws {
        let id = try create()
        XCTAssertTrue(model.edit(id) {
            try $0.importText(Data("0:05 - 0:10 | 4 | =Good | clear\r\n20 - 25 | | \r\n".utf8), replacing: true)
            try $0.decide(.later, note: "  Tomorrow  ")
        })
        XCTAssertEqual(try project().samples.map(\.rating), [4, nil])
        XCTAssertEqual(try project().samples.first?.note, "=Good | clear")
        XCTAssertEqual(try project().decisionNote, "Tomorrow")

        let original = try project()
        let json = try original.documentData()
        XCTAssertTrue(model.edit(id) { try $0.decide(.discard, note: "") })
        XCTAssertTrue(model.edit(id) { try $0.importDocument(json, replacing: true) })
        XCTAssertEqual(try project().decision, .later)
        XCTAssertEqual(try project().samples.map(\.note), original.samples.map(\.note))

        let parsed = try EpisodePreviewProject.parseText(String(decoding: try project().textData(), as: UTF8.self))
        XCTAssertEqual(parsed.map(\.start), [5, 20])
        XCTAssertEqual(parsed.map(\.rating), [4, nil])
        let csv = String(decoding: try project().csvData(), as: UTF8.self)
        XCTAssertTrue(csv.contains("\"'=Good | clear\""))

        let before = try project()
        var document = try JSONDecoder().decode(EpisodePreviewDocument.self, from: json)
        document.version = 2
        let future = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(future, replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.importDocument(json, replacing: false) })
        XCTAssertFalse(model.edit(id) { try $0.importText(Data("99 - 101 | 3 | Outside".utf8), replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.importText(Data([0xFF]), replacing: false) })
        XCTAssertThrowsError(try EpisodePreviewProject.parseText("1 - 2 | 9 | Bad"))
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

        let restored = EpisodePreviewSamplerModel()
        restored.attach(StudyFileStore<AudioProjectState<EpisodePreviewProject>>(fileURL: storeURL))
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
        let attachedID = try XCTUnwrap(player.episodePreviewSampler.add(
            try EpisodePreviewProject(name: "Attached", track: tracks[1])
        ))
        let saved = try StudyFileStore<AudioProjectState<EpisodePreviewProject>>(
            fileURL: directory.appendingPathComponent("chapters-episode-preview-sampler.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attachedID)
    }

    func testEditingSampleTimingResetsHeardStateAndDeletionSelectsNext() throws {
        let id = try create()
        let initial = try project().samples
        XCTAssertEqual(initial.count, 5)
        XCTAssertTrue(model.edit(id) { $0.setPauseAfterSample(true) })
        XCTAssertTrue(model.play(id))
        engine.currentTime = initial[0].end
        model.check()
        XCTAssertTrue(try project().samples[0].heard)

        var noted = try project().samples[0]
        noted.note = "Keep this sample"
        let noteValue = noted
        XCTAssertTrue(model.edit(id) { try $0.save(noteValue) })
        XCTAssertTrue(try project().samples[0].heard)

        var moved = try project().samples[0]
        moved.end -= 1
        let movedValue = moved
        XCTAssertTrue(model.edit(id) { try $0.save(movedValue) })
        XCTAssertFalse(try project().samples[0].heard)

        XCTAssertTrue(model.edit(id) {
            try $0.selectSample(initial[1].id)
            try $0.remove(initial[1].id)
        })
        XCTAssertEqual(try project().currentSampleID, initial[2].id)
        XCTAssertEqual(try project().position, initial[2].start)

        let remaining = try project().samples.map(\.id)
        XCTAssertTrue(model.edit(id) { value in
            for sampleID in remaining { try value.remove(sampleID) }
        })
        XCTAssertNil(try project().currentSampleID)
        XCTAssertFalse(model.play(id))
        XCTAssertNotNil(model.errorText)
        model.reload()
        XCTAssertTrue(try project().samples.isEmpty)
    }
}
