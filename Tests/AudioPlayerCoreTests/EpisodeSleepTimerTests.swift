import Foundation
import XCTest
@testable import AudioPlayerCore

final class EpisodeSleepTimerModelTests: XCTestCase {
    func testStartingAfterEpisodesRunsInEpisodeCountMode() {
        var timer = SleepTimer()
        XCTAssertTrue(timer.startAfterEpisodes(3))
        XCTAssertTrue(timer.isActive)
        XCTAssertTrue(timer.isCountingEpisodes)
        XCTAssertEqual(timer.mode, .episodeCount)
        XCTAssertEqual(timer.remainingEpisodes, 3)
        XCTAssertEqual(timer.scheduledEpisodes, 3)
    }

    func testStartingAfterZeroEpisodesIsRejected() {
        var timer = SleepTimer()
        XCTAssertFalse(timer.startAfterEpisodes(0))
        XCTAssertFalse(timer.startAfterEpisodes(-2))
        XCTAssertFalse(timer.isActive)
    }

    func testEpisodeCountIsCappedAtTheMaximum() {
        var timer = SleepTimer()
        XCTAssertTrue(timer.startAfterEpisodes(500))
        XCTAssertEqual(timer.remainingEpisodes, EpisodeSleepCount.maximum)
    }

    func testEachFinishedEpisodeCountsDownUntilTheLastOneStops() {
        var timer = SleepTimer()
        timer.startAfterEpisodes(2)
        XCTAssertEqual(timer.episodeDidFinish(), .continuePlaying)
        XCTAssertEqual(timer.remainingEpisodes, 1)
        XCTAssertTrue(timer.isActive)
        XCTAssertEqual(timer.episodeDidFinish(), .stop)
        XCTAssertEqual(timer.state, .expired)
    }

    func testEpisodeFinishDoesNotTouchOtherSleepModes() {
        var timer = SleepTimer()
        timer.startAtEndOfQueue()
        XCTAssertEqual(timer.episodeDidFinish(), .notCounting)
        XCTAssertTrue(timer.isActive)
        XCTAssertFalse(timer.trackDidFinish())
    }

    func testTrackFinishDoesNotExpireAnEpisodeCountTimer() {
        var timer = SleepTimer()
        timer.startAfterEpisodes(2)
        XCTAssertFalse(timer.trackDidFinish())
        XCTAssertTrue(timer.isCountingEpisodes)
    }

    func testAddingAnEpisodeExtendsOnlyAnEpisodeCountTimer() {
        var timer = SleepTimer()
        timer.start(minutes: 10)
        XCTAssertFalse(timer.addEpisode())
        timer.startAfterEpisodes(1)
        XCTAssertTrue(timer.addEpisode())
        XCTAssertEqual(timer.remainingEpisodes, 2)
        timer.startAfterEpisodes(EpisodeSleepCount.maximum)
        XCTAssertFalse(timer.addEpisode())
    }

    func testSwitchingToAnotherSleepModeClearsTheEpisodeCount() {
        var timer = SleepTimer()
        timer.startAfterEpisodes(3)
        timer.startAtEndOfTrack()
        XCTAssertEqual(timer.remainingEpisodes, 0)
        XCTAssertFalse(timer.isCountingEpisodes)
    }

    func testCancellingClearsTheEpisodeCount() {
        var timer = SleepTimer()
        timer.startAfterEpisodes(3)
        timer.cancel()
        XCTAssertEqual(timer.remainingEpisodes, 0)
        XCTAssertFalse(timer.isActive)
    }

    func testEpisodeSleepTitlesReadNaturallyForOneAndMany() {
        XCTAssertEqual(EpisodeSleepCount.menuTitle(for: 1), "After this episode")
        XCTAssertEqual(EpisodeSleepCount.menuTitle(for: 3), "After 3 episodes")
        XCTAssertEqual(EpisodeSleepCount.statusText(remaining: 1), "Stops after this episode")
        XCTAssertEqual(EpisodeSleepCount.statusText(remaining: 2), "Stops after 2 episodes")
    }
}

@MainActor
final class EpisodeSleepTimerControllerTests: XCTestCase {
    private func makeTrack(_ name: String) -> AudioTrack {
        AudioTrack(url: URL(fileURLWithPath: "/library/\(name).m4a"), title: name, duration: 100)
    }

