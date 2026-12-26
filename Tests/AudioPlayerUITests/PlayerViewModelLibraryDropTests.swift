import AppKit
import SwiftUI
import UniformTypeIdentifiers
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelLibraryDropTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("drop-ui-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func wav(_ name: String, in folder: URL? = nil) throws -> URL {
        let url = (folder ?? directory).appendingPathComponent(name).appendingPathExtension("wav")
        try SilentWAV.data(duration: 1).write(to: url)
        return url
    }

    private func makeModel() -> PlayerViewModel {
        PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()))
    }

    func testDroppingAudioFilesAddsThemAndShowsDropSummary() async throws {
        let one = try wav("one")
        let two = try wav("two")
        let model = makeModel()
        let summary = await model.importDroppedItems([one, two])
        XCTAssertEqual(summary.importedCount, 2)
        XCTAssertEqual(model.library.map(\.title), ["one", "two"])
        XCTAssertEqual(model.libraryDropSummaryText, "Imported 2 from the drop")
        XCTAssertNil(model.importSummaryText)
    }

    func testDroppingFolderImportsNestedAudioAndRejectsOtherFiles() async throws {
        let folder = directory.appendingPathComponent("Show", isDirectory: true)
        let nested = folder.appendingPathComponent("Season", isDirectory: true)
        try FileManager.default.createDirectory(at: nested, withIntermediateDirectories: true)
        _ = try wav("episode-1", in: folder)
        _ = try wav("episode-2", in: nested)
        try Data("cover".utf8).write(to: folder.appendingPathComponent("cover.jpg"))
        let model = makeModel()
        await model.importDroppedItems([folder])
        XCTAssertEqual(model.library.count, 2)
        XCTAssertEqual(model.libraryDropSummaryText, "Imported 2 from the drop, rejected 1")
    }

    func testDroppingUnsupportedAndMissingItemsReportsThemAsRejected() async throws {
        let notes = directory.appendingPathComponent("notes.txt")
        try Data("n".utf8).write(to: notes)
        let missing = directory.appendingPathComponent("gone.mp3")
        let model = makeModel()
        let summary = await model.importDroppedItems([notes, missing])
        XCTAssertEqual(summary.rejectedCount, 2)
        XCTAssertTrue(model.library.isEmpty)
        XCTAssertEqual(model.libraryDropSummaryText, "Imported 0 from the drop, rejected 2")
        XCTAssertFalse(model.canEnqueueLibraryDropImportedTracks)
    }

    func testDroppingAlreadyImportedFileCountsItAsDuplicate() async throws {
        let one = try wav("one")
        let model = makeModel()
        await model.importDroppedItems([one])
        await model.importDroppedItems([one, one])
        XCTAssertEqual(model.library.count, 1)
        XCTAssertEqual(model.libraryDropSummaryText, "Imported 0 from the drop, duplicates skipped 2")
    }

    func testDroppingPlaylistImportsItsFilesAndCreatesUserPlaylist() async throws {
        _ = try wav("first")
        _ = try wav("second")
        let playlist = directory.appendingPathComponent("Road Trip.m3u")
        try Data("#EXTM3U\nsecond.wav\nfirst.wav\n".utf8).write(to: playlist)
        let model = makeModel()
        let summary = await model.importDroppedItems([playlist])
        XCTAssertEqual(summary.importedCount, 2)
        XCTAssertEqual(summary.createdPlaylistCount, 1)
        XCTAssertEqual(model.library.count, 2)
        XCTAssertEqual(model.userPlaylists.count, 1)
        let ids = model.userPlaylists[0].trackIDs
        let titles = ids.compactMap { id in model.library.first { $0.id == id }?.title }
        XCTAssertEqual(titles, ["second", "first"])
        XCTAssertEqual(model.libraryDropSummaryText, "Imported 2 from the drop, 1 playlist added")
    }

    func testDroppingPlaylistWhoseFilesAreMissingReportsPlaylistNotAdded() async throws {
        let playlist = directory.appendingPathComponent("empty-refs.m3u")
        try Data("#EXTM3U\nmissing.wav\n".utf8).write(to: playlist)
        let model = makeModel()
        let summary = await model.importDroppedItems([playlist])
        XCTAssertEqual(summary.failedPlaylistCount, 1)
        XCTAssertTrue(model.userPlaylists.isEmpty)
        XCTAssertEqual(model.libraryDropSummaryText, "Imported 0 from the drop, rejected 1, 1 playlist not added")
    }

    func testEmptyDropShowsNothingWasDropped() async {
        let model = makeModel()
        await model.importDroppedItems([])
        XCTAssertEqual(model.libraryDropSummaryText, "Nothing was dropped")
    }

    func testDropTargetHighlightFollowsTargetedStateAndClearsAfterDrop() async throws {
        let one = try wav("one")
        let model = makeModel()
        XCTAssertFalse(model.isLibraryDropTargeted)
        model.setLibraryDropTargeted(true)
        XCTAssertTrue(model.isLibraryDropTargeted)
        await model.importDroppedItems([one])
        XCTAssertFalse(model.isLibraryDropTargeted)
    }

    func testAddToQueueFromDropSummaryEnqueuesImportedTracksOnce() async throws {
        let one = try wav("one")
        let two = try wav("two")
        let model = makeModel()
        XCTAssertEqual(model.enqueueLibraryDropImportedTracks(), 0)
        await model.importDroppedItems([one, two])
        XCTAssertTrue(model.canEnqueueLibraryDropImportedTracks)
        XCTAssertEqual(model.enqueueLibraryDropImportedTracks(), 2)
        XCTAssertEqual(model.enqueueLibraryDropImportedTracks(), 0)
        XCTAssertEqual(model.queue.count, 2)
    }

    func testClearingDropSummaryRemovesBannerAndQueueAction() async throws {
        let one = try wav("one")
        let model = makeModel()
        await model.importDroppedItems([one])
        model.clearLibraryDropSummary()
        XCTAssertNil(model.libraryDropSummaryText)
        XCTAssertFalse(model.canEnqueueLibraryDropImportedTracks)
    }

    func testRootViewRendersDropHighlightAndDropSummary() async throws {
        let one = try wav("one")
        let model = makeModel()
        model.setLibraryDropTargeted(true)
        await model.importDroppedItems([one])
        model.setLibraryDropTargeted(true)
        let host = NSHostingView(rootView: AudioPlayerRootView(model: model))
        host.frame = NSRect(x: 0, y: 0, width: 1100, height: 720)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(model.libraryDropSummaryText, "Imported 1 from the drop")
        XCTAssertTrue(model.isLibraryDropTargeted)
        let banner = NSHostingView(rootView: LibraryDropSummaryBanner(model: model, summary: "Imported 1 from the drop"))
        banner.frame = NSRect(x: 0, y: 0, width: 800, height: 40)
        banner.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(banner.fittingSize.height, 0)
    }

    func testDropReaderDecodesFileURLDataAndStrings() throws {
        let url = try wav("decode")
        let data = url.absoluteString.data(using: .utf8)!
        XCTAssertEqual(LibraryDropReader.decode(data as NSData)?.standardizedFileURL, url.standardizedFileURL)
        XCTAssertEqual(LibraryDropReader.decode(url as NSURL)?.standardizedFileURL, url.standardizedFileURL)
        XCTAssertEqual(LibraryDropReader.decode(url.absoluteString as NSString)?.standardizedFileURL, url.standardizedFileURL)
        XCTAssertNil(LibraryDropReader.decode(nil))
    }

    func testDropReaderLoadsFileURLFromItemProvider() async throws {
        let url = try wav("provider")
        let provider = NSItemProvider(object: url as NSURL)
        let loaded = await LibraryDropReader.fileURLs(from: [provider, NSItemProvider()])
        XCTAssertEqual(loaded.map(\.standardizedFileURL), [url.standardizedFileURL])
    }
}
