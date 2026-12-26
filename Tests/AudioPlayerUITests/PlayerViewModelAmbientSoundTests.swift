import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class AmbientStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1
    var volume: Float = 1

    func load(url: URL) throws {
        isLoaded = true
        duration = 600
        currentTime = 0
    }

    func play() -> Bool {
        isPlaying = true
        return true
    }

    func pause() {
        isPlaying = false
    }

    func stop() {
        isPlaying = false
    }

    func seek(to time: TimeInterval) {
        currentTime = min(max(time, 0), duration)
    }
}

private final class SpyAmbientSoundDriver: AmbientSoundAudioDriver {
    var isPlaying = false
    var activeSoundscape: AmbientSoundscape?
    var currentVolume: Float = 0
    var startCount = 0
    var volumeUpdateCount = 0
    var stopCount = 0

    @discardableResult
    func start(soundscape: AmbientSoundscape, volume: Float) -> Bool {
        isPlaying = true
        activeSoundscape = soundscape
        currentVolume = volume
        startCount += 1
        return true
    }

    func updateVolume(_ volume: Float) {
        currentVolume = volume
        volumeUpdateCount += 1
    }

    func stop() {
        isPlaying = false
        activeSoundscape = nil
        currentVolume = 0
        stopCount += 1
    }
}

@MainActor
final class PlayerViewModelAmbientSoundTests: XCTestCase {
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
        store: InMemoryAmbientSoundStore = InMemoryAmbientSoundStore(),
        driver: SpyAmbientSoundDriver = SpyAmbientSoundDriver(),
        library: [AudioTrack] = []
    ) -> PlayerViewModel {
        PlayerViewModel(
            library: library,
            controller: PlaybackController(engine: AmbientStubEngine()),
            ambientSoundStore: store,
            ambientSoundDriver: driver
        )
    }

    func testLoadsPersistedSettingsAndDismissesRecoveryWarning() {
        let store = InMemoryAmbientSoundStore(
            settings: AmbientSoundSettings(isEnabled: true, selectedSoundscape: .brownNoise, volume: 0.30),
            simulatedRecoveryWarning: "Ambient Soundscapes settings were corrupted and reset."
        )
        let model = makeModel(store: store)
        XCTAssertTrue(model.isAmbientSoundEnabled)
        XCTAssertEqual(model.ambientSoundSettings.selectedSoundscape, .brownNoise)
        XCTAssertEqual(model.ambientSoundButtonTitle, "Brown Noise 30%")
        XCTAssertEqual(model.ambientSoundRecoveryWarningText, "Ambient Soundscapes settings were corrupted and reset.")
        model.dismissAmbientSoundRecoveryWarning()
        XCTAssertNil(model.ambientSoundRecoveryWarningText)
    }

    func testSyncsDriverWithMainPlaybackWhenPlayOnlyDuringPlaybackIsEnabled() {
        let track = makeTrack()
        let store = InMemoryAmbientSoundStore()
        let driver = SpyAmbientSoundDriver()
        let model = makeModel(store: store, driver: driver, library: [track])

        XCTAssertTrue(model.toggleAmbientSound())
        XCTAssertFalse(driver.isPlaying)
        XCTAssertEqual(model.ambientSoundLiveStateText, "Waiting for playback")

        XCTAssertTrue(model.playFromLibrary(trackID: track.id))
        XCTAssertTrue(driver.isPlaying)
        XCTAssertEqual(driver.activeSoundscape, .rain)
        XCTAssertEqual(driver.currentVolume, 0.20, accuracy: 0.001)
        XCTAssertEqual(model.ambientSoundLiveStateText, "Playing")

        XCTAssertTrue(model.togglePlayPause())
        XCTAssertFalse(driver.isPlaying)
        XCTAssertEqual(driver.stopCount, 1)

        XCTAssertTrue(model.setAmbientPlayOnlyDuringPlayback(false))
        XCTAssertTrue(driver.isPlaying)
        XCTAssertEqual(driver.activeSoundscape, .rain)
    }

    func testSwitchingSoundscapeAndVolumeUpdatesDriverAndPersists() {
        let store = InMemoryAmbientSoundStore()
        let driver = SpyAmbientSoundDriver()
        let model = makeModel(store: store, driver: driver)

        XCTAssertTrue(model.setAmbientPlayOnlyDuringPlayback(false))
        XCTAssertTrue(model.setAmbientSoundEnabled(true))
        XCTAssertEqual(driver.activeSoundscape, .rain)
        XCTAssertEqual(driver.startCount, 1)

        XCTAssertTrue(model.setAmbientSoundVolume(0.45))
        XCTAssertEqual(driver.currentVolume, 0.45, accuracy: 0.001)
        XCTAssertEqual(driver.volumeUpdateCount, 1)
        XCTAssertEqual(store.savedSettings.volume, 0.45, accuracy: 0.001)

        XCTAssertTrue(model.selectAmbientSoundscape(.oceanWaves))
        XCTAssertEqual(driver.activeSoundscape, .oceanWaves)
        XCTAssertEqual(driver.startCount, 2)
        XCTAssertEqual(model.ambientSoundButtonTitle, "Ocean Waves 45%")
    }

    func testBuiltInAndCustomPresetsSaveApplyDeleteAndValidate() {
        let store = InMemoryAmbientSoundStore()
        let driver = SpyAmbientSoundDriver()
        let model = makeModel(store: store, driver: driver)

        let builtIn = AmbientSoundPreset.builtInPresets[2]
        XCTAssertTrue(model.applyAmbientPreset(builtIn))
        XCTAssertTrue(model.isAmbientSoundEnabled)
        XCTAssertEqual(model.ambientSoundSettings.selectedSoundscape, .oceanWaves)
        XCTAssertFalse(model.ambientSoundSettings.playOnlyDuringPlayback)
        XCTAssertTrue(driver.isPlaying)

        XCTAssertFalse(model.saveAmbientPreset(named: "   "))
        XCTAssertNotNil(model.ambientSoundErrorText)

        XCTAssertFalse(model.saveAmbientPreset(named: builtIn.name))
        XCTAssertNotNil(model.ambientSoundErrorText)

        XCTAssertTrue(model.saveAmbientPreset(named: "Writing Session"))
        XCTAssertNil(model.ambientSoundErrorText)
        XCTAssertEqual(model.ambientSoundSettings.customPresets.count, 1)
        let savedID = model.ambientSoundSettings.customPresets[0].id

        XCTAssertFalse(model.saveAmbientPreset(named: "writing session"))
        XCTAssertNotNil(model.ambientSoundErrorText)

        XCTAssertTrue(model.deleteAmbientPreset(id: savedID))
        XCTAssertTrue(model.ambientSoundSettings.customPresets.isEmpty)

        model.resetAmbientSoundSettings()
        XCTAssertEqual(model.ambientSoundSettings, .standard)
        XCTAssertFalse(driver.isPlaying)
    }

    func testPresentationAndSheetViewRender() {
        let model = makeModel()
        XCTAssertFalse(model.isAmbientSoundPresented)
        model.presentAmbientSound()
        XCTAssertTrue(model.isAmbientSoundPresented)
        let view = AmbientSoundView(model: model) { model.closeAmbientSound() }
        XCTAssertNotNil(view.body)
        model.closeAmbientSound()
        XCTAssertFalse(model.isAmbientSoundPresented)
    }
}
