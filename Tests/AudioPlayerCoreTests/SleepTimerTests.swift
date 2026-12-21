import XCTest
@testable import AudioPlayerCore

final class SleepTimerTests: XCTestCase {
    func testStartsInactive() {
        let timer = SleepTimer()
        XCTAssertEqual(timer.state, .inactive)
        XCTAssertFalse(timer.isActive)
    }

    func testCountdownExpiresAfterScheduledDuration() {
        var timer = SleepTimer()
        timer.start(minutes: 1)
        XCTAssertEqual(timer.remaining, 60)
        XCTAssertFalse(timer.advance(by: 30))
        XCTAssertEqual(timer.remaining, 30)
        XCTAssertTrue(timer.advance(by: 30))
        XCTAssertEqual(timer.state, .expired)
        XCTAssertEqual(timer.remaining, 0)
    }

    func testAdvanceBeyondRemainingClampsToZero() {
        var timer = SleepTimer()
        timer.start(duration: 10)
        XCTAssertTrue(timer.advance(by: 100))
        XCTAssertEqual(timer.remaining, 0)
    }

    func testInvalidDurationsLeaveTimerInactive() {
        var timer = SleepTimer()
        timer.start(duration: 0)
        XCTAssertEqual(timer.state, .inactive)
        timer.start(duration: -5)
        XCTAssertEqual(timer.state, .inactive)
        timer.start(duration: .nan)
        XCTAssertEqual(timer.state, .inactive)
    }

    func testAdvanceIgnoresNonPositiveOrInactiveTimer() {
        var timer = SleepTimer()
        XCTAssertFalse(timer.advance(by: 5))
        timer.start(duration: 10)
        XCTAssertFalse(timer.advance(by: 0))
        XCTAssertFalse(timer.advance(by: -3))
        XCTAssertFalse(timer.advance(by: .nan))
        XCTAssertEqual(timer.remaining, 10)
    }

    func testExtendAddsRemainingTime() {
        var timer = SleepTimer()
        timer.start(duration: 60)
        timer.advance(by: 50)
        XCTAssertTrue(timer.extend(by: 30))
        XCTAssertEqual(timer.remaining, 40)
        XCTAssertFalse(timer.extend(by: -1))
        XCTAssertFalse(timer.advance(by: 39))
        XCTAssertTrue(timer.advance(by: 1))
    }

    func testCancelStopsCountdown() {
        var timer = SleepTimer()
        timer.start(duration: 60)
        timer.cancel()
        XCTAssertEqual(timer.state, .inactive)
        XCTAssertFalse(timer.advance(by: 120))
        XCTAssertFalse(timer.extend(by: 10))
    }

    func testEndOfTrackModeExpiresOnlyWhenTrackFinishes() {
        var timer = SleepTimer()
        timer.startAtEndOfTrack()
        XCTAssertEqual(timer.mode, .endOfTrack)
        XCTAssertFalse(timer.advance(by: 10_000))
        XCTAssertTrue(timer.isActive)
        XCTAssertTrue(timer.trackDidFinish())
        XCTAssertEqual(timer.state, .expired)
        XCTAssertFalse(timer.trackDidFinish())
    }

    func testCountdownModeIgnoresTrackFinish() {
        var timer = SleepTimer()
        timer.start(duration: 60)
        XCTAssertFalse(timer.trackDidFinish())
        XCTAssertTrue(timer.isActive)
    }

    func testAcknowledgeExpirationResetsTimer() {
        var timer = SleepTimer()
        timer.start(duration: 1)
        timer.advance(by: 1)
        timer.acknowledgeExpiration()
        XCTAssertEqual(timer.state, .inactive)
    }
}

@MainActor
final class SleepTimerControllerTests: XCTestCase {
    private func makeController() -> (PlaybackController, MockAudioEngine, [AudioTrack]) {
        let engine = MockAudioEngine()
        let tracks = ["a", "b"].map { AudioTrack(url: URL(fileURLWithPath: "/lib/\($0).mp3"), duration: 100) }
        return (PlaybackController(playlist: Playlist(tracks: tracks, currentTrackID: tracks[0].id), engine: engine), engine, tracks)
    }

    func testCountdownExpiryPausesPlaybackAndKeepsPosition() {
        let (controller, engine, _) = makeController()
        controller.play()
        engine.currentTime = 25
        controller.startSleepTimer(minutes: 0.5)
        XCTAssertFalse(controller.advanceSleepTimer(by: 20))
        XCTAssertTrue(controller.isPlaying)
        XCTAssertTrue(controller.advanceSleepTimer(by: 10))
        XCTAssertEqual(controller.state, .paused)
        XCTAssertEqual(controller.currentTime, 25)
        XCTAssertEqual(controller.sleepTimer.state, .expired)
    }

    func testCancelledTimerDoesNotPause() {
        let (controller, _, _) = makeController()
        controller.play()
        controller.startSleepTimer(duration: 10)
        controller.cancelSleepTimer()
        XCTAssertFalse(controller.advanceSleepTimer(by: 20))
        XCTAssertTrue(controller.isPlaying)
    }

    func testExtendedTimerExpiresLater() {
        let (controller, _, _) = makeController()
        controller.play()
        controller.startSleepTimer(duration: 10)
        XCTAssertTrue(controller.extendSleepTimer(by: 10))
        XCTAssertFalse(controller.advanceSleepTimer(by: 15))
        XCTAssertTrue(controller.advanceSleepTimer(by: 5))
        XCTAssertEqual(controller.state, .paused)
    }

    func testEndOfTrackModeStopsAtFinishWithoutPausing() {
        let (controller, _, _) = makeController()
        controller.play()
        controller.startSleepTimerAtEndOfTrack()
        XCTAssertFalse(controller.advanceSleepTimer(by: 500))
        XCTAssertTrue(controller.isPlaying)
        controller.trackDidFinish()
        XCTAssertEqual(controller.state, .stopped)
        XCTAssertEqual(controller.sleepTimer.state, .inactive)
    }

    func testExpiryWhileAlreadyPausedKeepsPaused() {
        let (controller, _, _) = makeController()
        controller.loadCurrentTrack()
        controller.startSleepTimer(duration: 5)
        XCTAssertTrue(controller.advanceSleepTimer(by: 5))
        XCTAssertEqual(controller.state, .paused)
    }

    func testTickAdvancesSleepTimer() {
        let (controller, _, _) = makeController()
        controller.play()
        controller.startSleepTimer(duration: 2)
        XCTAssertFalse(controller.tick(elapsed: 1))
        XCTAssertTrue(controller.tick(elapsed: 1))
        XCTAssertEqual(controller.state, .paused)
    }
}
