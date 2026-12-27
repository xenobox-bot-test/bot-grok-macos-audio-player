import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class CueAlbumTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var model: CueAlbumModel!

    private var storeURL: URL { directory.appendingPathComponent("cue.json") }

    private let sheet = """
    REM GENRE Podcast
    PERFORMER "Alex"
    TITLE "Morning Show"
    FILE "one.mp3" MP3
      TRACK 01 AUDIO
        TITLE "Introduction"
        INDEX 01 00:00:00
      TRACK 02 AUDIO
        TITLE "Interview"
        PERFORMER "Guest"
        INDEX 00 00:59:00
        INDEX 01 01:00:00
      TRACK 03 AUDIO
        TITLE "Questions"
        INDEX 01 03:00:00
    """

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("cue-albums-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        first = AudioTrack(url: directory.appendingPathComponent("one.mp3"), title: "Morning Show", artist: "Alex", duration: 300, kind: .podcast)
        second = AudioTrack(url: directory.appendingPathComponent("two.mp3"), title: "Space News", duration: 300, kind: .podcast)
        for track in [first!, second!] {
            try Data([1, 2, 3]).write(to: track.url)
        }
        engine = StubAudioEngine()
        player = PlayerViewModel(
            library: [first, second],
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: engine),
            chapters: [
                Chapter(trackID: first.id, title: "Start", startTime: 0),
                Chapter(trackID: first.id, title: "Middle", startTime: 120)
            ]
        )
        player.chapterPlaylists.automaticMonitoring = false
        model = CueAlbumModel()
        model.attach(StudyFileStore<CueAlbumState>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func imported() throws -> CueAlbum {
        XCTAssertTrue(model.prepareImport(sheet, baseDirectory: directory))
        let id = try XCTUnwrap(model.savePreview())
        return try XCTUnwrap(model.state.albums.first(where: { $0.id == id }))
    }

    func testParsesMetadataPregapsAndMultipleFiles() throws {
        let text = "\u{FEFF}" + sheet.replacingOccurrences(of: "\n", with: "\r\n") + "\r\n" + """
        FILE "two.mp3" MP3
          TRACK 04 AUDIO
            TITLE "Second File"
            INDEX 01 00:00:00
        """
        let album = try CueSheet.parse(text)
        XCTAssertEqual(album.title, "Morning Show")
        XCTAssertEqual(album.performer, "Alex")
        XCTAssertEqual(album.sources.map(\.reference), ["one.mp3", "two.mp3"])
        XCTAssertEqual(album.entries.map(\.title), ["Introduction", "Interview", "Questions", "Second File"])
        XCTAssertEqual(album.entries[1].performer, "Guest")
        let resolved = CueSheet.resolve(album, library: player.library, baseDirectory: directory)
        XCTAssertEqual(resolved.sources.map(\.trackID), [first.id, second.id])
        XCTAssertEqual(resolved.endTime(for: resolved.entries[0].id, library: player.library), 60)
        XCTAssertEqual(resolved.endTime(for: resolved.entries[2].id, library: player.library), 300)
    }

    func testTimeBoundaries() throws {
        XCTAssertEqual(try CueSheet.parseTime("00:00:00"), 0)
        XCTAssertEqual(try CueSheet.parseTime("01:02:74"), 62 + 74.0 / 75, accuracy: 0.0001)
        XCTAssertEqual(CueSheet.formatTime(62 + 74.0 / 75), "01:02:74")
        XCTAssertEqual(CueSheet.formatTime(59.999), "01:00:00")
        for invalid in ["", "00:60:00", "00:00:75", "-1:00:00", "00:01", "00:01:aa", "10081:00:00"] {
            XCTAssertThrowsError(try CueSheet.parseTime(invalid), invalid)
        }
    }

    func testRejectsMalformedSheets() {
        let invalid = [
            "",
            "TRACK 01 AUDIO\nINDEX 01 00:00:00",
            "FILE \"one.mp3\" MP3\nTRACK 01 AUDIO",
            "FILE \"one.mp3 MP3\nTRACK 01 AUDIO\nINDEX 01 00:00:00",
            "FILE \"one.mp3\" MP3\nTRACK 01 MODE1/2352\nINDEX 01 00:00:00",
            "FILE \"one.mp3\" MP3\nTRACK 02 AUDIO\nINDEX 01 00:00:00",
            "FILE \"one.mp3\" MP3\nTRACK 01 AUDIO\nINDEX 01 00:10:00\nTRACK 02 AUDIO\nINDEX 01 00:10:00",
            "FILE \"one.mp3\" MP3\nTRACK 01 AUDIO\nINDEX 00 00:20:00\nINDEX 01 00:10:00",
            "UNKNOWN value"
        ]
        for text in invalid {
            XCTAssertThrowsError(try CueSheet.parse(text), text)
        }
        XCTAssertThrowsError(try CueSheet.parse(String(repeating: "a", count: CueSheet.maximumBytes + 1)))
    }

    func testAmbiguousFilesRequireManualMapping() throws {
        let a = AudioTrack(url: directory.appendingPathComponent("a/one.mp3"), duration: 300)
        let b = AudioTrack(url: directory.appendingPathComponent("b/one.mp3"), duration: 300)
        let album = try CueSheet.parse(sheet)
        let ambiguous = CueSheet.resolve(album, library: [a, b], baseDirectory: directory)
        XCTAssertNil(ambiguous.sources[0].trackID)
        XCTAssertFalse(CueSheet.problems(in: ambiguous, library: [a, b]).isEmpty)
        let exact = CueSheet.resolve(album, library: [a, b], baseDirectory: directory.appendingPathComponent("b"))
        XCTAssertEqual(exact.sources[0].trackID, b.id)

        let missing = sheet.replacingOccurrences(of: "one.mp3", with: "missing.mp3")
        XCTAssertTrue(model.prepareImport(missing))
        let preview = try XCTUnwrap(model.preview)
        model.mapPreviewSource(preview.sources[0].id, to: second.id)
        let id = try XCTUnwrap(model.savePreview())
        XCTAssertEqual(model.state.albums.first(where: { $0.id == id })?.sources[0].trackID, second.id)
        XCTAssertNil(model.preview)
    }

    func testPlaybackAdvancesAndCompletesAlbum() throws {
        let album = try imported()
        XCTAssertTrue(model.resume(album.id))
        XCTAssertTrue(player.isPlaying)
        XCTAssertEqual(player.currentTime, 0, accuracy: 0.001)
        engine.currentTime = 60
        model.check()
        XCTAssertEqual(model.activeEntryID, album.entries[1].id)
        XCTAssertEqual(player.currentTime, 60, accuracy: 0.001)
        XCTAssertEqual(model.state.selected?.completedEntryIDs, [album.entries[0].id])
        engine.currentTime = 180
        model.check()
        XCTAssertEqual(model.activeEntryID, album.entries[2].id)
        player.controller.trackDidFinish()
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(model.state.selected?.completedEntryIDs, album.entries.map(\.id))
        XCTAssertNil(model.state.selected?.checkpoint)
        XCTAssertNil(player.controller.chapterPlaylistFinishHandler)
    }

    func testPauseSeekResumeAndRestore() throws {
        let album = try imported()
        XCTAssertTrue(model.play(albumID: album.id, entryID: album.entries[1].id))
        XCTAssertTrue(model.seek(to: 20))
        XCTAssertFalse(model.seek(to: 120))
        XCTAssertFalse(model.seek(to: .nan))
        model.togglePause()
        XCTAssertFalse(player.isPlaying)
        model.togglePause()
        XCTAssertTrue(player.isPlaying)
        XCTAssertEqual(player.currentTime, 80, accuracy: 0.001)
        model.stop()
        XCTAssertFalse(player.isPlaying)

        let restored = CueAlbumModel()
        restored.attach(StudyFileStore<CueAlbumState>(fileURL: storeURL))
        restored.connect(player: player)
        XCTAssertEqual(restored.state, model.state)
        XCTAssertTrue(restored.resume(album.id))
        XCTAssertEqual(restored.activeEntryID, album.entries[1].id)
        XCTAssertEqual(player.currentTime, 80, accuracy: 0.001)
        restored.stop()
    }

    func testSingleAndRepeatModes() throws {
        let album = try imported()
        XCTAssertTrue(model.setMode(.single, for: album.id))
        XCTAssertTrue(model.resume(album.id))
        engine.currentTime = 61
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertFalse(player.isPlaying)
        XCTAssertEqual(model.state.selected?.checkpoint?.entryID, album.entries[1].id)

        XCTAssertTrue(model.setMode(.repeatEntry, for: album.id))
        XCTAssertTrue(model.resume(album.id))
        engine.currentTime = 181
        model.check()
        XCTAssertEqual(model.activeEntryID, album.entries[1].id)
        XCTAssertEqual(player.currentTime, 60, accuracy: 0.001)

        XCTAssertTrue(model.setMode(.repeatAlbum, for: album.id))
        XCTAssertTrue(model.play(albumID: album.id, entryID: album.entries[2].id))
        engine.currentTime = 300
        model.check()
        XCTAssertEqual(model.activeEntryID, album.entries[0].id)
    }

    func testExternalPlaybackAndMissingFiles() throws {
        let album = try imported()
        XCTAssertTrue(model.resume(album.id))
        XCTAssertTrue(player.playFromLibrary(trackID: second.id))
        model.check()
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(player.currentTrack?.id, second.id)
        XCTAssertTrue(player.isPlaying)

        XCTAssertTrue(model.resume(album.id))
        XCTAssertTrue(player.seek(to: 100))
        model.check()
        XCTAssertFalse(model.isActive)

        try FileManager.default.removeItem(at: first.url)
        XCTAssertFalse(model.play(albumID: album.id, entryID: album.entries[0].id))
        XCTAssertNotNil(model.errorText)
        XCTAssertFalse(model.isActive)
    }

    func testEditingSplittingMergingAndUndo() throws {
        let album = try imported()
        XCTAssertFalse(model.updateEntry(album.entries[1].id, in: album.id, title: "Bad", performer: "", startText: "04:00:00"))
        XCTAssertEqual(model.state.selected?.entries, album.entries)
        XCTAssertTrue(model.updateEntry(album.entries[1].id, in: album.id, title: "Renamed", performer: "Sam", startText: "01:10:00"))
        XCTAssertEqual(model.state.selected?.entries[1].title, "Renamed")

        XCTAssertTrue(model.play(albumID: album.id, entryID: album.entries[0].id))
        XCTAssertFalse(model.splitCurrentEntry(title: "Too Early"))
        XCTAssertTrue(model.seek(to: 30))
        XCTAssertTrue(model.splitCurrentEntry(title: "New Part"))
        XCTAssertFalse(model.isActive)
        let split = try XCTUnwrap(model.state.selected)
        XCTAssertEqual(split.entries.count, 4)
        XCTAssertEqual(split.entries[1].start, 30)
        XCTAssertTrue(model.mergeWithNext(split.entries[0].id, in: album.id))
        XCTAssertEqual(model.state.selected?.entries.count, 3)

        XCTAssertTrue(model.delete(album.id))
        XCTAssertTrue(model.state.albums.isEmpty)
        model.undo()
        XCTAssertEqual(model.state.selected?.id, album.id)
    }

    func testCreateExportAndReimport() throws {
        let id = try XCTUnwrap(model.createFromLibrary(first.id))
        let output = directory.appendingPathComponent("album.cue")
        XCTAssertTrue(model.export(id, to: output))
        let text = try String(contentsOf: output, encoding: .utf8)
        XCTAssertTrue(text.contains("FILE \"one.mp3\" MP3"))
        XCTAssertTrue(model.prepareImport(from: output))
        XCTAssertEqual(model.preview?.entries.map(\.title), ["Start", "Middle"])
        XCTAssertEqual(model.preview?.sources.first?.trackID, first.id)

        XCTAssertFalse(model.export(id, to: first.url))
        XCTAssertEqual(try Data(contentsOf: first.url), Data([1, 2, 3]))
        XCTAssertFalse(model.prepareImport(from: directory.appendingPathComponent("absent.cue")))
        XCTAssertNil(model.preview)
    }

    func testMappingRejectsShortAudioAndClearsProgress() throws {
        let album = try imported()
        let short = AudioTrack(url: directory.appendingPathComponent("short.mp3"), duration: 30)
        player.addToLibrary(short)
        XCTAssertFalse(model.mapSource(album.sources[0].id, in: album.id, to: short.id))
        XCTAssertTrue(model.resume(album.id))
        XCTAssertTrue(model.seek(to: 10))
        XCTAssertTrue(model.mapSource(album.sources[0].id, in: album.id, to: second.id))
        XCTAssertFalse(model.isActive)
        XCTAssertNil(model.state.selected?.checkpoint)
        XCTAssertEqual(model.state.selected?.sources[0].trackID, second.id)
    }

    func testCorruptStorageRecoveryAndSaveFailure() throws {
        let album = try imported()
        let corrupt = Data("not json".utf8)
        try corrupt.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertNil(model.createFromLibrary(first.id))
        XCTAssertEqual(try Data(contentsOf: storeURL), corrupt)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertEqual(try Data(contentsOf: storeURL.appendingPathExtension("corrupt")), corrupt)

        let blocker = directory.appendingPathComponent("blocker")
        try Data([1]).write(to: blocker)
        let failing = CueAlbumModel()
        failing.connect(player: player)
        failing.attach(StudyFileStore<CueAlbumState>(fileURL: blocker.appendingPathComponent("cue.json")))
        XCTAssertNil(failing.createFromLibrary(first.id))
        XCTAssertTrue(failing.state.albums.isEmpty)
        XCTAssertNotNil(failing.errorText)
        XCTAssertFalse(model.state.albums.contains(where: { $0.id == album.id }))
    }

    func testPlayerAttachesPersistentCUEAlbums() throws {
        let playlistURL = directory.appendingPathComponent("playlists.json")
        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(fileURL: playlistURL))
        let attached = player.chapterPlaylists.cueAlbums
        attached.connect(player: player)
        let id = try XCTUnwrap(attached.createFromLibrary(first.id))
        let saved = try StudyFileStore<CueAlbumState>(
            fileURL: directory.appendingPathComponent("playlists-cue-albums.json")
        ).load()
        XCTAssertEqual(saved?.albums.first?.id, id)
    }
}
