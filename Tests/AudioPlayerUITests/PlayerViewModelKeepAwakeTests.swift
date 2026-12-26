import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelKeepAwakeTests: XCTestCase {
    private let episode = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.mp3"), title: "Episode", duration: 600, kind: .podcast)
    private let song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.mp3"), title: "Song", duration: 200, kind: .music)

    private func makeModel(
        store: InMemoryKeepAwakeStore = InMemoryKeepAwakeStore(),
        manager: InMemoryKeepAwakeActivityManager = InMemoryKeepAwakeActivityManager()
    ) -> PlayerViewModel {
        let list = [episode, song]
        let controller = PlaybackController(playlist: Playlist(tracks: list), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(
            library: list,
            controller: controller,
            keepAwakeStore: store,
            keepAwakeActivityManager: manager
        )
    }

    func testDefaultsDoNotHoldTheMacAwake() {
        let manager = InMemoryKeepAwakeActivityManager()
        let model = makeModel(manager: manager)
        XCTAssertFalse(model.isKeepAwakeEnabled)
        XCTAssertFalse(model.isKeepAwakeHolding)
        XCTAssertEqual(model.keepAwakeButtonTitle, "Keep Awake")
        XCTAssertEqual(model.keepAwakeSummaryText, "Off")
        XCTAssertEqual(model.keepAwakeStatusSummaryText, "The Mac can sleep normally")
        model.playFromLibrary(trackID: episode.id)
        XCTAssertTrue(model.isPlaying)
        XCTAssertFalse(model.isKeepAwakeHolding)
        XCTAssertEqual(manager.beginCount, 0)
    }

    func testLoadsPersistedSettingsAndRecoveryWarning() {
        let store = InMemoryKeepAwakeStore(
            settings: KeepAwakeSettings(mode: .whileTrackLoaded, target: .system, graceSeconds: 30),
            simulatedRecoveryWarning: "Keep Awake settings were corrupted and reset."
        )
        let model = makeModel(store: store)
        XCTAssertEqual(model.keepAwakeSettings.mode, .whileTrackLoaded)
        XCTAssertEqual(model.keepAwakeSettings.target, .system)
        XCTAssertEqual(model.keepAwakeSettings.graceSeconds, 30)
        XCTAssertEqual(model.keepAwakeRecoveryWarningText, "Keep Awake settings were corrupted and reset.")
        model.dismissKeepAwakeRecoveryWarning()
        XCTAssertNil(model.keepAwakeRecoveryWarningText)
    }

    func testWhilePlayingHoldsAndReleasesOnPause() {
        let manager = InMemoryKeepAwakeActivityManager()
        let store = InMemoryKeepAwakeStore()
        let model = makeModel(store: store, manager: manager)
        XCTAssertTrue(model.setKeepAwakeMode(.whilePlaying))
        XCTAssertFalse(model.setKeepAwakeMode(.whilePlaying))
        XCTAssertEqual(store.savedSettings.mode, .whilePlaying)
        XCTAssertEqual(model.keepAwakeButtonTitle, "Keep Awake: While Playing")
        XCTAssertFalse(model.isKeepAwakeHolding)
        model.playFromLibrary(trackID: episode.id)
        XCTAssertTrue(model.isKeepAwakeHolding)
        XCTAssertEqual(manager.beginCount, 1)
        XCTAssertTrue(manager.lastDisplay)
        XCTAssertFalse(manager.lastSystem)
        XCTAssertEqual(model.keepAwakeButtonTitle, "Keep Awake: On")
        model.togglePlayPause()
        XCTAssertFalse(model.isPlaying)
        XCTAssertFalse(model.isKeepAwakeHolding)
        XCTAssertEqual(manager.endCount, 1)
    }

    func testWhileTrackLoadedKeepsHoldingWhilePaused() {
        let manager = InMemoryKeepAwakeActivityManager()
        let model = makeModel(manager: manager)
        model.setKeepAwakeMode(.whileTrackLoaded)
        model.playFromLibrary(trackID: song.id)
        model.togglePlayPause()
        XCTAssertFalse(model.isPlaying)
        XCTAssertTrue(model.isKeepAwakeHolding)
        XCTAssertEqual(manager.beginCount, 1)
    }

    func testGracePeriodKeepsHoldingAfterPauseThenReleases() {
        let manager = InMemoryKeepAwakeActivityManager()
        let model = makeModel(manager: manager)
        model.setKeepAwakeMode(.whilePlaying)
        XCTAssertTrue(model.setKeepAwakeGraceSeconds(2))
        XCTAssertFalse(model.setKeepAwakeGraceSeconds(2))
        XCTAssertFalse(model.setKeepAwakeGraceSeconds(-1))
        XCTAssertEqual(model.keepAwakeErrorText, "Choose a grace period from 0 to 600 seconds")
        XCTAssertFalse(model.setKeepAwakeGraceSeconds(601))
        model.playFromLibrary(trackID: episode.id)
        XCTAssertTrue(model.isKeepAwakeHolding)
        model.togglePlayPause()
        XCTAssertTrue(model.isKeepAwakeHolding)
        XCTAssertEqual(model.keepAwakeGraceRemainingSeconds ?? -1, 2, accuracy: 0.001)
        model.refreshPlaybackProgress(elapsed: 1)
        XCTAssertTrue(model.isKeepAwakeHolding)
        XCTAssertEqual(model.keepAwakeGraceRemainingSeconds ?? -1, 1, accuracy: 0.001)
        model.refreshPlaybackProgress(elapsed: 1)
        XCTAssertFalse(model.isKeepAwakeHolding)
        XCTAssertNil(model.keepAwakeGraceRemainingSeconds)
        XCTAssertEqual(manager.endCount, 1)
    }

    func testResumingDuringGraceCancelsTheRelease() {
        let manager = InMemoryKeepAwakeActivityManager()
        let model = makeModel(manager: manager)
        model.setKeepAwakeMode(.whilePlaying)
        model.setKeepAwakeGraceSeconds(30)
        model.playFromLibrary(trackID: episode.id)
        model.togglePlayPause()
        XCTAssertNotNil(model.keepAwakeGraceRemainingSeconds)
        model.togglePlayPause()
        XCTAssertTrue(model.isPlaying)
        XCTAssertTrue(model.isKeepAwakeHolding)
        XCTAssertNil(model.keepAwakeGraceRemainingSeconds)
        XCTAssertEqual(manager.beginCount, 1)
        XCTAssertEqual(manager.endCount, 0)
    }

    func testTargetChangeRestartsTheHoldAndPodcastsOnly() {
        let manager = InMemoryKeepAwakeActivityManager()
        let model = makeModel(manager: manager)
        model.setKeepAwakeMode(.whilePlaying)
        model.playFromLibrary(trackID: song.id)
        XCTAssertTrue(model.isKeepAwakeHolding)
        XCTAssertTrue(model.setKeepAwakeTarget(.displayAndSystem))
        XCTAssertFalse(model.setKeepAwakeTarget(.displayAndSystem))
        XCTAssertTrue(model.isKeepAwakeHolding)
        XCTAssertEqual(manager.endCount, 1)
        XCTAssertEqual(manager.beginCount, 2)
        XCTAssertTrue(manager.lastSystem)
        XCTAssertTrue(model.setKeepAwakePodcastsOnly(true))
        XCTAssertFalse(model.isKeepAwakeHolding)
        model.playFromLibrary(trackID: episode.id)
        XCTAssertTrue(model.isKeepAwakeHolding)
    }

    func testTurningOffReleasesImmediatelyAndReleaseNow() {
        let manager = InMemoryKeepAwakeActivityManager()
        let model = makeModel(manager: manager)
        model.setKeepAwakeMode(.whilePlaying)
        model.setKeepAwakeGraceSeconds(120)
        model.playFromLibrary(trackID: episode.id)
        XCTAssertTrue(model.releaseKeepAwakeNow())
        XCTAssertFalse(model.isKeepAwakeHolding)
        XCTAssertFalse(model.releaseKeepAwakeNow())
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertFalse(model.isKeepAwakeHolding)
        model.togglePlayPause()
        model.togglePlayPause()
        XCTAssertTrue(model.isPlaying)
        XCTAssertTrue(model.isKeepAwakeHolding)
        XCTAssertTrue(model.setKeepAwakeMode(.off))
        XCTAssertFalse(model.isKeepAwakeHolding)
    }

    func testFailedActivityShowsErrorAndReset() {
        let manager = InMemoryKeepAwakeActivityManager()
        manager.failsToBegin = true
        let store = InMemoryKeepAwakeStore()
        let model = makeModel(store: store, manager: manager)
        model.setKeepAwakeMode(.whilePlaying)
        model.playFromLibrary(trackID: episode.id)
        XCTAssertFalse(model.isKeepAwakeHolding)
        XCTAssertEqual(model.keepAwakeErrorText, "Could not keep the Mac awake")
        manager.failsToBegin = false
        XCTAssertTrue(model.resetKeepAwakeSettings())
        XCTAssertEqual(model.keepAwakeSettings, .standard)
        XCTAssertEqual(store.savedSettings, .standard)
        XCTAssertNil(model.keepAwakeErrorText)
        XCTAssertFalse(model.resetKeepAwakeSettings())
        model.presentKeepAwake()
        XCTAssertTrue(model.isKeepAwakePresented)
        model.closeKeepAwake()
        XCTAssertFalse(model.isKeepAwakePresented)
        XCTAssertEqual(model.keepAwakeGraceLabel(0), "No grace")
        XCTAssertEqual(model.keepAwakeGraceLabel(60), "1 min")
    }

    func testCorruptFileRecoverySurfacesWarning() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("keep-awake.json")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("{not json".utf8).write(to: fileURL)
        let list = [episode, song]
        let controller = PlaybackController(playlist: Playlist(tracks: list), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        let model = PlayerViewModel(
            library: list,
            controller: controller,
            keepAwakeStore: FileKeepAwakeStore(fileURL: fileURL),
            keepAwakeActivityManager: InMemoryKeepAwakeActivityManager()
        )
        XCTAssertEqual(model.keepAwakeSettings, .standard)
        XCTAssertEqual(model.keepAwakeRecoveryWarningText, "Keep Awake settings were corrupted and backed up to keep-awake.json.corrupt.")
        model.setKeepAwakeMode(.whilePlaying)
        XCTAssertEqual(FileKeepAwakeStore(fileURL: fileURL).loadKeepAwakeSettingsWithRecovery().settings.mode, .whilePlaying)
    }
}
