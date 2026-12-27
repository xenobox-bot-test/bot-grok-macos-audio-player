import Foundation
import SwiftUI
import AppKit
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class SpeakerMapModelTests: XCTestCase {
    private var directory: URL!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var engine: StubAudioEngine!
    private var player: PlayerViewModel!

    private var map: SpeakerMapModel { player.speakerMap }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("speaker-map-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        first = AudioTrack(url: directory.appendingPathComponent("first.mp3"), title: "Interview", duration: 300, kind: .podcast)
        second = AudioTrack(url: directory.appendingPathComponent("second.mp3"), title: "Panel", duration: 300, kind: .podcast)
        engine = StubAudioEngine()
        player = PlayerViewModel(
            library: [first, second],
            controller: PlaybackController(playlist: Playlist(tracks: [first, second], currentTrackID: first.id), engine: engine)
        )
        map.automaticMonitoring = false
        map.attach(store())
        XCTAssertTrue(player.selectQueueTrack(id: first.id))
        map.open(player: player)
    }

    override func tearDown() async throws {
        map.close()
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> StudyFileStore<SpeakerMapState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("speaker-map.json"))
    }

    @discardableResult
    private func add(_ speaker: String, _ start: String, _ end: String, text: String = "") throws -> UUID {
        XCTAssertTrue(map.beginNew())
        var draft = try XCTUnwrap(map.draft)
        draft.speaker = speaker
        draft.startText = start
        draft.endText = end
        draft.text = text
        map.draft = draft
        XCTAssertTrue(map.saveDraft(), map.errorText ?? "")
        return draft.id
    }

    private func writeTranscript(_ content: String, name: String = "first.vtt") throws -> URL {
        let url = directory.appendingPathComponent(name)
        try content.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    func testManualTurnsPersistAndRejectOverlapsAndInvalidTimes() throws {
        let id = try add("  Alice   Smith ", "0:10", "0:20.5", text: "Opening answer")
        XCTAssertEqual(map.turns.first?.speaker, "Alice Smith")
        XCTAssertEqual(try store().load(), map.saved)

        XCTAssertTrue(map.beginNew())
        map.draft?.speaker = "Bob"
        map.draft?.startText = "15"
        map.draft?.endText = "25"
        XCTAssertFalse(map.saveDraft())
        XCTAssertNotNil(map.draft)
        XCTAssertTrue(map.errorText?.contains("overlaps") == true)
        XCTAssertEqual(map.turns.count, 1)

        map.draft?.startText = "20.5"
        map.draft?.endText = "301"
        XCTAssertFalse(map.saveDraft())
        map.draft?.endText = "30"
        XCTAssertTrue(map.saveDraft())

        XCTAssertTrue(map.edit(id))
        map.draft?.text = "Corrected answer"
        XCTAssertTrue(map.saveDraft())
        let reopened = SpeakerMapModel()
        reopened.attach(store())
        XCTAssertEqual(reopened.saved.turns(for: first.id).map(\.text), ["Corrected answer", ""])

        XCTAssertTrue(map.selectTrack(second.id))
        XCTAssertTrue(map.turns.isEmpty)
        try add("Alice Smith", "10", "20")
        XCTAssertEqual(map.saved.turns.count, 3)
    }

    func testTranscriptPreviewPreservesExistingTurnsAndAppliesOffset() throws {
        let manual = try add("Moderator", "8", "12", text: "Manual correction")
        _ = try writeTranscript("""
        WEBVTT

        00:00:01.000 --> 00:00:05.000
        <v Alice>Welcome to the show

        00:00:05.000 --> 00:00:15.000
        <v Alice>Let us begin

        00:00:20.000 --> 00:00:25.000
        Bob: Thanks for having me

        00:00:25.000 --> 00:00:28.000
        I am happy to be here

        00:00:40.000 --> 00:00:42.000
        [Music]
        """)
        player.transcriptTimingOffsetSettings = TranscriptTimingOffset.setting(
            offset: 1,
            forPaths: [TranscriptTimingOffset.trackKey(for: first.url)],
            in: player.transcriptTimingOffsetSettings
        )
        XCTAssertTrue(map.prepareImport(continueUnlabeled: true), map.errorText ?? "")
        XCTAssertEqual(map.turns.count, 1)
        let preview = try XCTUnwrap(map.importPreview)
        XCTAssertEqual(preview.turns.map(\.speaker), ["Alice", "Alice", "Bob"])
        XCTAssertEqual(preview.turns.map(\.start), [0, 12, 19])
        XCTAssertEqual(preview.turns.map(\.end), [8, 14, 27])
        XCTAssertEqual(preview.skippedCues, 1)
        XCTAssertTrue(map.applyImport(), map.errorText ?? "")
        XCTAssertTrue(map.turns.contains(where: { $0.id == manual && $0.text == "Manual correction" }))
        XCTAssertEqual(try store().load(), map.saved)

        XCTAssertTrue(map.prepareImport(continueUnlabeled: true))
        XCTAssertEqual(map.importPreview?.turns.count, 0)
        XCTAssertFalse(map.applyImport())
        map.cancelImport()
        XCTAssertTrue(map.undo())
        XCTAssertEqual(map.turns.map(\.id), [manual])
    }

    func testImportErrorsAndExplicitFileImport() throws {
        XCTAssertFalse(map.prepareImport())
        XCTAssertTrue(map.errorText?.contains("No transcript") == true)

        let bad = try writeTranscript("not a transcript", name: "bad.txt")
        XCTAssertFalse(map.prepareImport(file: bad))

        let unreadable = directory.appendingPathComponent("first.vtt")
        try FileManager.default.createDirectory(at: unreadable, withIntermediateDirectories: false)
        XCTAssertFalse(map.prepareImport())
        XCTAssertTrue(map.errorText?.contains("Could not read") == true)

        let srt = try writeTranscript("""
        1
        00:00:02,000 --> 00:00:06,000
        [진행자] 안녕하세요

        2
        00:00:06,000 --> 00:00:09,000
        다음 이야기입니다
        """, name: "chosen.srt")
        XCTAssertTrue(map.prepareImport(file: srt), map.errorText ?? "")
        XCTAssertEqual(map.importPreview?.turns.map(\.speaker), ["진행자"])
        XCTAssertEqual(map.importPreview?.skippedCues, 1)
        XCTAssertTrue(map.applyImport())
    }

    func testLiveMarkingSplittingRenamingAndUndo() throws {
        XCTAssertTrue(player.seek(to: 10))
        XCTAssertTrue(map.beginLiveMark(speaker: "Alice"))
        XCTAssertFalse(map.selectTrack(second.id))
        XCTAssertFalse(map.finishLiveMark())
        XCTAssertNotNil(map.liveMark)
        XCTAssertTrue(player.seek(to: 30))
        XCTAssertTrue(map.finishLiveMark(), map.errorText ?? "")
        XCTAssertNil(map.liveMark)
        let id = try XCTUnwrap(map.turns.first?.id)

        XCTAssertFalse(map.split(id, timeText: "40", secondSpeaker: "Bob"))
        XCTAssertTrue(map.split(id, timeText: "0:20", secondSpeaker: "Bob"))
        XCTAssertEqual(map.turns.map(\.speaker), ["Alice", "Bob"])
        XCTAssertEqual(map.turns.map(\.start), [10, 20])

        XCTAssertTrue(map.rename("Bob", to: "alice"))
        XCTAssertEqual(map.speakers.count, 1)
        XCTAssertEqual(map.speakers.first?.speaker, "Alice")
        XCTAssertEqual(map.speakers.first?.duration, 20)
        XCTAssertEqual(map.speakers.first?.share, 1)

        XCTAssertTrue(map.undo())
        XCTAssertEqual(map.turns.map(\.speaker), ["Alice", "Bob"])
        XCTAssertTrue(map.clearSelectedEpisode())
        XCTAssertTrue(map.turns.isEmpty)
        XCTAssertTrue(map.undo())
        XCTAssertEqual(map.turns.count, 2)
    }

    func testSelectedSpeakerPlaybackSkipsOthersAndPausesAtEnd() throws {
        try add("Alice", "10", "20", text: "First answer")
        try add("Bob", "20", "30", text: "Question")
        try add("Alice", "40", "50", text: "Second answer")

        map.toggleSpeaker(SpeakerMapTime.key("Bob"))
        XCTAssertEqual(map.visibleTurns.count, 2)
        XCTAssertTrue(map.playIncluded(), map.errorText ?? "")
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)
        XCTAssertTrue(player.isPlaying)

        engine.currentTime = 20
        map.checkPlayback()
        XCTAssertEqual(player.currentTime, 40, accuracy: 0.001)
        XCTAssertEqual(map.activeTurn?.speaker, "Alice")

        map.togglePlaybackPause()
        XCTAssertFalse(player.isPlaying)
        map.checkPlayback()
        XCTAssertNotNil(map.activeTurn)
        map.togglePlaybackPause()
        XCTAssertTrue(player.isPlaying)

        engine.currentTime = 50
        map.checkPlayback()
        XCTAssertFalse(player.isPlaying)
        XCTAssertNil(map.activeTurn)

        map.search = "SECOND"
        XCTAssertEqual(map.visibleTurns.map(\.text), ["Second answer"])
    }

    func testPlaybackFromCurrentTimeManualSeekAndEpisodeChange() throws {
        let alice = try add("Alice", "10", "20")
        try add("Bob", "30", "40")
        XCTAssertTrue(player.seek(to: 15))
        XCTAssertTrue(map.playIncluded(fromCurrentTime: true))
        XCTAssertEqual(player.currentTime, 15, accuracy: 0.001)

        XCTAssertTrue(player.seek(to: 16))
        map.checkPlayback()
        XCTAssertNil(map.activeTurn)
        XCTAssertTrue(player.isPlaying)

        XCTAssertTrue(map.playTurn(alice))
        XCTAssertTrue(player.playFromLibrary(trackID: second.id))
        map.checkPlayback()
        XCTAssertNil(map.activeTurn)
        XCTAssertEqual(player.currentTrack?.id, second.id)
        XCTAssertTrue(player.isPlaying)

        XCTAssertTrue(map.playTurn(alice))
        XCTAssertTrue(map.delete(alice))
        XCTAssertNil(map.activeTurn)
        XCTAssertFalse(player.isPlaying)
    }

    func testPlaybackAndSaveFailuresKeepUsefulState() throws {
        let id = try add("Alice", "10", "20")
        engine.missingURLs.insert(first.url)
        XCTAssertFalse(map.playTurn(id))
        XCTAssertNil(map.activeTurn)
        XCTAssertNotNil(map.errorText)
        engine.missingURLs.remove(first.url)

        let blocked = directory.appendingPathComponent("blocked")
        try Data("file".utf8).write(to: blocked)
        let failing = SpeakerMapModel()
        failing.automaticMonitoring = false
        failing.attach(StudyFileStore(fileURL: blocked.appendingPathComponent("speaker-map.json")))
        failing.open(player: player)
        XCTAssertTrue(failing.beginNew())
        failing.draft?.speaker = "Bob"
        failing.draft?.startText = "20"
        failing.draft?.endText = "30"
        XCTAssertFalse(failing.saveDraft())
        XCTAssertNotNil(failing.draft)
        XCTAssertTrue(failing.saved.turns.isEmpty)
        XCTAssertNotNil(failing.errorText)
    }

    func testCorruptStorageRecoveryAndExport() throws {
        let corrupt = Data("broken json".utf8)
        try corrupt.write(to: store().fileURL)
        map.reload()
        XCTAssertTrue(map.loadFailed)
        XCTAssertFalse(map.beginNew())
        XCTAssertEqual(try Data(contentsOf: store().fileURL), corrupt)

        XCTAssertTrue(map.recover(), map.errorText ?? "")
        XCTAssertFalse(map.loadFailed)
        XCTAssertEqual(try Data(contentsOf: store().backupURL), corrupt)

        try add("Alice", "0", "10", text: "Hello")
        try add("Bob", "10", "40", text: "Longer answer")
        let output = directory.appendingPathComponent("speakers.md")
        XCTAssertTrue(map.export(to: output))
        let markdown = try String(contentsOf: output, encoding: .utf8)
        XCTAssertTrue(markdown.contains("# Interview — Speaker Map"))
        XCTAssertTrue(markdown.contains("Bob: 0:30 (75%, 1 turns)"))
        XCTAssertTrue(markdown.contains("**Alice**: Hello"))
        XCTAssertFalse(map.export(to: store().fileURL))
    }

    func testTimeParsingAndViewRendering() throws {
        XCTAssertEqual(try SpeakerMapTime.parse("1:02:03.250"), 3723.25, accuracy: 0.001)
        XCTAssertEqual(SpeakerMapTime.format(3723.25), "1:02:03.25")
        for invalid in ["", "-1", "nan", "1:60", "1:60:00", "1..2", "1:2:3:4", "2."] {
            XCTAssertThrowsError(try SpeakerMapTime.parse(invalid), invalid)
        }
        try add("Alice", "0", "10")
        let host = NSHostingView(rootView: SpeakerMapView(model: player, onClose: {}))
        host.frame = NSRect(x: 0, y: 0, width: 1000, height: 720)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, 1000)
    }
}
