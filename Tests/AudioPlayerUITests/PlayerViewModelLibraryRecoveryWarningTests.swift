import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelLibraryRecoveryWarningTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("library-recovery-ui-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private var storeURL: URL {
        directory.appendingPathComponent("store/library.json")
    }

    private func render<V: View>(_ view: V) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 1100, height: 720)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, 1100)
    }

    private func corruptedStore() throws -> FileLibraryStore {
        try FileManager.default.createDirectory(at: storeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{broken".utf8).write(to: storeURL)
        return FileLibraryStore(fileURL: storeURL)
    }

    func testModelStartedFromCorruptedStoreExposesRecoveryWarning() throws {
        let model = PlayerViewModel(
            controller: PlaybackController(engine: StubAudioEngine()),
            libraryStore: try corruptedStore()
        )
        XCTAssertTrue(model.library.isEmpty)
        XCTAssertEqual(model.libraryCorruptionBackupURL?.lastPathComponent, "library.json.corrupt")
        XCTAssertEqual(
            model.libraryRecoveryWarningText,
            "Library file was damaged and backed up as library.json.corrupt"
        )
        XCTAssertFalse(model.isLibraryRecoveryWarningDismissed)
    }

    func testHealthyStoreHasNoRecoveryWarning() throws {
        let store = FileLibraryStore(fileURL: storeURL)
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()), libraryStore: store)
        XCTAssertNil(model.libraryRecoveryWarningText)
        XCTAssertNil(model.libraryCorruptionBackupURL)
    }

    func testModelWithoutStoreHasNoRecoveryWarning() {
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()))
        XCTAssertNil(model.libraryRecoveryWarningText)
    }

    func testDismissingRecoveryWarningKeepsBackupReference() throws {
        let model = PlayerViewModel(
            controller: PlaybackController(engine: StubAudioEngine()),
            libraryStore: try corruptedStore()
        )
        model.dismissLibraryRecoveryWarning()
        XCTAssertTrue(model.isLibraryRecoveryWarningDismissed)
        XCTAssertNotNil(model.libraryCorruptionBackupURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: CorruptStoreBackup.backupURL(for: storeURL).path))
    }

    func testRootViewRendersRecoveryWarningAndDismissedState() throws {
        let model = PlayerViewModel(
            controller: PlaybackController(engine: StubAudioEngine()),
            libraryStore: try corruptedStore()
        )
        render(AudioPlayerRootView(model: model))
        let warning = try XCTUnwrap(model.libraryRecoveryWarningText)
        render(LibraryRecoveryWarningBanner(model: model, warning: warning))
        model.dismissLibraryRecoveryWarning()
        render(AudioPlayerRootView(model: model))
    }

    func testImportAfterCorruptionKeepsBackupAndPersistsNewTracks() async throws {
        let model = PlayerViewModel(
            controller: PlaybackController(engine: StubAudioEngine()),
            libraryStore: try corruptedStore()
        )
        let url = directory.appendingPathComponent("music/one.wav")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try SilentWAV.data(duration: 1).write(to: url)
        await model.importFolder(directory.appendingPathComponent("music"))
        XCTAssertEqual(model.library.map(\.title), ["one"])
        XCTAssertEqual(FileLibraryStore(fileURL: storeURL).loadLibrary().map(\.title), ["one"])
        XCTAssertEqual(try Data(contentsOf: CorruptStoreBackup.backupURL(for: storeURL)), Data("{broken".utf8))
    }
}
