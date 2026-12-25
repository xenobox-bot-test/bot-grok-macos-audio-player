import XCTest
@testable import AudioPlayerCore

@MainActor
final class ListeningStatusTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("listening-status-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func storeURL() -> URL {
        directory.appendingPathComponent("library.json")
    }

    func testUnknownTrackIsUnplayed() {
        XCTAssertEqual(ListeningStatusLog.status(of: UUID(), in: []), .unplayed)
    }

    func testSettingInProgressAndPlayedStoresStatus() {
        let id = UUID()
        let started = ListeningStatusLog.setting(.inProgress, for: id, in: [])
        XCTAssertEqual(ListeningStatusLog.status(of: id, in: started), .inProgress)
        let finished = ListeningStatusLog.setting(.played, for: id, in: started)
        XCTAssertEqual(finished, [ListeningStatusRecord(trackID: id, status: .played)])
    }

    func testSettingUnplayedRemovesStoredRecord() {
        let id = UUID()
        let played = ListeningStatusLog.setting(.played, for: id, in: [])
        XCTAssertTrue(ListeningStatusLog.setting(.unplayed, for: id, in: played).isEmpty)
    }

    func testMarkingStartedMovesOnlyUnplayedTrackToInProgress() {
        let fresh = UUID()
        let played = UUID()
        let records = ListeningStatusLog.setting(.played, for: played, in: [])
        XCTAssertEqual(ListeningStatusLog.status(of: fresh, in: ListeningStatusLog.markingStarted(fresh, in: records)), .inProgress)
        XCTAssertEqual(ListeningStatusLog.markingStarted(played, in: records), records)
        let inProgress = ListeningStatusLog.markingStarted(fresh, in: records)
        XCTAssertEqual(ListeningStatusLog.markingStarted(fresh, in: inProgress), inProgress)
    }

    func testNormalizedKeepsLastStatusPerTrackAndDropsUnplayed() {
        let a = UUID()
        let b = UUID()
        let records = [
            ListeningStatusRecord(trackID: a, status: .inProgress),
            ListeningStatusRecord(trackID: b, status: .played),
            ListeningStatusRecord(trackID: a, status: .played),
            ListeningStatusRecord(trackID: b, status: .unplayed)
        ]
        XCTAssertEqual(ListeningStatusLog.normalized(records), [ListeningStatusRecord(trackID: a, status: .played)])
    }

    func testKeepingPresentTracksDropsRemovedTracks() {
        let kept = UUID()
        let removed = UUID()
        let records = [
            ListeningStatusRecord(trackID: kept, status: .played),
            ListeningStatusRecord(trackID: removed, status: .inProgress)
        ]
        XCTAssertEqual(ListeningStatusLog.keeping(trackIDs: [kept], in: records).map(\.trackID), [kept])
    }

    func testStatusTitlesAndBadgeSymbols() {
        XCTAssertEqual(ListeningStatus.allCases.map(\.title), ["Unplayed", "In Progress", "Played"])
        XCTAssertEqual(ListeningStatus.played.badgeSystemImage, "checkmark.circle")
        XCTAssertEqual(ListeningStatus.inProgress.id, "inProgress")
    }

    func testFilterIncludesOnlyMatchingStatus() {
        XCTAssertTrue(ListeningStatusFilter.all.includes(.played))
        XCTAssertTrue(ListeningStatusFilter.unplayed.includes(.unplayed))
        XCTAssertFalse(ListeningStatusFilter.unplayed.includes(.inProgress))
        XCTAssertTrue(ListeningStatusFilter.inProgress.includes(.inProgress))
        XCTAssertFalse(ListeningStatusFilter.played.includes(.unplayed))
        XCTAssertEqual(ListeningStatusFilter.allCases.map(\.title), ["All", "Unplayed", "In Progress", "Played"])
    }

    func testRemainingTextUsesSecondsMinutesAndHours() {
        XCTAssertEqual(ListeningStatusFormatting.remainingText(42), "42 sec left")
        XCTAssertEqual(ListeningStatusFormatting.remainingText(125), "2 min left")
        XCTAssertEqual(ListeningStatusFormatting.remainingText(3600), "1 hr left")
        XCTAssertEqual(ListeningStatusFormatting.remainingText(3900), "1 hr 5 min left")
    }

    func testRemainingTextHidesInvalidOrTinyValues() {
        XCTAssertNil(ListeningStatusFormatting.remainingText(0.4))
        XCTAssertNil(ListeningStatusFormatting.remainingText(-10))
        XCTAssertNil(ListeningStatusFormatting.remainingText(.infinity))
        XCTAssertNil(ListeningStatusFormatting.remainingText(.nan))
    }

    func testBadgeTextDependsOnStatus() {
        XCTAssertNil(ListeningStatusFormatting.badgeText(for: .unplayed, remaining: 100))
        XCTAssertEqual(ListeningStatusFormatting.badgeText(for: .played, remaining: 100), "Played")
        XCTAssertEqual(ListeningStatusFormatting.badgeText(for: .inProgress, remaining: 600), "10 min left")
        XCTAssertEqual(ListeningStatusFormatting.badgeText(for: .inProgress, remaining: nil), "In Progress")
    }

    func testRecordDecodesUnknownStatusAsUnplayed() throws {
        let id = UUID()
        let json = #"{"trackID":"\#(id.uuidString)","status":"archived"}"#
        let record = try JSONDecoder().decode(ListeningStatusRecord.self, from: Data(json.utf8))
        XCTAssertEqual(record.status, .unplayed)
        let missing = #"{"trackID":"\#(id.uuidString)"}"#
        XCTAssertEqual(try JSONDecoder().decode(ListeningStatusRecord.self, from: Data(missing.utf8)).status, .unplayed)
    }

    func testFileStoreRoundTripsListeningStatuses() {
        let played = UUID()
        let started = UUID()
        let store = FileLibraryStore(fileURL: storeURL())
        store.saveListeningStatuses([
            ListeningStatusRecord(trackID: played, status: .played),
            ListeningStatusRecord(trackID: started, status: .inProgress)
        ])
        let reloaded = FileLibraryStore(fileURL: storeURL())
        XCTAssertEqual(reloaded.loadListeningStatuses(), [
            ListeningStatusRecord(trackID: played, status: .played),
            ListeningStatusRecord(trackID: started, status: .inProgress)
        ])
    }

    func testSavingLibraryAndHistoryKeepsListeningStatuses() {
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/a.mp3"), title: "A")
        let store = FileLibraryStore(fileURL: storeURL())
        store.saveListeningStatuses([ListeningStatusRecord(trackID: track.id, status: .played)])
        store.saveLibrary([track])
        store.saveListeningHistory([ListeningHistoryEntry(trackID: track.id, lastPlayedAt: Date())])
        store.saveFavoriteTrackIDs([track.id])
        XCTAssertEqual(store.loadListeningStatuses(), [ListeningStatusRecord(trackID: track.id, status: .played)])
        XCTAssertEqual(store.loadLibrary().map(\.id), [track.id])
    }

    func testSavingListeningStatusesKeepsLibraryTracks() {
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/a.mp3"), title: "A")
        let store = FileLibraryStore(fileURL: storeURL())
        store.saveLibrary([track])
        store.saveListeningStatuses([ListeningStatusRecord(trackID: track.id, status: .inProgress)])
        XCTAssertEqual(store.loadLibrary().map(\.id), [track.id])
        XCTAssertEqual(store.loadListeningStatuses().map(\.status), [.inProgress])
    }

    func testOlderLibraryFileWithoutStatusesLoadsEmptyStatuses() throws {
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/a.mp3"), title: "A")
        let legacy = FileLibraryStore(fileURL: storeURL())
        legacy.saveLibrary([track])
        legacy.saveFavoriteTrackIDs([track.id])
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: storeURL())) as? [String: Any])
        object.removeValue(forKey: "listeningStatuses")
        try JSONSerialization.data(withJSONObject: object).write(to: storeURL())
        let store = FileLibraryStore(fileURL: storeURL())
        XCTAssertEqual(store.loadLibrary().map(\.id), [track.id])
        XCTAssertEqual(store.loadFavoriteTrackIDs(), [track.id])
        XCTAssertTrue(store.loadListeningStatuses().isEmpty)
        XCTAssertFalse(store.recoveredFromCorruption)
    }

    func testMalformedStatusesDoNotCorruptLibrary() throws {
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/a.mp3"), title: "A")
        let writer = FileLibraryStore(fileURL: storeURL())
        writer.saveLibrary([track])
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: storeURL())) as? [String: Any])
        object["listeningStatuses"] = "broken"
        try JSONSerialization.data(withJSONObject: object).write(to: storeURL())
        let store = FileLibraryStore(fileURL: storeURL())
        XCTAssertEqual(store.loadLibrary().map(\.id), [track.id])
        XCTAssertTrue(store.loadListeningStatuses().isEmpty)
    }

    func testInMemoryStoreNormalizesListeningStatuses() {
        let id = UUID()
        let store = InMemoryLibraryStore()
        store.saveListeningStatuses([
            ListeningStatusRecord(trackID: id, status: .inProgress),
            ListeningStatusRecord(trackID: id, status: .unplayed)
        ])
        XCTAssertTrue(store.loadListeningStatuses().isEmpty)
        XCTAssertEqual(store.saveCount, 1)
    }

    func testNewLibrarySectionsHaveTitlesAndSymbols() {
        XCTAssertEqual(LibrarySection.unplayed.title, "Unplayed")
        XCTAssertEqual(LibrarySection.inProgress.title, "In Progress")
        XCTAssertFalse(LibrarySection.unplayed.systemImage.isEmpty)
        XCTAssertFalse(LibrarySection.inProgress.systemImage.isEmpty)
    }
}

