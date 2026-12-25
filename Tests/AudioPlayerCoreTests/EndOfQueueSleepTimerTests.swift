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

@MainActor
final class EndOfQueueSleepFailedTrackTests: XCTestCase {
    private func makeTrack(_ name: String) -> AudioTrack {
        AudioTrack(url: URL(fileURLWithPath: "/library/\(name).m4a"), title: name, duration: 100)
    }

    private func makeController(_ tracks: [AudioTrack], failing: [AudioTrack]) -> (PlaybackController, MockAudioEngine) {
        let engine = MockAudioEngine()
        for track in failing {
            engine.errorsByURL[track.url] = .cannotDecode
        }
        let controller = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: tracks[0].id),
            engine: engine
        )
        controller.analyzesSilenceOnLoad = false
        XCTAssertTrue(controller.loadCurrentTrack())
        controller.play()
        controller.startSleepTimerAtEndOfQueue()
        return (controller, engine)
    }

    func testQueueSleepSkipsACorruptedMiddleTrackAndKeepsPlayingTheRest() {
        let tracks = [makeTrack("one"), makeTrack("broken"), makeTrack("three")]
        let (controller, _) = makeController(tracks, failing: [tracks[1]])
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack?.id, tracks[2].id)
        XCTAssertTrue(controller.isPlaying)
        XCTAssertTrue(controller.sleepTimer.isActive)
        XCTAssertEqual(controller.sleepTimer.mode, .endOfQueue)
        XCTAssertEqual(controller.tracksLeftAfterCurrentInQueue, 0)
        controller.trackDidFinish()
        XCTAssertFalse(controller.isPlaying)
        XCTAssertFalse(controller.sleepTimer.isActive)
    }

    func testQueueSleepSkipsConsecutiveCorruptedTracksInShuffleOrder() {
        let tracks = [makeTrack("one"), makeTrack("two"), makeTrack("three"), makeTrack("four")]
        let (controller, engine) = makeController(tracks, failing: [])
        controller.setShuffleEnabled(true)
        let upcoming = controller.upcomingTrackIDs()
        XCTAssertEqual(upcoming.count, 3)
        for id in upcoming.prefix(2) {
            engine.errorsByURL[tracks.first { $0.id == id }!.url] = .fileNotFound
        }
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack?.id, upcoming[2])
        XCTAssertTrue(controller.isPlaying)
        XCTAssertTrue(controller.isSleepTimerWaitingForQueueEnd)
    }

    func testQueueSleepKeepsWaitingWhenAFailedTrackIsFollowedByMoreAndSkippingIsManual() {
        let tracks = [makeTrack("one"), makeTrack("broken"), makeTrack("three")]
        let (controller, _) = makeController(tracks, failing: [tracks[1]])
        controller.errorRecoveryPolicy = .manual
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack?.id, tracks[1].id)
        XCTAssertFalse(controller.isPlaying)
        XCTAssertTrue(controller.isSleepTimerWaitingForQueueEnd)
        XCTAssertEqual(controller.skipFailedTrack(), .recovered(trackID: tracks[2].id, skippedTrackIDs: [tracks[1].id]))
        XCTAssertTrue(controller.isPlaying)
        controller.trackDidFinish()
        XCTAssertFalse(controller.isPlaying)
        XCTAssertFalse(controller.sleepTimer.isActive)
    }

    func testQueueSleepEndsWhenTheOnlyRemainingTrackIsCorrupted() {
        let tracks = [makeTrack("one"), makeTrack("broken")]
        let (controller, _) = makeController(tracks, failing: [tracks[1]])
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack?.id, tracks[1].id)
        XCTAssertFalse(controller.isPlaying)
        XCTAssertFalse(controller.sleepTimer.isActive)
    }

    func testQueueSleepEndsWhenEveryRemainingTrackIsCorrupted() {
        let tracks = [makeTrack("one"), makeTrack("brokenA"), makeTrack("brokenB")]
        let (controller, _) = makeController(tracks, failing: [tracks[1], tracks[2]])
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack?.id, tracks[2].id)
        XCTAssertFalse(controller.isPlaying)
        XCTAssertFalse(controller.sleepTimer.isActive)
    }

    func testQueueSleepStopsSkippingFailedTracksAtTheFailureLimitAndKeepsWaiting() {
        let tracks = [makeTrack("one"), makeTrack("b1"), makeTrack("b2"), makeTrack("b3"), makeTrack("five")]
        let (controller, _) = makeController(tracks, failing: Array(tracks[1...3]))
        controller.errorRecoveryPolicy = ErrorRecoveryPolicy(automaticallySkipsToNextPlayableTrack: true, consecutiveFailureLimit: 2)
        controller.trackDidFinish()
        XCTAssertFalse(controller.isPlaying)
        XCTAssertTrue(controller.isSleepTimerWaitingForQueueEnd)
        XCTAssertGreaterThan(controller.tracksLeftAfterCurrentInQueue, 0)
    }

    func testQueueSleepSkipsATrackThatLoadsButCannotStart() {
        let tracks = [makeTrack("one"), makeTrack("silentStart"), makeTrack("three")]
        let engine = StartFailingOnceEngine(failingURL: tracks[1].url)
        let controller = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: tracks[0].id),
            engine: engine
        )
        controller.analyzesSilenceOnLoad = false
        XCTAssertTrue(controller.loadCurrentTrack())
        controller.play()
        controller.startSleepTimerAtEndOfQueue()
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack?.id, tracks[2].id)
        XCTAssertTrue(controller.isPlaying)
        XCTAssertTrue(controller.isSleepTimerWaitingForQueueEnd)
    }
}

@MainActor
final class StartFailingOnceEngine: AudioEngine {
    private let base = MockAudioEngine()
    private let failingURL: URL

    init(failingURL: URL) {
        self.failingURL = failingURL
    }

    private var loadedURL: URL?

    var isLoaded: Bool { base.isLoaded }
    var isPlaying: Bool { base.isPlaying }
    var duration: TimeInterval { base.duration }
    var currentTime: TimeInterval {
        get { base.currentTime }
        set { base.currentTime = newValue }
    }
    var rate: Float {
        get { base.rate }
        set { base.rate = newValue }
    }
    var volume: Float {
        get { base.volume }
        set { base.volume = newValue }
    }
    var pan: Float {
        get { base.pan }
        set { base.pan = newValue }
    }

    func load(url: URL) throws {
        loadedURL = url
        try base.load(url: url)
    }

    func play() -> Bool {
        if loadedURL == failingURL { return false }
        return base.play()
    }

    func pause() { base.pause() }
    func stop() { base.stop() }
}
