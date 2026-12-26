import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class PreviousRestartStubEngine: AudioEngine {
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
        currentTime = 0
    }
}

@MainActor
final class PlayerViewModelPreviousTrackRestartTests: XCTestCase {
    private var engine = PreviousRestartStubEngine()
    private let first = AudioTrack(url: URL(fileURLWithPath: "/lib/restart-one.mp3"), title: "Episode One", album: "Daily Brief", duration: 600, kind: .podcast)
    private let second = AudioTrack(url: URL(fileURLWithPath: "/lib/restart-two.mp3"), title: "Episode Two", album: "Daily Brief", duration: 600, kind: .podcast)
    private let third = AudioTrack(url: URL(fileURLWithPath: "/lib/restart-three.mp3"), title: "Episode Three", album: "Daily Brief", duration: 600, kind: .podcast)

    private func makeModel(store: (any PreviousTrackRestartStore)? = nil, startAt index: Int = 1) -> PlayerViewModel {
        engine = PreviousRestartStubEngine()
        let tracks = [first, second, third]
        let controller = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: tracks[index].id),
            engine: engine
        )
        controller.analyzesSilenceOnLoad = false
        let model = PlayerViewModel(library: tracks, controller: controller, previousTrackRestartStore: store)
        _ = controller.loadCurrentTrack()
        return model
    }

    func testDefaultRestartsCurrentTrackWhenMoreThanThreeSecondsIn() {
        let model = makeModel()
        model.togglePlayPause()
        engine.currentTime = 120
        XCTAssertTrue(model.previousTrackRestartWillRestartNow)
        XCTAssertEqual(model.previous(), .moved(second))
        XCTAssertEqual(model.currentTrack, second)
        XCTAssertEqual(engine.currentTime, 0)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.previousTrackRestartStatusText, "Restarted Episode Two from the beginning")
    }

    func testSecondPreviousRightAfterRestartGoesToPreviousTrack() {
        let model = makeModel()
        model.togglePlayPause()
        engine.currentTime = 120
        XCTAssertEqual(model.previous(), .moved(second))
        XCTAssertFalse(model.previousTrackRestartWillRestartNow)
        XCTAssertEqual(model.previous(), .moved(first))
        XCTAssertEqual(model.currentTrack, first)
        XCTAssertNil(model.previousTrackRestartStatusText)
    }

    func testPreviousNearStartGoesToPreviousTrack() {
        let model = makeModel()
        model.togglePlayPause()
        engine.currentTime = 2
        XCTAssertEqual(model.previous(), .moved(first))
        XCTAssertEqual(model.currentTrack, first)
    }

    func testTurningOffAlwaysGoesToPreviousTrack() {
        let store = InMemoryPreviousTrackRestartStore()
        let model = makeModel(store: store)
        model.togglePlayPause()
        XCTAssertTrue(model.setPreviousTrackRestartThreshold(.off))
        XCTAssertEqual(store.savedSettings.threshold, .off)
        engine.currentTime = 300
        XCTAssertEqual(model.previous(), .moved(first))
        XCTAssertEqual(model.currentTrack, first)
        XCTAssertEqual(model.previousTrackRestartButtonTitle, "Previous Restart Off")
    }

    func testTenSecondThresholdKeepsGoingBackBeforeTenSeconds() {
        let model = makeModel()
        XCTAssertTrue(model.setPreviousTrackRestartThreshold(.tenSeconds))
        model.togglePlayPause()
        engine.currentTime = 8
        XCTAssertEqual(model.previous(), .moved(first))
        engine.currentTime = 12
        XCTAssertEqual(model.currentTrack, first)
        XCTAssertEqual(model.previous(), .moved(first))
        XCTAssertEqual(engine.currentTime, 0)
    }

    func testRestartOnFirstTrackDoesNotHitBoundary() {
        let model = makeModel(startAt: 0)
        model.togglePlayPause()
        engine.currentTime = 30
        XCTAssertEqual(model.previous(), .moved(first))
        XCTAssertEqual(engine.currentTime, 0)
        XCTAssertEqual(model.previous(), .reachedBoundary)
        XCTAssertEqual(model.currentTrack, first)
    }

    func testRestartWhilePausedKeepsPaused() {
        let model = makeModel()
        model.togglePlayPause()
        model.togglePlayPause()
        engine.currentTime = 90
        XCTAssertEqual(model.previous(), .moved(second))
        XCTAssertEqual(engine.currentTime, 0)
        XCTAssertFalse(model.isPlaying)
    }

    func testRestartKeepsPositionForBackToPreviousPosition() {
        let model = makeModel()
        model.togglePlayPause()
        engine.currentTime = 75
        XCTAssertEqual(model.previous(), .moved(second))
        XCTAssertTrue(model.canReturnToPreviousSeekPosition)
        XCTAssertTrue(model.returnToPreviousSeekPosition())
        XCTAssertEqual(engine.currentTime, 75)
    }

    func testSavedThresholdLoadsAndRecoveryWarningCanBeDismissed() {
        let store = InMemoryPreviousTrackRestartStore(
            settings: PreviousTrackRestartSettings(threshold: .fiveSeconds),
            simulatedRecoveryWarning: "Previous Restart settings were corrupted and reset."
        )
        let model = makeModel(store: store)
        XCTAssertEqual(model.previousTrackRestartSettings.threshold, .fiveSeconds)
        XCTAssertEqual(model.previousTrackRestartButtonTitle, "Previous Restart 5s")
        XCTAssertEqual(model.previousTrackRestartRecoveryWarningText, "Previous Restart settings were corrupted and reset.")
        model.dismissPreviousTrackRestartRecoveryWarning()
        XCTAssertNil(model.previousTrackRestartRecoveryWarningText)
    }

    func testPreviewTextAndHelpDescribeWhatPreviousWillDo() {
        let model = makeModel()
        XCTAssertEqual(model.previousTrackRestartPreviewText, "Previous would go to the previous track")
        engine.currentTime = 20
        model.touch()
        XCTAssertEqual(model.previousTrackRestartPreviewText, "Previous would restart Episode Two from the beginning")
        XCTAssertTrue(model.previousButtonHelp.hasPrefix("Restart this track when it is more than 3 sec in"))
        XCTAssertFalse(model.setPreviousTrackRestartThreshold(.threeSeconds))
        XCTAssertTrue(model.setPreviousTrackRestartThreshold(.tenSeconds))
        XCTAssertTrue(model.resetPreviousTrackRestartSettings())
        XCTAssertEqual(model.previousTrackRestartSettings, .standard)
    }

    func testMiniPlayerAndDrivingModePreviousRestartThroughTheSameAction() {
        let model = makeModel()
        model.togglePlayPause()
        engine.currentTime = 50
        XCTAssertTrue(model.miniPlayerPreviousTrack())
        XCTAssertEqual(model.currentTrack, second)
        XCTAssertEqual(engine.currentTime, 0)
        engine.currentTime = 50
        XCTAssertTrue(model.drivingModePreviousTrack())
        XCTAssertEqual(model.currentTrack, second)
        XCTAssertEqual(engine.currentTime, 0)
    }
}
