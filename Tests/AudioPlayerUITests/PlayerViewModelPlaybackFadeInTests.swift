import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class FadeInStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1
    var volume: Float = 1
    var playResult = true

    func load(url: URL) throws {
        isLoaded = true
        duration = 600
        currentTime = 0
    }

    func play() -> Bool {
        guard playResult else { return false }
        isPlaying = true
        return true
    }

    func pause() {
        isPlaying = false
    }

    func stop() {
        isPlaying = false
    }
}

@MainActor
final class PlayerViewModelPlaybackFadeInTests: XCTestCase {
    private func makeTrack() -> AudioTrack {
        AudioTrack(
            url: URL(fileURLWithPath: "/lib/podcast-episode.mp3"),
            title: "Morning Tech Podcast",
            album: "Daily Brief",
            duration: 600,
            kind: .podcast
        )
    }

    private func makeModel(
        store: InMemoryPlaybackFadeInStore = InMemoryPlaybackFadeInStore(),
        engine: FadeInStubEngine? = nil,
        withTrack: Bool = true
    ) -> PlayerViewModel {
        let track = makeTrack()
        let playlist = withTrack ? Playlist(tracks: [track], currentTrackID: track.id) : Playlist()
        return PlayerViewModel(
            library: withTrack ? [track] : [],
            controller: PlaybackController(playlist: playlist, engine: engine ?? FadeInStubEngine()),
            playbackFadeInStore: store
        )
    }

    func testDefaultsWhenNoStoreIsProvided() {
        let model = PlayerViewModel(controller: PlaybackController(engine: FadeInStubEngine()))
        XCTAssertEqual(model.playbackFadeInSettings, .standard)
        XCTAssertFalse(model.isPlaybackFadeInEnabled)
        XCTAssertEqual(model.playbackFadeInButtonTitle, "Fade-In")
        XCTAssertEqual(model.playbackFadeInToggleTitle, "Turn On Playback Fade-In")
        XCTAssertEqual(model.playbackFadeInLiveStateText, "Off")
        XCTAssertNil(model.playbackFadeInRecoveryWarningText)
    }

    func testLoadsPersistedSettingsAppliesThemAndDismissesRecoveryWarning() {
        let store = InMemoryPlaybackFadeInStore(
            settings: PlaybackFadeInSettings(isEnabled: true, duration: .threeSeconds, startLevel: .tenPercent, trigger: .resumeOnly),
            simulatedRecoveryWarning: "Playback Fade-In settings were corrupted and reset."
        )
        let engine = FadeInStubEngine()
        let model = makeModel(store: store, engine: engine)
        XCTAssertTrue(model.isPlaybackFadeInEnabled)
        XCTAssertEqual(model.playbackFadeInSettings.duration, .threeSeconds)
        XCTAssertEqual(model.playbackFadeInButtonTitle, "Fade-In 3 sec")
        XCTAssertEqual(model.playbackFadeInToggleTitle, "Turn Off Playback Fade-In")
        XCTAssertEqual(model.playbackFadeInRecoveryWarningText, "Playback Fade-In settings were corrupted and reset.")
        model.controller.loadCurrentTrack()
        XCTAssertTrue(model.controller.play())
        XCTAssertFalse(model.controller.isPlaybackFadingIn)
        XCTAssertEqual(engine.volume, 1, accuracy: 0.001)
        XCTAssertTrue(model.controller.pause())
        XCTAssertTrue(model.controller.play())
        XCTAssertTrue(model.controller.isPlaybackFadingIn)
        XCTAssertEqual(engine.volume, 0.1, accuracy: 0.001)
        model.dismissPlaybackFadeInRecoveryWarning()
        XCTAssertNil(model.playbackFadeInRecoveryWarningText)
    }

