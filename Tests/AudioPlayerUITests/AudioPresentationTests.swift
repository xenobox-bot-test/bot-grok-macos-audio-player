import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class AudioPresentationTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: AudioPresentationModel!

    private var storeURL: URL { directory.appendingPathComponent("audio-presentation.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("audio-presentation-\(UUID().uuidString)", isDirectory: true)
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
        model = AudioPresentationModel()
        model.attach(StudyFileStore<AudioProjectState<AudioPresentationProject>>(fileURL: storeURL))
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
        try XCTUnwrap(model.add(try AudioPresentationProject(name: "Presentation", track: tracks[0])))
    }

    private func project() throws -> AudioPresentationProject {
        try XCTUnwrap(model.state.selected)
    }

    private func excerpt(_ title: String, _ start: Double, _ end: Double,
                         speaking: Double = 10, optional: Bool = false, track: Int = 0) -> PresentationExcerpt {
        PresentationExcerpt(title: title, audio: AudioToolSegment(track: tracks[track], start: start, end: end),
                            speakingSeconds: speaking, optional: optional)
    }

    func testCustomOrderAcrossEpisodesStopsForSpeaker() throws {
        let id = try create()
        let first = excerpt("  Closing first  ", 60, 70)
        let second = excerpt("Other episode", 5, 15, track: 1)
        let third = excerpt("Opening", 0, 10)
        XCTAssertTrue(model.edit(id) {
            try $0.save(first)
            try $0.save(second)
            try $0.save(third)
        })
        XCTAssertEqual(try project().excerpts[0].title, "Closing first")
        XCTAssertEqual(try project().totalDuration, 60, accuracy: 0.001)
        XCTAssertEqual(try project().offset(of: second.id), 20)

        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 60, accuracy: 0.001)
        engine.currentTime = 70
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(try project().currentExcerptID, second.id)
        XCTAssertEqual(try project().position, 5)

        XCTAssertTrue(model.edit(id) { try $0.setPauseAfterExcerpt(false) })
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTrack?.id, tracks[1].id)
        engine.currentTime = 15
        model.check()
        XCTAssertTrue(model.isActive)
        XCTAssertEqual(player.currentTrack?.id, tracks[0].id)
        XCTAssertEqual(player.currentTime, 0, accuracy: 0.001)

        engine.currentTime = 10
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(try project().finished)
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(try project().currentExcerptID, first.id)
    }

    func testReorderDuplicateDisableAndDelete() throws {
        var value = try AudioPresentationProject(name: "Talk", track: tracks[0])
        let a = excerpt("A", 0, 10)
        let b = excerpt("B", 20, 30)
        let c = excerpt("C", 40, 50)
        try value.save(a)
        try value.save(b)
        try value.save(c)
        try value.move(c.id, by: -1)
        XCTAssertEqual(value.excerpts.map(\.title), ["A", "C", "B"])
        XCTAssertEqual(value.currentExcerptID, a.id)

        try value.duplicate(a.id)
        XCTAssertEqual(value.excerpts.map(\.title), ["A", "A (copy)", "C", "B"])
        XCTAssertEqual(Set(value.excerpts.map(\.id)).count, 4)
        try value.remove(value.excerpts[1].id)

        try value.setEnabled(a.id, false)
        XCTAssertEqual(value.currentExcerptID, c.id)
        XCTAssertEqual(value.position, 40)
        XCTAssertThrowsError(try value.select(a.id))

        try value.remove(c.id)
        XCTAssertEqual(value.currentExcerptID, b.id)
        try value.remove(b.id)
        XCTAssertNil(value.currentExcerptID)
        XCTAssertEqual(value.position, 0)
        XCTAssertThrowsError(try value.preparePlayback())

        let before = value
        XCTAssertThrowsError(try value.move(a.id, by: -1))
        XCTAssertThrowsError(try value.move(a.id, by: 2))
        XCTAssertEqual(value, before)
    }

    func testFitTargetDisablesOptionalExcerptsAtomically() throws {
        var value = try AudioPresentationProject(name: "Talk", track: tracks[0])
        let required = excerpt("Required", 0, 30, speaking: 10)
        let long = excerpt("Long optional", 30, 70, speaking: 10, optional: true)
        let short = excerpt("Short optional", 70, 80, speaking: 0, optional: true)
        try value.save(required)
        try value.save(long)
        try value.save(short)
        XCTAssertEqual(value.totalDuration, 100, accuracy: 0.001)

        try value.setTarget(60)
        XCTAssertEqual(try value.fitToTarget(), 1)
        XCTAssertEqual(value.included.map(\.id), [required.id, short.id])
        XCTAssertEqual(value.totalDuration, 50, accuracy: 0.001)

        try value.setTarget(20)
        let before = value
        XCTAssertThrowsError(try value.fitToTarget())
        XCTAssertEqual(value, before)
    }

    func testRehearsalsAndInvalidInput() throws {
        let id = try create()
        XCTAssertFalse(model.play(id))
        XCTAssertFalse(model.edit(id) { try $0.recordRehearsal(duration: 20, note: "") })

        let item = excerpt("Opening", 10, 20)
        XCTAssertTrue(model.edit(id) { try $0.save(item) })
        let date = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(model.edit(id) {
            try $0.recordRehearsal(duration: 25, note: "  Speak more slowly  ", date: date)
        })
        XCTAssertEqual(try project().rehearsals.first?.note, "Speak more slowly")
        XCTAssertEqual(try project().rehearsals.first?.plannedDuration, 20)
        XCTAssertEqual(try project().rehearsals.first?.date, date)

        let before = model.state
        var invalid = item
        invalid.title = " "
        let emptyTitle = invalid
        XCTAssertFalse(model.edit(id) { try $0.save(emptyTitle) })
        invalid = item
        invalid.speakingSeconds = -1
        let negativeSpeaking = invalid
        XCTAssertFalse(model.edit(id) { try $0.save(negativeSpeaking) })
        invalid = item
        invalid.audio.end = 10
        let emptyRange = invalid
        XCTAssertFalse(model.edit(id) { try $0.save(emptyRange) })
        XCTAssertFalse(model.edit(id) { try $0.setTarget(.infinity) })
        XCTAssertFalse(model.edit(id) { try $0.setTarget(5) })
        XCTAssertFalse(model.edit(id) { try $0.recordRehearsal(duration: 0, note: "") })
        XCTAssertFalse(model.seek(id, to: 5))
        XCTAssertFalse(model.seek(id, to: 20))
        XCTAssertFalse(model.seek(id, to: .nan))
        XCTAssertEqual(model.state, before)

        XCTAssertThrowsError(try AudioPresentationProject(name: "", track: tracks[0]))
        XCTAssertThrowsError(try AudioPresentationProject(name: "Empty", track: tracks[2]))
        XCTAssertThrowsError(try audioProjectTrack(player, nil))

        let rehearsal = try XCTUnwrap(try project().rehearsals.first)
        XCTAssertTrue(model.edit(id) { try $0.removeRehearsal(rehearsal.id) })
        XCTAssertTrue(try project().rehearsals.isEmpty)

        try FileManager.default.removeItem(at: tracks[0].url)
        XCTAssertFalse(model.play(id))
        XCTAssertNotNil(model.errorText)
    }

    func testRehearsalHistoryKeepsLatestFifty() throws {
        var value = try AudioPresentationProject(name: "Talk", track: tracks[0])
        try value.save(excerpt("Opening", 0, 10))
        for index in 1...52 {
            try value.recordRehearsal(duration: Double(index), note: "")
        }
        XCTAssertEqual(value.rehearsals.count, 50)
        XCTAssertEqual(value.rehearsals.first?.duration, 3)
        XCTAssertEqual(value.rehearsals.last?.duration, 52)
    }

    func testTransferAndPersistenceRecovery() throws {
        let id = try create()
        var item = excerpt("Opening", 10, 20, track: 1)
        item.speakerNotes = "Introduce the guest, then pause"
        XCTAssertTrue(model.edit(id) { try $0.save(item) })
        let data = try project().documentData()

        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: false) })
        XCTAssertEqual(try project().excerpts.count, 2)
        XCTAssertEqual(try project().currentExcerptID, item.id)
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(try project().excerpts.count, 1)
        XCTAssertNotEqual(try project().excerpts[0].id, item.id)
        XCTAssertEqual(try project().excerpts[0].audio.trackID, tracks[1].id)

        let csv = String(decoding: try project().csvData(), as: UTF8.self)
        XCTAssertTrue(csv.contains("\"Introduce the guest, then pause\""))

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("broken".utf8), replacing: true) })
        var document = try JSONDecoder().decode(PresentationDocument.self, from: data)
        document.excerpts[0].audio.end = 0
        let invalid = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(invalid, replacing: true) })
        document.version = 2
        let unsupported = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: false) })
        XCTAssertEqual(model.state, before)

        XCTAssertTrue(model.seek(id, to: 15))
        let reloaded = AudioPresentationModel()
        reloaded.attach(StudyFileStore<AudioProjectState<AudioPresentationProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)

        let broken = Data("{".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.play(id))
        XCTAssertEqual(try Data(contentsOf: storeURL), broken)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertTrue(model.state.projects.isEmpty)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = try XCTUnwrap(player.audioPresentations.add(
            try AudioPresentationProject(name: "Attached", track: tracks[1])
        ))
        let saved = try StudyFileStore<AudioProjectState<AudioPresentationProject>>(
            fileURL: directory.appendingPathComponent("chapters-audio-presentation.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
    }
}
