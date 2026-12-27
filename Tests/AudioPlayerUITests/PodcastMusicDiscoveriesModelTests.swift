import Foundation
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastMusicDiscoveriesModelTests: XCTestCase {
    private var directory: URL!
    private var episode: AudioTrack!
    private var song: AudioTrack!
    private var player: PlayerViewModel!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("music-discoveries-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        episode = AudioTrack(url: directory.appendingPathComponent("episode.mp3"), title: "Morning Show", album: "Daily", duration: 1_200, kind: .podcast)
        song = AudioTrack(url: directory.appendingPathComponent("song.mp3"), title: "Blue Sky", artist: "The Rivers", duration: 180, kind: .music)
        player = PlayerViewModel(
            library: [episode, song],
            controller: PlaybackController(playlist: Playlist(tracks: [episode, song], currentTrackID: episode.id), engine: StubAudioEngine())
        )
        player.currentDate = { Date(timeIntervalSince1970: 1_800_000_000) }
        player.podcastMusicDiscoveries.attach(store())
        XCTAssertTrue(player.selectQueueTrack(id: episode.id))
        player.podcastMusicDiscoveries.open(player: player)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> StudyFileStore<PodcastMusicState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("music.json"))
    }

    func testCaptureIdentifyLinkAndPersist() throws {
        let music = player.podcastMusicDiscoveries
        XCTAssertTrue(player.seek(to: 45))
        XCTAssertTrue(music.captureCurrent(notes: "Opening melody"))
        let id = try XCTUnwrap(music.selectedID)
        XCTAssertEqual(music.selected?.occurrences.first?.timestamp, 45)
        XCTAssertEqual(music.unidentifiedCount, 1)
        music.beginEditing(id)
        music.draft?.title = "Blue Sky"
        music.draft?.artist = "The Rivers"
        music.draft?.collection = "Favorites"
        XCTAssertTrue(music.saveDraft())
        XCTAssertEqual(music.selected?.status, .identified)
        XCTAssertTrue(music.linkLocalTrack(song.id, to: id))
        XCTAssertFalse(music.linkLocalTrack(UUID(), to: id))
        XCTAssertTrue(music.toggleFavorite(id))

        let restored = PodcastMusicDiscoveriesModel()
        restored.attach(store())
        XCTAssertEqual(restored.saved, music.saved)
        XCTAssertTrue(music.playLocal(try XCTUnwrap(music.selected)))
        XCTAssertEqual(player.currentTrack?.id, song.id)
        let source = try XCTUnwrap(music.selected?.occurrences.first)
        XCTAssertTrue(music.play(source))
        XCTAssertEqual(player.currentTrack?.id, episode.id)
        XCTAssertEqual(player.currentTime, 45, accuracy: 0.01)
    }

    func testDraftReferencesAreTransactional() throws {
        let music = player.podcastMusicDiscoveries
        XCTAssertFalse(music.beginNew(trackID: nil, timeText: "0"))
        XCTAssertFalse(music.beginNew(trackID: episode.id, timeText: "30:00"))
        XCTAssertTrue(music.beginNew(trackID: episode.id, timeText: "1:00"))
        let id = try XCTUnwrap(music.draft?.id)
        XCTAssertTrue(music.addReference(to: id, trackID: episode.id, timeText: "2:00"))
        XCTAssertFalse(music.addReference(to: id, trackID: episode.id, timeText: "2:00"))
        XCTAssertTrue(music.saved.discoveries.isEmpty)
        XCTAssertEqual(music.draft?.occurrences.count, 2)
        let first = try XCTUnwrap(music.draft?.occurrences.first?.id)
        XCTAssertTrue(music.removeReference(first, from: id))
        XCTAssertTrue(music.saveDraft())
        XCTAssertEqual(music.saved.discoveries.first?.occurrences.count, 1)
    }

    func testMergeDismissDeleteAndUndo() throws {
        let music = player.podcastMusicDiscoveries
        XCTAssertTrue(music.captureCurrent())
        let first = try XCTUnwrap(music.selectedID)
        XCTAssertTrue(music.beginNew(trackID: episode.id, timeText: "3:00"))
        music.draft?.title = "Blue Sky"
        XCTAssertTrue(music.saveDraft())
        let second = try XCTUnwrap(music.selectedID)
        XCTAssertTrue(music.merge(first, into: second))
        XCTAssertEqual(music.saved.discoveries.count, 1)
        XCTAssertEqual(music.selected?.occurrences.count, 2)
        XCTAssertTrue(music.setStatus(.dismissed, for: second))
        music.filter.status = .dismissed
        XCTAssertEqual(music.visible.map(\.id), [second])
        XCTAssertTrue(music.delete(second))
        XCTAssertNil(music.selectedID)
        XCTAssertTrue(music.undo())
        XCTAssertEqual(music.selected?.id, second)
    }

    func testExportsAndBackupRestoration() throws {
        let music = player.podcastMusicDiscoveries
        XCTAssertTrue(music.captureCurrent())
        let id = try XCTUnwrap(music.selectedID)
        let playlist = directory.appendingPathComponent("music.m3u8")
        XCTAssertFalse(music.export(to: playlist, format: .playlist))
        XCTAssertTrue(music.linkLocalTrack(song.id, to: id))
        XCTAssertTrue(music.export(to: playlist, format: .playlist))
        XCTAssertTrue(try String(contentsOf: playlist, encoding: .utf8).contains(song.url.path))

        let backup = directory.appendingPathComponent("backup.json")
        XCTAssertTrue(music.export(to: backup, format: .backup))
        XCTAssertFalse(music.export(to: store().fileURL, format: .backup))
        XCTAssertTrue(music.delete(id))
        XCTAssertTrue(music.restoreBackup(from: backup))
        XCTAssertEqual(music.saved.discoveries.first?.id, id)
        try Data("bad".utf8).write(to: backup)
        XCTAssertFalse(music.restoreBackup(from: backup))
        XCTAssertEqual(music.saved.discoveries.count, 1)
    }

    func testCorruptFileRecovery() throws {
        let music = player.podcastMusicDiscoveries
        let corrupt = Data("broken".utf8)
        try corrupt.write(to: store().fileURL)
        music.attach(store())
        XCTAssertTrue(music.loadFailed)
        XCTAssertFalse(music.captureCurrent())
        XCTAssertEqual(try Data(contentsOf: store().fileURL), corrupt)
        XCTAssertTrue(music.recover())
        XCTAssertFalse(music.loadFailed)
        XCTAssertEqual(try Data(contentsOf: store().backupURL), corrupt)
        XCTAssertTrue(music.captureCurrent())
    }

    func testSaveFailurePreservesDraftAndState() throws {
        let music = player.podcastMusicDiscoveries
        XCTAssertTrue(music.captureCurrent())
        let id = try XCTUnwrap(music.selectedID)
        let before = music.saved
        try FileManager.default.removeItem(at: store().fileURL)
        try FileManager.default.createDirectory(at: store().fileURL, withIntermediateDirectories: true)
        music.beginEditing(id)
        music.draft?.title = "Changed"
        XCTAssertFalse(music.saveDraft())
        XCTAssertEqual(music.saved, before)
        XCTAssertEqual(music.draft?.title, "Changed")
        XCTAssertNotNil(music.errorText)
    }
}
