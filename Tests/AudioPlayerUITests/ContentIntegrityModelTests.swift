import Foundation
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ContentIntegrityModelTests: XCTestCase {
    private var directory: URL!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("integrity-model-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let a = directory.appendingPathComponent("a.mp3")
        let b = directory.appendingPathComponent("b.mp3")
        try Data("first".utf8).write(to: a)
        try Data("second".utf8).write(to: b)
        first = AudioTrack(url: a, title: "First", duration: 60, kind: .podcast)
        second = AudioTrack(url: b, title: "Second", duration: 60, kind: .podcast)
        model = PlayerViewModel(
            library: [first, second],
            controller: PlaybackController(playlist: Playlist(tracks: [first, second], currentTrackID: first.id), engine: StubAudioEngine())
        )
    }

    override func tearDown() async throws {
        await model.contentIntegrity.waitUntilIdle()
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> MiniPlayerJSONFileStore<ContentIntegritySavedState> {
        MiniPlayerJSONFileStore(fileURL: directory.appendingPathComponent("integrity.json"))
    }

    func testBaselinesResultsAndFilterPersist() throws {
        let storage = store()
        let integrity = model.contentIntegrity
        integrity.attach(storage)
        XCTAssertTrue(integrity.scanNow(tracks: model.portableToolTracks))
        XCTAssertEqual(integrity.unrecordedCount, 2)
        XCTAssertTrue(integrity.saveBaselinesNow(tracks: model.portableToolTracks))
        try Data("FIRST".utf8).write(to: first.url)
        XCTAssertTrue(integrity.scanNow(tracks: model.portableToolTracks))
        XCTAssertEqual(integrity.attentionCount, 1)
        integrity.setFilter(.attention)
        XCTAssertEqual(integrity.visibleEntries.map(\.id), [first.id])

        let restored = ContentIntegrityModel()
        restored.attach(storage)
        XCTAssertEqual(restored.saved, integrity.saved)
        XCTAssertEqual(restored.saved.baselines.count, 2)

        XCTAssertTrue(restored.saveBaselinesNow(id: first.id, tracks: model.portableToolTracks))
        XCTAssertEqual(restored.attentionCount, 0)
        XCTAssertTrue(restored.removeBaseline(id: first.id))
        XCTAssertEqual(restored.saved.entries.first?.status, .unrecorded)
        XCTAssertFalse(restored.removeBaseline(id: first.id))
    }

    func testSavingBaselineRejectsChangesSinceScan() throws {
        let integrity = model.contentIntegrity
        XCTAssertTrue(integrity.scanNow(tracks: model.portableToolTracks))
        try Data("changed".utf8).write(to: second.url)
        XCTAssertFalse(integrity.saveBaselinesNow(tracks: model.portableToolTracks))
        XCTAssertTrue(integrity.saved.baselines.isEmpty)
        XCTAssertEqual(integrity.errorText, ContentIntegrityError.fileChanged.localizedDescription)
        XCTAssertFalse(integrity.saveBaselinesNow(id: first.id, tracks: []))
        XCTAssertEqual(integrity.errorText, ContentIntegrityError.trackRemoved.localizedDescription)
    }

    func testBackgroundScanAndRestore() async throws {
        let integrity = model.contentIntegrity
        integrity.attach(store())
        integrity.startScan(tracks: model.portableToolTracks)
        XCTAssertTrue(integrity.isBusy)
        await integrity.waitUntilIdle()
        XCTAssertFalse(integrity.isBusy)
        integrity.startSavingBaselines(tracks: model.portableToolTracks)
        await integrity.waitUntilIdle()
        XCTAssertEqual(integrity.saved.baselines.count, 2)

        let backup = directory.appendingPathComponent("backup", isDirectory: true)
        try FileManager.default.createDirectory(at: backup, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: second.url, to: backup.appendingPathComponent("b.mp3"))
        try FileManager.default.removeItem(at: second.url)
        XCTAssertTrue(integrity.scanNow(tracks: model.portableToolTracks))
        integrity.startRestore(id: second.id, from: backup, player: model)
        await integrity.waitUntilIdle()
        XCTAssertNil(integrity.errorText)
        XCTAssertEqual(try String(contentsOf: second.url, encoding: .utf8), "second")
        XCTAssertEqual(try store().load()?.entries.last?.status, .unchanged)
    }

    func testRestoreRequiresPausingCurrentTrackAndReloadsIt() throws {
        let integrity = model.contentIntegrity
        XCTAssertTrue(model.selectQueueTrack(id: first.id))
        XCTAssertTrue(integrity.scanNow(tracks: model.portableToolTracks))
        XCTAssertTrue(integrity.saveBaselinesNow(tracks: model.portableToolTracks))
        let backup = directory.appendingPathComponent("backup", isDirectory: true)
        try FileManager.default.createDirectory(at: backup, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: first.url, to: backup.appendingPathComponent("a.mp3"))
        try Data("changed".utf8).write(to: first.url)
        XCTAssertTrue(integrity.scanNow(tracks: model.portableToolTracks))

        XCTAssertTrue(model.togglePlayPause())
        XCTAssertTrue(model.isPlaying)
        XCTAssertFalse(integrity.restoreNow(id: first.id, from: backup, player: model))
        XCTAssertEqual(integrity.errorText, ContentIntegrityError.currentTrackPlaying.localizedDescription)
        XCTAssertEqual(try String(contentsOf: first.url, encoding: .utf8), "changed")

        XCTAssertTrue(model.togglePlayPause())
        XCTAssertTrue(integrity.restoreNow(id: first.id, from: backup, player: model))
        XCTAssertEqual(try String(contentsOf: first.url, encoding: .utf8), "first")
        XCTAssertEqual(model.currentTrack?.id, first.id)
        XCTAssertFalse(model.isPlaying)
        XCTAssertNotNil(integrity.lastPreservedFile)
    }

    func testRemoveOrphanedDataAndExportVisibleReport() throws {
        let integrity = model.contentIntegrity
        XCTAssertTrue(integrity.scanNow(tracks: model.portableToolTracks))
        XCTAssertTrue(integrity.saveBaselinesNow(tracks: model.portableToolTracks))
        XCTAssertEqual(integrity.orphanedBaselineCount(tracks: [first]), 1)
        XCTAssertTrue(integrity.removeOrphanedData(tracks: [first]))
        XCTAssertEqual(integrity.saved.baselines.map(\.trackID), [first.id])
        XCTAssertEqual(integrity.saved.entries.map(\.id), [first.id])

        let report = directory.appendingPathComponent("report.csv")
        XCTAssertTrue(integrity.exportReport(to: report, tracks: [first]))
        let text = try String(contentsOf: report, encoding: .utf8)
        XCTAssertTrue(text.contains("First"))
        XCTAssertFalse(text.contains("Second"))
        XCTAssertFalse(integrity.exportReport(to: first.url, tracks: [first]))
    }

    func testCorruptAndFailedStorage() throws {
        let storage = store()
        try Data("broken".utf8).write(to: storage.fileURL)
        let integrity = model.contentIntegrity
        integrity.attach(storage)
        XCTAssertTrue(integrity.loadFailed)
        XCTAssertFalse(integrity.scanNow(tracks: model.portableToolTracks))
        XCTAssertEqual(try String(contentsOf: storage.fileURL, encoding: .utf8), "broken")
        XCTAssertTrue(integrity.recover())
        XCTAssertEqual(try String(contentsOf: storage.backupURL, encoding: .utf8), "broken")

        let blocker = directory.appendingPathComponent("blocker")
        try Data("file".utf8).write(to: blocker)
        integrity.attach(MiniPlayerJSONFileStore(fileURL: blocker.appendingPathComponent("state.json")))
        XCTAssertFalse(integrity.scanNow(tracks: model.portableToolTracks))
        XCTAssertTrue(integrity.saved.entries.isEmpty)
        XCTAssertNotNil(integrity.errorText)
    }
}
