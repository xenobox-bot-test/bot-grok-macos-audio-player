import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelPlaybackPreferencesTests: XCTestCase {
    private var directory: URL!
    private var tracks: [AudioTrack] = []

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("preferences-ui-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("one").appendingPathExtension("wav")
        try SilentWAV.data(duration: 60).write(to: url)
        tracks.append(AudioTrack(url: url, title: "one", duration: 60))
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private var preferencesURL: URL {
        directory.appendingPathComponent("preferences.json")
    }

    private func render<V: View>(_ view: V, width: CGFloat = 1100, height: CGFloat = 720) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, width)
    }

    private func makeModel(
        preferencesStore: (any PlaybackPreferencesStore)?,
        libraryStore: (any LibraryStore)? = nil
    ) -> PlayerViewModel {
        PlayerViewModel(
            library: tracks,
            controller: PlaybackController(engine: StubAudioEngine()),
            libraryStore: libraryStore,
            preferencesStore: preferencesStore
        )
    }

    func testModelWithoutPreferencesStoreKeepsDefaults() {
        let model = makeModel(preferencesStore: nil)
        XCTAssertEqual(model.rate, .normal)
        XCTAssertFalse(model.isSilenceSkippingEnabled)
        XCTAssertNil(model.preferencesRecoveryWarningText)
        model.setRate(1.5)
        XCTAssertEqual(model.rate.value, 1.5)
    }

    func testChangingRateSavesPreferencesFile() throws {
        let model = makeModel(preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        model.setRate(1.5)
        let stored = FilePlaybackPreferencesStore(fileURL: preferencesURL).loadPreferences()
        XCTAssertEqual(stored.rate, 1.5)
        XCTAssertFalse(stored.silenceSkippingEnabled)
    }

    func testChangingSilenceSkippingAndThresholdSavesPreferencesFile() {
        let model = makeModel(preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        model.setRate(0.75)
        model.setSilenceSkipping(enabled: true)
        model.setSilenceThreshold(dBFS: -30)
        let stored = FilePlaybackPreferencesStore(fileURL: preferencesURL).loadPreferences()
        XCTAssertEqual(stored, PlaybackPreferences(rate: 0.75, silenceSkippingEnabled: true, silenceThresholdDBFS: -30))
    }

    func testNewModelRestoresSavedPreferences() {
        let first = makeModel(preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        first.setRate(1.25)
        first.setSilenceSkipping(enabled: true)
        first.setSilenceThreshold(dBFS: -35)

        let restarted = makeModel(preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        XCTAssertEqual(restarted.rate.value, 1.25)
        XCTAssertTrue(restarted.isSilenceSkippingEnabled)
        XCTAssertEqual(restarted.silenceThresholdDBFS, -35)
        XCTAssertEqual(restarted.playbackPreferences, first.playbackPreferences)
    }

    func testRestoredRateAppliesToLoadedTrackPlayback() {
        let first = makeModel(preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        first.setRate(2.0)
        let restarted = makeModel(preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        XCTAssertTrue(restarted.playFromLibrary(trackID: tracks[0].id))
        XCTAssertEqual(restarted.rate.value, 2.0)
        XCTAssertTrue(restarted.isPlaying)
    }

    func testOutOfRangeRateIsSavedClamped() {
        let model = makeModel(preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        model.setRate(5)
        XCTAssertEqual(FilePlaybackPreferencesStore(fileURL: preferencesURL).loadPreferences().rate, PlaybackRate.maximum)
    }

    func testNonFiniteThresholdIsIgnoredAndNotSaved() {
        let store = InMemoryPlaybackPreferencesStore(preferences: PlaybackPreferences(silenceThresholdDBFS: -28))
        let model = makeModel(preferencesStore: store)
        model.setSilenceThreshold(dBFS: .nan)
        XCTAssertEqual(model.silenceThresholdDBFS, -28)
        XCTAssertEqual(store.saveCount, 0)
    }

    func testInMemoryStoreReceivesEachPreferenceChange() {
        let store = InMemoryPlaybackPreferencesStore()
        let model = makeModel(preferencesStore: store)
        model.setRate(1.75)
        model.setSilenceSkipping(enabled: true)
        XCTAssertEqual(store.saveCount, 2)
        XCTAssertEqual(store.loadPreferences(), PlaybackPreferences(rate: 1.75, silenceSkippingEnabled: true))
    }

    func testCorruptedPreferencesShowRecoveryWarningAndUseDefaults() throws {
        try Data("{broken preferences".utf8).write(to: preferencesURL)
        let model = makeModel(preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        XCTAssertEqual(model.rate, .normal)
        XCTAssertFalse(model.isSilenceSkippingEnabled)
        XCTAssertEqual(model.preferencesCorruptionBackupURL?.lastPathComponent, "preferences.json.corrupt")
        XCTAssertEqual(
            model.preferencesRecoveryWarningText,
            "Playback preferences file was damaged and backed up as preferences.json.corrupt"
        )
        XCTAssertFalse(model.isPreferencesRecoveryWarningDismissed)
        XCTAssertNil(model.libraryRecoveryWarningText)
        XCTAssertNil(model.resumeRecoveryWarningText)
    }

    func testHealthyPreferencesFileShowsNoRecoveryWarning() throws {
        try Data(#"{"rate": 1.5}"#.utf8).write(to: preferencesURL)
        let model = makeModel(preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        XCTAssertEqual(model.rate.value, 1.5)
        XCTAssertNil(model.preferencesRecoveryWarningText)
    }

    func testChangingPreferenceAfterCorruptionKeepsBackupAndRepairsFile() throws {
        let corrupted = Data("{broken preferences".utf8)
        try corrupted.write(to: preferencesURL)
        let model = makeModel(preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        XCTAssertNotNil(model.preferencesRecoveryWarningText)
        model.setRate(1.5)
        XCTAssertEqual(try Data(contentsOf: CorruptStoreBackup.backupURL(for: preferencesURL)), corrupted)
        let restarted = makeModel(preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        XCTAssertEqual(restarted.rate.value, 1.5)
        XCTAssertNil(restarted.preferencesRecoveryWarningText)
    }

    func testDismissingPreferencesWarningKeepsBackupFile() throws {
        try Data("{broken preferences".utf8).write(to: preferencesURL)
        let model = makeModel(preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        model.dismissPreferencesRecoveryWarning()
        XCTAssertTrue(model.isPreferencesRecoveryWarningDismissed)
        XCTAssertNotNil(model.preferencesCorruptionBackupURL)
        XCTAssertTrue(FileManager.default.fileExists(atPath: CorruptStoreBackup.backupURL(for: preferencesURL).path))
    }

    func testPreferencesLoadEvenWhenLibraryArgumentIsProvided() throws {
        let libraryURL = directory.appendingPathComponent("library.json")
        FileLibraryStore(fileURL: libraryURL).saveLibrary(tracks)
        FilePlaybackPreferencesStore(fileURL: preferencesURL).savePreferences(PlaybackPreferences(rate: 1.5))
        let model = makeModel(
            preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL),
            libraryStore: FileLibraryStore(fileURL: libraryURL)
        )
        XCTAssertEqual(model.library, tracks)
        XCTAssertEqual(model.rate.value, 1.5)
    }

    func testRootViewRendersPreferencesRecoveryWarningAndDismissedState() throws {
        try Data("{broken preferences".utf8).write(to: preferencesURL)
        let model = makeModel(preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        render(AudioPlayerRootView(model: model))
        let warning = try XCTUnwrap(model.preferencesRecoveryWarningText)
        render(PreferencesRecoveryWarningBanner(model: model, warning: warning), width: 260, height: 80)
        model.dismissPreferencesRecoveryWarning()
        render(AudioPlayerRootView(model: model))
    }

    func testRootViewRendersThreeRecoveryWarningsTogetherAtNarrowAndWideWidths() throws {
        try Data("{broken preferences".utf8).write(to: preferencesURL)
        let libraryURL = directory.appendingPathComponent("library.json")
        try Data("{broken library".utf8).write(to: libraryURL)
        let resumeURL = directory.appendingPathComponent("resume.json")
        try Data("{broken resume".utf8).write(to: resumeURL)
        let model = PlayerViewModel(
            controller: PlaybackController(
                engine: StubAudioEngine(),
                resumeStore: FileResumePositionStore(fileURL: resumeURL)
            ),
            libraryStore: FileLibraryStore(fileURL: libraryURL),
            preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL)
        )
        XCTAssertNotNil(model.libraryRecoveryWarningText)
        XCTAssertNotNil(model.resumeRecoveryWarningText)
        XCTAssertNotNil(model.preferencesRecoveryWarningText)
        render(AudioPlayerRootView(model: model), width: 420, height: 360)
        render(AudioPlayerRootView(model: model), width: 1600, height: 900)
        model.dismissPreferencesRecoveryWarning()
        XCTAssertFalse(model.isLibraryRecoveryWarningDismissed)
        XCTAssertFalse(model.isResumeRecoveryWarningDismissed)
        render(AudioPlayerRootView(model: model))
    }
}
