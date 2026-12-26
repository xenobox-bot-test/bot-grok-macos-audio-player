import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class SpeedTrainerStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1
    var volume: Float = 1

    func load(url: URL) throws {
        isLoaded = true
        duration = 1800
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
        currentTime = 0
    }
}

@MainActor
final class PlayerViewModelSpeedTrainerTests: XCTestCase {
    private var engine: SpeedTrainerStubEngine!
    private var store: InMemorySpeedTrainerStore!
    private var track: AudioTrack!

    override func setUp() async throws {
        engine = SpeedTrainerStubEngine()
        store = InMemorySpeedTrainerStore()
        track = AudioTrack(url: URL(fileURLWithPath: "/lib/ramp.mp3"), title: "Deep Dive", duration: 1800, kind: .podcast)
    }

    private func makeModel(state: SpeedTrainerState = .standard) -> PlayerViewModel {
        store = InMemorySpeedTrainerStore(state: state)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track], currentTrackID: track.id),
            engine: engine
        )
        return PlayerViewModel(
            library: [track],
            controller: controller,
            speedTrainerStore: store
        )
    }

    func testPlaybackProgressStepsUpRateAndPersistsMilestone() {
        let initial = SpeedTrainerState(
            isEnabled: true,
            startRate: 1.0,
            targetRate: 1.2,
            stepIncrement: 0.1,
            stepIntervalMinutes: 1
        )
        let model = makeModel(state: initial)
        XCTAssertTrue(model.playFromLibrary(trackID: track.id))

        _ = model.synchronizePlayback(elapsed: 60)
        XCTAssertEqual(model.controller.rate, PlaybackRate(1.1))
        XCTAssertEqual(model.speedTrainerState.currentRate, 1.1)
        XCTAssertEqual(model.speedTrainerState.milestones.count, 1)
        XCTAssertGreaterThanOrEqual(store.saveCount, 1)
    }

    func testManualRateChangePausesTrainerWhenConfigured() {
        let initial = SpeedTrainerState(
            isEnabled: true,
            startRate: 1.0,
            targetRate: 1.5,
            stepIncrement: 0.1,
            stepIntervalMinutes: 5,
            pausesOnManualRateChange: true
        )
        let model = makeModel(state: initial)
        model.setRate(1.25)
        XCTAssertFalse(model.speedTrainerState.isEnabled)
        XCTAssertEqual(model.speedTrainerStatusText, "Speed Trainer paused after manual speed change")
    }

    func testConfigureRejectsInvalidRangeAndResetRestoresStartRate() {
        let model = makeModel()
        XCTAssertFalse(
            model.configureSpeedTrainer(
                startRate: 1.5,
                targetRate: 1.25,
                stepIncrement: 0.1,
                stepIntervalMinutes: 5
            )
        )
        XCTAssertEqual(model.speedTrainerErrorText, SpeedTrainerValidationError.targetNotAboveStart.message)

        XCTAssertTrue(
            model.configureSpeedTrainer(
                startRate: 1.0,
                targetRate: 1.4,
                stepIncrement: 0.2,
                stepIntervalMinutes: 1
            )
        )
        model.setSpeedTrainerEnabled(true)
        XCTAssertTrue(model.playFromLibrary(trackID: track.id))
        _ = model.synchronizePlayback(elapsed: 60)
        XCTAssertEqual(model.speedTrainerState.currentRate, 1.2)

        model.resetSpeedTrainerProgress()
        XCTAssertEqual(model.speedTrainerState.currentRate, 1.0)
        XCTAssertTrue(model.speedTrainerState.milestones.isEmpty)
        XCTAssertEqual(model.controller.rate, PlaybackRate(1.0))
    }

    func testSpeedTrainerViewBuilds() {
        let model = makeModel(state: SpeedTrainerState(isEnabled: true))
        let view = SpeedTrainerView(model: model, onClose: {})
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 560, height: 460)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, 560)
    }
}
