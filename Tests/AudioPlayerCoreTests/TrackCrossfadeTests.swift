import XCTest
@testable import AudioPlayerCore

@MainActor
final class TrackCrossfadeTests: XCTestCase {
    private var engine: MockAudioEngine!
    private var first: AudioTrack!
    private var second: AudioTrack!

    override func setUp() async throws {
        engine = MockAudioEngine()
        first = AudioTrack(url: URL(fileURLWithPath: "/lib/first.m4a"), title: "First", duration: 100)
        second = AudioTrack(url: URL(fileURLWithPath: "/lib/second.m4a"), title: "Second", duration: 100)
    }

    private func makeController() -> PlaybackController {
        let controller = PlaybackController(
            playlist: Playlist(tracks: [first, second], currentTrackID: first.id),
            engine: engine
        )
        controller.loadCurrentTrack()
        return controller
    }

    func testCrossfadeIsOffByDefaultAndLeavesGainAtFull() {
        let crossfade = TrackCrossfade()
        XCTAssertFalse(crossfade.isEnabled)
        XCTAssertEqual(crossfade.length, .fourSeconds)
        XCTAssertEqual(crossfade.gain(remainingWallTime: 1, trackSeconds: 100, fadeOutSuppressed: false), 1)
    }

    func testFadeOutGainFallsLinearlyOverTheChosenLength() {
        var crossfade = TrackCrossfade()
        crossfade.setEnabled(true)
        XCTAssertEqual(crossfade.fadeOutGain(remainingWallTime: 4, trackSeconds: 100, suppressed: false), 1, accuracy: 0.001)
        XCTAssertEqual(crossfade.fadeOutGain(remainingWallTime: 2, trackSeconds: 100, suppressed: false), 0.5, accuracy: 0.001)
        XCTAssertEqual(crossfade.fadeOutGain(remainingWallTime: 1, trackSeconds: 100, suppressed: false), 0.25, accuracy: 0.001)
        XCTAssertEqual(crossfade.fadeOutGain(remainingWallTime: 0, trackSeconds: 100, suppressed: false), 0, accuracy: 0.001)
    }

    func testFadeOutIsSuppressedWhileALoopIsRunning() {
        var crossfade = TrackCrossfade()
        crossfade.setEnabled(true)
        XCTAssertEqual(crossfade.fadeOutGain(remainingWallTime: 1, trackSeconds: 100, suppressed: true), 1)
    }

    func testFadeLengthIsCappedAtHalfOfAShortTrack() {
        var crossfade = TrackCrossfade()
        crossfade.setEnabled(true)
        crossfade.setLength(.twelveSeconds)
        XCTAssertEqual(crossfade.fadeOutSeconds(trackSeconds: 10), 5)
        XCTAssertEqual(crossfade.fadeOutGain(remainingWallTime: 6, trackSeconds: 10, suppressed: false), 1, accuracy: 0.001)
        XCTAssertEqual(crossfade.fadeOutGain(remainingWallTime: 2.5, trackSeconds: 10, suppressed: false), 0.5, accuracy: 0.001)
    }

    func testFadeInRisesWhilePlayingAndCompletesAtFullGain() {
        var crossfade = TrackCrossfade()
        crossfade.setEnabled(true)
        crossfade.beginFadeIn(trackSeconds: 100)
        XCTAssertTrue(crossfade.isFadingIn)
        XCTAssertEqual(crossfade.fadeInGain, 0, accuracy: 0.001)
        crossfade.advanceFadeIn(by: 1, isPlaying: true)
        XCTAssertEqual(crossfade.fadeInGain, 0.25, accuracy: 0.001)
        crossfade.advanceFadeIn(by: 1, isPlaying: false)
        XCTAssertEqual(crossfade.fadeInGain, 0.25, accuracy: 0.001)
        crossfade.advanceFadeIn(by: 3, isPlaying: true)
        XCTAssertFalse(crossfade.isFadingIn)
        XCTAssertEqual(crossfade.fadeInGain, 1, accuracy: 0.001)
    }

    func testFadeInDoesNotStartWhenCrossfadeIsOff() {
        var crossfade = TrackCrossfade()
        crossfade.beginFadeIn(trackSeconds: 100)
        XCTAssertFalse(crossfade.isFadingIn)
    }

    func testTurningCrossfadeOffCancelsAFadeIn() {
        var crossfade = TrackCrossfade()
        crossfade.setEnabled(true)
        crossfade.beginFadeIn(trackSeconds: 100)
        crossfade.setEnabled(false)
        XCTAssertFalse(crossfade.isFadingIn)
        XCTAssertEqual(crossfade.fadeInGain, 1)
    }

    func testStoredLengthFallsBackToDefaultForUnknownValues() {
        XCTAssertEqual(TrackCrossfadeLength.stored(8), .eightSeconds)
        XCTAssertEqual(TrackCrossfadeLength.stored(7), .fourSeconds)
        XCTAssertEqual(TrackCrossfadeLength.twelveSeconds.title, "12 seconds")
    }

    func testControllerKeepsFullVolumeUntilTheCrossfadeWindow() {
        let controller = makeController()
        controller.setCrossfade(enabled: true)
        controller.play()
        controller.tick(elapsed: 4)
        XCTAssertEqual(controller.crossfadeGain, 1, accuracy: 0.001)
        XCTAssertFalse(controller.isCrossfadingIn)
        engine.currentTime = 90
        controller.tick(elapsed: 0.25)
        XCTAssertEqual(controller.crossfadeGain, 1, accuracy: 0.001)
    }

