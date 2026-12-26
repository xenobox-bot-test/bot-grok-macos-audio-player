import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class LaunchVolumeStubEngine: AudioEngine {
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
final class PlayerViewModelLaunchVolumeTests: XCTestCase {
    private func makeModel(store: InMemoryLaunchVolumeStore = InMemoryLaunchVolumeStore()) -> PlayerViewModel {
        PlayerViewModel(
            controller: PlaybackController(engine: LaunchVolumeStubEngine()),
            launchVolumeStore: store
        )
    }

    func testDefaultsLeaveLaunchVolumeUnchanged() {
        let model = PlayerViewModel(controller: PlaybackController(engine: LaunchVolumeStubEngine()))
        XCTAssertEqual(model.launchVolumeSettings, .standard)
        XCTAssertEqual(model.volume, 1, accuracy: 0.0001)
        XCTAssertFalse(model.isMuted)
        XCTAssertNil(model.launchVolumeAppliedText)
        XCTAssertEqual(model.launchVolumePreviewText, "Next launch would start at 100%")
    }

    func testFixedLevelAppliesAtStartupAndReportsResult() {
        let store = InMemoryLaunchVolumeStore(
            settings: LaunchVolumeSettings(mode: .fixedLevel, fixedLevel: 0.3),
            simulatedRecoveryWarning: "Launch Volume settings were corrupted and reset."
        )
        let model = makeModel(store: store)
        XCTAssertEqual(model.volume, 0.3, accuracy: 0.0001)
        XCTAssertFalse(model.isMuted)
        XCTAssertEqual(model.defaultPlaybackVolume, 0.3, accuracy: 0.0001)
        XCTAssertEqual(model.launchVolumeAppliedText, "Started at the fixed volume 30%")
        XCTAssertEqual(model.launchVolumeRecoveryWarningText, "Launch Volume settings were corrupted and reset.")
        model.dismissLaunchVolumeRecoveryWarning()
        XCTAssertNil(model.launchVolumeRecoveryWarningText)
    }

    func testCapAndStartMutedApplyAtStartup() {
        let capped = makeModel(store: InMemoryLaunchVolumeStore(settings: LaunchVolumeSettings(mode: .capLast, maximumLevel: 0.6)))
        XCTAssertEqual(capped.volume, 0.6, accuracy: 0.0001)
        XCTAssertEqual(capped.launchVolumeAppliedText, "Lowered the starting volume to the limit 60%")

        let muted = makeModel(store: InMemoryLaunchVolumeStore(settings: LaunchVolumeSettings(mode: .startMuted, fixedLevel: 0.45)))
        XCTAssertTrue(muted.isMuted)
        XCTAssertEqual(muted.volume, 0.45, accuracy: 0.0001)
        XCTAssertEqual(muted.launchVolumeAppliedText, "Started muted at 45%")
        XCTAssertEqual(muted.launchVolumePreviewText, "Next launch would start at 45%, muted")
    }

    func testChangingSettingsPersistsAndValidatesText() {
        let store = InMemoryLaunchVolumeStore()
        let model = makeModel(store: store)
        XCTAssertTrue(model.setLaunchVolumeMode(.fixedLevel))
        XCTAssertFalse(model.setLaunchVolumeMode(.fixedLevel))
        XCTAssertEqual(store.savedSettings.mode, .fixedLevel)
        XCTAssertEqual(model.launchVolumeStatusText, "Launch volume set to: always start at a fixed volume")

        XCTAssertTrue(model.setLaunchVolumeFixedLevel(0.2))
        XCTAssertFalse(model.setLaunchVolumeFixedLevel(0.2))
        XCTAssertEqual(model.launchVolumeFixedPercent, 20)
        XCTAssertFalse(model.setLaunchVolumeFixedLevel(.nan))
        XCTAssertEqual(model.launchVolumeErrorText, "Enter a fixed volume between 0% and 100%")

        XCTAssertFalse(model.setLaunchVolumeFixedLevel(percentText: "loud"))
        XCTAssertEqual(model.launchVolumeErrorText, "Enter the fixed volume as a percentage from 0 to 100")
        XCTAssertFalse(model.setLaunchVolumeFixedLevel(percentText: "140"))
        XCTAssertTrue(model.setLaunchVolumeFixedLevel(percentText: "35%"))
        XCTAssertEqual(model.launchVolumeFixedPercent, 35)
        XCTAssertNil(model.launchVolumeErrorText)

        XCTAssertTrue(model.setLaunchVolumeMaximumLevel(0.5))
        XCTAssertFalse(model.setLaunchVolumeMaximumLevel(0.5))
        XCTAssertEqual(model.launchVolumeMaximumPercent, 50)
        XCTAssertTrue(model.setLaunchVolumeRespectsShowVolume(false))
        XCTAssertFalse(model.setLaunchVolumeRespectsShowVolume(false))
        XCTAssertEqual(store.savedSettings, LaunchVolumeSettings(mode: .fixedLevel, fixedLevel: 0.35, maximumLevel: 0.5, respectsShowVolume: false))
        XCTAssertEqual(model.volume, 1, accuracy: 0.0001)
    }

    func testUseCurrentVolumeAndApplyNow() {
        let store = InMemoryLaunchVolumeStore()
        let model = makeModel(store: store)
        model.setVolume(0.42)
        XCTAssertTrue(model.useCurrentVolumeAsLaunchVolume())
        XCTAssertEqual(model.launchVolumeSettings.mode, .fixedLevel)
        XCTAssertEqual(model.launchVolumeSettings.fixedLevel, 0.42, accuracy: 0.0001)
        XCTAssertEqual(store.savedSettings.fixedLevel, 0.42, accuracy: 0.0001)

        model.setVolume(0.9)
        XCTAssertTrue(model.applyLaunchVolumeNow())
        XCTAssertEqual(model.volume, 0.42, accuracy: 0.0001)
        XCTAssertEqual(model.launchVolumeStatusText, "Started at the fixed volume 42%")
        XCTAssertFalse(model.applyLaunchVolumeNow())
        XCTAssertEqual(model.launchVolumeStatusText, "Volume already matches the launch volume")
    }

    func testPercentParsing() {
        XCTAssertEqual(LaunchVolumeInput.parsePercent(" 50 % ") ?? -1, 0.5, accuracy: 0.0001)
        XCTAssertEqual(LaunchVolumeInput.parsePercent("0") ?? -1, 0, accuracy: 0.0001)
        XCTAssertNil(LaunchVolumeInput.parsePercent(""))
        XCTAssertNil(LaunchVolumeInput.parsePercent("-5"))
        XCTAssertNil(LaunchVolumeInput.parsePercent("101"))
        XCTAssertNil(LaunchVolumeInput.parsePercent("nan"))
    }

    func testResetAndSheetRender() {
        let store = InMemoryLaunchVolumeStore(settings: LaunchVolumeSettings(mode: .capLast, maximumLevel: 0.7))
        let model = makeModel(store: store)
        XCTAssertTrue(model.resetLaunchVolumeSettings())
        XCTAssertEqual(model.launchVolumeSettings, .standard)
        XCTAssertEqual(store.savedSettings, .standard)
        XCTAssertNil(model.launchVolumeAppliedText)
        XCTAssertFalse(model.resetLaunchVolumeSettings())

        model.presentLaunchVolume()
        XCTAssertTrue(model.isLaunchVolumePresented)
        XCTAssertNotNil(LaunchVolumeView(model: model) { model.closeLaunchVolume() }.body)
        model.closeLaunchVolume()
        XCTAssertFalse(model.isLaunchVolumePresented)
        XCTAssertNotNil(AudioPlayerRootView(model: model).body)
    }
}
