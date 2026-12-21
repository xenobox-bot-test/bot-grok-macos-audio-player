import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelLibraryStoreTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("library-ui-\(UUID().uuidString)")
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

    func testImportedLibrarySurvivesRestartThroughFileStore() async throws {
        _ = try wav("one")
        _ = try wav("two")
        let storeURL = directory.appendingPathComponent("store/library.json")
        let first = PlayerViewModel(
            controller: PlaybackController(engine: StubAudioEngine()),
            libraryStore: FileLibraryStore(fileURL: storeURL)
        )
        await first.importFolder(directory)
        XCTAssertEqual(first.library.count, 2)

        let second = PlayerViewModel(
            controller: PlaybackController(engine: StubAudioEngine()),
            libraryStore: FileLibraryStore(fileURL: storeURL)
        )
        XCTAssertEqual(second.library.map(\.title), ["one", "two"])
        XCTAssertEqual(second.library.map(\.id), first.library.map(\.id))
    }

    func testExplicitLibraryWinsOverStoredLibrary() {
        let stored = AudioTrack(url: URL(fileURLWithPath: "/lib/stored.mp3"))
        let explicit = AudioTrack(url: URL(fileURLWithPath: "/lib/explicit.mp3"))
        let model = PlayerViewModel(
            library: [explicit],
            controller: PlaybackController(engine: StubAudioEngine()),
            libraryStore: InMemoryLibraryStore(tracks: [stored])
        )
        XCTAssertEqual(model.library, [explicit])
    }

    func testAddAndRemovePersistToStore() {
        let store = InMemoryLibraryStore()
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()), libraryStore: store)
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/a.mp3"))
        model.addToLibrary(track)
        XCTAssertEqual(store.loadLibrary(), [track])
        XCTAssertTrue(model.removeFromLibrary(trackID: track.id))
        XCTAssertTrue(store.loadLibrary().isEmpty)
        XCTAssertFalse(model.removeFromLibrary(trackID: track.id))
    }

    func testReloadLibraryFromStoreWithoutStoreReturnsFalse() {
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()))
        XCTAssertFalse(model.reloadLibraryFromStore())
        XCTAssertNil(model.libraryStore)
    }

    func testReloadLibraryFromStorePicksUpExternalChanges() {
        let store = InMemoryLibraryStore()
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()), libraryStore: store)
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/external.mp3"))
        store.saveLibrary([track])
        XCTAssertTrue(model.library.isEmpty)
        XCTAssertTrue(model.reloadLibraryFromStore())
        XCTAssertEqual(model.library, [track])
    }

    func testCorruptStoreStartsWithEmptyLibrary() throws {
        let storeURL = directory.appendingPathComponent("library.json")
        try Data("garbage".utf8).write(to: storeURL)
        let store = FileLibraryStore(fileURL: storeURL)
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()), libraryStore: store)
        XCTAssertTrue(model.library.isEmpty)
    }

    func testRootViewRendersImportActionsAndSummaryBanner() async throws {
        _ = try wav("one")
        try Data("x".utf8).write(to: directory.appendingPathComponent("notes.txt"))
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()))
        var folderRequests = 0
        render(AudioPlayerRootView(model: model, onRequestImportFolder: { folderRequests += 1 }, onRequestImportFiles: {}))
        await model.importFolder(directory)
        let summary = try XCTUnwrap(model.importSummaryText)
        XCTAssertEqual(summary, "Imported 1, rejected 1")
        render(AudioPlayerRootView(model: model))
        render(ImportSummaryBanner(model: model, summary: summary))
        XCTAssertEqual(folderRequests, 0)
        model.clearImportSummary()
        render(AudioPlayerRootView(model: model))
    }
}
