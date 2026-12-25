import XCTest
@testable import AudioPlayerCore

@MainActor
final class SleepFadeOutOutroTrimTests: XCTestCase {
    private func makeController(duration: TimeInterval = 100) -> (PlaybackController, MockAudioEngine) {
        let engine = MockAudioEngine()
        let track = AudioTrack(url: URL(fileURLWithPath: "/tmp/sleep-fade-outro.wav"), title: "Outro", duration: duration)
        engine.durationsByURL[track.url] = duration
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track], currentTrackID: track.id),
            engine: engine
        )
        controller.analyzesSilenceOnLoad = false
        controller.play()
        controller.setSleepFadeOut(enabled: true)
        controller.startSleepTimerAtEndOfTrack()
        return (controller, engine)
    }

    func testEndOfTrackFadeFollowsOutroSkipPoint() {
        let (controller, engine) = makeController()
        controller.setShowTrim(introSeconds: 0, outroSeconds: 30)
        controller.seek(to: 60)
        XCTAssertEqual(engine.volume, 1)
        controller.seek(to: 65)
        XCTAssertEqual(engine.volume, 0.5, accuracy: 0.0001)
        XCTAssertTrue(controller.isSleepFadingOut)
        controller.seek(to: 68)
        XCTAssertEqual(engine.volume, 0.2, accuracy: 0.0001)
    }

    func testEndOfTrackFadeBeforeOutroSkipUsesWallClockAtDoubleSpeed() {
        let (controller, engine) = makeController()
        controller.setShowTrim(introSeconds: 0, outroSeconds: 30)
        controller.seek(to: 58)
        XCTAssertEqual(engine.volume, 1)
        controller.setRate(2)
        XCTAssertEqual(engine.volume, 0.6, accuracy: 0.0001)
    }

    func testShortOutroSkipStillFadesPartlyBeforeSkipping() {
        let (controller, engine) = makeController()
        controller.setShowTrim(introSeconds: 0, outroSeconds: 5)
        controller.seek(to: 92)
        XCTAssertEqual(engine.volume, 0.3, accuracy: 0.0001)
    }

    func testSeekingIntoOutroKeepsFadeRelativeToFileEnd() {
        let (controller, engine) = makeController()
        controller.setShowTrim(introSeconds: 0, outroSeconds: 30)
        controller.seek(to: 95)
        XCTAssertEqual(engine.volume, 0.5, accuracy: 0.0001)
        controller.seek(to: 80)
        XCTAssertEqual(engine.volume, 1)
    }

    func testActiveSegmentLoopKeepsFadeRelativeToFileEnd() {
        let (controller, engine) = makeController()
        controller.setShowTrim(introSeconds: 0, outroSeconds: 30)
        controller.seek(to: 10)
        XCTAssertTrue(controller.markSegmentLoopStart())
        controller.seek(to: 65)
        XCTAssertTrue(controller.markSegmentLoopEnd())
        XCTAssertTrue(controller.segmentLoop.isActive)
        controller.updateSleepFade()
        XCTAssertEqual(engine.volume, 1)
        controller.clearSegmentLoop()
        controller.updateSleepFade()
        XCTAssertEqual(engine.volume, 0.5, accuracy: 0.0001)
    }

    func testCountdownFadeIgnoresOutroSkipPoint() {
        let (controller, engine) = makeController()
        controller.setShowTrim(introSeconds: 0, outroSeconds: 30)
        controller.startSleepTimer(duration: 60)
        controller.seek(to: 65)
        XCTAssertEqual(engine.volume, 1)
    }
}
