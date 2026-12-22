import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelLibraryRecoveryWarningEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("library-recovery-ui-edge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private var storeURL: URL {
        directory.appendingPathComponent("store/library.json")
    }

    private func render<V: View>(_ view: V, width: CGFloat = 1100, height: CGFloat = 720) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, width)
    }

    private func writeStore(_ data: Data) throws {
        try FileManager.default.createDirectory(at: storeURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: storeURL)
    }

    func testZeroByteStoreShowsRecoveryWarning() throws {
        try writeStore(Data())
        let model = PlayerViewModel(
            controller: PlaybackController(engine: StubAudioEngine()),
            libraryStore: FileLibraryStore(fileURL: storeURL)
        )
        XCTAssertEqual(model.libraryRecoveryWarningText, "Library file was damaged and backed up as library.json.corrupt")
        render(AudioPlayerRootView(model: model))
    }

    func testReloadedModelAfterRecoverySaveShowsNoWarning() throws {
        try writeStore(Data("{broken".utf8))
        let first = PlayerViewModel(
            controller: PlaybackController(engine: StubAudioEngine()),
            libraryStore: FileLibraryStore(fileURL: storeURL)
        )
        XCTAssertNotNil(first.libraryRecoveryWarningText)
        let track = AudioTrack(url: directory.appendingPathComponent("one.wav"), title: "one")
        first.addToLibrary(track)
        let restarted = PlayerViewModel(
            controller: PlaybackController(engine: StubAudioEngine()),
            libraryStore: FileLibraryStore(fileURL: storeURL)
        )
        XCTAssertEqual(restarted.library, [track])
        XCTAssertNil(restarted.libraryRecoveryWarningText)
        XCTAssertTrue(FileManager.default.fileExists(atPath: CorruptStoreBackup.backupURL(for: storeURL).path))
    }

    func testDismissedWarningStaysDismissedWhileModelLives() throws {
        try writeStore(Data("{broken".utf8))
        let model = PlayerViewModel(
            controller: PlaybackController(engine: StubAudioEngine()),
            libraryStore: FileLibraryStore(fileURL: storeURL)
        )
        model.dismissLibraryRecoveryWarning()
        model.dismissLibraryRecoveryWarning()
        XCTAssertTrue(model.isLibraryRecoveryWarningDismissed)
        XCTAssertNotNil(model.libraryRecoveryWarningText)
        render(AudioPlayerRootView(model: model))
    }

    func testNewModelFromStillCorruptedStoreShowsWarningAgainAfterDismiss() throws {
        try writeStore(Data("{broken".utf8))
        let first = PlayerViewModel(
            controller: PlaybackController(engine: StubAudioEngine()),
            libraryStore: FileLibraryStore(fileURL: storeURL)
        )
        first.dismissLibraryRecoveryWarning()
        let second = PlayerViewModel(
            controller: PlaybackController(engine: StubAudioEngine()),
            libraryStore: FileLibraryStore(fileURL: storeURL)
        )
        XCTAssertFalse(second.isLibraryRecoveryWarningDismissed)
        XCTAssertNotNil(second.libraryRecoveryWarningText)
    }

    func testInMemoryStoreModelNeverShowsRecoveryWarning() {
        let model = PlayerViewModel(
            controller: PlaybackController(engine: StubAudioEngine()),
            libraryStore: InMemoryLibraryStore()
        )
        XCTAssertNil(model.libraryRecoveryWarningText)
        render(AudioPlayerRootView(model: model))
    }

    func testRecoveryBannerRendersAtNarrowAndWideWidths() throws {
        try writeStore(Data("{broken".utf8))
        let model = PlayerViewModel(
            controller: PlaybackController(engine: StubAudioEngine()),
            libraryStore: FileLibraryStore(fileURL: storeURL)
        )
        let warning = try XCTUnwrap(model.libraryRecoveryWarningText)
        render(LibraryRecoveryWarningBanner(model: model, warning: warning), width: 240, height: 80)
        render(LibraryRecoveryWarningBanner(model: model, warning: warning), width: 1400, height: 80)
        render(AudioPlayerRootView(model: model, onRequestImportFolder: {}, onRequestImportFiles: {}), width: 480, height: 400)
    }

    func testRecoveryBannerCoexistsWithImportSummary() async throws {
        try writeStore(Data("{broken".utf8))
        let model = PlayerViewModel(
            controller: PlaybackController(engine: StubAudioEngine()),
            libraryStore: FileLibraryStore(fileURL: storeURL)
        )
        let music = directory.appendingPathComponent("music")
        try FileManager.default.createDirectory(at: music, withIntermediateDirectories: true)
        try SilentWAV.data(duration: 1).write(to: music.appendingPathComponent("one.wav"))
        await model.importFolder(music)
        XCTAssertNotNil(model.importSummaryText)
        XCTAssertNotNil(model.libraryRecoveryWarningText)
        render(AudioPlayerRootView(model: model))
    }
}
