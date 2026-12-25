import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class PlaylistTransferStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1

    func load(url: URL) throws {
        isLoaded = true
        duration = 600
    }

    func play() -> Bool {
        guard isLoaded else { return false }
        isPlaying = true
        return true
    }

    func pause() { isPlaying = false }

    func stop() {
        isPlaying = false
        currentTime = 0
    }
}

@MainActor
final class PlayerViewModelPlaylistTransferTests: XCTestCase {
    private var store: InMemoryLibraryStore!
    private var episodeOne: AudioTrack!
    private var episodeTwo: AudioTrack!
    private var songThree: AudioTrack!
    private var model: PlayerViewModel!
    private var folder: URL!

    override func setUp() async throws {
        episodeOne = AudioTrack(url: URL(fileURLWithPath: "/lib/one.m4a"), title: "Episode One", album: "Daily Show", duration: 600, kind: .podcast)
        episodeTwo = AudioTrack(url: URL(fileURLWithPath: "/lib/two.m4a"), title: "Episode Two", album: "Daily Show", duration: 300, kind: .podcast)
        songThree = AudioTrack(url: URL(fileURLWithPath: "/lib/three.mp3"), title: "Song Three", duration: 200, kind: .music)
        store = InMemoryLibraryStore(tracks: [episodeOne, episodeTwo, songThree])
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: PlaylistTransferStubEngine())
        controller.analyzesSilenceOnLoad = false
        model = PlayerViewModel(library: [episodeOne, episodeTwo, songThree], controller: controller, libraryStore: store)
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("playlist-transfer-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func makePlaylist(named name: String, tracks: [AudioTrack]) -> UUID {
        let id = model.createUserPlaylist(named: name)!
        for track in tracks {
            model.addTrack(track.id, toUserPlaylist: id)
        }
        return id
    }

    func testExportedPlaylistTextListsTracksInPlaylistOrder() {
        let id = makePlaylist(named: "Morning", tracks: [songThree, episodeOne])
        let text = model.userPlaylistM3UText(id)
        XCTAssertEqual(text, PlaylistM3U.export(name: "Morning", tracks: [songThree, episodeOne]))
        XCTAssertEqual(model.suggestedM3UFileName(for: id), "Morning.m3u8")
    }

    func testEmptyPlaylistCannotBeExported() {
        let id = makePlaylist(named: "Empty", tracks: [])
        XCTAssertFalse(model.canExportUserPlaylist(id))
        XCTAssertFalse(model.copyUserPlaylistAsM3U(id, to: NSPasteboard(name: NSPasteboard.Name("playlist-transfer-empty"))))
        XCTAssertFalse(model.saveUserPlaylistAsM3U(id, to: folder.appendingPathComponent("empty.m3u8")))
        XCTAssertNil(model.userPlaylistM3UText(UUID()))
    }

