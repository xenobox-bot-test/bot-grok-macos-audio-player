import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PLSPlaylistTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var model: PLSPlaylistModel!

    private var storeURL: URL { directory.appendingPathComponent("pls.json") }

    private let text = """
    [playlist]
    Title2=Second=Episode
    File2=two.mp3
    Length2=300
    File1=one.mp3
    Title1=First
    Length1=300
    NumberOfEntries=2
    Version=2
    """

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("pls-playlists-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        first = AudioTrack(url: directory.appendingPathComponent("one.mp3"), title: "First", duration: 300, kind: .podcast)
        second = AudioTrack(url: directory.appendingPathComponent("two.mp3"), title: "Second", duration: 300, kind: .podcast)
        for track in [first!, second!] {
            try Data([1, 2, 3]).write(to: track.url)
        }
        engine = StubAudioEngine()
        player = PlayerViewModel(
            library: [first, second],
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: engine)
        )
        player.chapterPlaylists.automaticMonitoring = false
        model = PLSPlaylistModel()
        model.attach(StudyFileStore<PLSPlaylistState>(fileURL: storeURL))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.stop()
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func imported(_ content: String? = nil, name: String = "Commute") throws -> PLSPlaylist {
        XCTAssertTrue(model.prepareImport(content ?? text, name: name, baseDirectory: directory))
        let id = try XCTUnwrap(model.savePreview())
        return try XCTUnwrap(model.state.playlists.first(where: { $0.id == id }))
    }

    func testParsesUnorderedFieldsAndDefaults() throws {
        let parsed = try PLSCodec.parse("\u{FEFF}" + text.replacingOccurrences(of: "\n", with: "\r\n"), name: "Commute")
        XCTAssertEqual(parsed.entries.map(\.location), ["one.mp3", "two.mp3"])
        XCTAssertEqual(parsed.entries.map(\.title), ["First", "Second=Episode"])
        let minimal = try PLSCodec.parse("[playlist]\nfile1=https://example.com/live/show.mp3", name: "Stream")
        XCTAssertEqual(minimal.entries[0].title, "show")
        XCTAssertEqual(minimal.entries[0].length, -1)
        XCTAssertTrue(minimal.entries[0].isRemote)
        XCTAssertTrue(try PLSCodec.parse("[playlist]\nNumberOfEntries=0\nVersion=2", name: "Empty").entries.isEmpty)
    }

    func testRejectsMalformedPlaylists() {
        let invalid = [
            "",
            "File1=one.mp3",
            "[playlist]\n[other]",
            "[playlist]\nFile1=one.mp3\nFile1=two.mp3",
            "[playlist]\nFile2=one.mp3",
            "[playlist]\nTitle1=Missing File",
            "[playlist]\nFile1=one.mp3\nLength1=-2",
            "[playlist]\nFile1=one.mp3\nNumberOfEntries=2",
            "[playlist]\nFile1=one.mp3\nVersion=3",
            "[playlist]\nFile0=one.mp3",
            "[playlist]\nFile2001=one.mp3",
            "[playlist]\nFile1="
        ]
        for content in invalid {
            XCTAssertThrowsError(try PLSCodec.parse(content, name: "Test"), content)
        }
        XCTAssertThrowsError(try PLSCodec.parse(text, name: " "))
        XCTAssertThrowsError(try PLSCodec.parse(String(repeating: "a", count: PLSCodec.maximumBytes + 1), name: "Test"))
    }

    func testMatchingUsesPathsAndDurations() throws {
        let a = AudioTrack(url: directory.appendingPathComponent("a/same.mp3"), duration: 100)
        let b = AudioTrack(url: directory.appendingPathComponent("b/same.mp3"), duration: 200)
        let library = [a, b]
        XCTAssertNil(PLSCodec.match(PLSEntry(location: "same.mp3", title: ""), library: library, baseDirectory: nil))
        XCTAssertEqual(PLSCodec.match(PLSEntry(location: "same.mp3", title: "", length: 200), library: library, baseDirectory: nil), b.id)
        XCTAssertEqual(PLSCodec.match(PLSEntry(location: "a/same.mp3", title: ""), library: library, baseDirectory: directory), a.id)
        XCTAssertEqual(PLSCodec.match(PLSEntry(location: b.url.absoluteString, title: ""), library: library, baseDirectory: nil), b.id)
        XCTAssertNil(PLSCodec.match(PLSEntry(location: "file://server/share/same.mp3", title: ""), library: library, baseDirectory: nil))
    }

    func testImportRepairAppendAndOmission() throws {
        let content = "[playlist]\nFile1=one.mp3\nFile2=missing.mp3\nFile3=https://example.com/live"
        XCTAssertTrue(model.prepareImport(content, name: "Review"))
        let preview = try XCTUnwrap(model.preview)
        model.mapPreview(preview.entries[1].id, to: second.id)
        let id = try XCTUnwrap(model.savePreview())
        var playlist = try XCTUnwrap(model.state.selected)
        XCTAssertEqual(playlist.entries.map(\.trackID), [first.id, second.id, nil])

        XCTAssertTrue(model.prepareImport(content, name: "Append"))
        XCTAssertEqual(model.savePreview(appendingTo: id, omitUnresolved: true), id)
        playlist = try XCTUnwrap(model.state.selected)
        XCTAssertEqual(playlist.entries.count, 4)

        let late = AudioTrack(url: directory.appendingPathComponent("late.mp3"), duration: 20)
        XCTAssertTrue(model.prepareImport("[playlist]\nFile1=late.mp3", name: "Late"))
        let lateID = try XCTUnwrap(model.savePreview())
        player.addToLibrary(late)
        XCTAssertTrue(model.rematch(lateID, directory: directory))
        XCTAssertEqual(model.state.playlists.first(where: { $0.id == lateID })?.entries.first?.trackID, late.id)
    }

    func testEditingDuplicatesAndUndo() throws {
        let playlist = try imported()
        let a = playlist.entries[0].id
        let b = playlist.entries[1].id
        XCTAssertFalse(model.move(a, in: playlist.id, by: -1))
        XCTAssertTrue(model.move(a, in: playlist.id, by: 1))
        XCTAssertEqual(model.state.selected?.entries.map(\.id), [b, a])
        XCTAssertTrue(model.add(first.id, to: playlist.id))
        XCTAssertTrue(model.removeDuplicates(playlist.id))
        XCTAssertEqual(model.state.selected?.entries.map(\.id), [b, a])
        XCTAssertFalse(model.updateTitle("  ", entryID: a, in: playlist.id))
        XCTAssertTrue(model.updateTitle("Renamed", entryID: a, in: playlist.id))
        XCTAssertNil(model.create(name: "commute"))
        XCTAssertEqual(model.uniqueName("Commute"), "Commute 2")
        XCTAssertTrue(model.delete(playlist.id))
        XCTAssertTrue(model.state.playlists.isEmpty)
        model.undo()
        XCTAssertEqual(model.state.selected?.entries.last?.title, "Renamed")
    }

    func testPlaybackAdvancesPreservesDuplicatesAndRepeats() throws {
        let playlist = try imported()
        XCTAssertTrue(model.add(first.id, to: playlist.id))
        let entries = try XCTUnwrap(model.state.selected).entries
        XCTAssertTrue(model.resume(playlist.id))
        XCTAssertEqual(player.currentTrack?.id, first.id)
        player.controller.trackDidFinish()
        XCTAssertEqual(player.currentTrack?.id, second.id)
        player.controller.trackDidFinish()
        XCTAssertEqual(model.activeEntryID, entries[2].id)
        XCTAssertEqual(player.currentTrack?.id, first.id)

        XCTAssertTrue(model.setOptions(playlist.id, repeats: true, skipUnavailable: false))
        player.controller.trackDidFinish()
        XCTAssertEqual(model.activeEntryID, entries[0].id)

        XCTAssertTrue(model.setOptions(playlist.id, repeats: false, skipUnavailable: false))
        XCTAssertTrue(model.play(playlist.id, entryID: entries[2].id))
        player.controller.trackDidFinish()
        XCTAssertFalse(model.isActive)
        XCTAssertNil(model.state.selected?.currentEntryID)
        XCTAssertNil(player.controller.chapterPlaylistFinishHandler)
    }

    func testResumePersistenceAndSeeking() throws {
        let playlist = try imported()
        XCTAssertTrue(model.play(playlist.id, entryID: playlist.entries[1].id))
        XCTAssertFalse(model.seek(to: -1))
        XCTAssertFalse(model.seek(to: 300))
        XCTAssertFalse(model.seek(to: .infinity))
        XCTAssertTrue(model.seek(to: 42))
        model.togglePause()
        XCTAssertFalse(player.isPlaying)
        model.togglePause()
        XCTAssertTrue(player.isPlaying)
        model.stop()

        let restored = PLSPlaylistModel()
        restored.attach(StudyFileStore<PLSPlaylistState>(fileURL: storeURL))
        restored.connect(player: player)
        XCTAssertEqual(restored.state, model.state)
        XCTAssertTrue(restored.resume(playlist.id))
        XCTAssertEqual(player.currentTrack?.id, second.id)
        XCTAssertEqual(player.currentTime, 42, accuracy: 0.001)
        restored.stop()
    }

    func testUnavailableEntriesAndSkipping() throws {
        let playlist = try imported("[playlist]\nFile1=missing.mp3\nFile2=two.mp3")
        XCTAssertFalse(model.resume(playlist.id))
        XCTAssertNotNil(model.errorText)
        XCTAssertTrue(model.setOptions(playlist.id, repeats: false, skipUnavailable: true))
        XCTAssertTrue(model.resume(playlist.id))
        XCTAssertEqual(player.currentTrack?.id, second.id)

        XCTAssertTrue(player.playFromLibrary(trackID: first.id))
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(player.isPlaying)

        XCTAssertTrue(model.play(playlist.id, entryID: playlist.entries[1].id))
        let cue = player.chapterPlaylists.cueAlbums
        cue.connect(player: player)
        let cueID = try XCTUnwrap(cue.createFromLibrary(first.id))
        XCTAssertTrue(cue.resume(cueID))
        XCTAssertFalse(model.isActive)
        XCTAssertTrue(cue.isActive)
        cue.stop()
    }

    func testQueueCreationAndExportStyles() throws {
        XCTAssertNil(model.create(name: "Queue", fromQueue: true))
        XCTAssertTrue(player.enqueue(first))
        let id = try XCTUnwrap(model.create(name: "Queue", fromQueue: true))
        XCTAssertTrue(model.add(second.id, to: id))
        XCTAssertEqual(model.addToQueue(id), 1)
        XCTAssertEqual(player.controller.queue.map(\.id), [first.id, second.id])

        let folder = directory.appendingPathComponent("exports", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let output = folder.appendingPathComponent("queue.pls")
        XCTAssertTrue(model.export(id, to: output))
        XCTAssertTrue(try String(contentsOf: output, encoding: .utf8).contains("File1=../one.mp3"))
        XCTAssertTrue(model.prepareImport(from: output))
        XCTAssertEqual(model.preview?.entries.map(\.trackID), [first.id, second.id])
        model.cancelImport()

        XCTAssertTrue(model.setExportStyle(.fileURL))
        XCTAssertTrue(model.export(id, to: output))
        XCTAssertTrue(try String(contentsOf: output, encoding: .utf8).contains("File1=file://"))
        XCTAssertTrue(model.setExportStyle(.absolute))
        XCTAssertTrue(model.export(id, to: output))
        XCTAssertTrue(try String(contentsOf: output, encoding: .utf8).contains("File1=" + first.url.standardizedFileURL.path))

        XCTAssertFalse(model.export(id, to: first.url))
        XCTAssertEqual(try Data(contentsOf: first.url), Data([1, 2, 3]))
        XCTAssertFalse(model.prepareImport(from: directory))
    }

    func testRemovingCurrentEntryAndStorageRecovery() throws {
        let playlist = try imported()
        XCTAssertTrue(model.resume(playlist.id))
        XCTAssertTrue(model.remove(playlist.entries[0].id, from: playlist.id))
        XCTAssertFalse(model.isActive)
        XCTAssertEqual(model.state.selected?.currentEntryID, playlist.entries[1].id)

        let corrupt = Data([0, 1, 2])
        try corrupt.write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertNil(model.create(name: "Blocked"))
        XCTAssertEqual(try Data(contentsOf: storeURL), corrupt)
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertEqual(try Data(contentsOf: storeURL.appendingPathExtension("corrupt")), corrupt)
        XCTAssertTrue(model.state.playlists.isEmpty)
    }

    func testSaveFailureKeepsPreviousStateAndPlayerAttachment() throws {
        let blocker = directory.appendingPathComponent("blocker")
        try Data([1]).write(to: blocker)
        let failing = PLSPlaylistModel()
        failing.connect(player: player)
        failing.attach(StudyFileStore<PLSPlaylistState>(fileURL: blocker.appendingPathComponent("pls.json")))
        XCTAssertNil(failing.create(name: "Cannot Save"))
        XCTAssertTrue(failing.state.playlists.isEmpty)
        XCTAssertNotNil(failing.errorText)

        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        let attached = player.chapterPlaylists.plsPlaylists
        attached.connect(player: player)
        let id = try XCTUnwrap(attached.create(name: "Attached"))
        let saved = try StudyFileStore<PLSPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters-pls-playlists.json")
        ).load()
        XCTAssertEqual(saved?.playlists.first?.id, id)
    }

    func testSavedRelativePathsRetainOriginalFolderAfterRestore() throws {
        let album = directory.appendingPathComponent("album", isDirectory: true)
        let other = directory.appendingPathComponent("other", isDirectory: true)
        try FileManager.default.createDirectory(at: album, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        let source = album.appendingPathComponent("list.pls")
        let content = "[playlist]\nFile1=late.mp3\nFile2=https://example.com/live\nFile3=/absolute.mp3\n"
        try content.write(to: source, atomically: true, encoding: .utf8)
        XCTAssertTrue(model.prepareImport(from: source))
        let id = try XCTUnwrap(model.savePreview())
        XCTAssertTrue(model.prepareImport("[playlist]\nFile1=another.mp3", name: "Other", baseDirectory: other))
        XCTAssertEqual(model.savePreview(appendingTo: id), id)

        let restored = PLSPlaylistModel()
        restored.attach(StudyFileStore<PLSPlaylistState>(fileURL: storeURL))
        restored.connect(player: player)
        XCTAssertFalse(restored.loadFailed)
        XCTAssertEqual(restored.state, model.state)

        let wanted = AudioTrack(url: album.appendingPathComponent("late.mp3"), duration: 20)
        let duplicate = AudioTrack(url: other.appendingPathComponent("late.mp3"), duration: 20)
        let another = AudioTrack(url: other.appendingPathComponent("another.mp3"), duration: 20)
        let output = other.appendingPathComponent("export.pls")
        XCTAssertTrue(restored.export(id, to: output))
        let exported = try PLSCodec.parse(String(contentsOf: output, encoding: .utf8), name: "Export")
        XCTAssertEqual(exported.entries[0].location, "../album/late.mp3")
        XCTAssertEqual(exported.entries[1].location, "https://example.com/live")
        XCTAssertEqual(exported.entries[2].location, "/absolute.mp3")

        for track in [wanted, duplicate, another] { player.addToLibrary(track) }
        XCTAssertTrue(restored.rematch(id))
        let saved = try XCTUnwrap(restored.state.playlists.first(where: { $0.id == id }))
        XCTAssertEqual(saved.entries.map(\.trackID), [wanted.id, nil, nil, another.id])
        XCTAssertEqual(saved.entries[0].location, "late.mp3")
        XCTAssertNil(saved.entries[1].baseDirectory)
        XCTAssertNil(saved.entries[2].baseDirectory)

        let legacy = try JSONEncoder().encode(PLSEntry(location: "late.mp3", title: "Late"))
        XCTAssertNil(try JSONDecoder().decode(PLSEntry.self, from: legacy).baseDirectory)
    }

    func testPreviousRestartsCurrentEntryWhenEarlierEntriesAreUnavailable() throws {
        let playlist = try imported("[playlist]\nFile1=missing.mp3\nFile2=also-missing.mp3\nFile3=two.mp3\nFile4=one.mp3")
        XCTAssertTrue(model.setOptions(playlist.id, repeats: false, skipUnavailable: true))
        XCTAssertTrue(model.play(playlist.id, entryID: playlist.entries[2].id, from: 2))
        model.previous()
        XCTAssertEqual(model.activeEntryID, playlist.entries[2].id)
        XCTAssertEqual(player.currentTime, 0, accuracy: 0.001)
        XCTAssertTrue(player.isPlaying)

        XCTAssertTrue(model.play(playlist.id, entryID: playlist.entries[3].id))
        model.previous()
        XCTAssertEqual(model.activeEntryID, playlist.entries[2].id)
    }
}
