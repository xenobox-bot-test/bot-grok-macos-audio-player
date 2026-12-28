import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ContentWarningsTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: ContentWarningsModel!

    private var storeURL: URL { directory.appendingPathComponent("warnings.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("content-warnings-\(UUID().uuidString)", isDirectory: true)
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
        model = ContentWarningsModel()
        model.attach(StudyFileStore<AudioProjectState<ContentWarningProject>>(fileURL: storeURL))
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
        var value = try ContentWarningProject(name: "Sensitive episode", track: tracks[0])
        try value.save(ContentWarningSection(start: 10, end: 20, category: .violence, detail: "Battle scene"))
        try value.save(ContentWarningSection(start: 15, end: 25, category: .loudSound, detail: "Explosion"))
        try value.save(ContentWarningSection(start: 40, end: 50, category: .spoiler, detail: "Ending revealed"))
        try value.setPolicy(.skip, for: .violence)
        try value.setPolicy(.skip, for: .loudSound)
        return try XCTUnwrap(model.add(value))
    }

    private func project() throws -> ContentWarningProject {
        try XCTUnwrap(model.state.selected)
    }

    func testOverlappingSectionsSkipAndLaterWarningPauses() throws {
        let id = try create()
        XCTAssertEqual(try project().skippedDuration, 15, accuracy: 0.001)
        XCTAssertEqual(try project().listeningDuration, 85, accuracy: 0.001)
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(try project().playbackCursor().segment.end, 10)
        engine.currentTime = 10
        model.check()
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(player.currentTime, 25, accuracy: 0.001)

        engine.currentTime = 40
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(try project().pendingWarnings.map(\.detail), ["Ending revealed"])

        let restored = ContentWarningsModel()
        restored.attach(StudyFileStore<AudioProjectState<ContentWarningProject>>(fileURL: storeURL))
        XCTAssertEqual(restored.state, model.state)

        XCTAssertTrue(model.edit(id) { try $0.acknowledgePending() })
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 40, accuracy: 0.001)
        engine.currentTime = 100
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(try project().finished)

        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 0, accuracy: 0.001)
        XCTAssertTrue(try project().acknowledged.isEmpty)
    }

    func testSeekingPauseAndSkippingWarnings() throws {
        let id = try create()
        XCTAssertTrue(model.play(id))
        engine.currentTime = 5
        model.togglePause()
        XCTAssertTrue(model.isActive)
        XCTAssertFalse(model.isPlaying)
        model.togglePause()
        XCTAssertTrue(model.isPlaying)

        XCTAssertTrue(model.seek(id, to: 17))
        XCTAssertEqual(player.currentTime, 25, accuracy: 0.001)
        XCTAssertTrue(model.seek(id, to: 45))
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(try project().pendingWarnings.count, 1)
        XCTAssertTrue(model.edit(id) { try $0.skipPending() })
        XCTAssertEqual(try project().position, 50)
        XCTAssertFalse(model.edit(id) { try $0.skipPending() })

        XCTAssertTrue(model.play(id))
        XCTAssertTrue(model.seek(id, to: 42))
        XCTAssertTrue(model.edit(id) { try $0.acknowledgePending() })
        XCTAssertTrue(model.seek(id, to: 41))
        XCTAssertEqual(try project().pendingWarnings.count, 1)

        for invalid in [-1.0, 100.0, Double.nan, Double.infinity] {
            XCTAssertFalse(model.seek(id, to: invalid))
        }
    }

    func testBoundarySectionsAndEntireEpisodeSkipped() throws {
        var value = try ContentWarningProject(name: "Edges", track: tracks[1])
        let first = ContentWarningSection(start: 0, end: 10, category: .grief, detail: "Loss")
        try value.save(first)
        try value.save(ContentWarningSection(start: 20, end: 30, category: .medical, detail: "Surgery", override: .skip))
        let id = try XCTUnwrap(model.add(value))
        XCTAssertFalse(model.play(id))
        XCTAssertEqual(try project().pendingWarnings.map(\.id), [first.id])
        XCTAssertTrue(model.edit(id) { try $0.acknowledgePending() })
        XCTAssertTrue(model.play(id))
        engine.currentTime = 20
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(try project().finished)

        XCTAssertTrue(model.edit(id) {
            try $0.setPolicy(.skip, for: .grief)
            try $0.save(ContentWarningSection(start: 10, end: 20, category: .other, detail: "Middle", override: .skip))
            $0.restart()
        })
        XCTAssertFalse(model.play(id))
        XCTAssertTrue(try project().finished)
        XCTAssertEqual(try project().skippedDuration, 30, accuracy: 0.001)
    }

    func testEditingValidationAndReplacement() throws {
        let id = try create()
        let before = try project()
        let invalid = [
            ContentWarningSection(start: 60, end: 60, detail: "Empty"),
            ContentWarningSection(start: 90, end: 101, detail: "Too long"),
            ContentWarningSection(start: 60, end: 70, detail: "  "),
            ContentWarningSection(start: 25.05, end: 30, detail: "Too close"),
            ContentWarningSection(start: .nan, end: 70, detail: "Invalid")
        ]
        for section in invalid {
            XCTAssertFalse(model.edit(id) { try $0.save(section) })
            XCTAssertEqual(try project(), before)
        }

        var edited = before.sections[0]
        edited.override = .allow
        let changed = edited
        XCTAssertTrue(model.edit(id) { try $0.save(changed) })
        XCTAssertEqual(try project().skippedDuration, 10, accuracy: 0.001)
        XCTAssertTrue(model.edit(id) { try $0.setPolicy(.allow, for: .loudSound) })
        XCTAssertEqual(try project().skippedDuration, 0, accuracy: 0.001)

        XCTAssertFalse(model.edit(id) { try $0.shift(by: -11) })
        XCTAssertTrue(model.edit(id) { try $0.shift(by: -10) })
        XCTAssertEqual(try project().sections.first?.start, 0)
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: self.tracks[1], removeOutOfRange: false) })
        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: self.tracks[1], removeOutOfRange: true) })
        XCTAssertEqual(try project().sections.count, 2)

        XCTAssertTrue(model.edit(id) { try $0.remove(changed.id) })
        XCTAssertFalse(model.edit(id) { try $0.remove(changed.id) })
        model.undo()
        XCTAssertEqual(try project().sections.count, 2)
        XCTAssertTrue(model.rename(id, to: "Renamed"))
        XCTAssertTrue(model.delete(id))
        XCTAssertTrue(model.state.projects.isEmpty)
    }

    func testImportExportAndTextParsing() throws {
        let id = try create()
        let output = directory.appendingPathComponent("export.json")
        XCTAssertTrue(model.export(id, to: output) { try $0.documentData() })
        let data = try Data(contentsOf: output)
        let ids = Set(try project().sections.map(\.id))
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertTrue(ids.isDisjoint(with: Set(try project().sections.map(\.id))))
        XCTAssertEqual(try project().policy(for: .violence), .skip)
        let imported = try project()
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: false) })
        XCTAssertEqual(try project(), imported)
        XCTAssertFalse(model.edit(id) { try $0.importText(imported.textData(), replacing: false) })
        XCTAssertEqual(try project(), imported)

        var partial = try JSONDecoder().decode(ContentWarningDocument.self, from: data)
        partial.sections.append(ContentWarningSection(start: 60, end: 65, category: .other, detail: "Additional warning"))
        let partialData = try JSONEncoder().encode(partial)
        XCTAssertTrue(model.edit(id) { try $0.importDocument(partialData, replacing: false) })
        XCTAssertEqual(try project().sections.map(\.start), [10, 15, 40, 60])
        XCTAssertEqual(Array(try project().sections.prefix(3)), imported.sections)

        let text = try project().textData()
        XCTAssertTrue(model.edit(id) { try $0.importText(text, replacing: true) })
        XCTAssertEqual(try project().sections.map(\.start), [10, 15, 40, 60])

        let parsed = try ContentWarningProject.parseSections("0:01 - 0:02 | Loud Sounds | Bang | crash\r\n")
        XCTAssertEqual(parsed.first?.category, .loudSound)
        XCTAssertEqual(parsed.first?.detail, "Bang | crash")
        XCTAssertThrowsError(try ContentWarningProject.parseSections("1 - 2 | unknown | Text"))
        XCTAssertThrowsError(try ContentWarningProject.parseSections(""))
        XCTAssertThrowsError(try ContentWarningProject.parseSections("2 - 1 | other | Backwards"))

        var document = try JSONDecoder().decode(ContentWarningDocument.self, from: data)
        document.version = 2
        let future = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(future, replacing: true) })
        XCTAssertFalse(model.export(id, to: storeURL) { try $0.documentData() })
    }

    func testSalvageAndResetOfCorruptStorage() throws {
        let id = try create()
        let second = try XCTUnwrap(model.add(try ContentWarningProject(name: "Second", track: tracks[1])))
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: storeURL)) as? [String: Any])
        var projects = try XCTUnwrap(object["projects"] as? [Any])
        projects.append(["name": "Damaged"])
        object["projects"] = projects
        let damaged = try JSONSerialization.data(withJSONObject: object)
        try damaged.write(to: storeURL)

        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.play(id))
        XCTAssertFalse(model.delete(id))
        XCTAssertTrue(model.salvageUnreadableData())
        XCTAssertEqual(model.state.projects.map(\.id), [id, second])
        XCTAssertEqual(model.state.selectedID, second)
        XCTAssertEqual(try Data(contentsOf: storeURL.appendingPathExtension("corrupt")), damaged)

        let broken = Data("broken".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertFalse(model.salvageUnreadableData())
        XCTAssertTrue(model.loadFailed)
        XCTAssertEqual(try Data(contentsOf: storeURL), broken)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertTrue(model.state.projects.isEmpty)
        XCTAssertEqual(try Data(contentsOf: storeURL.appendingPathExtension("corrupt")), broken)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = player.contentWarnings
        let attachedID = try XCTUnwrap(attached.add(try ContentWarningProject(name: "Attached", track: tracks[1])))
        let saved = try StudyFileStore<AudioProjectState<ContentWarningProject>>(
            fileURL: directory.appendingPathComponent("chapters-content-warnings.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attachedID)
    }

    func testMissingAudioAndMutualExclusion() throws {
        let id = try create()
        let errata = player.podcastErrata
        errata.connect(player: player)
        let other = try XCTUnwrap(errata.add(try PodcastErrataProject(name: "Other", track: tracks[1])))
        XCTAssertTrue(model.play(id))
        engine.currentTime = 6
        model.check()
        XCTAssertTrue(errata.play(other))
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(try project().position, 6, accuracy: 0.001)
        XCTAssertTrue(model.play(id))
        XCTAssertFalse(errata.isActive)
        model.stop()

        try FileManager.default.removeItem(at: tracks[0].url)
        XCTAssertFalse(model.play(id))
        XCTAssertNotNil(model.errorText)
    }
}
