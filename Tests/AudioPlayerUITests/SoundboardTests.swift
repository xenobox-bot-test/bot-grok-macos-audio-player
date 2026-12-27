import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class SoundboardTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var a: AudioTrack!
    private var b: AudioTrack!
    private var c: AudioTrack!
    private var model: SoundboardModel!
    private var clock = Date(timeIntervalSinceReferenceDate: 1000)

    private var storeURL: URL { directory.appendingPathComponent("soundboards.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("soundboards-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        a = AudioTrack(url: directory.appendingPathComponent("a.mp3"), title: "Applause", duration: 60)
        b = AudioTrack(url: directory.appendingPathComponent("b.mp3"), title: "Rain", duration: 60)
        c = AudioTrack(url: directory.appendingPathComponent("c.mp3"), title: "Bell", duration: 60)
        for track in [a!, b!, c!] {
            try Data([1, 2, 3]).write(to: track.url)
        }
        engine = StubAudioEngine()
        player = PlayerViewModel(
            library: [a, b, c],
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: engine)
        )
        player.chapterPlaylists.automaticMonitoring = false
        clock = Date(timeIntervalSinceReferenceDate: 1000)
        model = SoundboardModel()
        model.now = { [weak self] in self?.clock ?? Date(timeIntervalSinceReferenceDate: 1000) }
        model.attach(StudyFileStore<SoundboardState>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func board() throws -> UUID {
        try XCTUnwrap(model.create(name: "Live Show"))
    }

    @discardableResult
    private func add(_ track: AudioTrack, to boardID: UUID, shortcut: Int? = nil,
                     repetitions: Int = 1, cooldown: TimeInterval = 0) -> SoundboardPad {
        let pad = SoundboardPad(
            name: track.title,
            audio: AudioToolSegment(track: track, start: 5, end: 15),
            shortcut: shortcut,
            repetitions: repetitions,
            cooldown: cooldown
        )
        XCTAssertTrue(model.savePad(pad, in: boardID))
        return pad
    }

    private func finishSegment() {
        engine.currentTime = 15
        model.check()
    }

    func testBoardAndPadValidation() throws {
        XCTAssertNil(model.create(name: "  "))
        let id = try board()
        let first = add(a, to: id, shortcut: 1)
        let conflict = SoundboardPad(name: "Conflict", audio: AudioToolSegment(track: b), shortcut: 1)
        XCTAssertFalse(model.savePad(conflict, in: id))

        var invalid = SoundboardPad(name: "Invalid", audio: AudioToolSegment(track: b), shortcut: 10)
        XCTAssertFalse(model.savePad(invalid, in: id))
        invalid.shortcut = 0
        invalid.repetitions = 51
        XCTAssertFalse(model.savePad(invalid, in: id))
        invalid.repetitions = 0
        invalid.cooldown = -1
        XCTAssertFalse(model.savePad(invalid, in: id))
        invalid.cooldown = 3600
        XCTAssertTrue(model.savePad(invalid, in: id))
        invalid.id = UUID()
        invalid.shortcut = nil
        invalid.audio.end = 61
        XCTAssertFalse(model.savePad(invalid, in: id))

        XCTAssertEqual(model.state.selected?.pads.count, 2)
        XCTAssertEqual(model.state.selected?.pads.first?.id, first.id)
        XCTAssertEqual(model.state.selected?.nextShortcut(), 2)
    }

    func testRepeatedPlaybackPauseAndToggle() throws {
        let id = try board()
        let pad = add(a, to: id, shortcut: 1, repetitions: 2)
        XCTAssertTrue(model.triggerShortcut(1, in: id))
        XCTAssertEqual(player.currentTime, 5, accuracy: 0.001)
        XCTAssertEqual(model.repetition, 1)

        model.togglePause()
        XCTAssertFalse(player.isPlaying)
        model.togglePause()
        XCTAssertTrue(player.isPlaying)
        XCTAssertTrue(model.seek(to: 10))
        XCTAssertFalse(model.seek(to: 15))

        finishSegment()
        XCTAssertTrue(model.isActive)
        XCTAssertEqual(model.repetition, 2)
        XCTAssertEqual(player.currentTime, 5, accuracy: 0.001)
        finishSegment()
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(model.state.selected?.pad(pad.id)?.triggerCount, 1)

        XCTAssertTrue(model.trigger(pad.id, in: id))
        XCTAssertTrue(model.trigger(pad.id, in: id))
        XCTAssertFalse(model.isActive)
        XCTAssertFalse(player.isPlaying)

        XCTAssertTrue(model.configure(id, retrigger: .restart, skipUnavailable: false))
        XCTAssertTrue(model.trigger(pad.id, in: id))
        XCTAssertTrue(model.seek(to: 12))
        XCTAssertTrue(model.trigger(pad.id, in: id))
        XCTAssertEqual(player.currentTime, 5, accuracy: 0.001)
        XCTAssertEqual(model.state.selected?.pad(pad.id)?.triggerCount, 4)
        XCTAssertFalse(model.triggerShortcut(9, in: id))
    }

    func testContinuousLoopAndCooldown() throws {
        let id = try board()
        let loop = add(b, to: id, repetitions: 0, cooldown: 10)
        XCTAssertTrue(model.trigger(loop.id, in: id))
        finishSegment()
        finishSegment()
        XCTAssertTrue(model.isActive)
        XCTAssertEqual(model.repetition, 3)
        model.stop()

        XCTAssertFalse(model.trigger(loop.id, in: id))
        XCTAssertNotNil(model.errorText)
        clock = clock.addingTimeInterval(9)
        XCTAssertFalse(model.trigger(loop.id, in: id))
        clock = clock.addingTimeInterval(1)
        XCTAssertTrue(model.trigger(loop.id, in: id))
        model.stop()

        XCTAssertTrue(model.resetUsage(id))
        XCTAssertEqual(model.state.selected?.pad(loop.id)?.triggerCount, 0)
        XCTAssertNil(model.state.selected?.pad(loop.id)?.lastTriggered)
    }

    func testQueueOrderingSkippingAndPersistence() throws {
        let id = try board()
        let first = add(a, to: id)
        let second = add(b, to: id, repetitions: 0)
        let third = add(c, to: id)
        XCTAssertFalse(model.playQueue(id))
        for pad in [first, second, third] {
            XCTAssertTrue(model.enqueue(pad.id, in: id))
        }
        let lastEntry = try XCTUnwrap(model.state.selected?.queue.last)
        XCTAssertTrue(model.moveQueueEntry(lastEntry.id, by: -1, in: id))
        XCTAssertEqual(model.state.selected?.queue.map(\.padID), [first.id, third.id, second.id])
        XCTAssertEqual(model.state.selected?.queuedDuration ?? 0, 30, accuracy: 0.001)

        try FileManager.default.removeItem(at: c.url)
        XCTAssertTrue(model.playQueue(id))
        XCTAssertFalse(model.moveQueueEntry(lastEntry.id, by: 1, in: id))
        finishSegment()
        XCTAssertFalse(model.isActive)
        XCTAssertNotNil(model.errorText)
        XCTAssertEqual(model.state.selected?.queue.map(\.padID), [third.id, second.id])

        XCTAssertTrue(model.configure(id, retrigger: .stop, skipUnavailable: true))
        XCTAssertTrue(model.playQueue(id))
        XCTAssertEqual(model.activePadID, second.id)

        let restored = SoundboardModel()
        restored.attach(StudyFileStore<SoundboardState>(fileURL: storeURL))
        XCTAssertEqual(restored.state, model.state)
        XCTAssertFalse(restored.isActive)

        finishSegment()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(model.state.selected?.queue.isEmpty == true)
    }

    func testEditingCopyingAndRemovingPads() throws {
        let id = try board()
        let first = add(a, to: id, shortcut: 1)
        let second = add(b, to: id, shortcut: 2)
        XCTAssertTrue(model.movePad(second.id, by: -1, in: id))
        XCTAssertFalse(model.movePad(second.id, by: -1, in: id))
        XCTAssertEqual(model.state.selected?.pads.map(\.id), [second.id, first.id])

        let other = try XCTUnwrap(model.create(name: "Other"))
        add(c, to: other, shortcut: 1)
        let copied = try XCTUnwrap(model.copyPad(first.id, from: id, to: other))
        let copiedPad = try XCTUnwrap(model.state.boards.first(where: { $0.id == other })?.pad(copied))
        XCTAssertEqual(copiedPad.shortcut, 2)

        XCTAssertTrue(model.enqueue(first.id, in: id))
        XCTAssertTrue(model.playQueue(id))
        var edited = first
        edited.name = "Big Applause"
        XCTAssertTrue(model.savePad(edited, in: id))
        XCTAssertFalse(model.isActive)

        XCTAssertTrue(model.removePad(first.id, from: id))
        let remaining = try XCTUnwrap(model.state.boards.first(where: { $0.id == id }))
        XCTAssertTrue(remaining.queue.isEmpty)
        model.undo()
        XCTAssertEqual(model.state.boards.first(where: { $0.id == id })?.queue.first?.padID, first.id)

        XCTAssertTrue(model.delete(id))
        model.undo()
        XCTAssertTrue(model.state.boards.contains(where: { $0.id == id }))
    }

    func testMissingAudioAndMutualExclusion() throws {
        let id = try board()
        let first = add(a, to: id)
        let second = add(b, to: id)
        XCTAssertTrue(model.trigger(first.id, in: id))
        try FileManager.default.removeItem(at: b.url)
        XCTAssertFalse(model.trigger(second.id, in: id))
        XCTAssertEqual(model.activePadID, first.id)
        XCTAssertNotNil(model.unavailableReason(second))

        let stories = player.chapterPlaylists.branchingStories
        stories.connect(player: player)
        let story = try XCTUnwrap(stories.create(name: "Story", openingTrackID: c.id))
        XCTAssertTrue(stories.resume(story))
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(model.trigger(first.id, in: id))
        XCTAssertFalse(stories.isActive)

        XCTAssertTrue(player.playFromLibrary(trackID: c.id))
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(player.isPlaying)

        XCTAssertTrue(model.trigger(first.id, in: id))
        player.controller.trackDidFinish()
        XCTAssertFalse(model.isActive)

        var repaired = second
        repaired.audio = AudioToolSegment(track: c, start: 5, end: 15)
        XCTAssertTrue(model.savePad(repaired, in: id))
        XCTAssertNil(model.unavailableReason(repaired))
        XCTAssertTrue(model.trigger(repaired.id, in: id))
    }

    func testImportExportAndRecovery() throws {
        let id = try board()
        let pad = add(a, to: id, shortcut: 3)
        XCTAssertTrue(model.enqueue(pad.id, in: id))
        let file = directory.appendingPathComponent("board.json")
        XCTAssertTrue(model.export(id, to: file))
        XCTAssertFalse(model.export(id, to: a.url))
        XCTAssertFalse(model.export(id, to: storeURL))

        var exported = try XCTUnwrap(model.state.selected)
        exported.pads[0].audio.trackID = UUID()
        try JSONEncoder().encode(exported).write(to: file)
        let imported = try XCTUnwrap(model.importBoard(from: file))
        let importedBoard = try XCTUnwrap(model.state.boards.first(where: { $0.id == imported }))
        XCTAssertNotEqual(imported, id)
        XCTAssertEqual(importedBoard.pads.first?.audio.trackID, a.id)
        XCTAssertEqual(importedBoard.queue.first?.padID, importedBoard.pads.first?.id)

        try Data("invalid".utf8).write(to: file)
        XCTAssertNil(model.importBoard(from: file))
        XCTAssertEqual(model.state.boards.count, 2)

        let corrupt = Data("broken".utf8)
        try corrupt.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertNil(model.create(name: "Blocked"))
        XCTAssertFalse(model.trigger(pad.id, in: id))
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertEqual(try Data(contentsOf: storeURL.appendingPathExtension("corrupt")), corrupt)

        let blocker = directory.appendingPathComponent("blocker")
        try Data([1]).write(to: blocker)
        let failing = SoundboardModel()
        failing.attach(StudyFileStore<SoundboardState>(fileURL: blocker.appendingPathComponent("data.json")))
        XCTAssertNil(failing.create(name: "Cannot Save"))
        XCTAssertTrue(failing.state.boards.isEmpty)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = player.chapterPlaylists.soundboards
        let attachedID = try XCTUnwrap(attached.create(name: "Attached"))
        let saved = try StudyFileStore<SoundboardState>(
            fileURL: directory.appendingPathComponent("chapters-soundboards.json")
        ).load()
        XCTAssertEqual(saved?.boards.first?.id, attachedID)
    }
}
