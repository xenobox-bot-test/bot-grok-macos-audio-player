import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class RhythmMapTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: RhythmMapModel!

    private var storeURL: URL { directory.appendingPathComponent("rhythm-map.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("rhythm-map-\(UUID().uuidString)", isDirectory: true)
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
        model = RhythmMapModel()
        model.attach(StudyFileStore<AudioProjectState<RhythmMapProject>>(fileURL: storeURL))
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
        try XCTUnwrap(model.add(try RhythmMapProject(name: "Test episode", track: tracks[0])))
    }

    private func project() throws -> RhythmMapProject {
        try XCTUnwrap(model.state.selected)
    }

    private func populate(_ id: UUID) throws -> [RhythmSection] {
        let sections = [
            RhythmSection(title: "Intro", start: 10, end: 18, bpm: 120, beatsPerBar: 4),
            RhythmSection(title: "Chorus", start: 40, end: 46, bpm: 120, beatsPerBar: 3, downbeatOffset: 0.5)
        ]
        XCTAssertTrue(model.edit(id) { project in
            for section in sections { try project.save(section) }
        })
        return sections
    }

    func testTapTempoMeasurementAndReset() throws {
        var counter = RhythmTapCounter()
        try counter.tap(at: 10)
        try counter.tap(at: 10.5)
        XCTAssertThrowsError(try counter.analysis())
        try counter.tap(at: 11)
        try counter.tap(at: 11.5)
        let result = try counter.analysis()
        XCTAssertEqual(result.bpm, 120, accuracy: 0.001)
        XCTAssertEqual(result.consistency, 1, accuracy: 0.001)
        XCTAssertEqual(result.firstTap, 10)
        XCTAssertThrowsError(try counter.tap(at: 11.55))
        XCTAssertThrowsError(try counter.tap(at: .nan))
        XCTAssertEqual(counter.taps.count, 4)

        try counter.tap(at: 13)
        XCTAssertEqual(try counter.analysis().bpm, 120, accuracy: 0.001)
        XCTAssertLessThan(try counter.analysis().consistency, 1)

        try counter.tap(at: 20)
        XCTAssertEqual(counter.taps, [20])
        try counter.tap(at: 5)
        XCTAssertEqual(counter.taps, [5])
        for index in 1...40 {
            try counter.tap(at: 5 + Double(index) * 0.5)
        }
        XCTAssertEqual(counter.taps.count, 32)
        counter.reset()
        XCTAssertTrue(counter.taps.isEmpty)
    }

    func testBarsTempoChangesAndSplitting() throws {
        let id = try create()
        let sections = try populate(id)
        XCTAssertEqual(sections[0].barCount, 4)
        XCTAssertNil(sections[1].bar(at: 40.2))
        XCTAssertEqual(sections[1].bar(at: 40.5), 1)
        XCTAssertEqual(sections[1].beatInBar(at: 41.5), 3)
        XCTAssertEqual(sections[1].bar(at: 42), 2)
        XCTAssertEqual(try XCTUnwrap(try project().averageBPM), 120, accuracy: 0.001)

        XCTAssertTrue(model.seek(id, to: 10))
        XCTAssertTrue(model.edit(id) { try $0.moveBar(by: 1) })
        XCTAssertEqual(try project().position, 12, accuracy: 0.001)
        XCTAssertTrue(model.edit(id) { try $0.moveBar(by: -1) })
        XCTAssertEqual(try project().position, 10, accuracy: 0.001)
        XCTAssertFalse(model.edit(id) { try $0.moveBar(by: -1) })

        XCTAssertTrue(model.edit(id) { try $0.scaleTempo(sections[0].id, by: 2) })
        XCTAssertEqual(try project().sections[0].bpm, 240)
        XCTAssertFalse(model.edit(id) { try $0.scaleTempo(sections[0].id, by: 2) })
        XCTAssertTrue(model.edit(id) { try $0.scaleTempo(sections[0].id, by: 0.5) })

        XCTAssertFalse(model.edit(id) { try $0.split(sections[0].id, atBar: 1, newTitle: "Invalid") })
        XCTAssertTrue(model.seek(id, to: 15))
        XCTAssertTrue(model.edit(id) { try $0.setMode(.singleSection) })
        XCTAssertTrue(model.edit(id) { try $0.split(sections[0].id, atBar: 3, newTitle: "Verse") })
        let split = try project()
        XCTAssertEqual(split.sections.map(\.title), ["Intro", "Verse", "Chorus"])
        XCTAssertEqual(split.sections[0].end, 14)
        XCTAssertEqual(split.sections[1].start, 14)
        XCTAssertEqual(split.currentSection?.title, "Verse")
        model.undo()
        XCTAssertEqual(try project().sections.map(\.title), ["Intro", "Chorus"])
    }

    func testApplyingTapsAndValidationBoundaries() throws {
        let id = try create()
        XCTAssertFalse(model.edit(id) { try $0.setMode(.sections) })
        let sections = try populate(id)
        var counter = RhythmTapCounter()
        for time in [11.0, 11.6, 12.2, 12.8] { try counter.tap(at: time) }
        let taps = counter
        XCTAssertTrue(model.edit(id) { try $0.applyTaps(taps, to: sections[0].id, alignDownbeat: true) })
        XCTAssertEqual(try project().sections[0].bpm, 100, accuracy: 0.001)
        XCTAssertEqual(try project().sections[0].downbeatOffset, 1, accuracy: 0.001)

        let before = try project()
        XCTAssertFalse(model.edit(id) { try $0.applyTaps(taps, to: sections[1].id, alignDownbeat: false) })
        let invalid = [
            RhythmSection(title: "Overlap", start: 17, end: 20),
            RhythmSection(title: "", start: 20, end: 22),
            RhythmSection(title: "Slow", start: 20, end: 22, bpm: 19),
            RhythmSection(title: "Fast", start: 20, end: 22, bpm: 301),
            RhythmSection(title: "Meter", start: 20, end: 22, beatsPerBar: 13),
            RhythmSection(title: "Offset", start: 20, end: 22, downbeatOffset: 2),
            RhythmSection(title: "Outside", start: 99, end: 101),
            RhythmSection(title: "NaN", start: 20, end: 22, bpm: .nan)
        ]
        for section in invalid {
            XCTAssertFalse(model.edit(id) { try $0.save(section) })
        }
        XCTAssertFalse(model.edit(id) { try $0.setRepetitions(0) })
        XCTAssertFalse(model.edit(id) { try $0.setRepetitions(11) })
        XCTAssertEqual(try project(), before)

        XCTAssertTrue(model.edit(id) {
            try $0.save(RhythmSection(title: "Adjacent", start: 18, end: 20, bpm: 20, beatsPerBar: 1))
            try $0.save(RhythmSection(title: "Limit", start: 20, end: 22, bpm: 300, beatsPerBar: 12))
        })
        let short = tracks[1]
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: short, removeOutOfRange: false) })
        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: short, removeOutOfRange: true) })
        XCTAssertEqual(try project().sections.map(\.title), ["Intro", "Adjacent", "Limit"])
    }

    func testRepeatedSectionPlaybackAndSeeking() throws {
        let id = try create()
        let sections = try populate(id)
        XCTAssertTrue(model.edit(id) {
            try $0.setRepetitions(2)
            try $0.setMode(.sections)
        })
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)
        engine.currentTime = 18
        model.check()
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)
        XCTAssertEqual(try project().repetition, 2)

        engine.currentTime = 18
        model.check()
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(player.currentTime, 40, accuracy: 0.001)
        XCTAssertEqual(try project().currentSectionID, sections[1].id)
        XCTAssertEqual(try project().repetition, 1)

        XCTAssertFalse(model.seek(id, to: 30))
        for invalid in [-1.0, 100.0, Double.nan, Double.infinity] {
            XCTAssertFalse(model.seek(id, to: invalid))
        }
        XCTAssertTrue(model.seek(id, to: 42))
        XCTAssertTrue(model.seek(id, to: 12))
        XCTAssertEqual(try project().currentSectionID, sections[0].id)
        XCTAssertTrue(model.seek(id, to: 42))

        engine.currentTime = 46
        model.check()
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(player.currentTime, 40, accuracy: 0.001)
        engine.currentTime = 46
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(try project().finished)

        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)
        XCTAssertTrue(model.edit(id) { try $0.remove(sections[0].id) })
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(try project().mode, .fullEpisode)

        XCTAssertTrue(model.edit(id) { try $0.selectSection(sections[1].id, bar: 2) })
        XCTAssertEqual(try project().position, 42, accuracy: 0.001)
        XCTAssertEqual(try project().mode, .singleSection)
    }

    func testImportAndExport() throws {
        let id = try create()
        XCTAssertTrue(model.edit(id) {
            try $0.importText(Data("0:10 - 0:18 | 120 | 4 | 0 | =Intro | live\r\n40 - 46 | 90 | 3 | 0.5 | Chorus\r\n".utf8),
                              replacing: true)
            try $0.setRepetitions(3)
        })
        XCTAssertEqual(try project().sections.map(\.title), ["=Intro | live", "Chorus"])
        let original = try project()
        let json = try original.documentData()
        XCTAssertTrue(model.edit(id) { try $0.setRepetitions(1) })
        XCTAssertTrue(model.edit(id) { try $0.importDocument(json, replacing: true) })
        XCTAssertEqual(try project().repetitions, 3)
        XCTAssertEqual(try project().sections.map(\.bpm), original.sections.map(\.bpm))

        let parsed = try RhythmMapProject.parseText(String(decoding: try project().textData(), as: UTF8.self))
        XCTAssertEqual(parsed.map(\.start), [10, 40])
        XCTAssertEqual(parsed.map(\.downbeatOffset), [0, 0.5])
        let csv = String(decoding: try project().csvData(), as: UTF8.self)
        XCTAssertTrue(csv.contains("\"'=Intro | live\""))

        let before = try project()
        var document = try JSONDecoder().decode(RhythmMapDocument.self, from: json)
        document.version = 2
        let future = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(future, replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.importDocument(json, replacing: false) })
        XCTAssertFalse(model.edit(id) {
            try $0.importText(Data("99 - 101 | 120 | 4 | 0 | Outside".utf8), replacing: true)
        })
        XCTAssertFalse(model.edit(id) { try $0.importText(Data([0xFF]), replacing: false) })
        XCTAssertThrowsError(try RhythmMapProject.parseText("1 - 2 | fast | 4 | 0 | Bad"))
        XCTAssertThrowsError(try RhythmMapProject.parseText(""))
        XCTAssertEqual(try project(), before)
        XCTAssertFalse(model.export(id, to: storeURL) { try $0.documentData() })
        let output = directory.appendingPathComponent("rhythm.json")
        XCTAssertTrue(model.export(id, to: output) { try $0.documentData() })
        XCTAssertEqual(try JSONDecoder().decode(RhythmMapDocument.self, from: Data(contentsOf: output)).sections.count, 2)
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

        let restored = RhythmMapModel()
        restored.attach(StudyFileStore<AudioProjectState<RhythmMapProject>>(fileURL: storeURL))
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
        let attachedID = try XCTUnwrap(player.rhythmMaps.add(
            try RhythmMapProject(name: "Attached", track: tracks[1])
        ))
        let saved = try StudyFileStore<AudioProjectState<RhythmMapProject>>(
            fileURL: directory.appendingPathComponent("chapters-rhythm-map.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attachedID)
    }

    func testSectionEndReportsLastBeatWithinTheSection() throws {
        let id = try create()
        let sections = try populate(id)
        XCTAssertEqual(sections[0].barCount, 4)
        XCTAssertEqual(sections[0].bar(at: 17.9), 4)
        XCTAssertEqual(sections[0].bar(at: 18), 4)
        XCTAssertEqual(sections[0].beatInBar(at: 18), 4)
        XCTAssertNil(sections[0].bar(at: 18.1))
        XCTAssertNil(sections[0].bar(at: .nan))

        let partial = RhythmSection(title: "Partial", start: 0, end: 3.2, bpm: 120, beatsPerBar: 4)
        XCTAssertEqual(partial.barCount, 2)
        XCTAssertEqual(partial.bar(at: 3.2), 2)
        XCTAssertEqual(partial.beatInBar(at: 3.2), 3)

        XCTAssertTrue(model.edit(id) {
            try $0.selectSection(sections[0].id)
            $0.recordPlayback(18)
        })
        XCTAssertEqual(try project().currentSection?.bar(at: try project().position), 4)
        XCTAssertTrue(model.edit(id) { try $0.moveBar(by: -1) })
        XCTAssertEqual(try project().position, 16, accuracy: 0.001)
        XCTAssertTrue(model.edit(id) {
            $0.recordPlayback(18)
        })
        XCTAssertFalse(model.edit(id) { try $0.moveBar(by: 1) })
        XCTAssertTrue(model.edit(id) { try $0.remove(sections[0].id) })
        XCTAssertEqual(try project().mode, .fullEpisode)
        XCTAssertNil(try project().currentSectionID)
    }
}