    func testChangingSettingsPersistsAndUpdatesStatus() {
        let store = InMemoryPlaybackFadeInStore()
        let model = makeModel(store: store)
        XCTAssertTrue(model.setPlaybackFadeInEnabled(true))
        XCTAssertFalse(model.setPlaybackFadeInEnabled(true))
        XCTAssertEqual(store.savedSettings.isEnabled, true)
        XCTAssertEqual(model.playbackFadeInStatusText, "Playback Fade-In on, 2 sec from silence")

        XCTAssertTrue(model.setPlaybackFadeInDuration(.fiveSeconds))
        XCTAssertFalse(model.setPlaybackFadeInDuration(.fiveSeconds))
        XCTAssertEqual(store.savedSettings.duration, .fiveSeconds)

        XCTAssertTrue(model.setPlaybackFadeInStartLevel(.half))
        XCTAssertFalse(model.setPlaybackFadeInStartLevel(.half))
        XCTAssertEqual(store.savedSettings.startLevel, .half)

        XCTAssertTrue(model.setPlaybackFadeInTrigger(.trackStartOnly))
        XCTAssertFalse(model.setPlaybackFadeInTrigger(.trackStartOnly))
        XCTAssertEqual(store.savedSettings.trigger, .trackStartOnly)
        XCTAssertEqual(store.saveCount, 4)
        XCTAssertEqual(model.playbackFadeInSummaryText, "On, 5 sec from 50%, only when a track starts")

        XCTAssertTrue(model.togglePlaybackFadeIn())
        XCTAssertFalse(model.isPlaybackFadeInEnabled)
        XCTAssertEqual(store.savedSettings.isEnabled, false)
        XCTAssertEqual(model.playbackFadeInStatusText, "Playback Fade-In turned off")
    }

    func testFadeInProgressIsReportedWhilePlayingAndResetRestoresDefaults() {
        let store = InMemoryPlaybackFadeInStore(settings: PlaybackFadeInSettings(isEnabled: true, duration: .twoSeconds))
        let engine = FadeInStubEngine()
        let model = makeModel(store: store, engine: engine)
        model.controller.loadCurrentTrack()
        XCTAssertEqual(model.playbackFadeInLiveStateText, "Ready")
        XCTAssertTrue(model.togglePlayPause())
        XCTAssertEqual(model.playbackFadeInLiveStateText, "Fading in, 0% of volume")
        _ = model.synchronizePlayback(elapsed: 1)
        XCTAssertEqual(model.playbackFadeInGainPercent, 50)
        XCTAssertEqual(engine.volume, 0.5, accuracy: 0.001)
        _ = model.synchronizePlayback(elapsed: 1)
        XCTAssertEqual(model.playbackFadeInLiveStateText, "Full volume")
        XCTAssertEqual(engine.volume, 1, accuracy: 0.001)

        XCTAssertTrue(model.resetPlaybackFadeInSettings())
        XCTAssertEqual(model.playbackFadeInSettings, .standard)
        XCTAssertEqual(store.savedSettings, .standard)
        XCTAssertEqual(model.playbackFadeInStatusText, "Playback Fade-In settings reset to defaults")
        XCTAssertFalse(model.resetPlaybackFadeInSettings())
    }

    func testFailedPlayDoesNotStartFadeIn() {
        let engine = FadeInStubEngine()
        let model = makeModel(store: InMemoryPlaybackFadeInStore(settings: PlaybackFadeInSettings(isEnabled: true)), engine: engine)
        model.controller.loadCurrentTrack()
        engine.playResult = false
        XCTAssertFalse(model.controller.play())
        XCTAssertFalse(model.controller.isPlaybackFadingIn)
        XCTAssertEqual(model.playbackFadeInGainPercent, 100)
    }

    func testPresentationAndSheetViewRender() {
        let model = makeModel()
        XCTAssertFalse(model.isPlaybackFadeInPresented)
        model.presentPlaybackFadeIn()
        XCTAssertTrue(model.isPlaybackFadeInPresented)
        let view = PlaybackFadeInView(model: model) { model.closePlaybackFadeIn() }
        XCTAssertNotNil(view.body)
        model.closePlaybackFadeIn()
        XCTAssertFalse(model.isPlaybackFadeInPresented)
        XCTAssertNotNil(AudioPlayerRootView(model: model).body)
    }
}