    func testCopyingPlaylistAsM3UPutsThePlaylistTextOnThePasteboard() {
        let id = makePlaylist(named: "Morning", tracks: [episodeOne, episodeTwo])
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("playlist-transfer-\(UUID().uuidString)"))
        XCTAssertTrue(model.copyUserPlaylistAsM3U(id, to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), model.userPlaylistM3UText(id))
        XCTAssertEqual(model.playlistTransferStatusText, "Copied Morning as M3U")
    }

    func testSavingPlaylistAsM3UWritesAFileThatImportsBackToTheSameTracks() throws {
        let id = makePlaylist(named: "Morning", tracks: [episodeTwo, songThree])
        let url = folder.appendingPathComponent("Morning.m3u8")
        XCTAssertTrue(model.saveUserPlaylistAsM3U(id, to: url))
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), model.userPlaylistM3UText(id))
        XCTAssertEqual(model.playlistTransferStatusText, "Saved Morning to Morning.m3u8")

        let importedID = try XCTUnwrap(model.importUserPlaylist(from: url))
        let imported = try XCTUnwrap(model.userPlaylist(id: importedID))
        XCTAssertEqual(imported.name, "Morning 2")
        XCTAssertEqual(imported.trackIDs, [episodeTwo.id, songThree.id])
        XCTAssertEqual(model.selectedPlaylistID, importedID)
        XCTAssertEqual(model.playlistTransferStatusText, "Imported Morning 2 with 2 tracks")
    }

    func testImportUsesThePlaylistNameFromTheFileAndRelativePaths() throws {
        let url = folder.appendingPathComponent("ignored-name.m3u")
        try "#EXTM3U\n#PLAYLIST:Commute\nthree.mp3\n/lib/one.m4a\n".write(to: url, atomically: true, encoding: .utf8)
        let relativeModel = modelWithLibraryInFolder()
        let importedID = try XCTUnwrap(relativeModel.importUserPlaylist(from: url))
        XCTAssertEqual(relativeModel.userPlaylist(id: importedID)?.name, "Commute")
        XCTAssertEqual(relativeModel.userPlaylist(id: importedID)?.trackIDs.count, 2)
    }

    private func modelWithLibraryInFolder() -> PlayerViewModel {
        let local = AudioTrack(url: folder.appendingPathComponent("three.mp3"), title: "Song Three")
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: PlaylistTransferStubEngine())
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(library: [local, episodeOne], controller: controller, libraryStore: InMemoryLibraryStore(tracks: [local, episodeOne]))
    }

    func testImportFallsBackToTheFileNameWhenThePlaylistHasNoName() throws {
        let url = folder.appendingPathComponent("Road Trip.m3u")
        try "/lib/two.m4a\n".write(to: url, atomically: true, encoding: .utf8)
        let importedID = try XCTUnwrap(model.importUserPlaylist(from: url))
        XCTAssertEqual(model.userPlaylist(id: importedID)?.name, "Road Trip")
        XCTAssertEqual(model.userPlaylist(id: importedID)?.trackIDs, [episodeTwo.id])
    }

    func testImportReportsFilesThatAreNotInTheLibraryAndSkippedDuplicates() {
        let text = "/lib/one.m4a\n/gone/missing.mp3\n/lib/one.m4a\n/lib/two.m4a\n"
        let importedID = model.importUserPlaylist(m3uText: text, fallbackName: "Partial", relativeTo: nil)
        XCTAssertEqual(importedID.flatMap { model.userPlaylist(id: $0)?.trackIDs }, [episodeOne.id, episodeTwo.id])
        XCTAssertEqual(model.playlistTransferStatusText, "Imported Partial with 2 tracks, 1 file not in the library, 1 duplicate skipped")
    }

    func testImportCreatesNoPlaylistWhenNoFileIsInTheLibrary() {
        XCTAssertNil(model.importUserPlaylist(m3uText: "/gone/a.mp3\n/gone/b.mp3\n", fallbackName: "Gone", relativeTo: nil))
        XCTAssertTrue(model.userPlaylists.isEmpty)
        XCTAssertEqual(model.playlistTransferStatusText, "None of the 2 playlist files are in the library")
    }

    func testImportCreatesNoPlaylistForAFileWithoutTracks() {
        XCTAssertNil(model.importUserPlaylist(m3uText: "#EXTM3U\n#PLAYLIST:Nothing\n", fallbackName: "Nothing", relativeTo: nil))
        XCTAssertTrue(model.userPlaylists.isEmpty)
        XCTAssertEqual(model.playlistTransferStatusText, "No tracks found in the playlist file")
    }

    func testImportOfAMissingFileReportsThatItCouldNotBeRead() {
        XCTAssertNil(model.importUserPlaylist(from: folder.appendingPathComponent("absent.m3u")))
        XCTAssertEqual(model.playlistTransferStatusText, "Could not read absent.m3u")
    }

    func testImportedPlaylistIsSavedToTheLibraryStore() {
        let importedID = model.importUserPlaylist(m3uText: "/lib/three.mp3\n", fallbackName: "Saved", relativeTo: nil)
        XCTAssertNotNil(importedID)
        XCTAssertEqual(store.loadUserPlaylists().map(\.name), ["Saved"])
        XCTAssertEqual(store.loadUserPlaylists().first?.trackIDs, [songThree.id])
    }

    func testClearingPlaylistTransferStatusHidesTheMessage() {
        model.copyUserPlaylistAsM3U(makePlaylist(named: "Morning", tracks: [episodeOne]), to: NSPasteboard(name: NSPasteboard.Name("playlist-transfer-clear")))
        XCTAssertNotNil(model.playlistTransferStatusText)
        model.clearPlaylistTransferStatus()
        XCTAssertNil(model.playlistTransferStatusText)
    }
}
