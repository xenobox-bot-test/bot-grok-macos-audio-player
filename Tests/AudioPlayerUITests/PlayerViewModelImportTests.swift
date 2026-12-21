import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelImportTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("import-ui-\(UUID().uuidString)")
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

    func testImportFolderAddsTracksToLibraryAndSummarizes() async throws {
        _ = try wav("one")
        _ = try wav("two")
        try Data("x".utf8).write(to: directory.appendingPathComponent("notes.txt"))
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()))
        XCTAssertNil(model.importSummaryText)
        let result = await model.importFolder(directory)
        XCTAssertEqual(result.tracks.count, 2)
        XCTAssertEqual(model.library.map(\.title), ["one", "two"])
        XCTAssertEqual(model.importSummaryText, "Imported 2, rejected 1")
        XCTAssertEqual(model.visibleTracks.count, 2)
    }

    func testReimportingSameFolderCountsDuplicates() async throws {
        _ = try wav("one")
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()))
        await model.importFolder(directory)
        await model.importFolder(directory)
        XCTAssertEqual(model.library.count, 1)
        XCTAssertEqual(model.importSummaryText, "Imported 0, duplicates skipped 1")
    }

    func testEnqueueImportedTracksAddsThemToQueueOnce() async throws {
        _ = try wav("one")
        _ = try wav("two")
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()))
        XCTAssertEqual(model.enqueueImportedTracks(), 0)
        await model.importFolder(directory)
        XCTAssertEqual(model.enqueueImportedTracks(), 2)
        XCTAssertEqual(model.enqueueImportedTracks(), 0)
        XCTAssertEqual(model.queue.count, 2)
    }

    func testClearImportSummary() async throws {
        _ = try wav("one")
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()))
        await model.importFolder(directory)
        model.clearImportSummary()
        XCTAssertNil(model.lastImportResult)
        XCTAssertNil(model.importSummaryText)
    }

    func testImportedLibraryRendersInRootView() async throws {
        _ = try wav("one")
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()))
        await model.importFolder(directory)
        let host = NSHostingView(rootView: AudioPlayerRootView(model: model))
        host.frame = NSRect(x: 0, y: 0, width: 1100, height: 720)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, 1100)
    }

    func testImportedTrackCanStartPlaybackThroughViewModel() async throws {
        let url = try wav("playme")
        let model = PlayerViewModel(controller: PlaybackController(engine: AVFoundationAudioEngine()))
        await model.importAudio(from: [url])
        let track = try XCTUnwrap(model.library.first)
        model.playFromLibrary(trackID: track.id)
        XCTAssertEqual(model.currentTrack?.id, track.id)
        XCTAssertEqual(model.duration, 1, accuracy: 0.05)
    }
}
