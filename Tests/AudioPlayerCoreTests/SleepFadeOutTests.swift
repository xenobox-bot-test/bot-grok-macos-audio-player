import XCTest
@testable import AudioPlayerCore

@MainActor
final class SleepFadeOutTests: XCTestCase {
    private func makeController(duration: TimeInterval = 100) -> (PlaybackController, MockAudioEngine) {
        let engine = MockAudioEngine()
        let track = AudioTrack(url: URL(fileURLWithPath: "/tmp/sleep-fade.wav"), title: "Fade", duration: duration)
        engine.durationsByURL[track.url] = duration
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track], currentTrackID: track.id),
            engine: engine
        )
        controller.analyzesSilenceOnLoad = false
        controller.play()
        return (controller, engine)
    }

    func testGainIsFullOutsideFadeWindow() {
        XCTAssertEqual(SleepFadeOut.gain(remaining: 10), 1)
        XCTAssertEqual(SleepFadeOut.gain(remaining: 60), 1)
    }

    func testGainFallsLinearlyInsideFadeWindow() {
        XCTAssertEqual(SleepFadeOut.gain(remaining: 5), 0.5, accuracy: 0.0001)
        XCTAssertEqual(SleepFadeOut.gain(remaining: 2.5), 0.25, accuracy: 0.0001)
    }

    func testGainIsSilentAtOrBelowZeroRemaining() {
        XCTAssertEqual(SleepFadeOut.gain(remaining: 0), 0)
        XCTAssertEqual(SleepFadeOut.gain(remaining: -3), 0)
    }

    func testGainIgnoresInvalidInputs() {
        XCTAssertEqual(SleepFadeOut.gain(remaining: .nan), 1)
        XCTAssertEqual(SleepFadeOut.gain(remaining: 5, fadeDuration: 0), 1)
        XCTAssertEqual(SleepFadeOut.gain(remaining: 5, fadeDuration: .infinity), 1)
    }

    func testRemainingTrackTimeAccountsForPlaybackRate() {
        XCTAssertEqual(SleepFadeOut.remainingTrackTime(currentTime: 80, duration: 100, rate: 2), 10, accuracy: 0.0001)
        XCTAssertEqual(SleepFadeOut.remainingTrackTime(currentTime: 95, duration: 100, rate: 0.5), 10, accuracy: 0.0001)
        XCTAssertEqual(SleepFadeOut.remainingTrackTime(currentTime: 120, duration: 100, rate: 1), 0)
    }

    func testRemainingTrackTimeIsInfiniteWithoutKnownDuration() {
        XCTAssertEqual(SleepFadeOut.remainingTrackTime(currentTime: 0, duration: 0, rate: 1), .infinity)
        XCTAssertEqual(SleepFadeOut.remainingTrackTime(currentTime: .nan, duration: 100, rate: 1), .infinity)
    }

    func testFadeOutIsOffByDefault() {
        let (controller, engine) = makeController()
        XCTAssertFalse(controller.isSleepFadeOutEnabled)
        controller.startSleepTimer(duration: 20)
        controller.advanceSleepTimer(by: 15)
        XCTAssertEqual(controller.sleepFadeGain, 1)
        XCTAssertEqual(engine.volume, 1)
    }

    func testCountdownFadeLowersOutputVolumeInLastSeconds() {
        let (controller, engine) = makeController()
        controller.setSleepFadeOut(enabled: true)
        controller.startSleepTimer(duration: 20)
        XCTAssertEqual(engine.volume, 1)
        controller.advanceSleepTimer(by: 15)
        XCTAssertEqual(controller.sleepFadeGain, 0.5, accuracy: 0.0001)
        XCTAssertEqual(engine.volume, 0.5, accuracy: 0.0001)
        XCTAssertTrue(controller.isSleepFadingOut)
        controller.advanceSleepTimer(by: 2.5)
        XCTAssertEqual(engine.volume, 0.25, accuracy: 0.0001)
    }

    func testCountdownExpirationPausesAndRestoresVolume() {
        let (controller, engine) = makeController()
        controller.setSleepFadeOut(enabled: true)
        controller.startSleepTimer(duration: 20)
        XCTAssertTrue(controller.advanceSleepTimer(by: 20))
        XCTAssertFalse(controller.isPlaying)
        XCTAssertEqual(controller.sleepFadeGain, 1)
        XCTAssertEqual(engine.volume, 1)
        XCTAssertFalse(controller.isSleepFadingOut)
    }

    func testCancelDuringFadeRestoresVolume() {
        let (controller, engine) = makeController()
        controller.setSleepFadeOut(enabled: true)
        controller.startSleepTimer(duration: 6)
        XCTAssertEqual(engine.volume, 0.6, accuracy: 0.0001)
        controller.cancelSleepTimer()
        XCTAssertEqual(engine.volume, 1)
        XCTAssertEqual(controller.sleepFadeGain, 1)
    }

    func testExtendDuringFadeRestoresVolumeWhenOutsideWindow() {
        let (controller, engine) = makeController()
        controller.setSleepFadeOut(enabled: true)
        controller.startSleepTimer(duration: 12)
        controller.advanceSleepTimer(by: 8)
        XCTAssertEqual(engine.volume, 0.4, accuracy: 0.0001)
        XCTAssertTrue(controller.extendSleepTimer(by: 300))
        XCTAssertEqual(engine.volume, 1)
    }

    func testTurningFadeOffDuringFadeRestoresVolume() {
        let (controller, engine) = makeController()
        controller.setSleepFadeOut(enabled: true)
        controller.startSleepTimer(duration: 5)
        XCTAssertEqual(engine.volume, 0.5, accuracy: 0.0001)
        controller.setSleepFadeOut(enabled: false)
        XCTAssertEqual(engine.volume, 1)
    }

    func testTurningFadeOnDuringLastSecondsStartsFadeImmediately() {
        let (controller, engine) = makeController()
        controller.startSleepTimer(duration: 8)
        XCTAssertEqual(engine.volume, 1)
        controller.setSleepFadeOut(enabled: true)
        XCTAssertEqual(engine.volume, 0.8, accuracy: 0.0001)
    }

    func testVolumeChangeDuringFadeKeepsFadeProportion() {
        let (controller, engine) = makeController()
        controller.setSleepFadeOut(enabled: true)
        controller.startSleepTimer(duration: 5)
        controller.setVolume(0.5)
        XCTAssertEqual(controller.volume, 0.5)
        XCTAssertEqual(engine.volume, 0.25, accuracy: 0.0001)
    }

    func testMutedPlaybackStaysSilentDuringFade() {
        let (controller, engine) = makeController()
        controller.setSleepFadeOut(enabled: true)
        controller.setMuted(true)
        controller.startSleepTimer(duration: 5)
        XCTAssertEqual(engine.volume, 0)
    }

    func testStartingShortTimerBeginsAlreadyFaded() {
        let (controller, engine) = makeController()
        controller.setSleepFadeOut(enabled: true)
        controller.startSleepTimer(duration: 3)
        XCTAssertEqual(engine.volume, 0.3, accuracy: 0.0001)
    }

    func testEndOfTrackFadeFollowsRemainingTrackTime() {
        let (controller, engine) = makeController(duration: 100)
        controller.setSleepFadeOut(enabled: true)
        controller.startSleepTimerAtEndOfTrack()
        controller.seek(to: 50)
        controller.tick(elapsed: 0.25)
        XCTAssertEqual(engine.volume, 1)
        controller.seek(to: 96)
        XCTAssertEqual(engine.volume, 0.4, accuracy: 0.0001)
    }

    func testEndOfTrackFadeUsesWallClockTimeAtDoubleSpeed() {
        let (controller, engine) = makeController(duration: 100)
        controller.setSleepFadeOut(enabled: true)
        controller.startSleepTimerAtEndOfTrack()
        controller.seek(to: 84)
        XCTAssertEqual(engine.volume, 1)
        controller.setRate(2)
        XCTAssertEqual(engine.volume, 0.8, accuracy: 0.0001)
    }

    func testEndOfTrackSleepStopRestoresVolume() {
        let (controller, engine) = makeController(duration: 100)
        controller.setSleepFadeOut(enabled: true)
        controller.startSleepTimerAtEndOfTrack()
        controller.seek(to: 98)
        XCTAssertEqual(engine.volume, 0.2, accuracy: 0.0001)
        controller.trackDidFinish()
        XCTAssertFalse(controller.sleepTimer.isActive)
        XCTAssertEqual(controller.sleepFadeGain, 1)
        XCTAssertEqual(engine.volume, 1)
    }

    func testSeekingBackOutOfEndOfTrackFadeRestoresVolume() {
        let (controller, engine) = makeController(duration: 100)
        controller.setSleepFadeOut(enabled: true)
        controller.startSleepTimerAtEndOfTrack()
        controller.seek(to: 95)
        XCTAssertEqual(engine.volume, 0.5, accuracy: 0.0001)
        controller.seek(to: 10)
        XCTAssertEqual(engine.volume, 1)
    }
}
