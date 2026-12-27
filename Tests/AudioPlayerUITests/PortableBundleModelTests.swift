import Foundation
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PortableBundleModelTests: XCTestCase {
    private var directory: URL!
    private var destination: URL!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("portable-model-\(UUID().uuidString)", isDirectory: true)
        destination = directory.appendingPathComponent("out", isDirectory: true)
        try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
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
        await model.portableBundles.waitUntilIdle()
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> MiniPlayerJSONFileStore<PortableBundleSavedState> {
        MiniPlayerJSONFileStore(fileURL: directory.appendingPathComponent("bundles.json"))
    }

    func testSelectionOrderingAndPreviewInvalidation() throws {
        let bundle = model.portableBundles
        XCTAssertEqual(model.portableToolTracks.map(\.id), [first.id, second.id])
        bundle.select([first, second, first])
        XCTAssertEqual(bundle.selectedIDs, [first.id, second.id])
        XCTAssertTrue(bundle.prepare(tracks: model.portableToolTracks))
        bundle.move(second.id, by: -1)
        XCTAssertEqual(bundle.selectedIDs, [second.id, first.id])
        XCTAssertNil(bundle.plan)
        bundle.move(second.id, by: -1)
        XCTAssertEqual(bundle.selectedIDs, [second.id, first.id])
        bundle.toggle(first.id)
        XCTAssertEqual(bundle.selectedIDs, [second.id])
        XCTAssertFalse(bundle.exportNow(tracks: model.portableToolTracks, to: destination))
        XCTAssertEqual(bundle.errorText, "Preview the bundle before copying files")
    }

    func testExportPersistsOptionsAndHistoryAcrossModels() throws {
        let storage = store()
        let bundle = model.portableBundles
        bundle.attach(storage)
        XCTAssertTrue(bundle.updateOptions(PortableBundleOptions(folderName: "Commute", groupByShow: false)))
        bundle.select([second, first])
        XCTAssertTrue(bundle.prepare(tracks: model.portableToolTracks, title: { "Custom " + $0.title }))
        XCTAssertEqual(bundle.plan?.items.first?.audioPath, "001 Custom Second.mp3")
        XCTAssertTrue(bundle.exportNow(tracks: model.portableToolTracks, to: destination, title: { "Custom " + $0.title }))
        XCTAssertNil(bundle.plan)
        let record = try XCTUnwrap(bundle.saved.history.first)
        XCTAssertTrue(FileManager.default.fileExists(atPath: record.folder.appendingPathComponent("001 Custom Second.mp3").path))

        let restored = PortableBundleModel()
        restored.attach(storage)
        XCTAssertEqual(restored.saved, bundle.saved)
        XCTAssertEqual(restored.saved.options.folderName, "Commute")
        XCTAssertTrue(restored.verifyNow(record.folder))
        XCTAssertTrue(restored.removeHistory(record.id))
        XCTAssertTrue(try XCTUnwrap(storage.load()).history.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: record.folder.path))
        XCTAssertFalse(restored.removeHistory(record.id))
    }

    func testChangedFilesRequireAnotherPreview() throws {
        let bundle = model.portableBundles
        bundle.select([first])
        XCTAssertTrue(bundle.prepare(tracks: model.portableToolTracks))
        try Data("a longer first file".utf8).write(to: first.url)
        XCTAssertFalse(bundle.exportNow(tracks: model.portableToolTracks, to: destination))
        XCTAssertNotNil(bundle.errorText)
        XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: destination.path).isEmpty)
        XCTAssertTrue(bundle.exportNow(tracks: model.portableToolTracks, to: destination))

        bundle.select([first, second])
        XCTAssertFalse(bundle.prepare(tracks: [first]))
        XCTAssertEqual(bundle.selectedIDs, [first.id])
        XCTAssertNil(bundle.plan)
    }

    func testBackgroundExportAndVerification() async throws {
        let bundle = model.portableBundles
        bundle.select([first, second])
        XCTAssertTrue(bundle.prepare(tracks: model.portableToolTracks))
        bundle.startExport(tracks: model.portableToolTracks, to: destination)
        XCTAssertTrue(bundle.isBusy)
        bundle.toggle(first.id)
        XCTAssertEqual(bundle.selectedIDs.count, 2)
        await bundle.waitUntilIdle()
        XCTAssertFalse(bundle.isBusy)
        let record = try XCTUnwrap(bundle.saved.history.first)
        bundle.startVerification(record.folder)
        await bundle.waitUntilIdle()
        XCTAssertEqual(bundle.verification?.isIntact, true)

        try FileManager.default.removeItem(at: record.folder)
        XCTAssertFalse(bundle.verifyNow(record.folder))
        XCTAssertEqual(bundle.errorText, PortableBundleError.invalidManifest.localizedDescription)
    }

    func testCancellationLeavesNoBundle() async throws {
        let bundle = model.portableBundles
        bundle.select([first])
        XCTAssertTrue(bundle.prepare(tracks: model.portableToolTracks))
        bundle.startExport(tracks: model.portableToolTracks, to: destination)
        bundle.cancel()
        await bundle.waitUntilIdle()
        XCTAssertFalse(bundle.isBusy)
        XCTAssertFalse(bundle.isCancelling)
        if let record = bundle.saved.history.first {
            XCTAssertEqual(bundle.saved.history.count, 1)
            XCTAssertTrue(bundle.verifyNow(record.folder))
        } else {
            XCTAssertTrue(try FileManager.default.contentsOfDirectory(atPath: destination.path).isEmpty)
            XCTAssertEqual(bundle.statusText, "Bundle creation cancelled. No bundle was left in the destination")
        }
    }

    func testSaveFailuresPreserveSettingsAndReportCreatedBundle() throws {
        let bundle = model.portableBundles
        let working = store()
        bundle.attach(working)
        let blocker = directory.appendingPathComponent("blocker")
        try Data("file".utf8).write(to: blocker)
        let failing = PortableBundleModel()
        failing.attach(MiniPlayerJSONFileStore(fileURL: blocker.appendingPathComponent("state.json")))
        XCTAssertFalse(failing.updateOptions(PortableBundleOptions(folderName: "Changed")))
        XCTAssertEqual(failing.saved.options.folderName, "Portable Audio")

        failing.select([first])
        XCTAssertTrue(failing.prepare(tracks: model.portableToolTracks))
        XCTAssertTrue(failing.exportNow(tracks: model.portableToolTracks, to: destination))
        XCTAssertTrue(failing.saved.history.isEmpty)
        XCTAssertTrue(failing.errorText?.contains("history was not saved") == true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: destination.appendingPathComponent("Portable Audio").path))
    }

    func testCorruptSettingsBlockChangesUntilRecovery() throws {
        let storage = store()
        try Data("broken".utf8).write(to: storage.fileURL)
        let bundle = model.portableBundles
        bundle.attach(storage)
        XCTAssertTrue(bundle.loadFailed)
        bundle.select([first])
        XCTAssertFalse(bundle.prepare(tracks: model.portableToolTracks))
        XCTAssertFalse(bundle.updateOptions(PortableBundleOptions(folderName: "New")))
        XCTAssertEqual(try String(contentsOf: storage.fileURL, encoding: .utf8), "broken")
        XCTAssertTrue(bundle.recover())
        XCTAssertFalse(bundle.loadFailed)
        XCTAssertEqual(try String(contentsOf: storage.backupURL, encoding: .utf8), "broken")
        XCTAssertTrue(bundle.prepare(tracks: model.portableToolTracks))
    }
}