    private func makeController(_ tracks: [AudioTrack], startingAt index: Int = 0, failing: [AudioTrack] = []) -> (PlaybackController, MockAudioEngine) {
        let engine = MockAudioEngine()
        for track in failing {
            engine.errorsByURL[track.url] = .cannotDecode
        }
        let controller = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: tracks[index].id),
            engine: engine
        )
        controller.analyzesSilenceOnLoad = false
        XCTAssertTrue(controller.loadCurrentTrack())
        return (controller, engine)
    }

    func testEpisodeSleepContinuesToTheNextEpisodeUntilTheCountRunsOut() {
        let tracks = [makeTrack("one"), makeTrack("two"), makeTrack("three")]
        let (controller, _) = makeController(tracks)
        controller.play()
        XCTAssertTrue(controller.startSleepTimerAfterEpisodes(2))
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack?.id, tracks[1].id)
        XCTAssertTrue(controller.isPlaying)
        XCTAssertEqual(controller.sleepTimer.remainingEpisodes, 1)
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack?.id, tracks[1].id)
        XCTAssertFalse(controller.isPlaying)
        XCTAssertFalse(controller.sleepTimer.isActive)
    }

    func testAfterThisEpisodeStopsWhenTheCurrentEpisodeEnds() {
        let tracks = [makeTrack("one"), makeTrack("two")]
        let (controller, _) = makeController(tracks)
        controller.setRepeatMode(.all)
        controller.play()
        controller.startSleepTimerAfterEpisodes(1)
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack?.id, tracks[0].id)
        XCTAssertFalse(controller.isPlaying)
        XCTAssertFalse(controller.sleepTimer.isActive)
    }

    func testEpisodeSleepStopsEarlyWhenTheQueueRunsOut() {
        let tracks = [makeTrack("one"), makeTrack("two")]
        let (controller, _) = makeController(tracks)
        controller.play()
        controller.startSleepTimerAfterEpisodes(5)
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack?.id, tracks[1].id)
        XCTAssertTrue(controller.isPlaying)
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack?.id, tracks[1].id)
        XCTAssertFalse(controller.isPlaying)
        XCTAssertFalse(controller.sleepTimer.isActive)
    }

    func testEpisodeSleepDoesNotWrapAroundWhenRepeatAllIsOn() {
        let tracks = [makeTrack("one"), makeTrack("two")]
        let (controller, _) = makeController(tracks, startingAt: 1)
        controller.setRepeatMode(.all)
        controller.play()
        controller.startSleepTimerAfterEpisodes(3)
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack?.id, tracks[1].id)
        XCTAssertFalse(controller.isPlaying)
        XCTAssertFalse(controller.sleepTimer.isActive)
    }

    func testEpisodeSleepReplaysTheSameEpisodeWhenRepeatOneIsOn() {
        let tracks = [makeTrack("one"), makeTrack("two")]
        let (controller, _) = makeController(tracks)
        controller.setRepeatMode(.one)
        controller.play()
        controller.startSleepTimerAfterEpisodes(2)
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack?.id, tracks[0].id)
        XCTAssertTrue(controller.isPlaying)
        XCTAssertEqual(controller.sleepTimer.remainingEpisodes, 1)
        controller.trackDidFinish()
        XCTAssertFalse(controller.isPlaying)
        XCTAssertFalse(controller.sleepTimer.isActive)
    }

    func testEpisodeSleepSkipsACorruptedNextEpisodeAndKeepsCounting() {
        let tracks = [makeTrack("one"), makeTrack("broken"), makeTrack("three"), makeTrack("four")]
        let (controller, _) = makeController(tracks, failing: [tracks[1]])
        controller.play()
        controller.startSleepTimerAfterEpisodes(2)
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack?.id, tracks[2].id)
        XCTAssertTrue(controller.isPlaying)
        XCTAssertTrue(controller.isSleepTimerCountingEpisodes)
        XCTAssertEqual(controller.sleepTimer.remainingEpisodes, 1)
    }

    func testAddingAnEpisodeKeepsPlaybackGoingForOneMoreEpisode() {
        let tracks = [makeTrack("one"), makeTrack("two"), makeTrack("three")]
        let (controller, _) = makeController(tracks)
        controller.play()
        controller.startSleepTimerAfterEpisodes(1)
        XCTAssertTrue(controller.addEpisodeToSleepTimer())
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack?.id, tracks[1].id)
        XCTAssertTrue(controller.isPlaying)
        controller.trackDidFinish()
        XCTAssertFalse(controller.isPlaying)
        XCTAssertFalse(controller.sleepTimer.isActive)
    }

    func testCancellingEpisodeSleepLetsRepeatAllContinueNormally() {
        let tracks = [makeTrack("one"), makeTrack("two")]
        let (controller, _) = makeController(tracks)
        controller.setRepeatMode(.all)
        controller.play()
        controller.startSleepTimerAfterEpisodes(1)
        controller.cancelSleepTimer()
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack?.id, tracks[1].id)
        XCTAssertTrue(controller.isPlaying)
    }

    func testStartingWithAnInvalidEpisodeCountLeavesTheTimerUnchanged() {
        let tracks = [makeTrack("one")]
        let (controller, _) = makeController(tracks)
        controller.startSleepTimer(minutes: 15)
        XCTAssertFalse(controller.startSleepTimerAfterEpisodes(0))
        XCTAssertEqual(controller.sleepTimer.mode, .countdown)
        XCTAssertTrue(controller.sleepTimer.isActive)
    }
}
