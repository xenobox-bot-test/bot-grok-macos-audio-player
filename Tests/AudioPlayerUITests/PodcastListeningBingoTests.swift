import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastListeningBingoTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var tracks: [AudioTrack] = []
    private var model: PodcastListeningBingoModel!

    private var storeURL: URL { directory.appendingPathComponent("podcast-listening-bingo.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("podcast-listening-bingo-\(UUID().uuidString)", isDirectory: true)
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
        model = PodcastListeningBingoModel()
        model.attach(StudyFileStore<AudioProjectState<PodcastListeningBingoProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func project() throws -> PodcastListeningBingoProject {
        try XCTUnwrap(model.state.selected)
    }

    private func preparedGame(pattern: PodcastBingoPattern = .anyLine, size: Int = 3,
                              freeCenter: Bool = true) throws -> PodcastListeningBingoProject {
        var value = try PodcastListeningBingoProject(name: "Bingo", track: tracks[0])
        try value.configure(size: size, freeCenter: freeCenter, pattern: pattern)
        let count = size * size
        for index in (0..<count).reversed() {
            let start = Double(index * 3)
            try value.save(PodcastBingoClue(title: "Clue \(index + 1)", category: "Topic",
                                            start: start, end: start + 2))
        }
        try value.addParticipant("Mina")
        try value.addParticipant("Leo")
        return value
    }

    func testDealingCallingMarkingAndWinning() throws {
        var value = try preparedGame()
        XCTAssertEqual(value.requiredClues, 8)
        XCTAssertEqual(value.clues.map { $0.start }, (0..<9).map { Double($0 * 3) })
        var same = value
        try value.startGame(seed: 42)
        try same.startGame(seed: 42)
        XCTAssertEqual(value.participants, same.participants)

        let mina = value.participants[0]
        XCTAssertEqual(mina.cells.count, 9)
        XCTAssertNil(mina.cells[4])
        XCTAssertEqual(Set(mina.cells.compactMap { $0 }).count, 8)
        XCTAssertTrue(value.isFilled(4, participant: mina))

        let first = try XCTUnwrap(mina.cells[0])
        XCTAssertThrowsError(try value.toggleMark(first, participant: mina.id))
        for index in 0..<3 {
            let id = try XCTUnwrap(mina.cells[index])
            try value.call(id)
            try value.toggleMark(id, participant: mina.id)
        }
        XCTAssertEqual(value.completedLines(for: value.participants[0]), ["Row 1"])
        XCTAssertEqual(value.winners.map { $0.name }, ["Mina"])

        try value.undoLastCall()
        XCTAssertEqual(value.called.count, 2)
        XCTAssertTrue(value.winners.isEmpty)
        try value.toggleMark(first, participant: mina.id)
        XCTAssertEqual(value.participants[0].marked.count, 1)

        let leo = value.participants[1].id
        try value.markAllCalled(for: leo)
        let expected = value.participants[1].cells.compactMap { $0 }.filter { value.called.contains($0) }
        XCTAssertEqual(value.participants[1].marked, expected)

        try value.setFilter(.called)
        XCTAssertEqual(Set(value.visibleClues.map { $0.id }), Set(value.called))
        let uncalled = try XCTUnwrap(value.clues.first { !value.called.contains($0.id) })
        XCTAssertThrowsError(try value.select(uncalled.id))

        try value.resetGame()
        XCTAssertFalse(value.started)
        XCTAssertTrue(value.called.isEmpty)
        XCTAssertTrue(value.participants.allSatisfy { $0.cells.isEmpty && $0.marked.isEmpty })
        XCTAssertEqual(value.clues.count, 9)
    }

    func testCornersBlackoutAndAutomaticCalls() throws {
        var corners = try preparedGame(pattern: .fourCorners, size: 4, freeCenter: false)
        try corners.startGame(seed: 7)
        let mina = corners.participants[0]
        XCTAssertFalse(mina.cells.contains(where: { $0 == nil }))
        for index in [0, 3, 12, 15] {
            let id = try XCTUnwrap(mina.cells[index])
            try corners.call(id)
        }
        try corners.markAllCalled(for: mina.id)
        XCTAssertTrue(corners.hasWon(corners.participants[0]))

        var full = try preparedGame(pattern: .blackout)
        try full.startGame(seed: 3)
        XCTAssertEqual(try full.callNext(), full.clues[0].id)
        XCTAssertEqual(try full.callThrough(8), 2)
        XCTAssertEqual(full.called.count, 3)
        let participant = full.participants[0].id
        try full.markAllCalled(for: participant)
        XCTAssertFalse(full.hasWon(full.participants[0]))
        XCTAssertEqual(try full.callThrough(100), 6)
        try full.markAllCalled(for: participant)
        XCTAssertTrue(full.hasWon(full.participants[0]))
        XCTAssertThrowsError(try full.callNext())
        XCTAssertTrue(String(decoding: full.csvData(), as: UTF8.self).contains("\"Mina"))
    }

    func testValidationAndLockedGameAreAtomic() throws {
        var empty = try PodcastListeningBingoProject(name: "Empty", track: tracks[0])
        XCTAssertThrowsError(try empty.startGame(seed: 1))
        try empty.addParticipant("Mina")
        XCTAssertThrowsError(try empty.addParticipant(" mina "))
        XCTAssertThrowsError(try empty.startGame(seed: 1))
        XCTAssertThrowsError(try empty.configure(size: 4, freeCenter: true, pattern: .anyLine))
        XCTAssertThrowsError(try empty.configure(size: 6, freeCenter: false, pattern: .anyLine))
        XCTAssertThrowsError(try empty.callNext())

        var value = try preparedGame()
        let beforeStart = value
        XCTAssertThrowsError(try value.save(PodcastBingoClue(title: "CLUE 1", start: 40, end: 45)))
        XCTAssertThrowsError(try value.save(PodcastBingoClue(title: "Outside", start: 99, end: 101)))
        XCTAssertEqual(value, beforeStart)

        try value.startGame(seed: 9)
        let id = try value.callNext()
        let before = value
        XCTAssertThrowsError(try value.call(id))
        XCTAssertThrowsError(try value.remove(id))
        XCTAssertThrowsError(try value.addParticipant("New"))
        XCTAssertThrowsError(try value.callThrough(.nan))
        XCTAssertThrowsError(try value.toggleMark(UUID(), participant: value.participants[0].id))
        let shorter = AudioTrack(url: tracks[1].url, title: "Short episode", duration: 20, kind: .podcast)
        XCTAssertThrowsError(try value.replaceAudio(with: shorter, removeOutOfRange: true))
        XCTAssertEqual(value, before)

        var damaged = value
        damaged.participants[0].cells[4] = id
        XCTAssertThrowsError(try damaged.validate())
        damaged = value
        damaged.participants[0].marked = [UUID()]
        XCTAssertThrowsError(try damaged.validate())
    }

    func testImportPreservesCardsAndMergesPreparation() throws {
        var source = try preparedGame()
        try source.startGame(seed: 11)
        let called = try XCTUnwrap(source.participants[0].cells[0])
        try source.call(called)
        let holder = source.participants[0]
        try source.toggleMark(called, participant: holder.id)
        let data = try source.documentData()

        var target = try PodcastListeningBingoProject(name: "Target", track: tracks[0])
        try target.importDocument(data, replacing: true)
        XCTAssertTrue(target.started)
        XCTAssertNotEqual(target.clues[0].id, source.clues[0].id)
        XCTAssertEqual(target.called.compactMap { target.clue($0)?.title }, [try XCTUnwrap(source.clue(called)).title])
        XCTAssertEqual(target.participants[0].marked.compactMap { target.clue($0)?.title },
                       source.participants[0].marked.compactMap { source.clue($0)?.title })
        XCTAssertThrowsError(try target.importDocument(data, replacing: false))

        var merged = try PodcastListeningBingoProject(name: "Merged", track: tracks[0])
        try merged.save(PodcastBingoClue(title: "Existing", start: 90, end: 95))
        try merged.importDocument(data, replacing: false)
        XCTAssertFalse(merged.started)
        XCTAssertEqual(merged.clues.count, 10)
        XCTAssertEqual(merged.clues.last?.title, "Existing")
        XCTAssertEqual(merged.participants.map { $0.name }, ["Mina", "Leo"])

        let before = merged
        XCTAssertThrowsError(try merged.importDocument(data, replacing: false))
        XCTAssertEqual(merged, before)
        let different = try preparedGame(pattern: .blackout)
        XCTAssertThrowsError(try merged.importDocument(try different.documentData(), replacing: false))
        XCTAssertEqual(merged, before)
    }

    func testDocumentTransferPlaybackAndReplacement() throws {
        let early = PodcastBingoClue(title: "Early", start: 5, end: 10)
        let late = PodcastBingoClue(title: "Late", start: 50, end: 60)
        let id = try XCTUnwrap(model.add(try PodcastListeningBingoProject(name: "Transfer", track: tracks[0])))
        XCTAssertFalse(model.play(id))
        XCTAssertTrue(model.edit(id) { try $0.save(late) })
        XCTAssertTrue(model.edit(id) { try $0.save(early) })
        let data = try project().documentData()
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertEqual(try project().clues.count, 2)
        XCTAssertEqual(try project().clues.map { $0.start }, [5.0, 50.0])
        XCTAssertNotEqual(try project().clues.first?.id, early.id)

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
        XCTAssertEqual(try project().clues.count, 1)
        XCTAssertEqual(try project().audio.trackID, tracks[1].id)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: true) })
        XCTAssertTrue(model.play(id))
        model.stop()
        try FileManager.default.removeItem(at: tracks[1].url)
        XCTAssertFalse(model.play(id))
        XCTAssertThrowsError(try PodcastListeningBingoProject(name: "Empty", track: tracks[2]))
        XCTAssertThrowsError(try PodcastListeningBingoProject(name: " ", track: tracks[0]))
    }

    func testPersistenceUndoAndCorruptedStoreRecovery() throws {
        let early = PodcastBingoClue(title: "Early", start: 5, end: 10)
        let late = PodcastBingoClue(title: "Late", start: 50, end: 60)
        let id = try XCTUnwrap(model.add(try PodcastListeningBingoProject(name: "Saved", track: tracks[0])))
        XCTAssertTrue(model.edit(id) { try $0.save(early) })
        let savedState = model.state
        XCTAssertTrue(model.edit(id) { try $0.save(late) })
        model.undo()
        XCTAssertEqual(model.state, savedState)

        let reloaded = PodcastListeningBingoModel()
        reloaded.attach(StudyFileStore<AudioProjectState<PodcastListeningBingoProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)
        let encoded = try JSONEncoder().encode(try project())
        XCTAssertEqual(try JSONDecoder().decode(PodcastListeningBingoProject.self, from: encoded), try project())

        var damaged = try project()
        damaged.id = UUID()
        damaged.clues[0].end = 1000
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
        var attachedProject = try PodcastListeningBingoProject(name: "Attached", track: tracks[0])
        try attachedProject.save(early)
        let attached = try XCTUnwrap(player.podcastListeningBingos.add(attachedProject))
        let saved = try StudyFileStore<AudioProjectState<PodcastListeningBingoProject>>(
            fileURL: directory.appendingPathComponent("chapters-podcast-listening-bingo.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
        XCTAssertEqual(saved?.projects.first, attachedProject)
    }
}