    func testControllerFadesOutNearTheEndOfTheTrack() {
        let controller = makeController()
        controller.setCrossfade(enabled: true)
        controller.play()
        controller.tick(elapsed: 4)
        engine.currentTime = 98
        controller.tick(elapsed: 0.25)
        XCTAssertTrue(controller.isCrossfadingOut)
        XCTAssertEqual(controller.crossfadeGain, 0.5, accuracy: 0.001)
        XCTAssertEqual(engine.volume, 0.5, accuracy: 0.001)
    }

    func testControllerDoesNotFadeOutWhenCrossfadeIsOff() {
        let controller = makeController()
        controller.play()
        engine.currentTime = 99
        controller.tick(elapsed: 0.25)
        XCTAssertFalse(controller.isCrossfadingOut)
        XCTAssertEqual(controller.crossfadeGain, 1, accuracy: 0.001)
    }

    func testFadeOutUsesWallClockTimeAtDoubleSpeed() {
        let controller = makeController()
        controller.setCrossfade(enabled: true)
        controller.setCrossfadeLength(.eightSeconds)
        controller.setRate(2)
        controller.play()
        controller.tick(elapsed: 8)
        XCTAssertTrue(controller.seek(to: 90))
        controller.tick(elapsed: 0.25)
        XCTAssertEqual(controller.crossfadeGain, 0.625, accuracy: 0.001)
    }

    func testNextTrackFadesInFromSilenceAfterAnAutomaticAdvance() {
        let controller = makeController()
        controller.setCrossfade(enabled: true)
        controller.setRepeatMode(.all)
        controller.play()
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack, second)
        XCTAssertTrue(controller.isPlaying)
        XCTAssertTrue(controller.isCrossfadingIn)
        XCTAssertEqual(engine.volume, 0, accuracy: 0.001)
        controller.tick(elapsed: 2)
        XCTAssertEqual(controller.crossfadeGain, 0.5, accuracy: 0.001)
        controller.tick(elapsed: 2)
        XCTAssertFalse(controller.isCrossfadingIn)
        XCTAssertEqual(controller.crossfadeGain, 1, accuracy: 0.001)
        XCTAssertEqual(engine.volume, 1, accuracy: 0.001)
    }

    func testManuallyChoosingTheNextTrackWhilePlayingFadesItIn() {
        let controller = makeController()
        controller.setCrossfade(enabled: true)
        controller.play()
        XCTAssertEqual(controller.next(), .moved(second))
        XCTAssertTrue(controller.isCrossfadingIn)
    }

    func testPausingHoldsTheFadeInUntilPlaybackResumes() {
        let controller = makeController()
        controller.setCrossfade(enabled: true)
        controller.play()
        controller.tick(elapsed: 1)
        controller.pause()
        controller.tick(elapsed: 5)
        XCTAssertEqual(controller.crossfadeGain, 0.25, accuracy: 0.001)
        controller.play()
        controller.tick(elapsed: 1)
        XCTAssertEqual(controller.crossfadeGain, 0.5, accuracy: 0.001)
    }

    func testSeekingDuringAFadeInRestoresFullVolume() {
        let controller = makeController()
        controller.setCrossfade(enabled: true)
        controller.play()
        XCTAssertTrue(controller.isCrossfadingIn)
        XCTAssertTrue(controller.seek(to: 20))
        XCTAssertFalse(controller.isCrossfadingIn)
        XCTAssertEqual(controller.crossfadeGain, 1, accuracy: 0.001)
    }

    func testTurningCrossfadeOffNearTheEndRestoresFullVolume() {
        let controller = makeController()
        controller.setCrossfade(enabled: true)
        controller.play()
        controller.tick(elapsed: 4)
        engine.currentTime = 99
        controller.tick(elapsed: 0.25)
        XCTAssertLessThan(controller.crossfadeGain, 1)
        controller.setCrossfade(enabled: false)
        XCTAssertEqual(controller.crossfadeGain, 1, accuracy: 0.001)
        XCTAssertEqual(engine.volume, 1, accuracy: 0.001)
    }

    func testCrossfadeGainMultipliesTheListenerVolume() {
        let controller = makeController()
        controller.setVolume(0.5)
        controller.setCrossfade(enabled: true)
        controller.play()
        controller.tick(elapsed: 4)
        engine.currentTime = 98
        controller.tick(elapsed: 0.25)
        XCTAssertEqual(engine.volume, 0.25, accuracy: 0.001)
    }

    func testSegmentLoopPreventsTheFadeOutAtTheTrackEnd() {
        let controller = makeController()
        controller.setCrossfade(enabled: true)
        controller.play()
        XCTAssertTrue(controller.seek(to: 90))
        XCTAssertTrue(controller.markSegmentLoopStart())
        XCTAssertTrue(controller.seek(to: 99))
        XCTAssertTrue(controller.markSegmentLoopEnd())
        controller.tick(elapsed: 0.25)
        XCTAssertFalse(controller.isCrossfadingOut)
        XCTAssertEqual(controller.crossfadeGain, 1, accuracy: 0.001)
    }
}
