import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class AudacityLabelsTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: AudacityLabelsModel!

    private var storeURL: URL { directory.appendingPathComponent("labels.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("audacity-labels-\(UUID().uuidString)", isDirectory: true)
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
        model = AudacityLabelsModel()
        model.attach(StudyFileStore<AudioProjectState<AudacityLabelProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private let sample = "20.000000\t40.000000\tInterview\r\n0.000000\t10.000000\tIntro\r\n\\\t100\t1000\r\n95.000000\t95.000000\t\r\n"

    private func create(importing: Bool = true) throws -> UUID {
        var project = try AudacityLabelProject(name: "Episode Labels", track: tracks[0])
        if importing {
            let parsed = try AudacityLabelCodec.parse(Data(sample.utf8), duration: tracks[0].duration)
            try project.importLabels(parsed.labels, replacing: true)
        }
        return try XCTUnwrap(model.add(project))
    }

    private func project() throws -> AudacityLabelProject {
        try XCTUnwrap(model.state.selected)
    }

    func testImportSortingPointsAndExport() throws {
        let parsed = try AudacityLabelCodec.parse(Data(("\u{FEFF}" + sample).utf8), duration: 100)
        XCTAssertEqual(parsed.labels.map(\.text), ["Intro", "Interview", "Untitled Label"])
        XCTAssertEqual(parsed.ignoredSpectralLines, 1)
        XCTAssertTrue(parsed.labels[2].isPoint)

        var labels = parsed.labels
        labels[1].category = .speech
        let exported = AudacityLabelCodec.export(labels, includeCategories: true)
        let reparsed = try AudacityLabelCodec.parse(exported, duration: 100)
        XCTAssertEqual(reparsed.labels.map(\.text), ["Intro", "[Speech] Interview", "Untitled Label"])
        XCTAssertEqual(reparsed.labels.map(\.start), [0, 20, 95])
        XCTAssertTrue(AudacityLabelCodec.export([], includeCategories: false).isEmpty)

        let value = try AudacityLabelProject(name: "Points", track: tracks[0])
        XCTAssertEqual(value.segment(for: labels[2]).end, 100)
    }

    func testRejectsMalformedImports() throws {
        let invalid = [
            "",
            "0 10 Intro",
            "0\t10\tIntro\textra",
            "10\t5\tBackward",
            "0\t101\tToo long",
            "-1\t5\tNegative",
            "nan\t5\tInvalid",
            "\\\t100\t1000",
            "0\t1\tA\n\\\t500\t100"
        ]
        for text in invalid {
            XCTAssertThrowsError(try AudacityLabelCodec.parse(Data(text.utf8), duration: 100), text)
        }
        XCTAssertThrowsError(try AudacityLabelCodec.parse(Data([0xFF, 0xFE, 0xFF]), duration: 100))
        XCTAssertThrowsError(try AudacityLabelProject(name: " ", track: tracks[0]))

        let many = (0..<501).map { "\($0 % 90)\t\($0 % 90)\tPoint" }.joined(separator: "\n")
        XCTAssertThrowsError(try AudacityLabelCodec.parse(Data(many.utf8), duration: 100))
    }

    func testSplitMergeShiftAndGaps() throws {
        _ = try create()
        var value = try project()
        let interview = value.labels[1].id
        try value.split(interview, at: 30)
        XCTAssertEqual(value.labels.map(\.start), [0, 20, 30, 95])
        XCTAssertThrowsError(try value.split(interview, at: 20))
        try value.mergeWithNext(interview)
        XCTAssertEqual(value.labels[1].start, 20)
        XCTAssertEqual(value.labels[1].end, 40)

        let before = value
        XCTAssertThrowsError(try value.shift(by: -1))
        XCTAssertEqual(value, before)
        XCTAssertThrowsError(try value.shift(by: 6))
        XCTAssertEqual(value, before)
        try value.shift(by: 2)
        XCTAssertEqual(value.labels[0].start, 2)

        let added = try value.fillGaps(minimum: 1)
        XCTAssertEqual(added, 3)
        XCTAssertEqual(value.labeledDuration, 100, accuracy: 0.001)
        XCTAssertNoThrow(try value.validate())

        try value.saveLabel(AudacityLabel(start: 5, end: 8, text: "Overlap"))
        XCTAssertFalse(value.overlappingLabelIDs.isEmpty)
        XCTAssertThrowsError(try value.saveLabel(AudacityLabel(start: 50, end: 50.05, text: "Short")))
        XCTAssertThrowsError(try value.saveLabel(AudacityLabel(start: 50, end: 60, text: "Two\tfields")))
    }

    func testReplacementAndDeletion() throws {
        let id = try create()
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: self.tracks[1], trim: false) })
        XCTAssertEqual(try project().labels.count, 3)
        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: self.tracks[1], trim: true) })
        var value = try project()
        XCTAssertEqual(value.labels.count, 2)
        XCTAssertEqual(value.labels[1].end, 30)

        for label in value.labels {
            XCTAssertTrue(model.edit(id) { try $0.removeLabel(label.id) })
        }
        value = try project()
        XCTAssertTrue(value.labels.isEmpty)
        XCTAssertNil(value.currentLabelID)
        XCTAssertFalse(model.play(id))
        model.undo()
        XCTAssertEqual(try project().labels.count, 1)
    }

    func testSequentialPlaybackPauseAndRestore() throws {
        let id = try create()
        XCTAssertTrue(model.play(id))
        engine.currentTime = 4
        model.check()
        model.togglePause()
        XCTAssertFalse(model.isPlaying)
        model.stop()

        let restored = AudacityLabelsModel()
        restored.attach(StudyFileStore<AudioProjectState<AudacityLabelProject>>(fileURL: storeURL))
        restored.connect(player: player)
        XCTAssertEqual(restored.state, model.state)
        XCTAssertFalse(restored.isActive)

        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 4, accuracy: 0.001)
        engine.currentTime = 10
        model.check()
        XCTAssertTrue(try project().labels[0].heard)
        XCTAssertEqual(try project().currentLabel?.text, "Interview")
        XCTAssertTrue(model.isActive)
        XCTAssertEqual(player.currentTime, 20, accuracy: 0.001)

        XCTAssertTrue(model.seek(id, to: 35))
        XCTAssertFalse(model.seek(id, to: 40))
        engine.currentTime = 40
        model.check()
        XCTAssertEqual(try project().currentLabel?.text, "Untitled Label")
        engine.currentTime = 100
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(try project().finished)
        XCTAssertTrue(try project().labels.allSatisfy(\.heard))

        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 0, accuracy: 0.001)
    }

    func testCategoryFilterManualAdvanceAndMutualExclusion() throws {
        let id = try create()
        let initial = try project()
        var interview = initial.labels[1]
        interview.category = .speech
        let changed = interview
        XCTAssertTrue(model.edit(id) { try $0.saveLabel(changed) })
        XCTAssertTrue(model.edit(id) {
            $0.setCategoryFilter(.speech)
            $0.autoAdvance = false
        })
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 20, accuracy: 0.001)
        engine.currentTime = 40
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(try project().finished)

        XCTAssertTrue(model.edit(id) { $0.setCategoryFilter(nil) })
        XCTAssertTrue(model.play(id))
        engine.currentTime = 10
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(try project().currentLabel?.text, "Interview")

        XCTAssertTrue(model.play(id))
        let clubs = player.chapterPlaylists.listeningClubs
        clubs.connect(player: player)
        let club = try XCTUnwrap(clubs.create(name: "Club", firstMember: "Alex"))
        XCTAssertTrue(clubs.nominate(tracks[0].id, in: club))
        let episode = try XCTUnwrap(clubs.state.selected?.episodes.first)
        XCTAssertTrue(clubs.play(episode.id, in: club))
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(model.play(id))
        XCTAssertFalse(clubs.isActive)
        XCTAssertTrue(player.playFromLibrary(trackID: tracks[1].id))
        XCTAssertFalse(model.isActive)
    }

    func testExportAndStorageRecovery() throws {
        let id = try create()
        let output = directory.appendingPathComponent("export.txt")
        XCTAssertTrue(model.export(id, to: output) {
            AudacityLabelCodec.export($0.labels, includeCategories: false)
        })
        XCTAssertEqual(try AudacityLabelCodec.parse(Data(contentsOf: output), duration: 100).labels.count, 3)
        XCTAssertFalse(model.export(id, to: tracks[0].url) { _ in Data() })
        XCTAssertFalse(model.export(id, to: storeURL) { _ in Data() })

        try FileManager.default.removeItem(at: tracks[0].url)
        XCTAssertFalse(model.play(id))
        XCTAssertNotNil(model.errorText)

        let corrupt = Data("broken".utf8)
        try corrupt.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.rename(id, to: "Blocked"))
        XCTAssertEqual(try Data(contentsOf: storeURL), corrupt)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertEqual(try Data(contentsOf: storeURL.appendingPathExtension("corrupt")), corrupt)
        XCTAssertTrue(model.state.projects.isEmpty)

        let blocker = directory.appendingPathComponent("blocker")
        try Data([1]).write(to: blocker)
        let failing = AudacityLabelsModel()
        failing.attach(StudyFileStore<AudioProjectState<AudacityLabelProject>>(
            fileURL: blocker.appendingPathComponent("data.json")
        ))
        XCTAssertNil(failing.add(try AudacityLabelProject(name: "Cannot Save", track: tracks[1])))
        XCTAssertTrue(failing.state.projects.isEmpty)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = player.audacityLabels
        attached.connect(player: player)
        let attachedID = try XCTUnwrap(attached.add(try AudacityLabelProject(name: "Attached", track: tracks[1])))
        let saved = try StudyFileStore<AudioProjectState<AudacityLabelProject>>(
            fileURL: directory.appendingPathComponent("chapters-audacity-labels.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attachedID)
    }

    func testEmptyProjectCannotPlay() throws {
        let id = try create(importing: false)
        XCTAssertFalse(model.play(id))
        XCTAssertTrue(model.delete(id))
        XCTAssertNil(model.state.selectedID)
    }
}
