import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastErrataTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: PodcastErrataModel!

    private var storeURL: URL { directory.appendingPathComponent("errata.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("podcast-errata-\(UUID().uuidString)", isDirectory: true)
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
        model = PodcastErrataModel()
        model.attach(StudyFileStore<AudioProjectState<PodcastErrataProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func create(times: [Double] = [20, 60]) throws -> UUID {
        var value = try PodcastErrataProject(name: "Corrections", track: tracks[0])
        for (index, time) in times.enumerated() {
            try value.save(PodcastErratum(time: time, original: "Original \(index + 1)",
                                          correction: "Corrected \(index + 1)", source: "Publisher",
                                          severity: index == 1 ? .critical : .factual))
        }
        return try XCTUnwrap(model.add(value))
    }

    private func project() throws -> PodcastErrataProject {
        try XCTUnwrap(model.state.selected)
    }

    func testPlaybackStopsAtCorrectionsAndRestoresPendingState() throws {
        let id = try create()
        XCTAssertTrue(model.play(id))
        engine.currentTime = 20
        model.check()
        XCTAssertFalse(model.isActive)
        let first = try XCTUnwrap(try project().pending)
        XCTAssertEqual(first.time, 20)
        XCTAssertFalse(model.play(id))

        let restored = PodcastErrataModel()
        restored.attach(StudyFileStore<AudioProjectState<PodcastErrataProject>>(fileURL: storeURL))
        restored.connect(player: player)
        XCTAssertEqual(restored.state, model.state)

        XCTAssertTrue(model.edit(id) { try $0.acknowledge(first.id) })
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 20, accuracy: 0.001)
        engine.currentTime = 60
        model.check()
        let second = try XCTUnwrap(try project().pending)
        XCTAssertEqual(second.time, 60)
        XCTAssertTrue(model.edit(id) { try $0.acknowledge(second.id) })
        XCTAssertTrue(model.play(id))
        engine.currentTime = 100
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(try project().finished)
        XCTAssertEqual(try project().unreadCount, 0)

        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 0, accuracy: 0.001)
        XCTAssertFalse(try project().finished)
    }

    func testSeekingRecalculatesCorrectionBoundaries() throws {
        let id = try create()
        XCTAssertTrue(model.edit(id, undo: false) { try $0.seekPlayback(to: 30) })
        XCTAssertTrue(model.play(id))
        XCTAssertTrue(model.seek(id, to: 10))
        XCTAssertTrue(model.isActive)
        engine.currentTime = 20
        model.check()
        XCTAssertEqual(try project().pending?.time, 20)

        XCTAssertTrue(model.seek(id, to: 40))
        XCTAssertNil(try project().pending)
        XCTAssertTrue(model.play(id))
        XCTAssertTrue(model.seek(id, to: 59.95))
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(try project().pending?.time, 60)
        XCTAssertFalse(model.seek(id, to: 100))
        XCTAssertFalse(model.seek(id, to: .nan))
    }

    func testCorrectionAtBeginningCriticalFilterAndRetraction() throws {
        let id = try create(times: [0, 60])
        XCTAssertFalse(model.play(id))
        XCTAssertEqual(try project().pending?.time, 0)

        XCTAssertTrue(model.edit(id) { $0.setPauseOnlyForCritical(true) })
        XCTAssertNil(try project().pending)
        XCTAssertTrue(model.play(id))

        let critical = try project().entries[1]
        XCTAssertTrue(model.edit(id) { try $0.setRetracted(critical.id, retracted: true) })
        XCTAssertFalse(model.edit(id) { try $0.acknowledge(critical.id) })
        XCTAssertTrue(model.play(id))
        engine.currentTime = 100
        model.check()
        XCTAssertTrue(try project().finished)

        XCTAssertTrue(model.edit(id) { try $0.setRetracted(critical.id, retracted: false) })
        XCTAssertFalse(try project().entries[1].acknowledged)
        XCTAssertTrue(model.edit(id) { try $0.go(to: critical.id, context: 5) })
        XCTAssertEqual(try project().position, 55)
        XCTAssertTrue(model.edit(id) { $0.acknowledgeAll() })
        XCTAssertEqual(try project().unreadCount, 0)
        XCTAssertTrue(model.edit(id) { try $0.markUnread(critical.id) })
        XCTAssertEqual(try project().unreadCount, 1)
    }

    func testValidationEditingAndReplacement() throws {
        let id = try create()
        let before = try project()
        let invalid = [
            PodcastErratum(time: 20.05, original: "A", correction: "B"),
            PodcastErratum(time: 99.95, original: "A", correction: "B"),
            PodcastErratum(time: -1, original: "A", correction: "B"),
            PodcastErratum(time: 30, original: "Same", correction: "Same"),
            PodcastErratum(time: 30, original: " ", correction: "B")
        ]
        for entry in invalid {
            XCTAssertFalse(model.edit(id) { try $0.save(entry) })
            XCTAssertEqual(try project(), before)
        }

        let first = before.entries[0]
        XCTAssertTrue(model.edit(id) { try $0.acknowledge(first.id) })
        var edited = try project().entries[0]
        edited.correction = "Updated correction"
        let changed = edited
        XCTAssertTrue(model.edit(id) { try $0.save(changed) })
        XCTAssertFalse(try project().entries[0].acknowledged)

        XCTAssertFalse(model.edit(id) { try $0.shift(by: 50) })
        XCTAssertTrue(model.edit(id) { try $0.shift(by: -20) })
        XCTAssertEqual(try project().entries.map(\.time), [0, 40])

        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: self.tracks[1], removeOutOfRange: false) })
        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: self.tracks[1], removeOutOfRange: true) })
        XCTAssertEqual(try project().entries.map(\.time), [0])
        XCTAssertTrue(model.edit(id) { try $0.remove(first.id) })
        XCTAssertTrue(try project().entries.isEmpty)
        model.undo()
        XCTAssertEqual(try project().entries.count, 1)
    }

    func testImportExportAndRecovery() throws {
        let id = try create()
        XCTAssertTrue(model.edit(id) { $0.acknowledgeAll() })
        let output = directory.appendingPathComponent("export.json")
        XCTAssertTrue(model.export(id, to: output) { try $0.documentData() })
        let data = try Data(contentsOf: output)
        let originalIDs = try project().entries.map(\.id)
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(try project().unreadCount, 2)
        XCTAssertTrue(Set(try project().entries.map(\.id)).isDisjoint(with: originalIDs))

        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: false) })
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("bad".utf8), replacing: true) })
        var document = try JSONDecoder().decode(PodcastErrataDocument.self, from: data)
        document.version = 2
        let future = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(future, replacing: true) })

        let report = String(decoding: try project().reportData(), as: UTF8.self)
        XCTAssertTrue(report.contains("Correction: Corrected 1"))
        XCTAssertTrue(report.contains("Source: Publisher"))
        XCTAssertFalse(model.export(id, to: storeURL) { try $0.documentData() })

        try FileManager.default.removeItem(at: tracks[0].url)
        XCTAssertFalse(model.play(id))

        let corrupt = Data("broken".utf8)
        try corrupt.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.delete(id))
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertEqual(try Data(contentsOf: storeURL.appendingPathExtension("corrupt")), corrupt)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = player.podcastErrata
        attached.connect(player: player)
        let attachedID = try XCTUnwrap(attached.add(try PodcastErrataProject(name: "Attached", track: tracks[1])))
        let saved = try StudyFileStore<AudioProjectState<PodcastErrataProject>>(
            fileURL: directory.appendingPathComponent("chapters-podcast-errata.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attachedID)
    }

    func testMutualExclusionWithAudacityLabels() throws {
        let id = try create(times: [])
        let labels = player.audacityLabels
        labels.connect(player: player)
        var labelProject = try AudacityLabelProject(name: "Labels", track: tracks[1])
        try labelProject.saveLabel(AudacityLabel(start: 0, end: 10, text: "Intro"))
        let labelID = try XCTUnwrap(labels.add(labelProject))

        XCTAssertTrue(model.play(id))
        engine.currentTime = 8
        model.check()
        XCTAssertTrue(labels.play(labelID))
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(try project().position, 8, accuracy: 0.001)
        XCTAssertTrue(model.play(id))
        XCTAssertFalse(labels.isActive)
        XCTAssertEqual(player.currentTime, 8, accuracy: 0.001)
    }

    func testRestartingNearEndShowsBeginningCorrection() throws {
        let id = try create(times: [0, 60])
        XCTAssertTrue(model.edit(id) {
            $0.position = $0.audio.end - 0.0005
            $0.finished = false
            $0.pendingID = nil
        })
        XCTAssertFalse(model.play(id))
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(try project().pending?.time, 0)
        XCTAssertEqual(try project().position, 0)
        let saved = try StudyFileStore<AudioProjectState<PodcastErrataProject>>(fileURL: storeURL).load()
        XCTAssertEqual(saved, model.state)

        let pending = try XCTUnwrap(try project().pending)
        XCTAssertTrue(model.edit(id) { try $0.acknowledge(pending.id) })
        XCTAssertTrue(model.play(id))
    }
}
