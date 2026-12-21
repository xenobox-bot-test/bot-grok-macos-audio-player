import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelLibraryRefreshTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("library-refresh-ui-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func wav(_ name: String) throws -> URL {
        let url = directory.appendingPathComponent(name).appendingPathExtension("wav")
        try SilentWAV.data(duration: 1).write(to: url)
        return url
    }

    private func render<V: View>(_ view: V) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 1100, height: 720)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, 1100)
    }

    func testPruneMissingTracksPersistsRemainingLibrary() async throws {
        let keptURL = try wav("kept")
        let goneURL = try wav("gone")
        let storeURL = directory.appendingPathComponent("store/library.json")
        let model = PlayerViewModel(
            controller: PlaybackController(engine: StubAudioEngine()),
            libraryStore: FileLibraryStore(fileURL: storeURL)
        )
        await model.importFolder(directory)
        XCTAssertEqual(model.library.count, 2)
        try FileManager.default.removeItem(at: goneURL)
        XCTAssertEqual(model.missingLibraryTrackCount, 1)
        let removed = model.pruneMissingLibraryTracks()
        XCTAssertEqual(removed.map { $0.url.resolvingSymlinksInPath().lastPathComponent }, [goneURL.lastPathComponent])
        XCTAssertEqual(model.library.map { $0.url.resolvingSymlinksInPath().lastPathComponent }, [keptURL.lastPathComponent])
        XCTAssertEqual(FileLibraryStore(fileURL: storeURL).loadLibrary().map { $0.url.resolvingSymlinksInPath().lastPathComponent }, [keptURL.lastPathComponent])
        XCTAssertTrue(model.pruneMissingLibraryTracks().isEmpty)
    }

    func testRefreshLibraryRescansImportedFolderAndPersists() async throws {
        _ = try wav("one")
        let storeURL = directory.appendingPathComponent("store/library.json")
        let model = PlayerViewModel(
            controller: PlaybackController(engine: StubAudioEngine()),
            libraryStore: FileLibraryStore(fileURL: storeURL)
        )
        await model.importFolder(directory)
        XCTAssertEqual(model.librarySourceFolders.count, 1)
        _ = try wav("two")
        let result = await model.refreshLibrary()
        XCTAssertEqual(result.added.map(\.title), ["two"])
        XCTAssertEqual(Set(model.library.map(\.title)), ["one", "two"])
        XCTAssertEqual(model.refreshSummaryText, "Removed 0, added 1")
        XCTAssertEqual(Set(FileLibraryStore(fileURL: storeURL).loadLibrary().map(\.title)), ["one", "two"])
    }

    func testRefreshLibraryRemovesDeletedTrackFromStore() async throws {
        let one = try wav("one")
        _ = try wav("two")
        let storeURL = directory.appendingPathComponent("store/library.json")
        let model = PlayerViewModel(
            controller: PlaybackController(engine: StubAudioEngine()),
            libraryStore: FileLibraryStore(fileURL: storeURL)
        )
        await model.importFolder(directory)
        try FileManager.default.removeItem(at: one)
        let result = await model.refreshLibrary()
        XCTAssertEqual(result.removed.map(\.title), ["one"])
        XCTAssertEqual(model.library.map(\.title), ["two"])
        XCTAssertEqual(FileLibraryStore(fileURL: storeURL).loadLibrary().map(\.title), ["two"])
    }

    func testRepeatedFolderImportDoesNotDuplicateSourceFolder() async throws {
        _ = try wav("one")
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()))
        await model.importFolder(directory)
        await model.importFolder(directory)
        XCTAssertEqual(model.librarySourceFolders.count, 1)
    }

    func testFolderAndFilePanelsAreConfiguredForImport() {
        let folder = AudioImportPanel.configureFolderPanel()
        XCTAssertFalse(folder.canChooseFiles)
        XCTAssertTrue(folder.canChooseDirectories)
        XCTAssertTrue(folder.allowsMultipleSelection)

        let files = AudioImportPanel.configureFilePanel()
        XCTAssertTrue(files.canChooseFiles)
        XCTAssertFalse(files.canChooseDirectories)
        XCTAssertTrue(files.allowsMultipleSelection)
        XCTAssertFalse(files.allowedContentTypes.isEmpty)
    }

    func testRootViewRendersRefreshAndMissingActions() async throws {
        _ = try wav("one")
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()))
        render(AudioPlayerRootView(model: model, onRequestImportFolder: {}, onRequestImportFiles: {}))
        await model.importFolder(directory)
        try FileManager.default.removeItem(at: directory.appendingPathComponent("one.wav"))
        XCTAssertEqual(model.missingLibraryTrackCount, 1)
        render(AudioPlayerRootView(model: model))
        await model.refreshLibrary()
        render(AudioPlayerRootView(model: model))
    }
}
