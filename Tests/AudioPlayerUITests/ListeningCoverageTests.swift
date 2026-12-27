import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ListeningCoverageTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: ListeningCoverageModel!

    private var storeURL: URL { directory.appendingPathComponent("listening-coverage.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("listening-coverage-\(UUID().uuidString)", isDirectory: true)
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
        model = ListeningCoverageModel()
        model.attach(StudyFileStore<AudioProjectState<ListeningCoverageProject>>(fileURL: storeURL))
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
        try XCTUnwrap(model.add(try ListeningCoverageProject(name: "Test episode", track: tracks[0])))
    }

    private func project() throws -> ListeningCoverageProject {
        try XCTUnwrap(model.state.selected)
    }

    func testPlaybackRecordsHeardAudioAndSeekingLeavesGaps() throws {
        let id = try create()
        XCTAssertTrue(model.play(id))
        engine.currentTime = 10
        model.check()
        XCTAssertTrue(model.seek(id, to: 40))
        XCTAssertEqual(try project().heard, [ListeningCoverageRange(start: 0, end: 10)])
        engine.currentTime = 50
        model.check()
        model.stop()
        XCTAssertEqual(try project().heard, [
            ListeningCoverageRange(start: 0, end: 10),
            ListeningCoverageRange(start: 40, end: 50)
        ])
        XCTAssertEqual(try project().fraction, 0.2, accuracy: 0.001)
        XCTAssertEqual(try project().unheard, [
            ListeningCoverageRange(start: 10, end: 40),
            ListeningCoverageRange(start: 50, end: 100)
        ])

        XCTAssertTrue(model.play(id))
        XCTAssertTrue(player.controller.seek(to: 70))
        model.check()
        engine.currentTime = 75
        model.check()
        XCTAssertEqual(try project().heard.last, ListeningCoverageRange(start: 70, end: 75))
        XCTAssertFalse(try project().heard.contains { $0.start <= 60 && $0.end >= 60 })

        XCTAssertTrue(player.controller.seek(to: 90))
        model.stop()
        XCTAssertEqual(try project().position, 90, accuracy: 0.001)
        XCTAssertFalse(try project().heard.contains { $0.start <= 80 && $0.end >= 80 })
    }

    func testUnheardPlaybackSkipsHeardSectionsAndWraps() throws {
        let id = try create()
        XCTAssertTrue(model.edit(id) {
            try $0.markHeard(from: 0, to: 20)
            try $0.markHeard(from: 40, to: 60)
            $0.setMode(.unheardOnly)
        })
        XCTAssertTrue(model.seek(id, to: 70))
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 70, accuracy: 0.001)

        engine.currentTime = 100
        model.check()
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(player.currentTime, 20, accuracy: 0.001)

        engine.currentTime = 40
        model.check()
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(player.currentTime, 60, accuracy: 0.001)

        engine.currentTime = 70
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(try project().isComplete)
        XCTAssertTrue(try project().finished)
        XCTAssertFalse(model.play(id))
        XCTAssertNotNil(model.errorText)

        XCTAssertTrue(model.edit(id) { try $0.markUnheard(from: 30, to: 35) })
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 30, accuracy: 0.001)
    }

    func testManualRangesBoundariesAndUndo() throws {
        let id = try create()
        XCTAssertTrue(model.edit(id) {
            try $0.markHeard(from: 10, to: 20)
            try $0.markHeard(from: 20.05, to: 30)
            try $0.markHeard(from: 0.05, to: 2)
            try $0.markHeard(from: 90, to: 99.95)
        })
        XCTAssertEqual(try project().heard, [
            ListeningCoverageRange(start: 0, end: 2),
            ListeningCoverageRange(start: 10, end: 30),
            ListeningCoverageRange(start: 90, end: 100)
        ])
        XCTAssertTrue(model.edit(id) { try $0.markUnheard(from: 15, to: 25) })
        XCTAssertEqual(try project().heard, [
            ListeningCoverageRange(start: 0, end: 2),
            ListeningCoverageRange(start: 10, end: 15),
            ListeningCoverageRange(start: 25, end: 30),
            ListeningCoverageRange(start: 90, end: 100)
        ])
        let before = try project()
        for (start, end) in [(-1.0, 2.0), (5.0, 5.0), (8.0, 7.0), (0.0, 101.0), (Double.nan, 3.0)] {
            XCTAssertFalse(model.edit(id) { try $0.markHeard(from: start, to: end) })
        }
        for invalid in [-1.0, 100.0, Double.nan, Double.infinity] {
            XCTAssertFalse(model.seek(id, to: invalid))
        }
        XCTAssertEqual(try project(), before)
        XCTAssertTrue(model.edit(id) { $0.reset() })
        XCTAssertTrue(try project().heard.isEmpty)
        model.undo()
        XCTAssertEqual(try project(), before)
    }

    func testWholeEpisodeCompletionAndReplacement() throws {
        let id = try create()
        XCTAssertTrue(model.play(id))
        engine.currentTime = 100
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(try project().finished)
        XCTAssertTrue(try project().isComplete)

        let short = tracks[1]
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: short, removeOutOfRange: false) })
        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: short, removeOutOfRange: true) })
        XCTAssertEqual(try project().heard, [ListeningCoverageRange(start: 0, end: 30)])
        XCTAssertEqual(try project().position, 0)
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 0, accuracy: 0.001)
    }

    func testImportAndExport() throws {
        let id = try create()
        XCTAssertTrue(model.edit(id) {
            try $0.importText(Data("\u{FEFF}0:10 - 0:20\r\n30 - 40\r\n".utf8), replacing: false)
        })
        let json = try project().documentData()
        XCTAssertTrue(model.edit(id) { try $0.markHeard(from: 50, to: 60) })
        XCTAssertTrue(model.edit(id) { try $0.importDocument(json, replacing: true) })
        XCTAssertEqual(try project().heard.count, 2)
        XCTAssertEqual(try ListeningCoverageProject.parseText(String(decoding: try project().textData(), as: UTF8.self)),
                       try project().heard)

        let csv = String(decoding: try project().csvData(), as: UTF8.self)
        XCTAssertTrue(csv.contains("\"Episode 1\",\"heard\",10.0,20.0,10.0"))
        XCTAssertTrue(csv.contains("\"Episode 1\",\"unheard\",40.0,100.0,60.0"))

        let before = try project()
        var document = try JSONDecoder().decode(ListeningCoverageDocument.self, from: json)
        document.version = 2
        let future = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(future, replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.importText(Data("90 - 110".utf8), replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.importText(Data([0xFF, 0xFE]), replacing: false) })
        XCTAssertThrowsError(try ListeningCoverageProject.parseText("20 - 10"))
        XCTAssertThrowsError(try ListeningCoverageProject.parseText("\n"))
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

        let restored = ListeningCoverageModel()
        restored.attach(StudyFileStore<AudioProjectState<ListeningCoverageProject>>(fileURL: storeURL))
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
        let attachedID = try XCTUnwrap(player.listeningCoverage.add(
            try ListeningCoverageProject(name: "Attached", track: tracks[1])
        ))
        let saved = try StudyFileStore<AudioProjectState<ListeningCoverageProject>>(
            fileURL: directory.appendingPathComponent("chapters-listening-coverage.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attachedID)
    }
}
