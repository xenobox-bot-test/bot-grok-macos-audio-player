import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelLibraryPersistenceEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("library-ui-edge-\(UUID().uuidString)")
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
        XCTAssertGreaterThan(host.fittingSize.height, 0)
    }

    func testRestartRestoresLibraryFromNestedFileStore() async throws {
        _ = try wav("one")
        _ = try wav("two")
        let storeURL = directory.appendingPathComponent("a/b/c/library.json")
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

    func testSecondImportOfSameFilesDoesNotDuplicateLibraryOrPersistedStore() async throws {
        _ = try wav("one")
        _ = try wav("two")
        let storeURL = directory.appendingPathComponent("dupes.json")
        let model = PlayerViewModel(
            controller: PlaybackController(engine: StubAudioEngine()),
            libraryStore: FileLibraryStore(fileURL: storeURL)
        )
        await model.importFolder(directory)
        XCTAssertEqual(model.library.count, 2)
        let firstIDs = model.library.map(\.id)

        await model.importFolder(directory)
        XCTAssertEqual(model.library.count, 2)
        XCTAssertEqual(model.library.map(\.id), firstIDs)
        let summary = try XCTUnwrap(model.importSummaryText)
        XCTAssertTrue(summary.contains("duplicates skipped") || summary.contains("Imported 0"))
        XCTAssertEqual(FileLibraryStore(fileURL: storeURL).loadLibrary().map(\.id), firstIDs)
    }

    func testRejectedImportLeavesPersistedLibraryUnchanged() async throws {
        try Data("x".utf8).write(to: directory.appendingPathComponent("notes.txt"))
        let storeURL = directory.appendingPathComponent("reject.json")
        let model = PlayerViewModel(
            controller: PlaybackController(engine: StubAudioEngine()),
            libraryStore: FileLibraryStore(fileURL: storeURL)
        )
        let before = model.library
        await model.importAudio(from: [directory.appendingPathComponent("notes.txt")])
        XCTAssertEqual(model.library, before)
        let summary = try XCTUnwrap(model.importSummaryText)
        XCTAssertTrue(summary.contains("rejected"))
        XCTAssertTrue(FileLibraryStore(fileURL: storeURL).loadLibrary().isEmpty)
    }

    func testImportSummaryClearsAfterDismissAndDoesNotPersistSummaryState() async throws {
        _ = try wav("one")
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()))
        XCTAssertNil(model.importSummaryText)
        await model.importFolder(directory)
        XCTAssertNotNil(model.importSummaryText)
        model.clearImportSummary()
        XCTAssertNil(model.importSummaryText)
        XCTAssertNil(model.lastImportResult)
    }

    func testEnqueueImportedTracksAddsOnlyNewQueueEntries() async throws {
        _ = try wav("one")
        _ = try wav("two")
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()))
        await model.importFolder(directory)
        let added = model.enqueueImportedTracks()
        XCTAssertEqual(added, 2)
        XCTAssertEqual(model.queue.count, 2)
        XCTAssertEqual(model.enqueueImportedTracks(), 0)
        XCTAssertEqual(model.queue.count, 2)
    }

    func testRootViewRendersWithAndWithoutImportCallbacks() {
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()))
        var folderRequests = 0
        var fileRequests = 0
        render(AudioPlayerRootView(
            model: model,
            onRequestImportFolder: { folderRequests += 1 },
            onRequestImportFiles: { fileRequests += 1 }
        ))
        render(AudioPlayerRootView(model: model))
        render(AudioPlayerRootView(model: model, onRequestImportFolder: nil, onRequestImportFiles: nil))
        XCTAssertEqual(folderRequests, 0)
        XCTAssertEqual(fileRequests, 0)
    }

    func testImportCallbacksCanBeInvokedIndependently() {
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()))
        var folderRequests = 0
        var fileRequests = 0
        let folder: () -> Void = { folderRequests += 1 }
        let files: () -> Void = { fileRequests += 1 }
        let view = AudioPlayerRootView(model: model, onRequestImportFolder: folder, onRequestImportFiles: files)
        render(view)
        folder()
        files()
        files()
        XCTAssertEqual(folderRequests, 1)
        XCTAssertEqual(fileRequests, 2)
    }

    func testSummaryBannerRendersAfterPartialAndRejectedImport() async throws {
        _ = try wav("one")
        try Data("x".utf8).write(to: directory.appendingPathComponent("notes.txt"))
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()))
        render(AudioPlayerRootView(model: model))
        await model.importAudio(from: [
            directory.appendingPathComponent("one.wav"),
            directory.appendingPathComponent("notes.txt")
        ])
        let summary = try XCTUnwrap(model.importSummaryText)
        XCTAssertTrue(summary.contains("rejected"))
        render(ImportSummaryBanner(model: model, summary: summary))
        render(AudioPlayerRootView(model: model, onRequestImportFolder: {}, onRequestImportFiles: {}))
        model.clearImportSummary()
        render(AudioPlayerRootView(model: model))
        XCTAssertNil(model.importSummaryText)
    }

    func testStoredLibraryDoesNotIncludeTransientImportSummaryAcrossRestart() async throws {
        _ = try wav("one")
        let storeURL = directory.appendingPathComponent("session.json")
        let first = PlayerViewModel(
            controller: PlaybackController(engine: StubAudioEngine()),
            libraryStore: FileLibraryStore(fileURL: storeURL)
        )
        await first.importFolder(directory)
        XCTAssertNotNil(first.importSummaryText)
        let second = PlayerViewModel(
            controller: PlaybackController(engine: StubAudioEngine()),
            libraryStore: FileLibraryStore(fileURL: storeURL)
        )
        XCTAssertEqual(second.library.map(\.title), ["one"])
        XCTAssertNil(second.importSummaryText)
    }
}
