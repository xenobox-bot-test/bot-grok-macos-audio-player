import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelPreferencesRecoveryEdgeTests: XCTestCase {
    private var directory: URL!
    private var tracks: [AudioTrack] = []

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("preferences-ui-edge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for name in ["one", "two"] {
            let url = directory.appendingPathComponent(name).appendingPathExtension("wav")
            try SilentWAV.data(duration: 60).write(to: url)
            tracks.append(AudioTrack(url: url, title: name, duration: 60))
        }
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private var preferencesURL: URL {
        directory.appendingPathComponent("preferences.json")
    }

    private var libraryURL: URL {
        directory.appendingPathComponent("library.json")
    }

    private var resumeURL: URL {
        directory.appendingPathComponent("resume.json")
    }

    private var backupURL: URL {
        CorruptStoreBackup.backupURL(for: preferencesURL)
    }

    private func render<V: View>(_ view: V, width: CGFloat = 1100, height: CGFloat = 720) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, width)
    }

    private func makeModel(
        preferencesStore: (any PlaybackPreferencesStore)?,
        libraryStore: (any LibraryStore)? = nil,
        resumeStore: (any ResumePositionStore)? = nil
    ) -> PlayerViewModel {
        PlayerViewModel(
            library: libraryStore == nil ? tracks : [],
            controller: PlaybackController(engine: StubAudioEngine(), resumeStore: resumeStore),
            libraryStore: libraryStore,
            preferencesStore: preferencesStore
        )
    }

    private func makeModelWithAllStoresCorrupted() throws -> PlayerViewModel {
        try Data("{broken preferences".utf8).write(to: preferencesURL)
        try Data("{broken library".utf8).write(to: libraryURL)
        try Data("{broken resume".utf8).write(to: resumeURL)
        return makeModel(
            preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL),
            libraryStore: FileLibraryStore(fileURL: libraryURL),
            resumeStore: FileResumePositionStore(fileURL: resumeURL)
        )
    }

    func testZeroBytePreferencesFileShowsRecoveryWarning() throws {
        try Data().write(to: preferencesURL)
        let model = makeModel(preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        XCTAssertEqual(
            model.preferencesRecoveryWarningText,
            "Playback preferences file was damaged and backed up as preferences.json.corrupt"
        )
        XCTAssertEqual(try Data(contentsOf: backupURL).count, 0)
        XCTAssertEqual(model.rate, .normal)
    }

    func testPreferencesWorkAfterRecoveryAndNewModelShowsNoWarning() throws {
        let corrupted = Data("{broken preferences".utf8)
        try corrupted.write(to: preferencesURL)
        let model = makeModel(preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        XCTAssertNotNil(model.preferencesRecoveryWarningText)
        model.setRate(1.5)
        model.setSilenceSkipping(enabled: true)
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
        model.togglePlayPause()

        let restarted = makeModel(preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        XCTAssertNil(restarted.preferencesRecoveryWarningText)
        XCTAssertEqual(restarted.rate.value, 1.5)
        XCTAssertTrue(restarted.isSilenceSkippingEnabled)
        XCTAssertEqual(try Data(contentsOf: backupURL), corrupted)
    }

    func testDismissedPreferencesWarningStaysDismissedWhileModelLives() throws {
        try Data("{broken preferences".utf8).write(to: preferencesURL)
        let model = makeModel(preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        model.dismissPreferencesRecoveryWarning()
        model.dismissPreferencesRecoveryWarning()
        model.setRate(1.25)
        XCTAssertTrue(model.isPreferencesRecoveryWarningDismissed)
        XCTAssertNotNil(model.preferencesRecoveryWarningText)
        render(AudioPlayerRootView(model: model))
    }

    func testNewModelFromUnchangedCorruptedPreferencesFileShowsWarningAgain() throws {
        try Data("{broken preferences".utf8).write(to: preferencesURL)
        let model = makeModel(preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        model.dismissPreferencesRecoveryWarning()
        XCTAssertTrue(model.isPreferencesRecoveryWarningDismissed)

        let next = makeModel(preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        XCTAssertFalse(next.isPreferencesRecoveryWarningDismissed)
        XCTAssertEqual(
            next.preferencesRecoveryWarningText,
            "Playback preferences file was damaged and backed up as preferences.json.corrupt"
        )
    }

    func testDismissingPreferencesWarningKeepsLibraryAndResumeWarnings() throws {
        let model = try makeModelWithAllStoresCorrupted()
        XCTAssertNotNil(model.libraryRecoveryWarningText)
        XCTAssertNotNil(model.resumeRecoveryWarningText)
        XCTAssertNotNil(model.preferencesRecoveryWarningText)
        model.dismissPreferencesRecoveryWarning()
        XCTAssertTrue(model.isPreferencesRecoveryWarningDismissed)
        XCTAssertFalse(model.isLibraryRecoveryWarningDismissed)
        XCTAssertFalse(model.isResumeRecoveryWarningDismissed)
        render(AudioPlayerRootView(model: model))
    }

    func testDismissingLibraryWarningKeepsPreferencesWarning() throws {
        let model = try makeModelWithAllStoresCorrupted()
        model.dismissLibraryRecoveryWarning()
        XCTAssertTrue(model.isLibraryRecoveryWarningDismissed)
        XCTAssertFalse(model.isPreferencesRecoveryWarningDismissed)
        XCTAssertFalse(model.isResumeRecoveryWarningDismissed)
    }

    func testDismissingResumeWarningKeepsPreferencesWarning() throws {
        let model = try makeModelWithAllStoresCorrupted()
        model.dismissResumeRecoveryWarning()
        XCTAssertTrue(model.isResumeRecoveryWarningDismissed)
        XCTAssertFalse(model.isPreferencesRecoveryWarningDismissed)
        XCTAssertFalse(model.isLibraryRecoveryWarningDismissed)
    }

    func testThreeWarningsAndImportSummaryRenderAtNarrowAndWideWidths() async throws {
        let model = try makeModelWithAllStoresCorrupted()
        await model.importFolder(directory)
        XCTAssertNotNil(model.importSummaryText)
        XCTAssertNotNil(model.preferencesRecoveryWarningText)
        render(AudioPlayerRootView(model: model), width: 420, height: 360)
        render(AudioPlayerRootView(model: model), width: 1600, height: 900)
        let warning = try XCTUnwrap(model.preferencesRecoveryWarningText)
        render(PreferencesRecoveryWarningBanner(model: model, warning: warning), width: 200, height: 60)
    }

    func testDanglingSymlinkPreferencesFileShowsNoWarning() throws {
        try FileManager.default.createSymbolicLink(
            at: preferencesURL,
            withDestinationURL: directory.appendingPathComponent("missing-target.json")
        )
        let model = makeModel(preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        XCTAssertNil(model.preferencesRecoveryWarningText)
        XCTAssertEqual(model.rate, .normal)
    }

    func testSymlinkToCorruptedPreferencesShowsWarningAndBacksUpTargetBytes() throws {
        let target = directory.appendingPathComponent("target.json")
        let corrupted = Data("{linked broken preferences".utf8)
        try corrupted.write(to: target)
        try FileManager.default.createSymbolicLink(at: preferencesURL, withDestinationURL: target)
        let model = makeModel(preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        XCTAssertEqual(model.preferencesCorruptionBackupURL?.lastPathComponent, "preferences.json.corrupt")
        XCTAssertNotNil(model.preferencesRecoveryWarningText)
        XCTAssertEqual(try Data(contentsOf: backupURL), corrupted)
    }

    func testDirectoryAtPreferencesPathShowsNoWarning() throws {
        try FileManager.default.createDirectory(at: preferencesURL, withIntermediateDirectories: true)
        let model = makeModel(preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        XCTAssertNil(model.preferencesRecoveryWarningText)
        XCTAssertFalse(FileManager.default.fileExists(atPath: backupURL.path))
    }

    func testStoredNegativeRateIsRestoredClampedToMinimum() throws {
        try Data(#"{"rate": -2}"#.utf8).write(to: preferencesURL)
        let model = makeModel(preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        XCTAssertEqual(model.rate.value, PlaybackRate.minimum)
        XCTAssertNil(model.preferencesRecoveryWarningText)
    }

    func testInMemoryPreferencesStoreModelNeverShowsRecoveryWarning() {
        let model = makeModel(preferencesStore: InMemoryPlaybackPreferencesStore(preferences: PlaybackPreferences(rate: 1.75)))
        XCTAssertEqual(model.rate.value, 1.75)
        XCTAssertNil(model.preferencesRecoveryWarningText)
        XCTAssertNil(model.preferencesCorruptionBackupURL)
    }
}
