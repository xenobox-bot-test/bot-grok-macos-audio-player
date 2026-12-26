import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelRetentionPolicyTests: XCTestCase {
    private var tempDir: URL!

    override func setUp() async throws {
        tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        if let tempDir {
            try? FileManager.default.removeItem(at: tempDir)
        }
    }

    private func makeModel(
        tracks: [AudioTrack],
        store: (any LibraryStore)? = nil,
        bookmarks: [Bookmark] = []
    ) -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(
            library: tracks,
            controller: controller,
            bookmarks: bookmarks,
            libraryStore: store ?? InMemoryLibraryStore(tracks: tracks)
        )
    }

    func testEvaluateHideUndoAndShowRulePersistenceWorkEndToEnd() {
        let now = Date(timeIntervalSince1970: 1_750_000_000)
        let oldPlayed = now.addingTimeInterval(-45 * 86_400)

        let ep1 = AudioTrack(url: URL(fileURLWithPath: "/tmp/a1.mp3"), title: "Show A Ep 1", album: "Show A", duration: 1200, kind: .podcast)
        let ep2 = AudioTrack(url: URL(fileURLWithPath: "/tmp/a2.mp3"), title: "Show A Ep 2", album: "Show A", duration: 1200, kind: .podcast)
        let ep3 = AudioTrack(url: URL(fileURLWithPath: "/tmp/b1.mp3"), title: "Show B Ep 1", album: "Show B", duration: 1800, kind: .podcast)

        let store = InMemoryLibraryStore(
            tracks: [ep1, ep2, ep3],
            listeningHistory: [
                ListeningHistoryEntry(trackID: ep1.id, playCount: 1, lastPlayedAt: oldPlayed),
                ListeningHistoryEntry(trackID: ep3.id, playCount: 1, lastPlayedAt: oldPlayed)
            ],
            listeningStatuses: [
                ListeningStatusRecord(trackID: ep1.id, status: .played),
                ListeningStatusRecord(trackID: ep3.id, status: .played)
            ]
        )

        let model = makeModel(
            tracks: [ep1, ep2, ep3],
            store: store,
            bookmarks: [Bookmark(trackID: ep3.id, time: 120, note: "Keep this")]
        )
        model.presentRetentionPolicy(now: now)

        XCTAssertTrue(model.isRetentionPolicyPresented)
        XCTAssertEqual(model.retentionReport.candidates.map(\.trackID), [ep1.id])
        XCTAssertEqual(model.retentionReport.protectedEntries.map(\.trackID), [ep3.id])
        XCTAssertEqual(model.retentionButtonTitle, "Retention (1)")

        let hiddenCount = model.applyRetentionPolicyToAll(now: now)
        XCTAssertEqual(hiddenCount, 1)
        XCTAssertTrue(model.isTrackHidden(ep1.id))
        XCTAssertTrue(model.canUndoLastHiddenRetentionBatch)
        XCTAssertTrue(model.retentionReport.candidates.isEmpty)

        let restored = model.undoLastHiddenRetentionBatch(now: now)
        XCTAssertEqual(restored, 1)
        XCTAssertFalse(model.isTrackHidden(ep1.id))
        XCTAssertFalse(model.canUndoLastHiddenRetentionBatch)
        XCTAssertEqual(model.retentionReport.candidates.map(\.trackID), [ep1.id])

        let showKey = ShowIdentity.key(for: ep1) ?? "__ungrouped__"
        model.setShowRetentionRule(
            showKey: showKey,
            showName: "Show A",
            maxEpisodes: .unlimited,
            playedAgeLimit: .never,
            exemptFromGlobalPolicy: true,
            now: now
        )
        XCTAssertTrue(model.retentionReport.candidates.isEmpty)
        XCTAssertEqual(store.loadRetentionPreferences().showRules.count, 1)

        model.clearShowRetentionRule(showKey: showKey, now: now)
        XCTAssertEqual(model.retentionReport.candidates.map(\.trackID), [ep1.id])
        XCTAssertTrue(store.loadRetentionPreferences().showRules.isEmpty)
    }

    func testRemoveActionRefusesCurrentlyPlayingAndHandlesEmptyCandidates() {
        let now = Date(timeIntervalSince1970: 1_750_000_000)
        let ep1 = AudioTrack(url: URL(fileURLWithPath: "/tmp/r1.mp3"), title: "Ep 1", album: "Show R", duration: 600, kind: .podcast)
        let ep2 = AudioTrack(url: URL(fileURLWithPath: "/tmp/r2.mp3"), title: "Ep 2", album: "Show R", duration: 600, kind: .podcast)

        let model = makeModel(tracks: [ep1, ep2])
        model.setRetentionArchiveAction(.removeFromLibrary, now: now)
        model.setRetentionDefaultMaxEpisodes(.keep1, now: now)

        XCTAssertEqual(model.retentionReport.candidates.map(\.trackID), [ep1.id])
        XCTAssertTrue(model.applyRetentionToCandidate(trackID: ep1.id, now: now))
        XCTAssertEqual(model.library.map(\.id), [ep2.id])

        XCTAssertEqual(model.applyRetentionPolicyToAll(now: now), 0)
        XCTAssertEqual(model.retentionErrorText, "No episodes match the current retention policy")
    }

    func testFileLibraryStorePersistsPreferencesAndRespectsCorruptStoreGuard() throws {
        let storeURL = tempDir.appendingPathComponent("library.json")
        let ep = AudioTrack(url: URL(fileURLWithPath: "/tmp/p1.mp3"), title: "Ep", album: "Show P", duration: 600, kind: .podcast)
        let fileStore = FileLibraryStore(fileURL: storeURL)
        fileStore.saveLibrary([ep])

        let model = makeModel(tracks: [ep], store: fileStore)
        model.setRetentionDefaultMaxEpisodes(.keep5)
        model.setRetentionDefaultPlayedAgeLimit(.days14)
        model.setRetentionArchiveAction(.removeFromLibrary)

        let reloaded = FileLibraryStore(fileURL: storeURL).loadRetentionPreferences()
        XCTAssertEqual(reloaded.defaultMaxEpisodes, .keep5)
        XCTAssertEqual(reloaded.defaultPlayedAgeLimit, .days14)
        XCTAssertEqual(reloaded.archiveAction, .removeFromLibrary)

        let corruptURL = tempDir.appendingPathComponent("corrupt-library.json")
        try Data("{not valid json".utf8).write(to: corruptURL)
        let corruptStore = FileLibraryStore(fileURL: corruptURL)
        let corruptModel = makeModel(tracks: [], store: corruptStore)
        XCTAssertNotNil(corruptStore.corruptionBackupURL)
        corruptModel.setRetentionDefaultMaxEpisodes(.keep1)
        let rawAfter = try String(contentsOf: corruptURL, encoding: .utf8)
        XCTAssertEqual(rawAfter, "{not valid json")
    }
}
