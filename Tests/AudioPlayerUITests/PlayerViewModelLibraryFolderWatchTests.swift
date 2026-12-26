import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelLibraryFolderWatchTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("folder-watch-vm-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func folder(_ name: String) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @discardableResult
    private func wav(_ relative: String, duration: TimeInterval = 1) throws -> URL {
        let url = directory.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try SilentWAV.data(duration: duration).write(to: url)
        return url
    }

    private func makeModel(
        store: InMemoryLibraryFolderWatchPreferencesStore? = InMemoryLibraryFolderWatchPreferencesStore(),
        libraryStore: (any LibraryStore)? = nil
    ) -> PlayerViewModel {
        PlayerViewModel(
            controller: PlaybackController(engine: StubAudioEngine()),
            libraryStore: libraryStore,
            sourceFolderWatchPreferencesStore: store
        )
    }

    private func titles(_ model: PlayerViewModel) -> [String] {
        model.library.map { $0.url.lastPathComponent }.sorted()
    }

    func testNewFileInSourceFolderIsAddedAfterTwoStableChecks() async throws {
        let music = try folder("music")
        try wav("music/one.wav")
        let model = makeModel()
        await model.importFolder(music)
        await model.checkSourceFoldersForChanges()
        try wav("music/sub/two.wav")
        let waiting = await model.checkSourceFoldersForChanges()
        XCTAssertEqual(waiting, .waitingForFilesToSettle)
        XCTAssertEqual(titles(model), ["one.wav"])
        XCTAssertEqual(model.sourceFolderWatchStatusText, "Waiting for new files to finish copying")
        let settled = await model.checkSourceFoldersForChanges()
        guard case .settledChange(let paths) = settled else { return XCTFail("expected settled change") }
        XCTAssertEqual(paths.map { URL(fileURLWithPath: $0).lastPathComponent }, ["two.wav"])
        XCTAssertEqual(titles(model), ["one.wav", "two.wav"])
        XCTAssertEqual(model.lastSourceFolderWatchAddedTracks.map { $0.url.lastPathComponent }, ["two.wav"])
        XCTAssertEqual(model.sourceFolderWatchStatusText, "Added 1 new file")
    }

    func testFileThatKeepsGrowingIsNotImportedUntilItsSizeSettles() async throws {
        let music = try folder("music")
        try wav("music/one.wav")
        let model = makeModel()
        await model.importFolder(music)
        await model.checkSourceFoldersForChanges()
        let growing = music.appendingPathComponent("growing.wav")
        try Data().write(to: growing)
        await model.checkSourceFoldersForChanges()
        try SilentWAV.data(duration: 1).write(to: growing)
        let stillWaiting = await model.checkSourceFoldersForChanges()
        XCTAssertEqual(stillWaiting, .waitingForFilesToSettle)
        XCTAssertEqual(titles(model), ["one.wav"])
        await model.checkSourceFoldersForChanges()
        XCTAssertEqual(titles(model), ["growing.wav", "one.wav"])
    }

    func testTrackRemovedFromLibraryIsNotAddedBackWhenAnotherFileArrives() async throws {
        let music = try folder("music")
        try wav("music/one.wav")
        try wav("music/two.wav")
        let model = makeModel()
        await model.importFolder(music)
        await model.checkSourceFoldersForChanges()
        let removed = try XCTUnwrap(model.library.first { $0.url.lastPathComponent == "one.wav" })
        XCTAssertTrue(model.removeFromLibrary(trackID: removed.id))
        try wav("music/three.wav")
        await model.checkSourceFoldersForChanges()
        await model.checkSourceFoldersForChanges()
        XCTAssertEqual(titles(model), ["three.wav", "two.wav"])
    }

    func testDeletedSourceFileDoesNotRemoveItsLibraryTrack() async throws {
        let music = try folder("music")
        try wav("music/one.wav")
        let two = try wav("music/two.wav")
        let model = makeModel()
        await model.importFolder(music)
        await model.checkSourceFoldersForChanges()
        try FileManager.default.removeItem(at: two)
        await model.checkSourceFoldersForChanges()
        await model.checkSourceFoldersForChanges()
        XCTAssertEqual(titles(model), ["one.wav", "two.wav"])
    }

    func testUnreadableNewFileIsCountedAsSkipped() async throws {
        let music = try folder("music")
        try wav("music/one.wav")
        let model = makeModel()
        await model.importFolder(music)
        await model.checkSourceFoldersForChanges()
        try Data("broken".utf8).write(to: music.appendingPathComponent("broken.wav"))
        await model.checkSourceFoldersForChanges()
        await model.checkSourceFoldersForChanges()
        XCTAssertEqual(titles(model), ["one.wav"])
        XCTAssertEqual(model.lastSourceFolderWatchRejectedCount, 1)
        XCTAssertEqual(model.sourceFolderWatchStatusText, "1 unreadable file skipped")
    }

    func testDisabledWatchIgnoresNewFilesUntilTurnedBackOn() async throws {
        let music = try folder("music")
        try wav("music/one.wav")
        let store = InMemoryLibraryFolderWatchPreferencesStore()
        let model = makeModel(store: store)
        await model.importFolder(music)
        await model.checkSourceFoldersForChanges()
        model.setSourceFolderWatchEnabled(false)
        XCTAssertFalse(store.loadLibraryFolderWatchPreferences().isEnabled)
        XCTAssertEqual(model.sourceFolderWatchStatusText, "Folder watching is off")
        try wav("music/two.wav")
        await model.checkSourceFoldersForChanges()
        await model.checkSourceFoldersForChanges()
        XCTAssertEqual(titles(model), ["one.wav"])
        model.setSourceFolderWatchEnabled(true)
        await model.checkSourceFoldersForChanges()
        await model.checkSourceFoldersForChanges()
        XCTAssertEqual(titles(model), ["one.wav", "two.wav"])
    }

    func testSavedDisabledPreferenceIsLoadedOnLaunch() {
        let store = InMemoryLibraryFolderWatchPreferencesStore(preferences: LibraryFolderWatchPreferences(isEnabled: false))
        let model = makeModel(store: store)
        XCTAssertFalse(model.isSourceFolderWatchEnabled)
        XCTAssertEqual(model.sourceFolderWatchSymbolName, "eye.slash")
    }

    func testFilesAddedWhileAppWasClosedAreImportedOnNextLaunch() async throws {
        let music = try folder("music")
        try wav("music/one.wav")
        let store = InMemoryLibraryFolderWatchPreferencesStore()
        let libraryStore = FileLibraryStore(fileURL: directory.appendingPathComponent("store/library.json"))
        let first = makeModel(store: store, libraryStore: libraryStore)
        await first.importFolder(music)
        await first.checkSourceFoldersForChanges()
        XCTAssertNotNil(store.loadLibraryFolderWatchPreferences().baseline)
        try wav("music/two.wav")
        let relaunched = makeModel(store: store, libraryStore: libraryStore)
        XCTAssertEqual(titles(relaunched), ["one.wav"])
        await relaunched.checkSourceFoldersForChanges()
        await relaunched.checkSourceFoldersForChanges()
        XCTAssertEqual(titles(relaunched), ["one.wav", "two.wav"])
    }

    func testManualRefreshMovesWatchBaselinePastFilesItImported() async throws {
        let music = try folder("music")
        try wav("music/one.wav")
        let store = InMemoryLibraryFolderWatchPreferencesStore()
        let model = makeModel(store: store)
        await model.importFolder(music)
        await model.checkSourceFoldersForChanges()
        try wav("music/two.wav")
        await model.refreshLibrary()
        XCTAssertEqual(titles(model), ["one.wav", "two.wav"])
        let baseline = try XCTUnwrap(store.loadLibraryFolderWatchPreferences().baseline)
        XCTAssertEqual(baseline.files.map { URL(fileURLWithPath: $0.path).lastPathComponent }.sorted(), ["one.wav", "two.wav"])
        let next = await model.checkSourceFoldersForChanges()
        XCTAssertEqual(next, .unchanged)
    }

    func testWatchDoesNothingWithoutSourceFolders() async throws {
        let model = makeModel()
        let observation = await model.checkSourceFoldersForChanges()
        XCTAssertEqual(observation, .unchanged)
        XCTAssertEqual(model.sourceFolderWatchStatusText, "Add a source folder to watch for new files")
    }

    func testSourceFoldersSectionWithWatchControlsRenders() async throws {
        let music = try folder("music")
        try wav("music/one.wav")
        let model = makeModel()
        await model.importFolder(music)
        let host = NSHostingView(rootView: List { SourceFoldersSidebarSection(model: model) })
        host.frame = NSRect(x: 0, y: 0, width: 280, height: 400)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, 280)
        XCTAssertEqual(model.sourceFolderWatchStatusText, "Watching source folders for new files")
    }

    func testTrackRemovedAfterImportingAnotherFolderIsNotAddedBackByWatch() async throws {
        let music = try folder("music")
        try wav("music/one.wav")
        let podcasts = try folder("podcasts")
        try wav("podcasts/episode.wav")
        let model = makeModel()
        await model.importFolder(music)
        await model.checkSourceFoldersForChanges()
        await model.importFolder(podcasts)
        XCTAssertEqual(titles(model), ["episode.wav", "one.wav"])
        let episode = try XCTUnwrap(model.library.first { $0.url.lastPathComponent == "episode.wav" })
        XCTAssertTrue(model.removeFromLibrary(trackID: episode.id))
        await model.checkSourceFoldersForChanges()
        await model.checkSourceFoldersForChanges()
        XCTAssertEqual(titles(model), ["one.wav"])
    }

    func testImportingAnotherFolderKeepsWatchBaselineOfEarlierFoldersInSavedPreferences() async throws {
        let music = try folder("music")
        try wav("music/one.wav")
        let podcasts = try folder("podcasts")
        try wav("podcasts/episode.wav")
        let store = InMemoryLibraryFolderWatchPreferencesStore()
        let model = makeModel(store: store)
        await model.importFolder(music)
        await model.checkSourceFoldersForChanges()
        await model.importFolder(podcasts)
        let baseline = try XCTUnwrap(store.loadLibraryFolderWatchPreferences().baseline)
        XCTAssertEqual(baseline.files.map { URL(fileURLWithPath: $0.path).lastPathComponent }.sorted(), ["episode.wav", "one.wav"])
        XCTAssertEqual(baseline.sourceFolderKeys.count, 2)
        let next = await model.checkSourceFoldersForChanges()
        XCTAssertEqual(next, .unchanged)
    }

    func testNewFileArrivingInImportedFolderAfterImportIsStillAddedByWatch() async throws {
        let music = try folder("music")
        try wav("music/one.wav")
        let podcasts = try folder("podcasts")
        try wav("podcasts/episode.wav")
        let model = makeModel()
        await model.importFolder(music)
        await model.checkSourceFoldersForChanges()
        await model.importFolder(podcasts)
        try wav("podcasts/later.wav")
        await model.checkSourceFoldersForChanges()
        await model.checkSourceFoldersForChanges()
        XCTAssertEqual(titles(model), ["episode.wav", "later.wav", "one.wav"])
    }

    func testImportingAnotherFolderDoesNotSwallowAPendingNewFileInAnEarlierFolder() async throws {
        let music = try folder("music")
        try wav("music/one.wav")
        let podcasts = try folder("podcasts")
        try wav("podcasts/episode.wav")
        let model = makeModel()
        await model.importFolder(music)
        await model.checkSourceFoldersForChanges()
        try wav("music/two.wav")
        let waiting = await model.checkSourceFoldersForChanges()
        XCTAssertEqual(waiting, .waitingForFilesToSettle)
        await model.importFolder(podcasts)
        await model.checkSourceFoldersForChanges()
        await model.checkSourceFoldersForChanges()
        XCTAssertEqual(titles(model), ["episode.wav", "one.wav", "two.wav"])
    }

    func testReimportingASourceFolderMovesWatchBaselinePastFilesItImported() async throws {
        let music = try folder("music")
        try wav("music/one.wav")
        let model = makeModel()
        await model.importFolder(music)
        await model.checkSourceFoldersForChanges()
        try wav("music/two.wav")
        await model.importFolder(music)
        XCTAssertEqual(titles(model), ["one.wav", "two.wav"])
        let two = try XCTUnwrap(model.library.first { $0.url.lastPathComponent == "two.wav" })
        XCTAssertTrue(model.removeFromLibrary(trackID: two.id))
        await model.checkSourceFoldersForChanges()
        await model.checkSourceFoldersForChanges()
        XCTAssertEqual(titles(model), ["one.wav"])
    }

}
