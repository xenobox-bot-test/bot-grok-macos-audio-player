import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastTeleprompterTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var tracks: [AudioTrack] = []
    private var model: PodcastTeleprompterModel!

    private var storeURL: URL { directory.appendingPathComponent("podcast-teleprompter.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("podcast-teleprompter-\(UUID().uuidString)", isDirectory: true)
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
        model = PodcastTeleprompterModel()
        model.attach(StudyFileStore<AudioProjectState<PodcastTeleprompterProject>>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func project() throws -> PodcastTeleprompterProject {
        try XCTUnwrap(model.state.selected)
    }

    private func sample() throws -> PodcastTeleprompterProject {
        var value = try PodcastTeleprompterProject(name: "Script", track: tracks[0])
        try value.save(PodcastTeleprompterPage(speaker: "Host", text: "Welcome to our podcast today", direction: "Smile", start: 10, end: 12))
        try value.save(PodcastTeleprompterPage(speaker: "Host", text: "Here is the next story", start: 14, end: 16))
        try value.save(PodcastTeleprompterPage(speaker: "Guest", text: "Thank you for having me", start: 50, end: 60))
        return value
    }

    func testScriptImportPacingAndNavigation() throws {
        var value = try PodcastTeleprompterProject(name: "Script", track: tracks[0])
        XCTAssertThrowsError(try value.preparePlayback())
        try value.importScript("One two three four five\r\nsix seven eight nine ten\r\n\r\nSecond paragraph", speaker: " Host ", from: 0)
        XCTAssertEqual(value.pages.count, 2)
        XCTAssertEqual(value.pages[0].speaker, "Host")
        XCTAssertEqual(value.pages[0].words.count, 10)
        XCTAssertEqual(value.pages[0].end, 4, accuracy: 0.000001)
        XCTAssertEqual(value.pages[1].start, 4, accuracy: 0.000001)
        XCTAssertEqual(value.totalWords, 12)
        XCTAssertEqual(value.pace(value.pages[0]), .comfortable)
        try value.preparePlayback()
        try value.select(value.pages[0].id)
        XCTAssertEqual(value.highlightedWord(value.pages[0]), 0)
        value.recordPlayback(2)
        XCTAssertEqual(value.highlightedWord(value.pages[0]), 5)
        value.recordPlayback(0)
        try value.move(by: 1)
        XCTAssertEqual(value.displayedPage?.id, value.pages[1].id)
        XCTAssertThrowsError(try value.move(by: 1))
        try value.move(by: -1)
        XCTAssertThrowsError(try value.move(by: -1))

        var paced = try sample()
        XCTAssertEqual(paced.pace(paced.pages[0]), .comfortable)
        XCTAssertEqual(paced.pace(paced.pages[2]), .slow)
        try paced.setReadingSpeed(60)
        XCTAssertEqual(paced.pace(paced.pages[0]), .fast)
        XCTAssertEqual(paced.speakerWords["Host"], 10)
        XCTAssertEqual(paced.speakerWords["Guest"], 5)
    }

    func testSplitMergeSwapAndRetime() throws {
        var value = try sample()
        let first = value.pages[0]
        try value.recordRehearsal(first.id, duration: 3)
        try value.split(first.id, atWord: 2)
        XCTAssertEqual(value.pages.count, 4)
        XCTAssertEqual(value.pages[0].text, "Welcome to")
        XCTAssertEqual(value.pages[1].text, "our podcast today")
        XCTAssertTrue(value.pages[0].rehearsals.isEmpty)
        try value.select(value.pages[1].id)
        try value.mergeWithNext(first.id)
        XCTAssertEqual(value.pages.count, 3)
        XCTAssertEqual(value.pages[0].text, first.text)
        XCTAssertEqual(value.pages[0].end, 12, accuracy: 0.000001)
        XCTAssertEqual(value.currentPageID, first.id)

        let second = value.pages[1]
        try value.swapWithNext(first.id)
        XCTAssertEqual(value.pages[0].id, second.id)
        XCTAssertEqual(value.pages[0].start, 10, accuracy: 0.000001)
        XCTAssertEqual(value.pages[1].start, 14, accuracy: 0.000001)
        XCTAssertEqual(value.pages[1].end, 16, accuracy: 0.000001)

        let before = value
        XCTAssertThrowsError(try value.mergeWithNext(value.pages[1].id))
        XCTAssertThrowsError(try value.split(first.id, atWord: 0))
        XCTAssertThrowsError(try value.split(first.id, atWord: 99))
        XCTAssertThrowsError(try value.swapWithNext(value.pages[2].id))
        XCTAssertEqual(value, before)

        try value.retime()
        XCTAssertEqual(value.pages[0].start, 10, accuracy: 0.000001)
        XCTAssertEqual(value.pages[1].start, value.pages[0].end, accuracy: 0.000001)
        XCTAssertEqual(value.pages[2].end, 16, accuracy: 0.000001)
        try value.setReadingSpeed(60)
        var long = try PodcastTeleprompterProject(name: "Long", track: tracks[0])
        try long.save(PodcastTeleprompterPage(text: Array(repeating: "word", count: 60).joined(separator: " "), start: 50, end: 100))
        try long.setReadingSpeed(60)
        let longBefore = long
        XCTAssertThrowsError(try long.retime())
        XCTAssertEqual(long, longBefore)
    }

    func testRehearsalsEditingDisplayAndRemoval() throws {
        var value = try sample()
        let id = value.pages[0].id
        try value.recordRehearsal(id, duration: 2)
        try value.recordRehearsal(id, duration: 4)
        XCTAssertEqual(value.pages[0].averageRehearsal, 3)
        var edited = value.pages[0]
        edited.direction = "  Pause  "
        try value.save(edited)
        XCTAssertEqual(value.pages[0].direction, "Pause")
        XCTAssertEqual(value.pages[0].rehearsals, [2, 4])
        edited.text = "A completely new opening"
        try value.save(edited)
        XCTAssertTrue(value.pages[0].rehearsals.isEmpty)

        for _ in 0..<52 { try value.recordRehearsal(id, duration: 1) }
        XCTAssertEqual(value.pages[0].rehearsals.count, 50)
        try value.clearRehearsals(id)
        XCTAssertNil(value.pages[0].averageRehearsal)

        try value.select(value.pages[2].id)
        try value.setDisplay(fontSize: 40, mirrored: true, followsPlayback: false)
        XCTAssertEqual(value.displayedPage?.id, value.pages[2].id)
        XCTAssertTrue(value.mirrored)
        let last = value.pages[2].id
        try value.remove(last)
        XCTAssertEqual(value.currentPageID, value.pages[1].id)
        XCTAssertThrowsError(try value.remove(last))
        for page in value.pages { try value.remove(page.id) }
        XCTAssertNil(value.currentPageID)
        XCTAssertNil(value.displayedPage)
        XCTAssertEqual(value.scriptText(), "")
    }

    func testValidationTransferAndAudioReplacement() throws {
        var value = try sample()
        let before = value
        XCTAssertThrowsError(try value.save(PodcastTeleprompterPage(text: "Overlap", start: 11, end: 13)))
        XCTAssertThrowsError(try value.save(PodcastTeleprompterPage(text: " ", start: 70, end: 80)))
        XCTAssertThrowsError(try value.save(PodcastTeleprompterPage(text: "Outside", start: 90, end: 101)))
        XCTAssertThrowsError(try value.importScript(" \n\n ", speaker: "Host", from: 0))
        XCTAssertThrowsError(try value.importScript("Too late", speaker: "Host", from: 99.9))
        XCTAssertThrowsError(try value.setReadingSpeed(10))
        XCTAssertThrowsError(try value.setDisplay(fontSize: 100, mirrored: false, followsPlayback: true))
        XCTAssertThrowsError(try value.recordRehearsal(value.pages[0].id, duration: .nan))
        XCTAssertThrowsError(try value.recordRehearsal(UUID(), duration: 2))
        XCTAssertEqual(value, before)

        let data = try value.documentData()
        var target = try PodcastTeleprompterProject(name: "Target", track: tracks[0])
        try target.importDocument(data, replacing: false)
        XCTAssertEqual(target.pages.map { $0.text }, value.pages.map { $0.text })
        XCTAssertTrue(Set(target.pages.map { $0.id }).isDisjoint(with: Set(value.pages.map { $0.id })))
        let imported = target
        XCTAssertThrowsError(try target.importDocument(data, replacing: false))
        XCTAssertEqual(target, imported)
        try target.importDocument(data, replacing: true)
        XCTAssertEqual(target.pages.count, 3)

        XCTAssertTrue(value.scriptText().contains("(Smile)"))
        XCTAssertTrue(String(decoding: value.csvData(), as: UTF8.self).contains("\"Guest\""))
        try value.select(value.pages[2].id)
        try value.replaceAudio(with: tracks[1], removeOutOfRange: true)
        XCTAssertEqual(value.pages.count, 2)
        XCTAssertEqual(value.currentPageID, value.pages[0].id)
        try value.replaceAudio(with: tracks[0], removeOutOfRange: false)
        XCTAssertEqual(value.audio.end, 100)
    }

    func testPersistenceUndoAndCorruptedStoreRecovery() throws {
        let initial = try sample()
        let id = try XCTUnwrap(model.add(try PodcastTeleprompterProject(name: "Saved", track: tracks[0])))
        XCTAssertFalse(model.play(id))
        let data = try initial.documentData()
        XCTAssertTrue(model.edit(id) { try $0.importDocument(data, replacing: true) })
        let savedState = model.state
        XCTAssertTrue(model.edit(id) { try $0.setReadingSpeed(180) })
        XCTAssertNotEqual(model.state, savedState)
        model.undo()
        XCTAssertEqual(model.state, savedState)

        let reloaded = PodcastTeleprompterModel()
        reloaded.attach(StudyFileStore<AudioProjectState<PodcastTeleprompterProject>>(fileURL: storeURL))
        XCTAssertEqual(reloaded.state, model.state)
        let encoded = try JSONEncoder().encode(try project())
        XCTAssertEqual(try JSONDecoder().decode(PodcastTeleprompterProject.self, from: encoded), try project())

        let before = model.state
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data("bad".utf8), replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.importDocument(Data(), replacing: true) })
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["version"] = 2
        let unsupported = try JSONSerialization.data(withJSONObject: object)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(unsupported, replacing: true) })
        object["version"] = 1
        object["format"] = "another-format"
        let wrongFormat = try JSONSerialization.data(withJSONObject: object)
        XCTAssertFalse(model.edit(id) { try $0.importDocument(wrongFormat, replacing: true) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[1], removeOutOfRange: false) })
        XCTAssertFalse(model.edit(id) { try $0.replaceAudio(with: tracks[2], removeOutOfRange: true) })
        XCTAssertEqual(model.state, before)

        XCTAssertTrue(model.play(id))
        model.stop()

        var damaged = try project()
        damaged.id = UUID()
        damaged.pages[0].end = 1000
        let readableObject = try JSONSerialization.jsonObject(with: JSONEncoder().encode(try project()))
        let damagedObject = try JSONSerialization.jsonObject(with: JSONEncoder().encode(damaged))
        let mixed = try JSONSerialization.data(withJSONObject: [
            "projects": [readableObject, damagedObject],
            "selectedID": damaged.id.uuidString
        ] as [String: Any])
        try mixed.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.edit(id) { try $0.setReadingSpeed(180) })
        XCTAssertEqual(try Data(contentsOf: storeURL), mixed)
        XCTAssertTrue(model.salvageUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertEqual(model.state.projects.map { $0.id }, [id])

        try Data("[]".utf8).write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertTrue(model.state.projects.isEmpty)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = try XCTUnwrap(player.podcastTeleprompters.add(initial))
        let saved = try StudyFileStore<AudioProjectState<PodcastTeleprompterProject>>(
            fileURL: directory.appendingPathComponent("chapters-podcast-teleprompter.json")
        ).load()
        XCTAssertEqual(saved?.projects.first?.id, attached)
        XCTAssertEqual(saved?.projects.first, initial)
        XCTAssertThrowsError(try PodcastTeleprompterProject(name: "Empty", track: tracks[2]))
        XCTAssertThrowsError(try PodcastTeleprompterProject(name: " ", track: tracks[0]))
    }
}
