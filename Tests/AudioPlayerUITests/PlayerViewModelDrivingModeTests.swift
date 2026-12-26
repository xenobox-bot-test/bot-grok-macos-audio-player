import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class DrivingModeStubEngine: AudioEngine {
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

@MainActor
final class PlayerViewModelDrivingModeTests: XCTestCase {
    private func makeTracks() -> [AudioTrack] {
        (0..<4).map { index in
            AudioTrack(url: URL(fileURLWithPath: "/lib/episode\(index).mp3"), title: "Episode \(index)", album: "Daily Show", duration: 600, kind: .podcast)
        }
    }

    private func makeModel(store: InMemoryDrivingModeStore = InMemoryDrivingModeStore(), library: [AudioTrack] = []) -> PlayerViewModel {
        PlayerViewModel(
            library: library,
            controller: PlaybackController(engine: DrivingModeStubEngine()),
            drivingModeStore: store
        )
    }

    func testLoadsPersistedDrivingModeAndRecoveryWarning() {
        let store = InMemoryDrivingModeStore(
            settings: DrivingModeSettings(isActive: true, skipInterval: .sixty),
            simulatedRecoveryWarning: "Driving Mode settings were corrupted and reset."
        )
        let model = makeModel(store: store)
        XCTAssertTrue(model.isDrivingModeActive)
        XCTAssertEqual(model.drivingModeSettings.skipInterval, .sixty)
        XCTAssertEqual(model.drivingModeButtonTitle, "Driving Mode On")
        XCTAssertEqual(model.drivingModeRecoveryWarningText, "Driving Mode settings were corrupted and reset.")
        XCTAssertTrue(model.isDrivingModeHoldingScreenAwake)
        model.dismissDrivingModeRecoveryWarning()
        XCTAssertNil(model.drivingModeRecoveryWarningText)
    }

    func testEnteringAndExitingDrivingModePersistsAndHoldsScreenAwake() {
        let store = InMemoryDrivingModeStore()
        let model = makeModel(store: store)
        XCTAssertFalse(model.isDrivingModeActive)
        XCTAssertFalse(model.isDrivingModeHoldingScreenAwake)
        model.presentDrivingModeSettings()
        XCTAssertTrue(model.isDrivingModeSettingsPresented)

        XCTAssertTrue(model.enterDrivingMode())
        XCTAssertFalse(model.isDrivingModeSettingsPresented)
        XCTAssertTrue(model.isDrivingModeActive)
        XCTAssertTrue(store.loadDrivingModeSettingsWithRecovery().settings.isActive)
        XCTAssertTrue(model.isDrivingModeHoldingScreenAwake)
        XCTAssertEqual(model.drivingModeStatusText, "Driving Mode on")
        XCTAssertFalse(model.setDrivingModeActive(true))

        model.setDrivingModeKeepsScreenAwake(false)
        XCTAssertFalse(model.isDrivingModeHoldingScreenAwake)
        model.setDrivingModeKeepsScreenAwake(true)
        XCTAssertTrue(model.isDrivingModeHoldingScreenAwake)

        XCTAssertTrue(model.exitDrivingMode())
        XCTAssertFalse(store.loadDrivingModeSettingsWithRecovery().settings.isActive)
        XCTAssertFalse(model.isDrivingModeHoldingScreenAwake)
        XCTAssertEqual(model.drivingModeButtonTitle, "Driving Mode")
        XCTAssertTrue(model.toggleDrivingMode())
        XCTAssertTrue(model.isDrivingModeActive)
        model.closeDrivingModeSettings()
        XCTAssertFalse(model.isDrivingModeSettingsPresented)
    }

    func testSkipButtonsUseDrivingSkipIntervalAndMovePlayback() {
        let tracks = makeTracks()
        let model = makeModel(library: tracks)
        XCTAssertFalse(model.drivingModeSkipForward())
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
        XCTAssertTrue(model.drivingModeSkipForward())
        XCTAssertEqual(model.currentTime, 30, accuracy: 0.5)
        model.setDrivingModeSkipInterval(.sixty)
        XCTAssertEqual(model.drivingModeForwardSymbolName, "goforward.60")
        XCTAssertTrue(model.drivingModeSkipForward())
        XCTAssertEqual(model.currentTime, 90, accuracy: 0.5)
        XCTAssertEqual(model.drivingModeBackwardSymbolName, "gobackward.60")
        XCTAssertTrue(model.drivingModeSkipBackward())
        XCTAssertEqual(model.currentTime, 30, accuracy: 0.5)
    }

    func testPlayPauseAndSeekFollowDrivingModeControls() {
        let tracks = makeTracks()
        let model = makeModel(library: tracks)
        XCTAssertEqual(model.drivingModeTitleText, "Nothing Playing")
        XCTAssertFalse(model.drivingModeCanSeek)
        XCTAssertFalse(model.drivingModeSeek(toProgress: 0.5))
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
        XCTAssertEqual(model.drivingModeTitleText, "Episode 0")
        XCTAssertEqual(model.drivingModeSubtitleText, "Daily Show")
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.drivingModePlayPauseSymbolName, "pause.fill")
        XCTAssertTrue(model.drivingModeTogglePlayPause())
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.drivingModePlayPauseTitle, "Play")

        XCTAssertTrue(model.drivingModeCanSeek)
        XCTAssertTrue(model.drivingModeSeek(toProgress: 0.5))
        XCTAssertEqual(model.drivingModeProgressFraction, 0.5, accuracy: 0.01)
        XCTAssertEqual(model.drivingModeElapsedText, "5:00")
        XCTAssertEqual(model.drivingModeRemainingText, "-5:00")
    }

    func testNextAndPreviousMoveBetweenQueuedTracks() {
        let tracks = makeTracks()
        let model = makeModel(library: tracks)
        for track in tracks.prefix(3) {
            XCTAssertTrue(model.enqueue(track))
        }
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
        XCTAssertTrue(model.drivingModeNextTrack())
        XCTAssertEqual(model.currentTrack?.id, tracks[1].id)
        XCTAssertTrue(model.drivingModePreviousTrack())
        XCTAssertEqual(model.currentTrack?.id, tracks[0].id)
    }

    func testUpcomingListHonorsVisibilityAndLimit() {
        let tracks = makeTracks()
        let model = makeModel(library: tracks)
        for track in tracks {
            XCTAssertTrue(model.enqueue(track))
        }
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
        XCTAssertEqual(model.upNextCount, 3)
        XCTAssertEqual(model.drivingModeUpcomingTracks.count, 3)
        XCTAssertEqual(model.drivingModeUpcomingSummaryText, "3 tracks Up Next")
        model.setDrivingModeUpcomingTrackLimit(1)
        XCTAssertEqual(model.drivingModeUpcomingTracks.map(\.id), [tracks[1].id])
        model.setDrivingModeUpcomingTrackLimit(20)
        XCTAssertEqual(model.drivingModeSettings.upcomingTrackLimit, 5)
        XCTAssertEqual(model.drivingModeUpcomingTracks.count, 3)
        model.setDrivingModeShowsUpcomingTracks(false)
        XCTAssertTrue(model.drivingModeUpcomingTracks.isEmpty)
    }

    func testDisplayChoicesChangeColorsAndTextScaleAndResetKeepsModeActive() {
        let store = InMemoryDrivingModeStore()
        let model = makeModel(store: store)
        XCTAssertEqual(model.drivingModeTextMultiplier, 1.25)
        XCTAssertEqual(model.drivingModeBackgroundColor, Color(nsColor: .windowBackgroundColor))
        XCTAssertFalse(model.resetDrivingModePreferences())
        _ = model.enterDrivingMode()
        model.setDrivingModeTextScale(.huge)
        model.setDrivingModeHighContrast(true)
        XCTAssertEqual(model.drivingModeTextMultiplier, 1.5)
        XCTAssertEqual(model.drivingModeBackgroundColor, .black)
        XCTAssertEqual(model.drivingModeForegroundColor, .white)
        XCTAssertEqual(model.drivingModeControlTint, .yellow)
        XCTAssertTrue(model.drivingModeSettings.hasCustomPreferences)

        XCTAssertTrue(model.resetDrivingModePreferences())
        XCTAssertTrue(model.isDrivingModeActive)
        XCTAssertEqual(model.drivingModeSettings.textScale, .large)
        XCTAssertFalse(model.drivingModeSettings.usesHighContrast)
        XCTAssertTrue(store.loadDrivingModeSettingsWithRecovery().settings.isActive)
        XCTAssertEqual(model.drivingModeStatusText, "Driving Mode settings reset to defaults")
        XCTAssertFalse(model.resetDrivingModePreferences())
    }

    func testUnchangedPreferenceDoesNotSaveAgain() {
        let store = InMemoryDrivingModeStore()
        let model = makeModel(store: store)
        model.setDrivingModeSkipInterval(.thirty)
        XCTAssertEqual(store.saveCount, 0)
        model.setDrivingModeSkipInterval(.fifteen)
        XCTAssertEqual(store.saveCount, 1)
        XCTAssertEqual(store.loadDrivingModeSettingsWithRecovery().settings.skipInterval, .fifteen)
    }
}
