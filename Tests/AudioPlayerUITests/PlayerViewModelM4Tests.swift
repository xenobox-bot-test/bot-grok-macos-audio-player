import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelM4Tests: XCTestCase {
    private func makeModel() -> (PlayerViewModel, StubAudioEngine, AudioTrack) {
        let engine = StubAudioEngine()
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", duration: 300, kind: .podcast)
        let controller = PlaybackController(playlist: Playlist(tracks: [track], currentTrackID: track.id), engine: engine)
        return (PlayerViewModel(library: [track], controller: controller), engine, track)
    }

    func testSleepTimerFromViewModelPausesOnExpiry() {
        let (model, engine, _) = makeModel()
        model.togglePlayPause()
        engine.currentTime = 80
        model.startSleepTimer(minutes: 1)
        XCTAssertEqual(model.sleepTimerRemainingText, "1:00")
        XCTAssertFalse(model.synchronizePlayback(elapsed: 30))
        XCTAssertEqual(model.sleepTimerRemainingText, "0:30")
        XCTAssertTrue(model.synchronizePlayback(elapsed: 30))
        XCTAssertEqual(model.state, .paused)
        XCTAssertEqual(model.currentTime, 80)
        XCTAssertNil(model.sleepTimerRemainingText)
    }

    func testExtendAndCancelSleepTimerFromViewModel() {
        let (model, _, _) = makeModel()
        model.startSleepTimer(minutes: 1)
        XCTAssertTrue(model.extendSleepTimer(byMinutes: 1))
        XCTAssertEqual(model.sleepTimer.remaining, 120)
        model.cancelSleepTimer()
        XCTAssertFalse(model.sleepTimer.isActive)
        XCTAssertFalse(model.extendSleepTimer(byMinutes: 1))
    }

    func testEndOfTrackSleepTimerTextAndCompletion() {
        let (model, _, _) = makeModel()
        model.togglePlayPause()
        model.startSleepTimerAtEndOfTrack()
        XCTAssertEqual(model.sleepTimerRemainingText, "End of track")
        model.controller.trackDidFinish()
        model.refresh()
        XCTAssertEqual(model.state, .stopped)
        XCTAssertNil(model.sleepTimerRemainingText)
    }

    func testSilenceSkippingToggleIsExposed() {
        let (model, _, _) = makeModel()
        XCTAssertFalse(model.isSilenceSkippingEnabled)
        model.setSilenceSkipping(enabled: true)
        XCTAssertTrue(model.isSilenceSkippingEnabled)
        model.controller.setSilenceRanges([SilenceRange(start: 10, end: 20)])
        model.togglePlayPause()
        model.seek(to: 12)
        model.synchronizePlayback(elapsed: 0.25)
        XCTAssertEqual(model.currentTime, 20)
        model.setSilenceSkipping(enabled: false)
        XCTAssertFalse(model.isSilenceSkippingEnabled)
    }

    func testSynchronizePlaybackUpdatesRevision() {
        let (model, _, _) = makeModel()
        let before = model.revision
        model.synchronizePlayback(elapsed: 0.25)
        XCTAssertEqual(model.revision, before + 1)
    }

    func testViewModelSavesResumePositionThroughController() {
        let engine = StubAudioEngine()
        let store = InMemoryResumePositionStore()
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), duration: 300)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track], currentTrackID: track.id),
            engine: engine,
            resumeStore: store
        )
        let model = PlayerViewModel(library: [track], controller: controller)
        model.togglePlayPause()
        model.seek(to: 90)
        model.saveResumePosition()
        XCTAssertEqual(store.position(for: track.id), 90)
    }
}
