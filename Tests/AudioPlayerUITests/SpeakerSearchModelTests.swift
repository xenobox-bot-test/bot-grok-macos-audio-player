import Foundation
import SwiftUI
import AppKit
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class SpeakerSearchModelTests: XCTestCase {
    private var directory: URL!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var engine: StubAudioEngine!
    private var player: PlayerViewModel!
    private var turns: [SpeakerTurn] = []

    private var search: SpeakerSearchModel { player.speakerSearch }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("speaker-search-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        first = AudioTrack(url: directory.appendingPathComponent("first.mp3"), title: "Interview", album: "Science Show", duration: 300, kind: .podcast)
        second = AudioTrack(url: directory.appendingPathComponent("second.mp3"), title: "Panel", album: "Music Show", duration: 300, kind: .podcast)
        engine = StubAudioEngine()
        player = PlayerViewModel(
            library: [first, second],
            controller: PlaybackController(playlist: Playlist(tracks: [first, second], currentTrackID: first.id), engine: engine)
        )
        turns = [
            SpeakerTurn(trackID: first.id, speaker: "Bob", start: 0, end: 10, text: "What about solar energy?"),
            SpeakerTurn(trackID: first.id, speaker: "Alice", start: 10, end: 30, text: "Solar energy is growing."),
            SpeakerTurn(trackID: first.id, speaker: "Alice", start: 40, end: 45, text: "Sponsored message"),
            SpeakerTurn(trackID: second.id, speaker: "Ali", start: 20, end: 50, text: "We discussed solar energy and batteries."),
            SpeakerTurn(trackID: second.id, speaker: "Bob", start: 60, end: 70, text: "Thank you.")
        ]
        try saveMap(turns)
        search.playback.automaticMonitoring = false
        search.attach(store())
        search.open(player: player)
    }

    override func tearDown() async throws {
        search.close()
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> StudyFileStore<SpeakerSearchState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("speaker-search.json"))
    }

    private func saveMap(_ values: [SpeakerTurn]) throws {
        var state = SpeakerMapState()
        state.turns = values
        let mapStore = StudyFileStore<SpeakerMapState>(fileURL: directory.appendingPathComponent("speaker-map.json"))
        try mapStore.save(state)
        player.speakerMap.attach(mapStore)
    }

    func testAliasesCombineSpeakersAcrossEpisodesAndPersist() throws {
        XCTAssertTrue(search.saveAlias(name: " Alice ", aliasesText: "Ali\n\nA. Smith"))
        search.toggleSpeaker("Ali")
        XCTAssertEqual(search.results.map(\.id), [turns[1].id, turns[2].id, turns[3].id])
        let summary = try XCTUnwrap(search.summaries.first { $0.name == "Alice" })
        XCTAssertEqual(summary.episodeCount, 2)
        XCTAssertEqual(summary.duration, 55)
        XCTAssertEqual(player.speakerMap.saved.turns, turns)

        XCTAssertFalse(search.saveAlias(name: "Bob", aliasesText: "alice"))
        XCTAssertFalse(search.saveAlias(name: "", aliasesText: "Someone"))
        XCTAssertFalse(search.saveAlias(name: "Carol", aliasesText: " \n "))
        XCTAssertEqual(search.storage.saved.aliases.count, 1)

        let reopened = SpeakerSearchModel()
        reopened.attach(store())
        XCTAssertEqual(reopened.storage.saved.aliases, search.storage.saved.aliases)

        let group = try XCTUnwrap(search.storage.saved.aliases.first)
        XCTAssertTrue(search.deleteAlias(group.id))
        XCTAssertTrue(search.storage.saved.aliases.isEmpty)
        XCTAssertTrue(search.undo())
        XCTAssertEqual(search.storage.saved.aliases, [group])
    }

    func testPhrasesExclusionsFiltersAndOrdering() throws {
        search.query.text = "\"solar energy\" -batteries"
        XCTAssertEqual(search.results.map(\.id), [turns[0].id, turns[1].id])
        search.query.minimumDuration = 15
        XCTAssertEqual(search.results.map(\.id), [turns[1].id])

        search.query = SpeakerSearchQuery()
        search.query.show = "music"
        XCTAssertEqual(search.results.map(\.id), [turns[3].id, turns[4].id])
        search.query.episodeID = first.id
        XCTAssertTrue(search.results.isEmpty)

        search.query = SpeakerSearchQuery()
        search.query.order = .longest
        XCTAssertEqual(search.results.first?.id, turns[3].id)
        search.query.order = .reverseLibrary
        XCTAssertEqual(search.results.map(\.id), [turns[3].id, turns[4].id, turns[0].id, turns[1].id, turns[2].id])

        for invalid in ["\"unclosed", "-", "\"\""] {
            search.query.text = invalid
            XCTAssertNotNil(search.searchError, invalid)
            XCTAssertTrue(search.results.isEmpty)
            XCTAssertFalse(search.play())
            XCTAssertFalse(search.saveSearch(name: "Invalid"))
        }
    }

    func testSavedSearchesCanBeReplacedRenamedAndRestored() throws {
        XCTAssertFalse(search.saveSearch(name: "   "))
        search.query.text = "solar"
        XCTAssertTrue(search.saveSearch(name: "Energy"))
        let id = try XCTUnwrap(search.storage.saved.searches.first?.id)
        search.query.text = "batteries"
        XCTAssertFalse(search.saveSearch(name: "energy"))
        XCTAssertTrue(search.saveSearch(name: "energy", replacing: true))
        XCTAssertTrue(search.renameSearch(id, to: "Batteries"))
        search.query = SpeakerSearchQuery()
        search.applySearch(id)
        XCTAssertEqual(search.query.text, "batteries")
        search.close()

        let reopened = SpeakerSearchModel()
        reopened.attach(store())
        XCTAssertEqual(reopened.query.text, "batteries")
        XCTAssertEqual(reopened.storage.saved.searches.first?.name, "Batteries")

        XCTAssertTrue(search.deleteSearch(id))
        XCTAssertTrue(search.storage.saved.searches.isEmpty)
        XCTAssertTrue(search.undo())
        XCTAssertEqual(search.storage.saved.searches.first?.id, id)
    }

    func testContinuousPlaybackCrossesEpisodesWithContext() throws {
        XCTAssertTrue(search.saveAlias(name: "Alice", aliasesText: "Ali"))
        search.toggleSpeaker("Alice")
        search.query.text = "solar"
        search.query.includeContext = true
        XCTAssertTrue(search.play(), search.playback.errorText ?? "")
        XCTAssertEqual(search.playback.queue.map(\.id), [turns[0].id, turns[1].id, turns[3].id])

        engine.currentTime = 10
        search.playback.check()
        XCTAssertEqual(search.playback.active?.id, turns[1].id)
        engine.currentTime = 30
        search.playback.check()
        XCTAssertEqual(player.currentTrack?.id, second.id)
        XCTAssertEqual(player.currentTime, 20, accuracy: 0.001)

        search.playback.togglePause()
        XCTAssertFalse(player.isPlaying)
        search.playback.check()
        XCTAssertEqual(search.playback.active?.id, turns[3].id)
        search.playback.togglePause()
        XCTAssertTrue(player.isPlaying)

        engine.currentTime = 50
        search.playback.check()
        XCTAssertNil(search.playback.active)
        XCTAssertFalse(player.isPlaying)
        XCTAssertNil(try store().load()?.checkpoint)
    }

    func testResumeAfterReopeningSkipsChangedTurns() throws {
        XCTAssertTrue(search.play())
        engine.currentTime = 10
        search.playback.check()
        engine.currentTime = 16
        search.close()
        XCTAssertEqual(try store().load()?.checkpoint?.position, 16)

        var changed = turns
        changed[3].text = "Corrected transcript"
        try saveMap(changed)

        let reopened = SpeakerSearchModel()
        reopened.playback.automaticMonitoring = false
        reopened.attach(store())
        reopened.open(player: player)
        XCTAssertTrue(reopened.resume(), reopened.storage.errorText ?? "")
        XCTAssertEqual(player.currentTrack?.id, first.id)
        XCTAssertEqual(player.currentTime, 16, accuracy: 0.001)
        XCTAssertEqual(reopened.playback.queue.map(\.id), [turns[1].id, turns[2].id, turns[4].id])
        reopened.playback.stop()

        try saveMap([])
        XCTAssertFalse(reopened.resume())
        XCTAssertTrue(reopened.discardCheckpoint())
        XCTAssertNil(reopened.storage.saved.checkpoint)
    }

    func testUnavailableAudioIsSkippedAndManualSeekStopsSequence() throws {
        engine.missingURLs.insert(first.url)
        XCTAssertTrue(search.play())
        XCTAssertEqual(player.currentTrack?.id, second.id)
        XCTAssertEqual(search.playback.warnings.count, 3)

        XCTAssertTrue(player.seek(to: 25))
        search.playback.check()
        XCTAssertNil(search.playback.active)
        XCTAssertTrue(player.isPlaying)

        engine.missingURLs.insert(second.url)
        XCTAssertFalse(search.play())
        XCTAssertNil(search.playback.active)
        XCTAssertNotNil(search.playback.errorText)
        XCTAssertNotNil(search.storage.saved.checkpoint)
    }

    func testMissingEpisodeAndCorruptStorageRecovery() throws {
        let missing = SpeakerTurn(trackID: UUID(), speaker: "Carol", start: 0, end: 5, text: "Lost episode")
        try saveMap(turns + [missing])
        let result = try XCTUnwrap(search.results.first { $0.id == missing.id })
        XCTAssertNotNil(result.unavailableReason)
        XCTAssertFalse(search.play(from: missing.id, onlyOne: true))

        let corrupt = Data("broken".utf8)
        try corrupt.write(to: store().fileURL)
        search.attach(store())
        XCTAssertTrue(search.storage.loadFailed)
        XCTAssertFalse(search.saveSearch(name: "Blocked"))
        XCTAssertEqual(try Data(contentsOf: store().fileURL), corrupt)
        XCTAssertTrue(search.recover())
        XCTAssertEqual(try Data(contentsOf: store().backupURL), corrupt)
        XCTAssertTrue(search.saveSearch(name: "After recovery"))
    }

    func testSaveFailureAndExportProtection() throws {
        let output = directory.appendingPathComponent("search.md")
        search.query.text = "batteries"
        XCTAssertTrue(search.export(to: output))
        let content = try String(contentsOf: output, encoding: .utf8)
        XCTAssertTrue(content.contains("## Panel"))
        XCTAssertTrue(content.contains("**Ali**"))
        XCTAssertFalse(content.contains("## Interview"))
        XCTAssertFalse(search.export(to: store().fileURL))
        search.query.text = "nothing matches this"
        XCTAssertFalse(search.export(to: output))

        let blocked = directory.appendingPathComponent("blocked")
        try Data("file".utf8).write(to: blocked)
        let failing = SpeakerSearchModel()
        failing.attach(StudyFileStore(fileURL: blocked.appendingPathComponent("search.json")))
        failing.open(player: player)
        XCTAssertFalse(failing.saveSearch(name: "Cannot save"))
        XCTAssertTrue(failing.storage.saved.searches.isEmpty)
        XCTAssertNotNil(failing.storage.errorText)

        let host = NSHostingView(rootView: SpeakerSearchView(model: player, onClose: {}))
        host.frame = NSRect(x: 0, y: 0, width: 1040, height: 740)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, 1040)
    }
}
