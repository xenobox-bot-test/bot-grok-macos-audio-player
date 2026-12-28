import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastAudioJigsawTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var tracks: [AudioTrack] = []
    private var model: PodcastAudioJigsawModel!

    private var storeURL: URL { directory.appendingPathComponent("podcast-audio-jigsaw.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("podcast-audio-jigsaw-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        tracks = [100.0, 30.0, 0.0].enumerated().map { index, duration in
            AudioTrack(url: directory.appendingPathComponent("\(index).mp3"),
                       title: "Episode \(index + 1)", duration: duration, kind: .podcast)
        }
        for track in tracks { try Data([1, 2, 3]).write(to: track.url) }
        player = PlayerViewModel(
            library: tracks,
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil),
                                           engine: StubAudioEngine())
        )
        player.chapterPlaylists.automaticMonitoring = false
        model = PodcastAudioJigsawModel()
        model.attach(StudyFileStore<AudioProjectState<PodcastAudioJigsawProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func project() throws -> PodcastAudioJigsawProject {
        try XCTUnwrap(model.state.selected)
    }

    private func puzzle() throws -> PodcastAudioJigsawProject {
        var value = try PodcastAudioJigsawProject(name: "Puzzle", track: tracks[0])
        try value.save(PodcastJigsawPiece(title: "Ending", start: 40, end: 50))
        try value.save(PodcastJigsawPiece(title: "Beginning", clue: "Welcome", start: 0, end: 10))
        try value.save(PodcastJigsawPiece(title: "Middle", start: 20, end: 30))
        return value
    }

    func testShuffleMoveCheckAndScore() throws {
        var value = try puzzle()
        XCTAssertEqual(value.pieces.map { $0.title }, ["Beginning", "Middle", "Ending"])
        var same = value
        try value.startRound(player: " Mina ", seed: 5)
        try same.startRound(player: "Mina", seed: 5)
        XCTAssertEqual(value.round, same.round)
        XCTAssertEqual(value.phase, .playing)
        XCTAssertNotEqual(value.round.order, value.pieces.map { $0.id })
        XCTAssertEqual(Set(value.round.order), Set(value.pieces.map { $0.id }))

        XCTAssertLessThan(try value.checkOrder(), 3)
        XCTAssertTrue(value.round.checked)
        XCTAssertEqual(value.round.failedChecks, 1)

        for index in value.pieces.indices {
            let wanted = value.pieces[index].id
            let current = value.round.order[index]
            if current != wanted {
                try value.swap(current, with: wanted)
                XCTAssertFalse(value.round.checked)
            }
        }
        XCTAssertEqual(try value.checkOrder(), 3)
        XCTAssertEqual(value.phase, .solved)
        XCTAssertEqual(value.results.count, 1)
        XCTAssertEqual(value.results[0].player, "Mina")
        XCTAssertEqual(value.results[0].score, 90)
        XCTAssertEqual(value.bestScore, 90)
        XCTAssertThrowsError(try value.checkOrder())

        try value.startRound(player: "Leo", seed: 8)
        XCTAssertEqual(value.round.moves, 0)
        let ids = value.pieces.map { $0.id }
        if value.round.order != [ids[1], ids[2], ids[0]] {
            for index in 0..<3 {
                let wanted = [ids[1], ids[2], ids[0]][index]
                let current = value.round.order[index]
                if current != wanted {
                    try value.swap(current, with: wanted)
                }
            }
        }
        try value.useHint()
        XCTAssertEqual(value.phase, .playing)
        try value.useHint()
        XCTAssertEqual(value.phase, .solved)
        XCTAssertEqual(value.results.count, 2)
        XCTAssertEqual(value.leaderboard.map { $0.player }, ["Mina", "Leo"])
        XCTAssertEqual(value.results[1].score, 70)
    }

    func testHintsLockPiecesAndRejectInvalidMoves() throws {
        var value = try puzzle()
        try value.startRound(player: "Mina", seed: 12)
        let ids = value.pieces.map { $0.id }
        let desired = [ids[1], ids[2], ids[0]]
        for index in 0..<3 {
            let current = value.round.order[index]
            if current != desired[index] {
                try value.swap(current, with: desired[index])
            }
        }
        try value.useHint()
        let locked = try XCTUnwrap(value.round.locked.first)
        XCTAssertEqual(value.round.order.first, locked)
        let before = value
        let other = value.round.order[1]
        XCTAssertThrowsError(try value.swap(locked, with: other))
        XCTAssertThrowsError(try value.swap(other, with: other))
        XCTAssertThrowsError(try value.move(other, by: 2))
        XCTAssertThrowsError(try value.move(value.round.order[2], by: 1))
        XCTAssertThrowsError(try value.swap(other, with: UUID()))
        XCTAssertThrowsError(try value.remove(other))
        XCTAssertThrowsError(try value.startRound(player: "Leo", seed: 1))
        XCTAssertEqual(value, before)

        let moves = value.round.moves
        try value.move(other, by: 1)
        XCTAssertEqual(value.round.moves, moves + 1)
        try value.returnToEditing()
        XCTAssertEqual(value.phase, .preparing)
        XCTAssertEqual(value.round, PodcastJigsawRound())
        XCTAssertTrue(value.results.isEmpty)
    }

    func testGenerationValidationAndImport() throws {
        var value = try PodcastAudioJigsawProject(name: "Generated", track: tracks[0])
        XCTAssertThrowsError(try value.startRound(player: "Mina", seed: 1))
        XCTAssertThrowsError(try value.generatePieces(count: 1))
        XCTAssertThrowsError(try value.generatePieces(count: 21))
        try value.generatePieces(count: 4)
        XCTAssertEqual(value.pieces.map { $0.start }, [0.0, 25.0, 50.0, 75.0])
        XCTAssertEqual(value.pieces.last?.end, 100)
        XCTAssertThrowsError(try value.generatePieces(count: 3))

        let before = value
        XCTAssertThrowsError(try value.save(PodcastJigsawPiece(title: "Overlap", start: 10, end: 30)))
        XCTAssertThrowsError(try value.save(PodcastJigsawPiece(title: " ", start: 10, end: 20)))
        XCTAssertThrowsError(try value.startRound(player: " ", seed: 1))
        XCTAssertEqual(value, before)

        try value.startRound(player: "Mina", seed: 3)
        try value.useHint()
        let data = try value.documentData()
        var target = try PodcastAudioJigsawProject(name: "Imported", track: tracks[0])
        try target.importDocument(data, replacing: true)
        XCTAssertEqual(target.phase, .playing)
        XCTAssertEqual(target.displayedPieces.map { $0.title }, value.displayedPieces.map { $0.title })
        XCTAssertTrue(Set(target.pieces.map { $0.id }).isDisjoint(with: Set(value.pieces.map { $0.id })))
        XCTAssertEqual(target.round.locked.compactMap { target.piece($0)?.title },
                       value.round.locked.compactMap { value.piece($0)?.title })

        var damaged = target
        damaged.round.order.removeLast()
        XCTAssertThrowsError(try damaged.validate())
        damaged = target
        damaged.phase = .solved
        XCTAssertThrowsError(try damaged.validate())

        var merged = try PodcastAudioJigsawProject(name: "Merged", track: tracks[0])
        try merged.save(PodcastJigsawPiece(title: "Existing", start: 0, end: 10))
        let unchanged = merged
        XCTAssertThrowsError(try merged.importDocument(data, replacing: false))
        XCTAssertEqual(merged, unchanged)

        var early = try PodcastAudioJigsawProject(name: "Early", track: tracks[0])
        try early.save(PodcastJigsawPiece(title: "First", start: 0, end: 10))
        var late = try PodcastAudioJigsawProject(name: "Late", track: tracks[0])
        try late.save(PodcastJigsawPiece(title: "Second", start: 20, end: 30))
        try early.importDocument(try late.documentData(), replacing: false)
        XCTAssertEqual(early.pieces.map { $0.title }, ["First", "Second"])

        let hidden = String(decoding: value.csvData(), as: UTF8.self)
        XCTAssertFalse(hidden.contains("\"25.0\""))
        try value.returnToEditing()
        XCTAssertTrue(String(decoding: value.csvData(), as: UTF8.self).contains("\"25.0\""))
    }

    func testDocumentTransferPlaybackAndReplacement() throws {
        let early = PodcastJigsawPiece(title: "Early", start: 5, end: 10)
        let late = PodcastJigsawPiece(title: "Late", start: 50, end: 60)
        let id = try XCTUnwrap(model.add(try PodcastAudioJigsawProject(name: "Transfer", track: tracks[0])))
        XCTAssertFalse(model.play(id))
        XCTAssertTrue(model.edit(id) { try $0.save(late) })
        XCTAssertTrue(model.edit(id) { try $0.save(early) })
        let data = try project().documentData()
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(try project().pieces.count, 2)
        XCTAssertEqual(try project().pieces.map { $0.start }, [5.0, 50.0])
        XCTAssertNotEqual(try project().pieces.first?.id, early.id)

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("bad".utf8), replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data(), replacing: true) })
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["version"] = 2
        let unsupported = try JSONSerialization.data(withJSONObject: object)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: false) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[2], removeOutOfRange: true) })
        XCTAssertEqual(model.state, before)

        var value = try project()
        try value.preparePlayback()
        XCTAssertEqual(try value.playbackCursor().segment.start, 5)
        value.recordPlayback(10)
        XCTAssertEqual(try value.advancePlayback(), .continuePlaying)
        XCTAssertEqual(try value.playbackCursor().segment.start, 50)
        value.recordPlayback(60)
        _ = try value.advancePlayback()
        XCTAssertTrue(value.timeline.finished)
        try value.preparePlayback()
        XCTAssertEqual(value.position, 5)
        XCTAssertThrowsError(try value.seekPlayback(to: -1))
        XCTAssertThrowsError(try value.seekPlayback(to: .nan))

        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: true) })
        XCTAssertEqual(try project().pieces.count, 1)
        XCTAssertEqual(try project().audio.trackID, tracks[1].id)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertTrue(model.play(id))
        model.stop()
        try FileManager.default.removeItem(at: tracks[1].url)
        XCTAssertFalse(model.play(id))
        XCTAssertThrowsError(try PodcastAudioJigsawProject(name: "Empty", track: tracks[2]))
        XCTAssertThrowsError(try PodcastAudioJigsawProject(name: " ", track: tracks[0]))
    }

    func testPersistenceUndoAndCorruptedStoreRecovery() throws {
        let early = PodcastJigsawPiece(title: "Early", start: 5, end: 10)
        let late = PodcastJigsawPiece(title: "Late", start: 50, end: 60)
        let id = try XCTUnwrap(model.add(try PodcastAudioJigsawProject(name: "Saved", track: tracks[0])))
        XCTAssertTrue(model.edit(id) { try $0.save(early) })
        let savedState = model.state
        XCTAssertTrue(model.edit(id) { try $0.save(late) })
        model.undo()
        XCTAssertEqual(model.state, savedState)

        let reloaded = PodcastAudioJigsawModel()
        reloaded.attach(StudyFileStore<AudioProjectState<PodcastAudioJigsawProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)
        let encoded = try JSONEncoder().encode(try project())
        XCTAssertEqual(try JSONDecoder().decode(PodcastAudioJigsawProject.self, from: encoded), try project())

        var damaged = try project()
        damaged.id = UUID()
        damaged.pieces[0].end = 1000
        let readableObject = try JSONSerialization.jsonObject(with: encoded)
        let damagedObject = try JSONSerialization.jsonObject(with: JSONEncoder().encode(damaged))
        let mixed = try JSONSerialization.data(withJSONObject: [
            "projects": [readableObject, damagedObject],
            "selectedID": damaged.id.uuidString
        ] as [String: Any])
        try mixed.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.edit(id) { try $0.save(late) })
        XCTAssertEqual(try Data(contentsOf: storeURL), mixed)
        XCTAssertTrue(model.salvageUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertEqual(model.state.projects.map { $0.id }, [id])

        let broken = Data("[]".utf8)
        try broken.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertTrue(model.state.projects.isEmpty)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        var attachedProject = try PodcastAudioJigsawProject(name: "Attached", track: tracks[0])
        try attachedProject.save(early)
        let attached = try XCTUnwrap(player.podcastAudioJigsaws.add(attachedProject))
        let saved = try StudyFileStore<AudioProjectState<PodcastAudioJigsawProject>>(
            fileURL: directory.appendingPathComponent("chapters-podcast-audio-jigsaw.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
        XCTAssertEqual(saved?.projects.first, attachedProject)
    }
}
