import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class SourceFoldersSidebarTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("source-folders-sidebar-\(UUID().uuidString)")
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

    func testSourceFolderItemsReportPresenceForEachRememberedFolder() async throws {
        let music = try folder("music")
        _ = try wav("music/one.wav")
        let gone = try folder("gone")
        let model = makeModel()
        await model.importFolder(music)
        model.addLibrarySourceFolder(gone)
        try FileManager.default.removeItem(at: gone)
        let items = model.sourceFolderItems
        XCTAssertEqual(items.map(\.name), ["music", "gone"])
        XCTAssertEqual(items.map(\.isPresent), [true, false])
        XCTAssertEqual(items.map(\.statusText), ["Available", "Missing"])
        XCTAssertEqual(items.map(\.systemImage), ["folder", "folder.badge.questionmark"])
    }

    func testSourceFolderItemPathUsesStandardizedPath() throws {
        let music = try folder("music")
        let item = SourceFolderItem(url: music.appendingPathComponent("."), isPresent: true)
        XCTAssertEqual(item.path, music.standardizedFileURL.path)
        XCTAssertEqual(item.name, "music")
    }

    func testSourceFolderItemIdentifiersMatchSymlinkAndRealFolder() throws {
        let real = try folder("real")
        let link = directory.appendingPathComponent("linked")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        XCTAssertEqual(SourceFolderItem(url: real, isPresent: true).id, SourceFolderItem(url: link, isPresent: true).id)
    }

    func testFileAtSourceFolderPathCountsAsMissingFolder() throws {
        let file = directory.appendingPathComponent("notafolder")
        try Data("x".utf8).write(to: file)
        let model = makeModel()
        model.addLibrarySourceFolder(file)
        XCTAssertFalse(model.isSourceFolderPresent(file))
        XCTAssertEqual(model.missingSourceFolderCount, 1)
    }

    func testMissingSourceFolderCountAndSectionTitleReflectDeletedFolders() throws {
        let a = try folder("a")
        let b = try folder("b")
        let model = makeModel()
        XCTAssertEqual(model.sourceFoldersSectionTitle, "Source Folders")
        model.addLibrarySourceFolder(a)
        model.addLibrarySourceFolder(b)
        XCTAssertEqual(model.missingSourceFolderCount, 0)
        try FileManager.default.removeItem(at: a)
        try FileManager.default.removeItem(at: b)
        XCTAssertEqual(model.missingSourceFolderCount, 2)
        XCTAssertEqual(names(model.missingSourceFolders), ["a", "b"])
        XCTAssertEqual(model.sourceFoldersSectionTitle, "Source Folders (2 missing)")
    }

    func testRemoveMissingSourceFoldersPersistsRemainingFolders() throws {
        let kept = try folder("kept")
        let gone = try folder("gone")
        let model = makeModel(store: FileLibraryStore(fileURL: storeURL))
        model.addLibrarySourceFolder(kept)
        model.addLibrarySourceFolder(gone)
        try FileManager.default.removeItem(at: gone)
        let removed = model.removeMissingSourceFolders()
        XCTAssertEqual(names(removed), ["gone"])
        XCTAssertEqual(names(model.librarySourceFolders), ["kept"])
        XCTAssertEqual(names(FileLibraryStore(fileURL: storeURL).loadSourceFolders()), ["kept"])
        XCTAssertTrue(model.removeMissingSourceFolders().isEmpty)
        XCTAssertEqual(model.sourceFoldersSectionTitle, "Source Folders")
    }

    func testRemovingSourceFolderFromSidebarRowPersistsRemoval() throws {
        let a = try folder("a")
        let b = try folder("b")
        let model = makeModel(store: FileLibraryStore(fileURL: storeURL))
        model.addLibrarySourceFolder(a)
        model.addLibrarySourceFolder(b)
        let item = try XCTUnwrap(model.sourceFolderItems.first { $0.name == "a" })
        XCTAssertTrue(model.removeLibrarySourceFolder(item.url))
        XCTAssertEqual(names(model.librarySourceFolders), ["b"])
        XCTAssertEqual(names(FileLibraryStore(fileURL: storeURL).loadSourceFolders()), ["b"])
    }

    func testSidebarRendersWithoutSourceFolders() {
        render(LibrarySidebarView(model: makeModel()))
        render(SourceFoldersSidebarSection(model: makeModel()))
    }

    func testSidebarRendersSourceFoldersWithMissingFolderAndActions() async throws {
        _ = try wav("music/one.wav")
        let gone = try folder("gone")
        let model = makeModel()
        await model.importFolder(directory.appendingPathComponent("music"))
        model.addLibrarySourceFolder(gone)
        try FileManager.default.removeItem(at: gone)
        XCTAssertEqual(model.missingSourceFolderCount, 1)
        render(LibrarySidebarView(model: model, onRequestAddFolder: {}))
        render(SourceFoldersSidebarSection(model: model, onRequestAddFolder: {}))
        for item in model.sourceFolderItems {
            render(SourceFolderRowView(item: item, onRemove: {}), height: 60)
        }
    }

    func testRootViewRendersSidebarSourceFoldersAndPassesFolderRequest() async throws {
        _ = try wav("music/one.wav")
        let model = makeModel()
        await model.importFolder(directory.appendingPathComponent("music"))
        render(
            AudioPlayerRootView(model: model, onRequestImportFolder: {}, onRequestImportFiles: {}),
            width: 1100,
            height: 720
        )
        model.removeMissingSourceFolders()
        await model.refreshLibrary()
        render(AudioPlayerRootView(model: model), width: 1100, height: 720)
    }
}