@MainActor
final class PlaybackControllerFinishedCountTests: XCTestCase {
    func testTrackDidFinishRecordsFinishedTrack() {
        let engine = MockAudioEngine()
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/finish.m4a"), title: "Finish", duration: 120)
        let controller = PlaybackController(playlist: Playlist(tracks: [track], currentTrackID: track.id), engine: engine)
        XCTAssertEqual(controller.finishedPlaybackCount, 0)
        XCTAssertTrue(controller.loadCurrentTrack())
        XCTAssertTrue(controller.play())
        controller.trackDidFinish()
        XCTAssertEqual(controller.finishedPlaybackCount, 1)
        XCTAssertEqual(controller.lastFinishedTrackID, track.id)
    }

    func testStopDoesNotCountAsFinishedPlayback() {
        let engine = MockAudioEngine()
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/stop.m4a"), title: "Stop", duration: 120)
        let controller = PlaybackController(playlist: Playlist(tracks: [track], currentTrackID: track.id), engine: engine)
        XCTAssertTrue(controller.loadCurrentTrack())
        XCTAssertTrue(controller.play())
        XCTAssertTrue(controller.stop())
        XCTAssertEqual(controller.finishedPlaybackCount, 0)
        XCTAssertNil(controller.lastFinishedTrackID)
    }

    func testFinishWhileNotPlayingIsIgnored() {
        let engine = MockAudioEngine()
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/idle.m4a"), title: "Idle", duration: 120)
        let controller = PlaybackController(playlist: Playlist(tracks: [track], currentTrackID: track.id), engine: engine)
        controller.trackDidFinish()
        XCTAssertEqual(controller.finishedPlaybackCount, 0)
    }
}
