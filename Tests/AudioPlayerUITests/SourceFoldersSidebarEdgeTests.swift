import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class SourceFoldersSidebarEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("source-folders-sidebar-edge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private var storeURL: URL {
        directory.appendingPathComponent("store/library.json")
    }

    private func folder(_ name: String) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func wav(_ relative: String) throws -> URL {
        let url = directory.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try SilentWAV.data(duration: 1).write(to: url)
        return url
    }

    private func names(_ folders: [URL]) -> [String] {
        folders.map { $0.resolvingSymlinksInPath().lastPathComponent }.sorted()
    }

    private func render<V: View>(_ view: V, width: CGFloat = 260, height: CGFloat = 640) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, width)
    }

    private func makeModel(store: (any LibraryStore)? = nil) -> PlayerViewModel {
        PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()), libraryStore: store)
    }

    func testSymlinkToExistingFolderIsPresentSourceFolder() throws {
        let real = try folder("real")
        let link = directory.appendingPathComponent("linked")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        let model = makeModel()
        model.addLibrarySourceFolder(link)
        XCTAssertTrue(model.isSourceFolderPresent(link))
        XCTAssertEqual(model.sourceFolderItems.map(\.isPresent), [true])
        XCTAssertEqual(model.missingSourceFolderCount, 0)
    }

    func testDanglingSymlinkSourceFolderIsMissing() throws {
        let link = directory.appendingPathComponent("dangling")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: directory.appendingPathComponent("nowhere"))
        let model = makeModel()
        model.addLibrarySourceFolder(link)
        XCTAssertFalse(model.isSourceFolderPresent(link))
        XCTAssertEqual(model.sourceFolderItems.map(\.statusText), ["Missing"])
    }

    func testSymlinkToRegularFileIsMissingSourceFolder() throws {
        let file = directory.appendingPathComponent("plain.txt")
        try Data("x".utf8).write(to: file)
        let link = directory.appendingPathComponent("filelink")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: file)
        let model = makeModel()
        model.addLibrarySourceFolder(link)
        XCTAssertFalse(model.isSourceFolderPresent(link))
        XCTAssertEqual(model.missingSourceFolderCount, 1)
    }

    func testSectionTitleWhenEverySourceFolderIsMissing() throws {
        let a = try folder("a")
        let model = makeModel()
        model.addLibrarySourceFolder(a)
        try FileManager.default.removeItem(at: a)
        XCTAssertEqual(model.librarySourceFolders.count, 1)
        XCTAssertEqual(model.missingSourceFolderCount, 1)
        XCTAssertEqual(model.sourceFoldersSectionTitle, "Source Folders (1 missing)")
    }

    func testSectionTitleWhenOnlySomeSourceFoldersAreMissing() throws {
        let a = try folder("a")
        let b = try folder("b")
        _ = try folder("c")
        let model = makeModel()
        for name in ["a", "b", "c"] {
            model.addLibrarySourceFolder(directory.appendingPathComponent(name))
        }
        try FileManager.default.removeItem(at: b)
        XCTAssertEqual(model.sourceFolderItems.map(\.isPresent), [true, false, true])
        XCTAssertEqual(model.missingSourceFolderCount, 1)
        XCTAssertEqual(model.sourceFoldersSectionTitle, "Source Folders (1 missing)")
        XCTAssertTrue(FileManager.default.fileExists(atPath: a.path))
    }

    func testRemovingAllMissingSourceFoldersLeavesEmptySection() throws {
        let a = try folder("a")
        let b = try folder("b")
        let model = makeModel(store: FileLibraryStore(fileURL: storeURL))
        model.addLibrarySourceFolder(a)
        model.addLibrarySourceFolder(b)
        try FileManager.default.removeItem(at: a)
        try FileManager.default.removeItem(at: b)
        XCTAssertEqual(model.removeMissingSourceFolders().count, 2)
        XCTAssertTrue(model.sourceFolderItems.isEmpty)
        XCTAssertEqual(model.sourceFoldersSectionTitle, "Source Folders")
        XCTAssertTrue(FileLibraryStore(fileURL: storeURL).loadSourceFolders().isEmpty)
    }

    func testRemovingMissingSourceFoldersKeepsLibraryTracks() async throws {
        _ = try wav("music/one.wav")
        let model = makeModel(store: FileLibraryStore(fileURL: storeURL))
        await model.importFolder(directory.appendingPathComponent("music"))
        try FileManager.default.removeItem(at: directory.appendingPathComponent("music"))
        XCTAssertEqual(model.removeMissingSourceFolders().count, 1)
        XCTAssertTrue(model.librarySourceFolders.isEmpty)
        XCTAssertEqual(model.library.map(\.title), ["one"])
        XCTAssertEqual(model.missingLibraryTrackCount, 1)
        XCTAssertEqual(FileLibraryStore(fileURL: storeURL).loadLibrary().map(\.title), ["one"])
    }

    func testRestartedModelShowsRestoredMissingSourceFolders() async throws {
        _ = try wav("music/one.wav")
        let first = makeModel(store: FileLibraryStore(fileURL: storeURL))
        await first.importFolder(directory.appendingPathComponent("music"))
        try FileManager.default.removeItem(at: directory.appendingPathComponent("music"))
        let restarted = makeModel(store: FileLibraryStore(fileURL: storeURL))
        XCTAssertEqual(restarted.sourceFolderItems.map(\.name), ["music"])
        XCTAssertEqual(restarted.sourceFolderItems.map(\.isPresent), [false])
        XCTAssertEqual(restarted.sourceFoldersSectionTitle, "Source Folders (1 missing)")
        render(LibrarySidebarView(model: restarted))
    }

    func testSourceFolderRecreatedOnDiskBecomesPresentAgain() throws {
        let a = try folder("a")
        let model = makeModel()
        model.addLibrarySourceFolder(a)
        try FileManager.default.removeItem(at: a)
        XCTAssertEqual(model.missingSourceFolderCount, 1)
        _ = try folder("a")
        XCTAssertEqual(model.missingSourceFolderCount, 0)
        XCTAssertEqual(model.sourceFolderItems.map(\.statusText), ["Available"])
    }

    func testRootLevelSourceFolderNameFallsBackToPath() {
        let root = SourceFolderItem(url: URL(fileURLWithPath: "/"), isPresent: true)
        XCTAssertEqual(root.name, "/")
        XCTAssertEqual(root.path, "/")
    }

    func testUnicodeSourceFolderNameIsShown() throws {
        let korean = try folder("밤 산책")
        let model = makeModel()
        model.addLibrarySourceFolder(korean)
        XCTAssertEqual(model.sourceFolderItems.map(\.name), ["밤 산책"])
        render(SourceFoldersSidebarSection(model: model))
    }

    func testSidebarRendersWhenAllSourceFoldersAreMissing() throws {
        let a = try folder("a")
        let b = try folder("b")
        let model = makeModel()
        model.addLibrarySourceFolder(a)
        model.addLibrarySourceFolder(b)
        try FileManager.default.removeItem(at: a)
        try FileManager.default.removeItem(at: b)
        render(LibrarySidebarView(model: model, onRequestAddFolder: {}))
        model.removeMissingSourceFolders()
        render(LibrarySidebarView(model: model))
        render(SourceFoldersSidebarSection(model: model), width: 120, height: 200)
    }

    func testSourceFolderRowRemoveActionRemovesFolder() throws {
        let a = try folder("a")
        let model = makeModel()
        model.addLibrarySourceFolder(a)
        let item = try XCTUnwrap(model.sourceFolderItems.first)
        let row = SourceFolderRowView(item: item) {
            model.removeLibrarySourceFolder(item.url)
        }
        render(row, height: 60)
        model.removeLibrarySourceFolder(item.url)
        XCTAssertTrue(model.sourceFolderItems.isEmpty)
    }

    func testSourceFolderItemsKeepImportOrder() throws {
        let model = makeModel()
        for name in ["zeta", "alpha", "mid"] {
            _ = try folder(name)
            model.addLibrarySourceFolder(directory.appendingPathComponent(name))
        }
        XCTAssertEqual(model.sourceFolderItems.map(\.name), ["zeta", "alpha", "mid"])
    }
}
