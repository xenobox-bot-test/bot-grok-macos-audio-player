import XCTest
@testable import AudioPlayerCore

@MainActor
final class ShowPlaybackSpeedTests: XCTestCase {
    private func track(album: String? = nil, artist: String? = nil) -> AudioTrack {
        AudioTrack(url: URL(fileURLWithPath: "/lib/ep.m4a"), title: "Episode", artist: artist, album: album, duration: 600, kind: .podcast)
    }

    private func storeURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("show-speed-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("library.json")
    }

    func testShowKeyPrefersAlbumOverArtist() {
        XCTAssertEqual(ShowIdentity.key(for: track(album: "Daily Tech", artist: "Host")), "album:daily tech")
        XCTAssertEqual(ShowIdentity.name(for: track(album: "Daily Tech", artist: "Host")), "Daily Tech")
    }

    func testShowKeyFallsBackToArtistWhenAlbumIsMissing() {
        XCTAssertEqual(ShowIdentity.key(for: track(artist: "Host")), "artist:host")
        XCTAssertEqual(ShowIdentity.name(for: track(artist: "Host")), "Host")
    }

    func testTrackWithoutAlbumOrArtistHasNoShow() {
        XCTAssertNil(ShowIdentity.key(for: track()))
        XCTAssertNil(ShowIdentity.name(for: track()))
    }

    func testShowKeyIgnoresCaseAndSurroundingWhitespace() {
        XCTAssertEqual(ShowIdentity.key(for: track(album: "  DAILY Tech ")), ShowIdentity.key(for: track(album: "daily tech")))
    }

    func testAlbumAndArtistWithSameNameAreDifferentShows() {
        XCTAssertNotEqual(ShowIdentity.key(for: track(album: "Host")), ShowIdentity.key(for: track(artist: "Host")))
    }

    func testNormalizationKeepsLastEntryPerShowAndDropsInvalidEntries() {
        let entries = [
            ShowPlaybackSpeed(showKey: "album:a", showName: "A", rate: 1.5),
            ShowPlaybackSpeed(showKey: "", showName: "Empty", rate: 1.25),
            ShowPlaybackSpeed(showKey: "album:b", showName: "  ", rate: 1.25),
            ShowPlaybackSpeed(showKey: "album:a", showName: "A", rate: 1.75)
        ]
        let normalized = ShowPlaybackSpeedLog.normalized(entries)
        XCTAssertEqual(normalized, [ShowPlaybackSpeed(showKey: "album:a", showName: "A", rate: 1.75)])
    }

    func testStoredRateIsClampedToSupportedRange() {
        XCTAssertEqual(ShowPlaybackSpeed(showKey: "album:a", showName: "A", rate: 4).rate, 2.0)
        XCTAssertEqual(ShowPlaybackSpeed(showKey: "album:a", showName: "A", rate: 0.1).rate, 0.5)
        XCTAssertEqual(ShowPlaybackSpeed(showKey: "album:a", showName: "A", rate: .nan).rate, 1.0)
    }

    func testSettingAndRemovingShowSpeed() {
        var entries = ShowPlaybackSpeedLog.setting(PlaybackRate(1.5), showKey: "album:a", showName: "A", in: [])
        entries = ShowPlaybackSpeedLog.setting(PlaybackRate(1.25), showKey: "album:b", showName: "B", in: entries)
        entries = ShowPlaybackSpeedLog.setting(PlaybackRate(2.0), showKey: "album:a", showName: "A", in: entries)
        XCTAssertEqual(ShowPlaybackSpeedLog.rate(forShowKey: "album:a", in: entries), PlaybackRate(2.0))
        XCTAssertEqual(entries.count, 2)
        entries = ShowPlaybackSpeedLog.removing(showKey: "album:a", in: entries)
        XCTAssertNil(ShowPlaybackSpeedLog.rate(forShowKey: "album:a", in: entries))
        XCTAssertEqual(ShowPlaybackSpeedLog.entry(forShowKey: "album:b", in: entries)?.showName, "B")
    }

    func testDecodingEntryWithMissingOrInvalidRateFallsBackToNormal() throws {
        let missing = try JSONDecoder().decode(ShowPlaybackSpeed.self, from: Data(#"{"showKey":"album:a","showName":"A"}"#.utf8))
        XCTAssertEqual(missing.rate, 1.0)
        let invalid = try JSONDecoder().decode(ShowPlaybackSpeed.self, from: Data(#"{"showKey":"album:a","showName":"A","rate":"fast"}"#.utf8))
        XCTAssertEqual(invalid.rate, 1.0)
    }

    func testFileStorePersistsShowSpeedsAlongsideTracks() {
        let url = storeURL()
        let store = FileLibraryStore(fileURL: url)
        let episode = track(album: "Daily Tech")
        store.saveLibrary([episode])
        store.saveShowPlaybackSpeeds([ShowPlaybackSpeed(showKey: "album:daily tech", showName: "Daily Tech", rate: 1.5)])
        store.saveListeningStatuses([ListeningStatusRecord(trackID: episode.id, status: .inProgress)])
        store.saveLibrary([episode])
        let reloaded = FileLibraryStore(fileURL: url)
        XCTAssertEqual(reloaded.loadShowPlaybackSpeeds(), [ShowPlaybackSpeed(showKey: "album:daily tech", showName: "Daily Tech", rate: 1.5)])
        XCTAssertEqual(reloaded.loadLibrary().map(\.id), [episode.id])
        XCTAssertEqual(reloaded.loadListeningStatuses().count, 1)
    }

    func testFileStoreWithoutShowSpeedsLoadsEmptyList() throws {
        let url = storeURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{"version":1,"tracks":[]}"#.utf8).write(to: url)
        XCTAssertEqual(FileLibraryStore(fileURL: url).loadShowPlaybackSpeeds(), [])
    }

    func testLegacyArrayLibraryLoadsEmptyShowSpeeds() throws {
        let url = storeURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("[]".utf8).write(to: url)
        XCTAssertEqual(FileLibraryStore(fileURL: url).loadShowPlaybackSpeeds(), [])
    }

    func testInMemoryStoreKeepsShowSpeeds() {
        let store = InMemoryLibraryStore(showPlaybackSpeeds: [
            ShowPlaybackSpeed(showKey: "album:a", showName: "A", rate: 1.5),
            ShowPlaybackSpeed(showKey: "album:a", showName: "A", rate: 1.25)
        ])
        XCTAssertEqual(store.loadShowPlaybackSpeeds(), [ShowPlaybackSpeed(showKey: "album:a", showName: "A", rate: 1.25)])
        store.saveShowPlaybackSpeeds([])
        XCTAssertEqual(store.loadShowPlaybackSpeeds(), [])
    }
}
