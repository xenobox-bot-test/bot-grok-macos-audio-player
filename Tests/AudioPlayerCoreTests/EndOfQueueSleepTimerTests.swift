import Foundation
import XCTest
@testable import AudioPlayerCore

@MainActor
final class EndOfQueueSleepTimerTests: XCTestCase {
    private func makeTrack(_ name: String) -> AudioTrack {
        AudioTrack(url: URL(fileURLWithPath: "/library/\(name).m4a"), title: name, duration: 100)
    }

    private func makeController(_ tracks: [AudioTrack], startingAt index: Int = 0) -> (PlaybackController, MockAudioEngine) {
        let engine = MockAudioEngine()
        let controller = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: tracks[index].id),
            engine: engine
        )
        controller.analyzesSilenceOnLoad = false
        XCTAssertTrue(controller.loadCurrentTrack())
        return (controller, engine)
    }

    func testStartingEndOfQueueRunsInQueueMode() {
        var timer = SleepTimer()
        timer.startAtEndOfQueue()
        XCTAssertTrue(timer.isActive)
        XCTAssertEqual(timer.mode, .endOfQueue)
    }

    func testQueueEndOnlyExpiresAnEndOfQueueTimer() {
        var timer = SleepTimer()
        timer.startAtEndOfTrack()
        XCTAssertFalse(timer.queueDidEnd())
        timer.startAtEndOfQueue()
        XCTAssertTrue(timer.queueDidEnd())
        XCTAssertEqual(timer.state, .expired)
    }

    func testTrackFinishDoesNotExpireAnEndOfQueueTimer() {
        var timer = SleepTimer()
        timer.startAtEndOfQueue()
        XCTAssertFalse(timer.trackDidFinish())
        XCTAssertTrue(timer.isActive)
    }

    func testQueueSleepContinuesToTheNextTrackWhenRepeatIsOff() {
        let tracks = [makeTrack("one"), makeTrack("two"), makeTrack("three")]
        let (controller, _) = makeController(tracks)
        controller.play()
        controller.startSleepTimerAtEndOfQueue()
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack?.id, tracks[1].id)
        XCTAssertTrue(controller.isPlaying)
        XCTAssertTrue(controller.sleepTimer.isActive)
        XCTAssertEqual(controller.tracksLeftAfterCurrentInQueue, 1)
    }

    func testQueueSleepPausesAfterTheLastTrackInTheQueue() {
        let tracks = [makeTrack("one"), makeTrack("two")]
        let (controller, _) = makeController(tracks)
        controller.play()
        controller.startSleepTimerAtEndOfQueue()
        controller.trackDidFinish()
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack?.id, tracks[1].id)
        XCTAssertFalse(controller.isPlaying)
        XCTAssertFalse(controller.sleepTimer.isActive)
    }

    func testQueueSleepDoesNotWrapAroundWhenRepeatAllIsOn() {
        let tracks = [makeTrack("one"), makeTrack("two")]
        let (controller, _) = makeController(tracks, startingAt: 1)
        controller.setRepeatMode(.all)
        controller.play()
        controller.startSleepTimerAtEndOfQueue()
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack?.id, tracks[1].id)
        XCTAssertFalse(controller.isPlaying)
        XCTAssertFalse(controller.sleepTimer.isActive)
    }

    func testQueueSleepDoesNotRepeatTheSameTrackWhenRepeatOneIsOn() {
        let tracks = [makeTrack("one"), makeTrack("two")]
        let (controller, _) = makeController(tracks, startingAt: 1)
        controller.setRepeatMode(.one)
        controller.play()
        controller.startSleepTimerAtEndOfQueue()
        controller.trackDidFinish()
        XCTAssertFalse(controller.isPlaying)
        XCTAssertFalse(controller.sleepTimer.isActive)
    }

    func testQueueSleepOnTheOnlyTrackStopsWhenItEnds() {
        let tracks = [makeTrack("solo")]
        let (controller, _) = makeController(tracks)
        controller.play()
        controller.startSleepTimerAtEndOfQueue()
        XCTAssertEqual(controller.tracksLeftAfterCurrentInQueue, 0)
        controller.trackDidFinish()
        XCTAssertFalse(controller.isPlaying)
        XCTAssertFalse(controller.sleepTimer.isActive)
    }

    func testQueueSleepFollowsShuffleOrderWithoutWrapping() {
        let tracks = [makeTrack("one"), makeTrack("two"), makeTrack("three")]
        let (controller, _) = makeController(tracks)
        controller.setShuffleEnabled(true)
        controller.setRepeatMode(.all)
        controller.play()
        controller.startSleepTimerAtEndOfQueue()
        var played: [UUID] = [tracks[0].id]
        for _ in 0..<2 {
            controller.trackDidFinish()
            XCTAssertTrue(controller.isPlaying)
            played.append(controller.currentTrack!.id)
        }
        XCTAssertEqual(Set(played), Set(tracks.map(\.id)))
        controller.trackDidFinish()
        XCTAssertFalse(controller.isPlaying)
        XCTAssertFalse(controller.sleepTimer.isActive)
    }

    func testFadeOutWaitsUntilTheLastQueueTrack() {
        let tracks = [makeTrack("one"), makeTrack("two")]
        let (controller, engine) = makeController(tracks)
        controller.setSleepFadeOut(enabled: true)
        controller.play()
        controller.startSleepTimerAtEndOfQueue()
        engine.currentTime = 97
        controller.updateSleepFade()
        XCTAssertFalse(controller.isSleepFadingOut)
        controller.trackDidFinish()
        engine.currentTime = 97
        controller.updateSleepFade()
        XCTAssertTrue(controller.isSleepFadingOut)
    }

    func testEndOfTrackSleepStillStopsAtTheCurrentTrack() {
        let tracks = [makeTrack("one"), makeTrack("two")]
        let (controller, _) = makeController(tracks)
        controller.setRepeatMode(.all)
        controller.play()
        controller.startSleepTimerAtEndOfTrack()
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack?.id, tracks[0].id)
        XCTAssertFalse(controller.isPlaying)
    }
}
