import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastWordSearchTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var tracks: [AudioTrack] = []
    private var model: PodcastWordSearchModel!

    private var storeURL: URL { directory.appendingPathComponent("podcast-word-search.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("podcast-word-search-\(UUID().uuidString)", isDirectory: true)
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
        model = PodcastWordSearchModel()
        model.attach(StudyFileStore<AudioProjectState<PodcastWordSearchProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func project() throws -> PodcastWordSearchProject {
        try XCTUnwrap(model.state.selected)
    }

    private func wordSearch() throws -> PodcastWordSearchProject {
        var value = try PodcastWordSearchProject(name: "Words", track: tracks[0])
        try value.save(PodcastWordSearchEntry(word: " café ", clue: "A place for coffee", start: 5, end: 10))
        try value.save(PodcastWordSearchEntry(word: "music", clue: "Organized sound", start: 20, end: 30))
        try value.save(PodcastWordSearchEntry(word: "podcast", start: 50, end: 60))
        return value
    }

    func testGenerationFindingHintsAndScoring() throws {
        var value = try wordSearch()
        XCTAssertEqual(value.entries.map { $0.word }, ["CAFE", "MUSIC", "PODCAST"])
        var same = value
        try value.generate(seed: 42)
        try same.generate(seed: 42)
        XCTAssertEqual(value, same)
        XCTAssertEqual(value.grid.count, 100)
        XCTAssertTrue(value.isPlaying)
        for entry in value.entries {
            XCTAssertEqual(value.cells(for: entry.id).map { value.grid[$0] }.joined(), entry.word)
        }

        try value.useHint()
        let first = value.entries[0].id
        XCTAssertEqual(value.hints, [first])
        XCTAssertEqual(value.hintedCells, Set([try XCTUnwrap(value.cells(for: first).first)]))

        var incorrect: (Int, Int)?
        outer: for a in 0..<value.grid.count {
            for b in 0..<value.grid.count where a != b {
                let matches = value.entries.contains { entry in
                    let cells = value.cells(for: entry.id)
                    return (cells.first == a && cells.last == b) || (cells.first == b && cells.last == a)
                }
                if !matches {
                    incorrect = (a, b)
                    break outer
                }
            }
        }
        let wrong = try XCTUnwrap(incorrect)
        XCTAssertNil(try value.choose(from: wrong.0, to: wrong.1))
        XCTAssertEqual(value.mistakes, 1)

        for entry in value.entries {
            let cells = value.cells(for: entry.id)
            let a = try XCTUnwrap(cells.first)
            let b = try XCTUnwrap(cells.last)
            XCTAssertEqual(try value.choose(from: b, to: a), entry.id)
        }
        XCTAssertTrue(value.isComplete)
        XCTAssertEqual(value.score, 260)
        XCTAssertTrue(value.hintedCells.isEmpty)
        XCTAssertThrowsError(try value.choose(from: 0, to: 1))
        XCTAssertThrowsError(try value.useHint())

        let grid = value.grid
        try value.restartGame()
        XCTAssertEqual(value.grid, grid)
        XCTAssertTrue(value.found.isEmpty)
        XCTAssertEqual(value.score, 0)
        try value.returnToEditing()
        XCTAssertFalse(value.isPlaying)
        XCTAssertEqual(value.entries.count, 3)
    }

    func testExtractionEditingAndValidation() throws {
        var value = try PodcastWordSearchProject(name: "Extracted", track: tracks[0])
        XCTAssertThrowsError(try value.generate(seed: 1))
        XCTAssertEqual(try value.extractWords(from: "This is about music, music and radio signals.", limit: 3), 3)
        XCTAssertEqual(value.entries.map { $0.word }, ["MUSIC", "RADIO", "SIGNALS"])
        XCTAssertEqual(value.entries.first?.start, 0)
        XCTAssertEqual(value.entries.last?.end, 100)

        var edited = value.entries[0]
        edited.word = "voices"
        edited.clue = " People speaking "
        try value.save(edited)
        XCTAssertEqual(value.entries[0].word, "VOICES")
        XCTAssertEqual(value.entries[0].clue, "People speaking")

        let before = value
        XCTAssertThrowsError(try value.save(PodcastWordSearchEntry(word: "RADIO")))
        XCTAssertThrowsError(try value.save(PodcastWordSearchEntry(word: "two words")))
        XCTAssertThrowsError(try value.save(PodcastWordSearchEntry(word: "A")))
        XCTAssertThrowsError(try value.save(PodcastWordSearchEntry(word: "SOUND", start: 90, end: 110)))
        XCTAssertThrowsError(try value.configure(size: 5, reversed: false))
        XCTAssertThrowsError(try value.extractWords(from: "a an to"))
        XCTAssertThrowsError(try value.remove(UUID()))
        XCTAssertEqual(value, before)

        try value.configure(size: 6, reversed: true)
        try value.save(PodcastWordSearchEntry(word: "BROADCAST", start: 0, end: 5))
        let tooLong = value
        XCTAssertThrowsError(try value.generate(seed: 3))
        XCTAssertEqual(value, tooLong)
        try value.remove(try XCTUnwrap(value.entries.last).id)
        try value.remove(try XCTUnwrap(value.entries.first(where: { $0.word == "SIGNALS" })).id)
        try value.generate(seed: 3)
        XCTAssertThrowsError(try value.remove(value.entries[0].id))
        XCTAssertThrowsError(try value.choose(from: 0, to: 0))
        XCTAssertThrowsError(try value.choose(from: -1, to: 2))
        XCTAssertThrowsError(try value.choose(from: 0, to: 36))

        var damaged = value
        damaged.grid[0] = "1"
        XCTAssertThrowsError(try damaged.validate())
        damaged = value
        damaged.placements[0].row = 99
        XCTAssertThrowsError(try damaged.validate())
    }

    func testDocumentTransferPlaybackAndReplacement() throws {
        var source = try wordSearch()
        try source.generate(seed: 9)
        try source.useHint()
        let first = source.entries[0]
        let cells = source.cells(for: first.id)
        try source.choose(from: try XCTUnwrap(cells.first), to: try XCTUnwrap(cells.last))
        let data = try source.documentData()

        let id = try XCTUnwrap(model.add(try PodcastWordSearchProject(name: "Imported", track: tracks[0])))
        XCTAssertFalse(model.play(id))
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        let imported = try project()
        XCTAssertEqual(imported.grid, source.grid)
        XCTAssertEqual(imported.found.compactMap { imported.entry($0)?.word }, ["CAFE"])
        XCTAssertEqual(imported.hints, imported.found)
        XCTAssertTrue(Set(imported.entries.map { $0.id }).isDisjoint(with: Set(source.entries.map { $0.id })))

        let csv = String(decoding: imported.csvData(), as: UTF8.self)
        XCTAssertTrue(csv.contains("\"CAFE\""))
        XCTAssertFalse(csv.contains("\"MUSIC\""))
        XCTAssertFalse(model.edit(id) { try $0.importDocument(data, replacing: false) })

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("bad".utf8), replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data(), replacing: true) })
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["version"] = 2
        let unsupported = try JSONSerialization.data(withJSONObject: object)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        object["version"] = 1
        object["grid"] = ["A"]
        let invalid = try JSONSerialization.data(withJSONObject: object)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(invalid, replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: true) })
        XCTAssertEqual(model.state, before)

        XCTAssertTrue(model.edit(id) { try $0.returnToEditing() })
        var extra = try PodcastWordSearchProject(name: "Extra", track: tracks[0])
        try extra.save(PodcastWordSearchEntry(word: "STUDIO", start: 0, end: 4))
        let extraData = try extra.documentData()
        XCTAssertTrue(model.edit(id) { try $0.importDocument(extraData, replacing: false) })
        XCTAssertEqual(try project().entries.map { $0.word }, ["CAFE", "MUSIC", "PODCAST", "STUDIO"])

        let importedFirst = try XCTUnwrap(try project().entries.first).id
        XCTAssertTrue(model.edit(id) { try $0.select(importedFirst) })
        XCTAssertEqual(try project().position, 5)
        XCTAssertTrue(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: true) })
        XCTAssertEqual(try project().entries.map { $0.word }, ["CAFE", "MUSIC", "STUDIO"])
        XCTAssertTrue(model.play(id))
        model.stop()
        try FileManager.default.removeItem(at: tracks[1].url)
        XCTAssertFalse(model.play(id))
        XCTAssertThrowsError(try PodcastWordSearchProject(name: "Empty", track: tracks[2]))
        XCTAssertThrowsError(try PodcastWordSearchProject(name: " ", track: tracks[0]))
    }

    func testPersistenceUndoAndCorruptedStoreRecovery() throws {
        let id = try XCTUnwrap(model.add(try PodcastWordSearchProject(name: "Saved", track: tracks[0])))
        XCTAssertTrue(model.edit(id) { try $0.save(PodcastWordSearchEntry(word: "EARLY", start: 5, end: 10)) })
        let savedState = model.state
        XCTAssertTrue(model.edit(id) { try $0.save(PodcastWordSearchEntry(word: "LATER", start: 50, end: 60)) })
        model.undo()
        XCTAssertEqual(model.state, savedState)

        let reloaded = PodcastWordSearchModel()
        reloaded.attach(StudyFileStore<AudioProjectState<PodcastWordSearchProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)
        let encoded = try JSONEncoder().encode(try project())
        XCTAssertEqual(try JSONDecoder().decode(PodcastWordSearchProject.self, from: encoded), try project())

        var damaged = try project()
        damaged.id = UUID()
        damaged.entries[0].end = 1000
        let readableObject = try JSONSerialization.jsonObject(with: encoded)
        let damagedObject = try JSONSerialization.jsonObject(with: JSONEncoder().encode(damaged))
        let mixed = try JSONSerialization.data(withJSONObject: [
            "projects": [readableObject, damagedObject],
            "selectedID": damaged.id.uuidString
        ] as [String: Any])
        try mixed.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.edit(id) { try $0.save(PodcastWordSearchEntry(word: "LATER", start: 50, end: 60)) })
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
        var attachedProject = try PodcastWordSearchProject(name: "Attached", track: tracks[0])
        try attachedProject.save(PodcastWordSearchEntry(word: "EARLY", start: 5, end: 10))
        let attached = try XCTUnwrap(player.podcastWordSearches.add(attachedProject))
        let saved = try StudyFileStore<AudioProjectState<PodcastWordSearchProject>>(
            fileURL: directory.appendingPathComponent("chapters-podcast-word-search.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
        XCTAssertEqual(saved?.projects.first, attachedProject)
    }
}
