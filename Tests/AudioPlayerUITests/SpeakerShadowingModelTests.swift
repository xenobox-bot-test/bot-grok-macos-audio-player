import Foundation
import SwiftUI
import AppKit
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class SpeakerShadowingModelTests: XCTestCase {
    private var directory: URL!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var engine: StubAudioEngine!
    private var player: PlayerViewModel!
    private var turns: [SpeakerTurn] = []
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)

    private var shadowing: SpeakerShadowingModel { player.speakerShadowing }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("speaker-shadowing-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        first = AudioTrack(url: directory.appendingPathComponent("first.mp3"), title: "Interview", duration: 300, kind: .podcast)
        second = AudioTrack(url: directory.appendingPathComponent("second.mp3"), title: "Panel", duration: 300, kind: .podcast)
        engine = StubAudioEngine()
        player = PlayerViewModel(
            library: [first, second],
            controller: PlaybackController(playlist: Playlist(tracks: [first, second], currentTrackID: first.id), engine: engine)
        )
        turns = [
            SpeakerTurn(trackID: first.id, speaker: "Alice", start: 10, end: 15, text: "Good morning everyone."),
            SpeakerTurn(trackID: first.id, speaker: "Bob", start: 15, end: 20, text: "Hello."),
            SpeakerTurn(trackID: first.id, speaker: "Alice", start: 30, end: 90, text: "A long explanation."),
            SpeakerTurn(trackID: second.id, speaker: "Ali", start: 20, end: 26, text: "Let us continue."),
            SpeakerTurn(trackID: second.id, speaker: "Alice", start: 40, end: 44, text: "See you next time.")
        ]
        try saveMap(turns)
        XCTAssertTrue(player.speakerSearch.saveAlias(name: "Alice", aliasesText: "Ali"))
        shadowing.playback.automaticMonitoring = false
        shadowing.now = { [weak self] in self?.clock ?? Date(timeIntervalSince1970: 0) }
        shadowing.attach(store())
        shadowing.open(player: player)
    }

    override func tearDown() async throws {
        shadowing.close()
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> StudyFileStore<SpeakerShadowingState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("speaker-shadowing.json"))
    }

    private func saveMap(_ values: [SpeakerTurn]) throws {
        var state = SpeakerMapState()
        state.turns = values
        let mapStore = StudyFileStore<SpeakerMapState>(fileURL: directory.appendingPathComponent("speaker-map.json"))
        try mapStore.save(state)
        player.speakerMap.attach(mapStore)
    }

    private func createDeck(limit: Int = 20) {
        XCTAssertTrue(
            shadowing.createDeck(name: "Daily Practice", speaker: "Alice", maximumDuration: 30, limit: limit),
            shadowing.storage.errorText ?? ""
        )
    }

    func testDeckCreationUsesAliasesAndRejectsInvalidInput() throws {
        XCTAssertFalse(shadowing.createDeck(name: "", speaker: "Alice", maximumDuration: 30, limit: 20))
        XCTAssertFalse(shadowing.createDeck(name: "Empty", speaker: "", maximumDuration: 30, limit: 20))
        XCTAssertFalse(shadowing.createDeck(name: "Unknown", speaker: "Nobody", maximumDuration: 30, limit: 20))
        XCTAssertFalse(shadowing.createDeck(name: "Invalid", speaker: "Alice", maximumDuration: .nan, limit: 20))
        createDeck(limit: 1)
        XCTAssertEqual(shadowing.deck?.cards.map(\.id), [turns[0].id])
        XCTAssertFalse(shadowing.createDeck(name: "daily practice", speaker: "Alice", maximumDuration: 30, limit: 20))
        XCTAssertTrue(shadowing.addNewCards(maximumDuration: 30))
        XCTAssertEqual(shadowing.deck?.cards.map(\.id), [turns[0].id, turns[3].id, turns[4].id])
        XCTAssertFalse(shadowing.addNewCards(maximumDuration: 30))

        let reopened = SpeakerShadowingModel()
        reopened.attach(store())
        XCTAssertEqual(reopened.storage.saved, shadowing.storage.saved)
    }

    func testListeningSpeakingRepetitionAndRating() throws {
        createDeck()
        XCTAssertTrue(shadowing.start())
        XCTAssertFalse(shadowing.showsTranscript)
        engine.currentTime = 15
        shadowing.playback.check()
        XCTAssertTrue(shadowing.speaking)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(shadowing.remainingSpeakingTime, 5, accuracy: 0.001)

        clock = clock.addingTimeInterval(2)
        shadowing.toggleCountdown()
        XCTAssertTrue(shadowing.countdownPaused)
        clock = clock.addingTimeInterval(20)
        shadowing.playback.check()
        XCTAssertEqual(shadowing.remainingSpeakingTime, 3, accuracy: 0.001)
        shadowing.toggleCountdown()
        clock = clock.addingTimeInterval(3)
        shadowing.playback.check()

        XCTAssertFalse(shadowing.speaking)
        XCTAssertEqual(shadowing.repetition, 2)
        XCTAssertTrue(player.isPlaying)
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)

        engine.currentTime = 15
        shadowing.playback.check()
        shadowing.finishSpeaking()
        XCTAssertTrue(shadowing.awaitingRating)
        XCTAssertTrue(shadowing.showsTranscript)
        XCTAssertTrue(shadowing.rate(.good))
        XCTAssertEqual(player.currentTrack?.id, second.id)
        XCTAssertEqual(shadowing.repetition, 1)
        XCTAssertEqual(shadowing.deck?.cards.first?.attempts, 1)
        XCTAssertEqual(shadowing.deck?.cards.first?.dueAt, clock.addingTimeInterval(86_400))

        XCTAssertTrue(shadowing.rate(.again))
        XCTAssertTrue(shadowing.rate(.easy))
        XCTAssertNil(shadowing.playback.active)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(try store().load(), shadowing.storage.saved)

        shadowing.filter = .due
        XCTAssertTrue(shadowing.visibleCards.isEmpty)
        clock = clock.addingTimeInterval(600)
        XCTAssertEqual(shadowing.visibleCards.map(\.id), [turns[3].id])
        shadowing.filter = .difficult
        XCTAssertEqual(shadowing.visibleCards.map(\.id), [turns[3].id])
    }

    func testAutomaticAdvanceAndSharedStopButton() throws {
        createDeck()
        var settings = ShadowingSettings()
        settings.repetitions = 1
        settings.automaticAdvance = true
        settings.hideTranscript = false
        XCTAssertTrue(shadowing.updateSettings(settings))
        XCTAssertTrue(shadowing.start())
        XCTAssertTrue(shadowing.showsTranscript)
        engine.currentTime = 15
        shadowing.playback.check()
        clock = clock.addingTimeInterval(5)
        shadowing.playback.check()
        XCTAssertEqual(shadowing.activeCard?.id, turns[3].id)
        engine.currentTime = 26
        shadowing.playback.check()
        XCTAssertTrue(shadowing.speaking)
        shadowing.playback.stop()
        XCTAssertNil(shadowing.activeCard)
        XCTAssertFalse(shadowing.speaking)
    }

    func testNotesSuspensionRemovalAndUndoPreserveProgress() throws {
        createDeck()
        XCTAssertTrue(shadowing.start(cardID: turns[0].id))
        XCTAssertTrue(shadowing.rate(.hard))
        XCTAssertTrue(shadowing.saveNote("  Stress the first word  ", cardID: turns[0].id))
        XCTAssertEqual(shadowing.deck?.cards.first?.note, "Stress the first word")
        XCTAssertFalse(shadowing.saveNote(String(repeating: "a", count: 2001), cardID: turns[0].id))

        XCTAssertTrue(shadowing.start(cardID: turns[0].id))
        XCTAssertTrue(shadowing.rate(.good))
        XCTAssertTrue(shadowing.undo())
        XCTAssertEqual(shadowing.deck?.cards.first?.note, "")
        XCTAssertEqual(shadowing.deck?.cards.first?.attempts, 2)

        XCTAssertTrue(shadowing.toggleSuspended(turns[0].id))
        XCTAssertFalse(shadowing.start(cardID: turns[0].id))
        XCTAssertTrue(shadowing.removeCard(turns[3].id))
        XCTAssertEqual(shadowing.deck?.cards.count, 2)
        XCTAssertTrue(shadowing.undo())
        XCTAssertEqual(shadowing.deck?.cards.count, 3)

        XCTAssertTrue(shadowing.resetProgress())
        XCTAssertEqual(shadowing.deck?.cards.first?.attempts, 0)
        XCTAssertTrue(shadowing.undo())
        XCTAssertEqual(shadowing.deck?.cards.first?.attempts, 2)

        var invalid = ShadowingSettings()
        invalid.repetitions = 0
        XCTAssertFalse(shadowing.updateSettings(invalid))
        XCTAssertFalse(shadowing.renameDeck(" "))
        XCTAssertTrue(shadowing.renameDeck("Morning Practice"))
        XCTAssertTrue(shadowing.deleteDeck())
        XCTAssertNil(shadowing.deck)
        XCTAssertTrue(shadowing.undo())
        XCTAssertEqual(shadowing.deck?.name, "Morning Practice")
    }

    func testChangedSpeakerMapAndMissingAudio() throws {
        createDeck()
        var changed = turns
        changed[0].text = "Good afternoon everyone."
        changed.removeAll { $0.id == turns[4].id }
        try saveMap(changed)
        XCTAssertTrue(shadowing.start())
        XCTAssertEqual(shadowing.playback.queue.map(\.id), [turns[3].id])
        shadowing.stop()

        XCTAssertTrue(shadowing.synchronizeDeck())
        XCTAssertEqual(shadowing.deck?.cards.map(\.id), [turns[0].id, turns[3].id])
        XCTAssertEqual(shadowing.deck?.cards.first?.turn.text, "Good afternoon everyone.")

        engine.missingURLs = [first.url, second.url]
        XCTAssertFalse(shadowing.start())
        XCTAssertNil(shadowing.activeCard)
        XCTAssertNotNil(shadowing.playback.errorText)
    }

    func testRatingSaveFailureKeepsCurrentCard() throws {
        createDeck()
        XCTAssertTrue(shadowing.start())
        let savedData = try Data(contentsOf: store().fileURL)
        try FileManager.default.removeItem(at: store().fileURL)
        try FileManager.default.createDirectory(at: store().fileURL, withIntermediateDirectories: false)

        XCTAssertFalse(shadowing.rate(.good))
        XCTAssertEqual(shadowing.activeCard?.id, turns[0].id)
        XCTAssertEqual(shadowing.deck?.cards.first?.attempts, 0)
        XCTAssertNotNil(shadowing.storage.errorText)

        try FileManager.default.removeItem(at: store().fileURL)
        try savedData.write(to: store().fileURL)
        XCTAssertTrue(shadowing.rate(.good))
        XCTAssertEqual(shadowing.activeCard?.id, turns[3].id)
    }

    func testCorruptStorageRecoveryExportAndRendering() throws {
        createDeck()
        let output = directory.appendingPathComponent("practice.md")
        XCTAssertTrue(shadowing.export(to: output))
        let content = try String(contentsOf: output, encoding: .utf8)
        XCTAssertTrue(content.contains("# Daily Practice"))
        XCTAssertTrue(content.contains("Good morning everyone."))
        XCTAssertFalse(shadowing.export(to: store().fileURL))

        let corrupt = Data("not json".utf8)
        try corrupt.write(to: store().fileURL)
        shadowing.attach(store())
        XCTAssertTrue(shadowing.storage.loadFailed)
        XCTAssertFalse(shadowing.start())
        XCTAssertFalse(shadowing.createDeck(name: "New", speaker: "Alice", maximumDuration: 30, limit: 5))
        XCTAssertEqual(try Data(contentsOf: store().fileURL), corrupt)
        XCTAssertTrue(shadowing.recover())
        XCTAssertEqual(try Data(contentsOf: store().backupURL), corrupt)

        let host = NSHostingView(rootView: SpeakerShadowingView(model: player, onClose: {}))
        host.frame = NSRect(x: 0, y: 0, width: 1000, height: 720)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, 1000)
    }
}
