import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class VolumeStepStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1
    var volume: Float = 1

    func load(url: URL) throws {
        isLoaded = true
        duration = 600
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
}

@MainActor
final class PlayerViewModelVolumeStepTests: XCTestCase {
    private func makeModel(store: InMemoryVolumeStepStore = InMemoryVolumeStepStore()) -> PlayerViewModel {
        PlayerViewModel(
            controller: PlaybackController(engine: VolumeStepStubEngine()),
            volumeStepStore: store
        )
    }

    func testDefaultsKeepFivePercentSteps() {
        let model = PlayerViewModel(controller: PlaybackController(engine: VolumeStepStubEngine()))
        XCTAssertEqual(model.volumeStepSettings, .standard)
        XCTAssertEqual(model.volumeStepButtonTitle, "Volume Step")
        XCTAssertEqual(model.volume, 1, accuracy: 0.0001)
        XCTAssertTrue(model.decreaseVolume())
        XCTAssertEqual(model.volume, 0.95, accuracy: 0.0001)
        XCTAssertTrue(model.increaseVolume())
        XCTAssertEqual(model.volume, 1, accuracy: 0.0001)
        XCTAssertFalse(model.increaseVolume())
    }

    func testLoadsPersistedSettingsAndDismissesRecoveryWarning() {
        let store = InMemoryVolumeStepStore(
            settings: VolumeStepSettings(stepSize: .tenPercent, stopsAtStepGrid: true),
            simulatedRecoveryWarning: "Volume Step settings were corrupted and reset."
        )
        let model = makeModel(store: store)
        XCTAssertEqual(model.volumeStepSettings.stepSize, .tenPercent)
        XCTAssertEqual(model.volumeStepButtonTitle, "Volume Step 10%")
        XCTAssertEqual(model.volumeStepRecoveryWarningText, "Volume Step settings were corrupted and reset.")
        model.dismissVolumeStepRecoveryWarning()
        XCTAssertNil(model.volumeStepRecoveryWarningText)
    }

    func testStepSizeChangesVolumeKeysAndPersists() {
        let store = InMemoryVolumeStepStore()
        let model = makeModel(store: store)
        XCTAssertTrue(model.setVolumeStepSize(.twentyPercent))
        XCTAssertFalse(model.setVolumeStepSize(.twentyPercent))
        XCTAssertEqual(store.savedSettings.stepSize, .twentyPercent)
        XCTAssertEqual(store.saveCount, 1)
        XCTAssertEqual(model.volumeStepStatusText, "Volume step set to 20%")
        XCTAssertTrue(model.decreaseVolume())
        XCTAssertEqual(model.volume, 0.8, accuracy: 0.0001)
        XCTAssertTrue(model.decreaseVolume())
        XCTAssertEqual(model.volume, 0.6, accuracy: 0.0001)
        XCTAssertEqual(model.volumeStepUpPreviewText, "Volume up: 60% to 80%")
        XCTAssertEqual(model.volumeStepDownPreviewText, "Volume down: 60% to 40%")
    }

    func testCustomStepTextValidatesInput() {
        let model = makeModel()
        XCTAssertFalse(model.setVolumeStepSize(percentText: "abc"))
        XCTAssertEqual(model.volumeStepErrorText, "Enter the step as a whole percentage")
        XCTAssertFalse(model.setVolumeStepSize(percentText: "7"))
        XCTAssertEqual(model.volumeStepErrorText, "Choose a step of 1%, 2%, 5%, 10%, 20%")
        XCTAssertEqual(model.volumeStepSettings.stepSize, .fivePercent)
        XCTAssertTrue(model.setVolumeStepSize(percentText: " 2% "))
        XCTAssertNil(model.volumeStepErrorText)
        XCTAssertEqual(model.volumeStepSettings.stepSize, .twoPercent)
        XCTAssertTrue(model.setVolumeStepSize(percentText: "2"))
        XCTAssertEqual(model.volumeStepStatusText, "Volume step is already 2%")
    }

    func testGridOptionAndSnapVolumeToStep() {
        let model = makeModel()
        model.setVolume(0.53)
        XCTAssertTrue(model.canSnapVolumeToStep)
        XCTAssertTrue(model.setVolumeStepLandsOnGrid(true))
        XCTAssertFalse(model.setVolumeStepLandsOnGrid(true))
        XCTAssertTrue(model.increaseVolume())
        XCTAssertEqual(model.volume, 0.55, accuracy: 0.0001)
        model.setVolume(0.53)
        XCTAssertTrue(model.snapVolumeToStep())
        XCTAssertEqual(model.volume, 0.55, accuracy: 0.0001)
        XCTAssertFalse(model.canSnapVolumeToStep)
        XCTAssertFalse(model.snapVolumeToStep())
        XCTAssertEqual(model.volumeStepErrorText, "Volume is already on a 5% step")
    }

    func testSliderSnappingAndMuteBehavior() {
        let model = makeModel()
        model.setVolumeFromSlider(0.53)
        XCTAssertEqual(model.volume, 0.53, accuracy: 0.0001)
        XCTAssertTrue(model.setVolumeSliderSnapsToStep(true))
        XCTAssertFalse(model.setVolumeSliderSnapsToStep(true))
        model.setVolumeFromSlider(0.53)
        XCTAssertEqual(model.volume, 0.55, accuracy: 0.0001)

        model.toggleMute()
        XCTAssertTrue(model.isMuted)
        XCTAssertTrue(model.setVolumeUpUnmutes(false))
        XCTAssertFalse(model.setVolumeUpUnmutes(false))
        XCTAssertTrue(model.increaseVolume())
        XCTAssertTrue(model.isMuted)
        XCTAssertEqual(model.volume, 0.6, accuracy: 0.0001)
        XCTAssertTrue(model.setVolumeUpUnmutes(true))
        XCTAssertTrue(model.increaseVolume())
        XCTAssertFalse(model.isMuted)
        XCTAssertEqual(model.volume, 0.65, accuracy: 0.0001)

        model.toggleMute()
        XCTAssertTrue(model.decreaseVolume())
        XCTAssertTrue(model.isMuted)
    }

    func testResetAndSheetRender() {
        let store = InMemoryVolumeStepStore(settings: VolumeStepSettings(stepSize: .onePercent, snapsSliderToStep: true))
        let model = makeModel(store: store)
        XCTAssertTrue(model.resetVolumeStepSettings())
        XCTAssertEqual(model.volumeStepSettings, .standard)
        XCTAssertEqual(store.savedSettings, .standard)
        XCTAssertEqual(model.volumeStepStatusText, "Volume Step settings reset to defaults")
        XCTAssertFalse(model.resetVolumeStepSettings())

        model.presentVolumeStep()
        XCTAssertTrue(model.isVolumeStepPresented)
        XCTAssertNotNil(VolumeStepView(model: model) { model.closeVolumeStep() }.body)
        model.closeVolumeStep()
        XCTAssertFalse(model.isVolumeStepPresented)
        XCTAssertNotNil(AudioPlayerRootView(model: model).body)
    }
}
