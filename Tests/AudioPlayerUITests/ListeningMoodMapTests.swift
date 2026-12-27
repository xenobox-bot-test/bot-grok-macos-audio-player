import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ListeningMoodMapTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: ListeningMoodMapModel!

    private var storeURL: URL { directory.appendingPathComponent("moods.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("listening-mood-maps-\(UUID().uuidString)", isDirectory: true)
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
        model = ListeningMoodMapModel()
        model.attach(StudyFileStore<AudioProjectState<ListeningMoodProject>>(fileURL: storeURL))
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
        var value = try ListeningMoodProject(name: "Moods", track: tracks[0])
        try value.save(ListeningMoodMoment(start: 10, end: 20, mood: .calm, intensity: 2, note: "Quiet opening"))
        try value.save(ListeningMoodMoment(start: 15, end: 25, mood: .calm, intensity: 4, note: "Still relaxed"))
        try value.save(ListeningMoodMoment(start: 40, end: 50, mood: .joyful, intensity: 5, note: "Great story"))
        try value.save(ListeningMoodMoment(start: 70, end: 80, mood: .sad, intensity: 3))
        return try XCTUnwrap(model.add(value))
    }

    private func project() throws -> ListeningMoodProject {
        try XCTUnwrap(model.state.selected)
    }

    func testSummaryMergesOverlappingDurationsAndTracksTransitions() throws {
        _ = try create()
        let value = try project()
        let calm = try XCTUnwrap(value.summaries.first { $0.mood == .calm })
        XCTAssertEqual(calm.count, 2)
        XCTAssertEqual(calm.duration, 15, accuracy: 0.001)
        XCTAssertEqual(calm.averageIntensity, 3, accuracy: 0.001)
        XCTAssertEqual(value.dominantMood, .calm)
        XCTAssertEqual(value.transitions.map(\.time), [40, 70])
        XCTAssertEqual(value.transitions.first?.from, .calm)
        XCTAssertEqual(value.transitions.first?.to, .joyful)
        XCTAssertNil(try ListeningMoodProject(name: "Empty", track: tracks[0]).dominantMood)
    }

    func testSelectedMoodPlaybackByIntensity() throws {
        let id = try create()
        XCTAssertTrue(model.edit(id) {
            try $0.configure(mode: .selectedMoments, moods: [.calm, .joyful],
                             minimumIntensity: 4, order: .strongest)
        })
        XCTAssertEqual(try project().queue.map(\.start), [40, 15])
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 40, accuracy: 0.001)

        engine.currentTime = 45
        model.togglePause()
        XCTAssertFalse(model.isPlaying)
        model.togglePause()
        XCTAssertTrue(model.isPlaying)

        engine.currentTime = 50
        model.check()
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(player.currentTime, 15, accuracy: 0.001)

        XCTAssertTrue(model.seek(id, to: 18))
        XCTAssertFalse(model.seek(id, to: 30))
        XCTAssertEqual(try project().position, 18, accuracy: 0.001)

        engine.currentTime = 25
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(try project().finished)

        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 40, accuracy: 0.001)
        XCTAssertFalse(try project().finished)
    }

    func testCheckInsPersistAndResume() throws {
        let id = try create()
        XCTAssertTrue(model.edit(id) { try $0.setCheckInInterval(30) })
        XCTAssertTrue(model.play(id))
        engine.currentTime = 30
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(try project().pendingCheckIn)

        let restored = ListeningMoodMapModel()
        restored.attach(StudyFileStore<AudioProjectState<ListeningMoodProject>>(fileURL: storeURL))
        XCTAssertEqual(restored.state, model.state)
        XCTAssertTrue(restored.state.selected?.pendingCheckIn == true)

        XCTAssertTrue(model.play(id))
        XCTAssertFalse(try project().pendingCheckIn)
        XCTAssertEqual(player.currentTime, 30, accuracy: 0.001)
        XCTAssertTrue(model.seek(id, to: 95))
        XCTAssertEqual(try project().playbackCursor().segment.end, 100)
        engine.currentTime = 100
        model.check()
        XCTAssertTrue(try project().finished)
        XCTAssertFalse(try project().pendingCheckIn)
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 0, accuracy: 0.001)
    }

    func testEditingDeletingAndValidationBoundaries() throws {
        let id = try create()
        let before = try project()
        let invalid = [
            ListeningMoodMoment(start: 0, end: 0.05),
            ListeningMoodMoment(start: -1, end: 2),
            ListeningMoodMoment(start: 99, end: 101),
            ListeningMoodMoment(start: 1, end: 2, intensity: 0),
            ListeningMoodMoment(start: 1, end: 2, intensity: 6),
            ListeningMoodMoment(start: .nan, end: 2),
            ListeningMoodMoment(start: 1, end: 2, note: String(repeating: "a", count: 2001))
        ]
        for moment in invalid {
            XCTAssertFalse(model.edit(id) { try $0.save(moment) })
            XCTAssertEqual(try project(), before)
        }
        XCTAssertFalse(model.edit(id) { try $0.setCheckInInterval(9) })
        XCTAssertFalse(model.edit(id) { try $0.setCheckInInterval(3601) })
        XCTAssertTrue(model.edit(id) { try $0.setCheckInInterval(10) })
        XCTAssertTrue(model.edit(id) {
            try $0.save(ListeningMoodMoment(start: 0, end: 0.1, mood: .curious, intensity: 1))
            try $0.save(ListeningMoodMoment(start: 99.9, end: 100, mood: .tense, intensity: 5))
        })

        let joyful = try XCTUnwrap(try project().moments.first { $0.mood == .joyful })
        XCTAssertTrue(model.edit(id) {
            try $0.configure(mode: .selectedMoments, moods: [.joyful], minimumIntensity: 1, order: .chronological)
        })
        var edited = joyful
        edited.mood = .inspired
        let changed = edited
        XCTAssertTrue(model.edit(id) { try $0.save(changed) })
        XCTAssertNil(try project().currentMomentID)
        XCTAssertFalse(model.play(id))

        XCTAssertTrue(model.edit(id) { try $0.selectMoment(changed.id) })
        XCTAssertEqual(try project().currentMomentID, changed.id)
        XCTAssertTrue(model.edit(id) { try $0.remove(changed.id) })
        XCTAssertFalse(model.edit(id) { try $0.remove(changed.id) })
        model.undo()
        XCTAssertTrue(try project().moments.contains { $0.id == changed.id })

        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: self.tracks[1], removeOutOfRange: false) })
        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: self.tracks[1], removeOutOfRange: true) })
        XCTAssertEqual(try project().moments.count, 3)
        XCTAssertEqual(try project().position, 0)
    }

    func testImportAndExportFormats() throws {
        let id = try create()
        let original = try project()
        let json = try original.documentData()
        XCTAssertTrue(model.edit(id) { try $0.importDocument(json, replacing: false) })
        XCTAssertEqual(try project().moments.count, 8)
        XCTAssertEqual(Set(try project().moments.map(\.id)).count, 8)

        XCTAssertTrue(model.edit(id) { try $0.importText(original.textData(), replacing: true) })
        XCTAssertEqual(try project().moments.map(\.mood), original.moments.map(\.mood))
        XCTAssertEqual(try project().moments.map(\.note), original.moments.map(\.note))

        let parsed = try ListeningMoodProject.parseText("0:01 - 0:02 | CURIOUS | 5\r\n")
        XCTAssertEqual(parsed.first?.mood, .curious)
        XCTAssertEqual(parsed.first?.note, "")
        XCTAssertThrowsError(try ListeningMoodProject.parseText("1 - 2 | angry | 3 |"))
        XCTAssertThrowsError(try ListeningMoodProject.parseText("1 - 2 | calm | 6 |"))
        XCTAssertThrowsError(try ListeningMoodProject.parseText("\n"))

        XCTAssertTrue(model.edit(id) {
            try $0.save(ListeningMoodMoment(start: 90, end: 95, mood: .calm, note: "=say \"hello\""))
        })
        let csv = String(decoding: try project().csvData(), as: UTF8.self)
        XCTAssertTrue(csv.contains("\"'=say \"\"hello\"\"\""))

        let before = try project()
        var document = try JSONDecoder().decode(ListeningMoodDocument.self, from: json)
        document.version = 2
        let future = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(future, replacing: true) })
        XCTAssertFalse(model.edit(id) {
            try $0.importText(Data("100 - 101 | calm | 2 | Outside".utf8), replacing: true)
        })
        XCTAssertEqual(try project(), before)
        XCTAssertFalse(model.export(id, to: storeURL) { try $0.documentData() })
    }

    func testRecoveryAndMutualExclusion() throws {
        let id = try create()
        let subtitles = player.bilingualSubtitles
        subtitles.connect(player: player)
        let other = try XCTUnwrap(subtitles.add(try BilingualSubtitleProject(name: "Subtitles", track: tracks[1])))
        XCTAssertTrue(model.play(id))
        engine.currentTime = 12
        model.check()
        XCTAssertTrue(subtitles.play(other))
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(try project().position, 12, accuracy: 0.001)
        XCTAssertTrue(model.play(id))
        XCTAssertFalse(subtitles.isActive)
        model.stop()

        try FileManager.default.removeItem(at: tracks[0].url)
        XCTAssertFalse(model.play(id))
        XCTAssertNotNil(model.errorText)

        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: storeURL)) as? [String: Any])
        var projects = try XCTUnwrap(object["projects"] as? [Any])
        projects.append(projects[0])
        object["projects"] = projects
        try JSONSerialization.data(withJSONObject: object).write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertTrue(model.salvageUnreadableData())
        XCTAssertEqual(model.state.projects.map(\.id), [id])

        let broken = Data("broken".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertFalse(model.play(id))
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertEqual(try Data(contentsOf: storeURL.appendingPathExtension("corrupt")), broken)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attachedID = try XCTUnwrap(player.listeningMoodMaps.add(
            try ListeningMoodProject(name: "Attached", track: tracks[1])
        ))
        let saved = try StudyFileStore<AudioProjectState<ListeningMoodProject>>(
            fileURL: directory.appendingPathComponent("chapters-listening-mood-maps.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attachedID)
    }
}
