import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class AudioEscapeRoomTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: AudioEscapeRoomModel!

    private var storeURL: URL { directory.appendingPathComponent("audio-escape-room.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("audio-escape-room-\(UUID().uuidString)", isDirectory: true)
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
        model = AudioEscapeRoomModel()
        model.attach(StudyFileStore<AudioProjectState<AudioEscapeRoomProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func project() throws -> AudioEscapeRoomProject {
        try XCTUnwrap(model.state.selected)
    }

    private func firstPuzzle() -> EscapePuzzle {
        EscapePuzzle(title: "Café bell", room: "Entrance", start: 2, end: 8,
                     question: "Which place is mentioned?", answer: "Café Central",
                     alternatives: ["Central Café"], hint: "A place that serves coffee",
                     grantsKey: "Brass Key", points: 100)
    }

    private func secondPuzzle(after first: EscapePuzzle) -> EscapePuzzle {
        EscapePuzzle(title: "Clock tower", room: "Hall", start: 20, end: 28,
                     question: "How many chimes?", answer: "3",
                     prerequisites: [first.id], requiredKey: "brass key", points: 200)
    }

    func testKeysAnswersHintsAndScoring() throws {
        var value = try AudioEscapeRoomProject(name: "Escape", track: tracks[0])
        XCTAssertThrowsError(try value.startGame())
        let first = firstPuzzle()
        let second = secondPuzzle(after: first)
        let third = EscapePuzzle(title: "Exit", room: "Garden", start: 40, end: 45,
                                 question: "Which animal?", answer: "Owl",
                                 prerequisites: [second.id])
        let empty = value
        XCTAssertThrowsError(try value.save(third))
        XCTAssertEqual(value, empty)
        for puzzle in [third, second, first] {
            var independent = puzzle
            independent.prerequisites = []
            independent.requiredKey = ""
            independent.grantsKey = ""
            try value.save(independent)
        }
        for puzzle in [first, second, third] { try value.save(puzzle) }
        XCTAssertEqual(value.puzzles.map { $0.id }, [first.id, second.id, third.id])

        try value.startGame()
        XCTAssertEqual(value.availablePuzzles.map { $0.id }, [first.id])
        XCTAssertThrowsError(try value.submit("3", for: second.id))
        XCTAssertThrowsError(try value.submit("   ", for: first.id))
        XCTAssertEqual(value.mistakes, 0)
        XCTAssertThrowsError(try value.save(first))

        try value.submit("Library", for: first.id)
        try value.revealHint(for: first.id)
        XCTAssertThrowsError(try value.revealHint(for: first.id))
        try value.submit("  CAFE   central ", for: first.id)
        XCTAssertEqual(value.earnedPoints(first), 65)
        XCTAssertEqual(value.inventory, ["Brass Key"])
        XCTAssertEqual(value.availablePuzzles.map { $0.id }, [second.id])
        XCTAssertThrowsError(try value.submit("Central Café", for: first.id))
        XCTAssertThrowsError(try value.revealHint(for: second.id))

        try value.submit("3", for: second.id)
        try value.skip(third.id)
        XCTAssertEqual(value.phase, .escaped)
        XCTAssertEqual(value.score, 265)
        XCTAssertEqual(value.rounds.count, 1)
        XCTAssertEqual(value.rounds.first?.score, 265)
        XCTAssertEqual(value.rounds.first?.maximum, 400)
        XCTAssertEqual(value.rounds.first?.escaped, true)

        try value.returnToAuthoring()
        XCTAssertTrue(value.progress.isEmpty)
        try value.startGame()
        XCTAssertEqual(value.score, 0)
        XCTAssertEqual(value.rounds.count, 1)
        try value.clearHistory()
        XCTAssertTrue(value.rounds.isEmpty)
    }

    func testCyclesMissingKeysAndDependentRemoval() throws {
        var value = try AudioEscapeRoomProject(name: "Escape", track: tracks[0])
        var first = firstPuzzle()
        let second = secondPuzzle(after: first)
        try value.save(first)
        try value.save(second)
        let before = value

        first.prerequisites = [second.id]
        XCTAssertThrowsError(try value.save(first))
        XCTAssertThrowsError(try value.save(EscapePuzzle(
            title: "Missing key", start: 50, end: 55, question: "Open?", answer: "Yes",
            requiredKey: "Silver Key")))
        XCTAssertThrowsError(try value.save(EscapePuzzle(
            title: "Duplicate key", start: 50, end: 55, question: "Open?", answer: "Yes",
            grantsKey: "BRASS KEY")))
        XCTAssertThrowsError(try value.save(EscapePuzzle(
            title: "Duplicate answer", start: 50, end: 55, question: "Open?", answer: "Yes",
            alternatives: ["yes"])))
        XCTAssertThrowsError(try value.remove(first.id))
        XCTAssertThrowsError(try value.setMistakeLimit(0))
        XCTAssertEqual(value, before)

        try value.remove(first.id, includingDependents: true)
        XCTAssertTrue(value.puzzles.isEmpty)
        XCTAssertThrowsError(try AudioEscapeRoomProject(name: "Empty audio", track: tracks[2]))
    }

    func testGamePlaybackLockoutAndPersistence() throws {
        let id = try XCTUnwrap(model.add(try AudioEscapeRoomProject(name: "Escape", track: tracks[0])))
        XCTAssertFalse(model.play(id))
        let first = firstPuzzle()
        let second = secondPuzzle(after: first)
        XCTAssertTrue(model.edit(id) {
            try $0.save(first)
            try $0.save(second)
            try $0.setMistakeLimit(2)
            try $0.startGame()
        })
        XCTAssertEqual(try project().playbackSegments.map { $0.start }, [2])
        XCTAssertFalse(model.edit(id) { try $0.select(second.id) })
        XCTAssertTrue(model.edit(id, undo: false) { try $0.select(first.id) })
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTime, 2, accuracy: 0.001)
        model.stop()

        XCTAssertTrue(model.edit(id, undo: false) { try $0.submit("Central Café", for: first.id) })
        XCTAssertEqual(try project().playbackSegments.map { $0.start }, [20])
        XCTAssertTrue(model.edit(id, undo: false) { try $0.submit("4", for: second.id) })

        let reloaded = AudioEscapeRoomModel()
        reloaded.attach(StudyFileStore<AudioProjectState<AudioEscapeRoomProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)

        XCTAssertTrue(model.edit(id, undo: false) { try $0.submit("5", for: second.id) })
        XCTAssertEqual(try project().phase, .lockedOut)
        XCTAssertEqual(try project().rounds.first?.escaped, false)
        XCTAssertFalse(model.play(id))
        XCTAssertFalse(model.edit(id) { try $0.submit("3", for: second.id) })
    }

    func testTransferReplacementAndRecovery() throws {
        let id = try XCTUnwrap(model.add(try AudioEscapeRoomProject(name: "Escape", track: tracks[0])))
        var first = firstPuzzle()
        first.title = "Café, entrance"
        let second = secondPuzzle(after: first)
        let late = EscapePuzzle(title: "Late puzzle", start: 50, end: 60,
                                question: "Ready?", answer: "Yes")
        XCTAssertTrue(model.edit(id) {
            try $0.save(first)
            try $0.save(second)
            try $0.save(late)
        })
        let data = try project().documentData()
        let csv = String(decoding: try project().csvData(), as: UTF8.self)
        XCTAssertTrue(csv.contains("\"Café, entrance\""))
        XCTAssertTrue(csv.contains("\"Café Central\""))

        XCTAssertTrue(model.edit(id) { try $0.startGame() })
        let playingCSV = String(decoding: try project().csvData(), as: UTF8.self)
        XCTAssertFalse(playingCSV.contains("\"Café Central\""))
        XCTAssertFalse(playingCSV.contains("Clock tower"))
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertTrue(model.edit(id) { try $0.returnToAuthoring() })

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("bad".utf8), replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: false) })
        var document = try JSONDecoder().decode(EscapeRoomDocument.self, from: data)
        document.version = 2
        let unsupported = try JSONEncoder().encode(document)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: false) })
        XCTAssertEqual(model.state, before)

        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        let imported = try project().puzzles
        XCTAssertEqual(imported.count, 3)
        XCTAssertNotEqual(imported[0].id, first.id)
        XCTAssertEqual(imported[1].prerequisites, [imported[0].id])

        document.version = 1
        document.puzzles = [EscapePuzzle(title: "Extra", start: 28, end: 30,
                                         question: "Extra?", answer: "Extra")]
        let extra = try JSONEncoder().encode(document)
        XCTAssertTrue(model.edit(id) { try $0.importDocument(extra, replacing: false) })
        XCTAssertEqual(try project().puzzles.count, 4)

        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: true) })
        XCTAssertEqual(try project().puzzles.count, 3)

        try FileManager.default.removeItem(at: tracks[1].url)
        XCTAssertFalse(model.play(id))

        let broken = Data("[]".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.edit(id) { try $0.setMistakeLimit(3) })
        XCTAssertEqual(try Data(contentsOf: storeURL), broken)
        XCTAssertTrue(model.recoverUnreadableData())

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = try XCTUnwrap(player.audioEscapeRooms.add(
            try AudioEscapeRoomProject(name: "Attached", track: tracks[0])
        ))
        let saved = try StudyFileStore<AudioProjectState<AudioEscapeRoomProject>>(
            fileURL: directory.appendingPathComponent("chapters-audio-escape-room.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
    }
}
