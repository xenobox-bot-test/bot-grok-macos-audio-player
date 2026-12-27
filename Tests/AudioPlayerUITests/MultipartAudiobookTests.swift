import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class MultipartAudiobookTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: MultipartAudiobookModel!

    private var storeURL: URL { directory.appendingPathComponent("audiobooks.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("audiobooks-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        tracks = [100.0, 80.0, 60.0].enumerated().map { index, duration in
            AudioTrack(url: directory.appendingPathComponent("\(index).mp3"),
                       title: "Part \(index + 1)", duration: duration)
        }
        for track in tracks { try Data([1, 2, 3]).write(to: track.url) }
        engine = StubAudioEngine()
        player = PlayerViewModel(
            library: tracks,
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: engine)
        )
        player.chapterPlaylists.automaticMonitoring = false
        model = MultipartAudiobookModel()
        model.attach(StudyFileStore<MultipartAudiobookState>(fileURL: storeURL))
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
        try XCTUnwrap(model.create(name: "Novel", author: "Writer", trackIDs: tracks.map(\.id)))
    }

    private func book() throws -> MultipartAudiobook {
        try XCTUnwrap(model.state.selected)
    }

    func testContinuousTimelineBoundaries() throws {
        var value = try MultipartAudiobook(name: "  Novel  ", tracks: tracks)
        XCTAssertEqual(value.name, "Novel")
        XCTAssertEqual(value.duration, 240)
        XCTAssertEqual(try value.locate(0), AudiobookLocation(index: 0, time: 0))
        XCTAssertEqual(try value.locate(100), AudiobookLocation(index: 1, time: 0))
        XCTAssertEqual(try value.locate(190), AudiobookLocation(index: 2, time: 10))
        try value.seek(global: 240)
        XCTAssertTrue(value.finished)
        XCTAssertEqual(value.remaining, 0)
        XCTAssertNoThrow(try value.validate())
        XCTAssertThrowsError(try value.locate(-1))
        XCTAssertThrowsError(try value.locate(241))
        XCTAssertThrowsError(try value.locate(.nan))
        XCTAssertThrowsError(try MultipartAudiobook(name: " ", tracks: tracks))
        let unknown = AudioTrack(url: directory.appendingPathComponent("unknown.mp3"), duration: 0)
        XCTAssertThrowsError(try MultipartAudiobook(name: "Unknown", tracks: [unknown]))
        let empty = try MultipartAudiobook(name: "Empty", tracks: [])
        XCTAssertThrowsError(try empty.locate(0))
    }

    func testSplitMergeTrimAndBookmarks() throws {
        var value = try MultipartAudiobook(name: "Novel", tracks: tracks)
        let first = value.parts[0].id
        let early = AudiobookBookmark(partID: first, time: 10, title: "Early")
        let late = AudiobookBookmark(partID: first, time: 70, title: "Late", note: "Remember")
        try value.saveBookmark(early)
        try value.saveBookmark(late)
        try value.seek(global: 80)
        try value.split(first, at: 50, secondTitle: "Second half")
        XCTAssertEqual(value.parts.count, 4)
        XCTAssertEqual(value.currentPartID, value.parts[1].id)
        XCTAssertEqual(value.bookmarks.last?.partID, value.parts[1].id)
        XCTAssertEqual(value.globalPosition, 80)
        XCTAssertThrowsError(try value.split(first, at: 0, secondTitle: "Invalid"))
        XCTAssertThrowsError(try value.trim(first, title: "Trimmed", start: 20, end: 50))
        try value.mergeWithNext(first)
        XCTAssertEqual(value.parts.count, 3)
        XCTAssertEqual(value.currentPartID, first)
        XCTAssertEqual(value.bookmarks.last?.partID, first)
        XCTAssertThrowsError(try value.mergeWithNext(first))
        try value.trim(first, title: "Trimmed", start: 5, end: 90)
        XCTAssertEqual(value.duration, 225)
        XCTAssertEqual(value.globalPosition, 75)
        XCTAssertNoThrow(try value.validate())
        XCTAssertTrue(value.report().contains("Remember"))
    }

    func testReorderingRemovingAndAppending() throws {
        var value = try MultipartAudiobook(name: "Novel", tracks: [tracks[2], tracks[0], tracks[1]])
        value.sortNaturally()
        XCTAssertEqual(value.parts.map(\.title), ["Part 1", "Part 2", "Part 3"])
        let first = value.parts[0].id
        try value.saveBookmark(AudiobookBookmark(partID: first, time: 5, title: "Start"))
        try value.move(first, by: 1)
        XCTAssertEqual(value.parts[1].id, first)
        XCTAssertThrowsError(try value.move(value.parts[0].id, by: -1))
        try value.remove(first)
        XCTAssertTrue(value.bookmarks.isEmpty)
        XCTAssertEqual(value.currentPart?.title, "Part 3")
        try value.seek(global: value.duration)
        try value.append([tracks[0]])
        XCTAssertFalse(value.finished)
        XCTAssertEqual(value.currentPart?.title, "Part 1")
        for id in value.parts.map(\.id) { try value.remove(id) }
        XCTAssertTrue(value.parts.isEmpty)
        XCTAssertNil(value.currentPartID)
        XCTAssertNoThrow(try value.validate())
        try value.append([tracks[1]])
        XCTAssertEqual(value.currentPart?.title, "Part 2")
    }

    func testListeningPlan() throws {
        var value = try MultipartAudiobook(name: "Novel", tracks: tracks)
        let sessions = try value.sessions(minutes: 1, speed: 2)
        XCTAssertEqual(sessions.map(\.start), [0, 120])
        XCTAssertEqual(sessions.map(\.end), [120, 240])
        XCTAssertEqual(sessions.map(\.listeningTime), [60, 60])
        try value.seek(global: 230)
        XCTAssertEqual(try value.sessions(minutes: 1, speed: 1).count, 1)
        XCTAssertThrowsError(try value.sessions(minutes: 0, speed: 1))
        XCTAssertThrowsError(try value.sessions(minutes: 10, speed: .infinity))
        try value.seek(global: value.duration)
        XCTAssertTrue(try value.sessions(minutes: 10, speed: 1).isEmpty)
    }

    func testPlaybackAdvancesAndRestoresProgress() throws {
        let id = try create()
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTrack?.id, tracks[0].id)
        engine.currentTime = 100
        model.check()
        XCTAssertTrue(model.isActive)
        XCTAssertEqual(player.currentTrack?.id, tracks[1].id)
        engine.currentTime = 20
        model.check()
        XCTAssertEqual(try book().globalPosition, 120, accuracy: 0.001)
        model.togglePause()
        XCTAssertFalse(model.isPlaying)
        model.stop()

        let restored = MultipartAudiobookModel()
        restored.attach(StudyFileStore<MultipartAudiobookState>(fileURL: storeURL))
        restored.connect(player: player)
        XCTAssertEqual(restored.state, model.state)
        XCTAssertFalse(restored.isActive)
        XCTAssertTrue(restored.play(id))
        XCTAssertEqual(player.currentTime, 20, accuracy: 0.001)
        restored.stop()

        XCTAssertTrue(model.edit(id) { $0.stopAtEndOfPart = true })
        XCTAssertTrue(model.play(id))
        engine.currentTime = 80
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(try book().currentIndex, 2)
        XCTAssertTrue(model.play(id))
        player.controller.trackDidFinish()
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(try book().finished)
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTrack?.id, tracks[0].id)
    }

    func testSeekingBookmarksAndMissingAudio() throws {
        let id = try create()
        XCTAssertTrue(model.seek(id, to: 110))
        XCTAssertTrue(model.addBookmark(to: id, title: "Middle", note: "A note"))
        let bookmark = try XCTUnwrap(try book().bookmarks.first)
        XCTAssertTrue(model.play(id))
        XCTAssertTrue(model.seek(id, to: 130))
        XCTAssertEqual(player.currentTime, 30, accuracy: 0.001)
        XCTAssertTrue(model.openBookmark(bookmark.id, in: id))
        XCTAssertEqual(player.currentTime, 10, accuracy: 0.001)
        XCTAssertFalse(model.seek(id, to: 1000))
        model.stop()

        try FileManager.default.removeItem(at: tracks[1].url)
        let part = try book().parts[1]
        XCTAssertNotNil(model.unavailableReason(part))
        XCTAssertFalse(model.play(id))
        XCTAssertFalse(model.replaceAudio(part.id, with: tracks[2].id, in: id))
        XCTAssertTrue(model.replaceAudio(part.id, with: tracks[0].id, in: id))
        XCTAssertTrue(model.play(id))
        XCTAssertEqual(player.currentTrack?.id, tracks[0].id)

        XCTAssertTrue(player.playFromLibrary(trackID: tracks[2].id))
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(player.isPlaying)
    }

    func testMutualExclusionWithOtherTools() throws {
        let id = try create()
        let boards = player.chapterPlaylists.soundboards
        boards.connect(player: player)
        let board = try XCTUnwrap(boards.create(name: "Board"))
        let pad = SoundboardPad(name: "Pad", audio: AudioToolSegment(track: tracks[2]))
        XCTAssertTrue(boards.savePad(pad, in: board))
        XCTAssertTrue(model.play(id))
        XCTAssertTrue(boards.trigger(pad.id, in: board))
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(model.play(id))
        XCTAssertFalse(boards.isActive)
    }

    func testImportExportUndoAndRecovery() throws {
        let id = try create()
        let output = directory.appendingPathComponent("book.json")
        XCTAssertTrue(model.export(id, to: output, portable: true))
        XCTAssertFalse(model.export(id, to: tracks[0].url, portable: true))
        XCTAssertFalse(model.export(id, to: storeURL, portable: false))
        let imported = try XCTUnwrap(model.importBook(from: output))
        XCTAssertNotEqual(imported, id)
        XCTAssertEqual(model.state.books.count, 2)
        XCTAssertTrue(model.delete(imported))
        model.undo()
        XCTAssertEqual(model.state.books.count, 2)

        let invalid = directory.appendingPathComponent("invalid.json")
        try Data("{}".utf8).write(to: invalid)
        XCTAssertNil(model.importBook(from: invalid))
        XCTAssertEqual(model.state.books.count, 2)

        let corrupt = Data("broken".utf8)
        try corrupt.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.play(id))
        XCTAssertNil(model.create(name: "Blocked", trackIDs: [tracks[0].id]))
        XCTAssertEqual(try Data(contentsOf: storeURL), corrupt)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertEqual(try Data(contentsOf: storeURL.appendingPathExtension("corrupt")), corrupt)

        let blocker = directory.appendingPathComponent("blocker")
        try Data([1]).write(to: blocker)
        let failing = MultipartAudiobookModel()
        failing.connect(player: player)
        failing.attach(StudyFileStore<MultipartAudiobookState>(fileURL: blocker.appendingPathComponent("data.json")))
        XCTAssertNil(failing.create(name: "Cannot Save", trackIDs: [tracks[0].id]))
        XCTAssertTrue(failing.state.books.isEmpty)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = player.chapterPlaylists.audiobooks
        attached.connect(player: player)
        let attachedID = try XCTUnwrap(attached.create(name: "Attached", trackIDs: [tracks[0].id]))
        let saved = try StudyFileStore<MultipartAudiobookState>(
            fileURL: directory.appendingPathComponent("chapters-audiobooks.json")
        ).load()
        XCTAssertEqual(saved?.books.first?.id, attachedID)
    }

    func testSeekingJustBeforeEndFinishesAndPersists() throws {
        let id = try create()
        let duration = try book().duration
        XCTAssertTrue(model.seek(id, to: duration - 0.0000005))
        XCTAssertTrue(try book().finished)
        XCTAssertEqual(try book().currentPartID, try book().parts.last?.id)
        XCTAssertEqual(try book().position, try book().parts.last?.audio.end)
        XCTAssertNoThrow(try book().validate())

        let restored = MultipartAudiobookModel()
        restored.attach(StudyFileStore<MultipartAudiobookState>(fileURL: storeURL))
        XCTAssertFalse(restored.loadFailed)
        XCTAssertEqual(restored.state, model.state)

        XCTAssertTrue(model.seek(id, to: duration + 0.0005))
        XCTAssertTrue(try book().finished)
        XCTAssertTrue(model.seek(id, to: 0))
        XCTAssertFalse(try book().finished)
        XCTAssertEqual(try book().position, 0)
    }
}
