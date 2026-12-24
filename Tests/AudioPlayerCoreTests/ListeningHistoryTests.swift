import XCTest
@testable import AudioPlayerCore

@MainActor
final class ListeningHistoryTests: XCTestCase {
    private var directory: URL!
    private let song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.mp3"), title: "Song", duration: 120)
    private let episode = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", duration: 1800, kind: .podcast)
    private let base = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("listening-history-\(UUID().uuidString)")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func storeURL(_ name: String = "library.json") -> URL {
        directory.appendingPathComponent(name)
    }

    func testRecordingFirstPlayCreatesEntryWithOnePlay() {
        let history = ListeningHistory.recordingPlay(of: song.id, at: base, in: [])
        XCTAssertEqual(history, [ListeningHistoryEntry(trackID: song.id, playCount: 1, lastPlayedAt: base)])
    }

    func testRecordingReplayIncrementsCountAndMovesTrackToFront() {
        var history = ListeningHistory.recordingPlay(of: song.id, at: base, in: [])
        history = ListeningHistory.recordingPlay(of: episode.id, at: base.addingTimeInterval(60), in: history)
        history = ListeningHistory.recordingPlay(of: song.id, at: base.addingTimeInterval(120), in: history)
        XCTAssertEqual(history.map(\.trackID), [song.id, episode.id])
        XCTAssertEqual(history.map(\.playCount), [2, 1])
        XCTAssertEqual(history.first?.lastPlayedAt, base.addingTimeInterval(120))
    }

    func testNormalizedMergesDuplicateEntriesAndSortsNewestFirst() {
        let entries = [
            ListeningHistoryEntry(trackID: song.id, playCount: 2, lastPlayedAt: base),
            ListeningHistoryEntry(trackID: episode.id, playCount: 1, lastPlayedAt: base.addingTimeInterval(10)),
            ListeningHistoryEntry(trackID: song.id, playCount: 3, lastPlayedAt: base.addingTimeInterval(20))
        ]
        let normalized = ListeningHistory.normalized(entries)
        XCTAssertEqual(normalized.map(\.trackID), [song.id, episode.id])
        XCTAssertEqual(normalized.first?.playCount, 5)
        XCTAssertEqual(normalized.first?.lastPlayedAt, base.addingTimeInterval(20))
    }

    func testNormalizedCapsHistoryAtMaximumEntryCount() {
        let entries = (0..<(ListeningHistory.maximumEntryCount + 25)).map { index in
            ListeningHistoryEntry(trackID: UUID(), playCount: 1, lastPlayedAt: base.addingTimeInterval(Double(index)))
        }
        let normalized = ListeningHistory.normalized(entries)
        XCTAssertEqual(normalized.count, ListeningHistory.maximumEntryCount)
        XCTAssertEqual(normalized.first?.lastPlayedAt, base.addingTimeInterval(Double(ListeningHistory.maximumEntryCount + 24)))
    }

    func testEntryInitializerClampsPlayCountToAtLeastOne() {
        XCTAssertEqual(ListeningHistoryEntry(trackID: song.id, playCount: 0, lastPlayedAt: base).playCount, 1)
        XCTAssertEqual(ListeningHistoryEntry(trackID: song.id, playCount: -4, lastPlayedAt: base).playCount, 1)
    }

    func testRemovingAndKeepingFilterEntries() {
        var history = ListeningHistory.recordingPlay(of: song.id, at: base, in: [])
        history = ListeningHistory.recordingPlay(of: episode.id, at: base.addingTimeInterval(5), in: history)
        XCTAssertEqual(ListeningHistory.removing(trackID: episode.id, from: history).map(\.trackID), [song.id])
        XCTAssertEqual(ListeningHistory.keeping(trackIDs: [episode.id], in: history).map(\.trackID), [episode.id])
        XCTAssertEqual(ListeningHistory.keeping(trackIDs: [], in: history), [])
    }

    func testEntryDecodingDefaultsMissingPlayCountAndDate() throws {
        let json = #"{"trackID":"\#(song.id.uuidString)"}"#
        let entry = try JSONDecoder().decode(ListeningHistoryEntry.self, from: Data(json.utf8))
        XCTAssertEqual(entry.trackID, song.id)
        XCTAssertEqual(entry.playCount, 1)
        XCTAssertEqual(entry.lastPlayedAt, Date(timeIntervalSince1970: 0))
    }

    func testFormattingPlayCountAndRelativeTime() {
        XCTAssertEqual(ListeningHistoryFormatting.playCountText(1), "1 play")
        XCTAssertEqual(ListeningHistoryFormatting.playCountText(3), "3 plays")
        XCTAssertEqual(ListeningHistoryFormatting.relativeTimeText(from: base, to: base.addingTimeInterval(30)), "Just now")
        XCTAssertEqual(ListeningHistoryFormatting.relativeTimeText(from: base, to: base.addingTimeInterval(-30)), "Just now")
        XCTAssertEqual(ListeningHistoryFormatting.relativeTimeText(from: base, to: base.addingTimeInterval(5 * 60)), "5 min ago")
        XCTAssertEqual(ListeningHistoryFormatting.relativeTimeText(from: base, to: base.addingTimeInterval(3600)), "1 hour ago")
        XCTAssertEqual(ListeningHistoryFormatting.relativeTimeText(from: base, to: base.addingTimeInterval(3 * 3600)), "3 hours ago")
        XCTAssertEqual(ListeningHistoryFormatting.relativeTimeText(from: base, to: base.addingTimeInterval(86400)), "Yesterday")
        XCTAssertEqual(ListeningHistoryFormatting.relativeTimeText(from: base, to: base.addingTimeInterval(4 * 86400)), "4 days ago")
        XCTAssertEqual(
            ListeningHistoryFormatting.detailText(playCount: 2, lastPlayedAt: base, now: base.addingTimeInterval(600)),
            "2 plays, 10 min ago"
        )
    }

    func testFileStorePersistsListeningHistoryAcrossInstances() {
        let store = FileLibraryStore(fileURL: storeURL())
        store.saveLibrary([song, episode])
        let history = ListeningHistory.recordingPlay(of: episode.id, at: base, in: [])
        store.saveListeningHistory(history)

        let reloaded = FileLibraryStore(fileURL: storeURL())
        XCTAssertEqual(reloaded.loadListeningHistory(), history)
        XCTAssertEqual(reloaded.loadLibrary(), [song, episode])
    }

    func testSavingLibraryFavoritesAndFoldersKeepsListeningHistory() {
        let store = FileLibraryStore(fileURL: storeURL())
        let history = ListeningHistory.recordingPlay(of: song.id, at: base, in: [])
        store.saveListeningHistory(history)
        store.saveLibrary([song, episode])
        store.saveFavoriteTrackIDs([episode.id])
        store.saveSourceFolders([URL(fileURLWithPath: "/lib")])

        let reloaded = FileLibraryStore(fileURL: storeURL())
        XCTAssertEqual(reloaded.loadListeningHistory(), history)
        XCTAssertEqual(reloaded.loadFavoriteTrackIDs(), [episode.id])
    }

    func testSavingListeningHistoryKeepsFavoritesAndTracks() {
        let store = FileLibraryStore(fileURL: storeURL())
        store.saveLibrary([song, episode])
        store.saveFavoriteTrackIDs([song.id])
        store.saveListeningHistory(ListeningHistory.recordingPlay(of: episode.id, at: base, in: []))

        let reloaded = FileLibraryStore(fileURL: storeURL())
        XCTAssertEqual(reloaded.loadLibrary(), [song, episode])
        XCTAssertEqual(reloaded.loadFavoriteTrackIDs(), [song.id])
        XCTAssertEqual(reloaded.loadListeningHistory().map(\.trackID), [episode.id])
    }

    func testSnapshotSavedBeforeHistoryExistedLoadsEmptyHistory() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let json = #"{"version":1,"tracks":[],"sourceFolders":[],"favoriteTrackIDs":["\#(song.id.uuidString)"]}"#
        try Data(json.utf8).write(to: storeURL())

        let store = FileLibraryStore(fileURL: storeURL())
        XCTAssertEqual(store.loadListeningHistory(), [])
        XCTAssertEqual(store.loadFavoriteTrackIDs(), [song.id])
        XCTAssertFalse(store.recoveredFromCorruption)
    }

    func testMalformedHistoryDoesNotMakeLibraryLookCorrupted() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let snapshot = LibrarySnapshot(tracks: [song])
        var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot)) as! [String: Any]
        object["listeningHistory"] = "broken"
        try JSONSerialization.data(withJSONObject: object).write(to: storeURL())

        let store = FileLibraryStore(fileURL: storeURL())
        XCTAssertEqual(store.loadLibrary(), [song])
        XCTAssertEqual(store.loadListeningHistory(), [])
        XCTAssertFalse(store.recoveredFromCorruption)
    }

    func testInMemoryStoreKeepsListeningHistory() {
        let store = InMemoryLibraryStore()
        let history = ListeningHistory.recordingPlay(of: song.id, at: base, in: [])
        store.saveListeningHistory(history)
        XCTAssertEqual(store.loadListeningHistory(), history)
    }

    func testRecentlyPlayedSectionMetadata() {
        XCTAssertEqual(LibrarySection.recentlyPlayed.title, "Recently Played")
        XCTAssertEqual(LibrarySection.recentlyPlayed.id, "recentlyPlayed")
        XCTAssertFalse(LibrarySection.recentlyPlayed.systemImage.isEmpty)
    }
}
