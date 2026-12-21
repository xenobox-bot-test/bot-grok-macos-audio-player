import XCTest
@testable import AudioPlayerCore

@MainActor
final class PlaybackControllerEdgeCaseTests: XCTestCase {
    private var engine: MockAudioEngine!
    private var tracks: [AudioTrack] = []

    override func setUp() async throws {
        engine = MockAudioEngine()
        tracks = ["a", "b", "c"].map { AudioTrack(url: URL(fileURLWithPath: "/lib/\($0).mp3"), duration: 100) }
    }

    private func makeController(selected: Int? = 0) -> PlaybackController {
        let playlist = Playlist(tracks: tracks, currentTrackID: selected.map { tracks[$0].id })
        return PlaybackController(playlist: playlist, engine: engine)
    }

    func testSeekWhilePlayingKeepsPlayingStateAndPosition() {
        let controller = makeController()
        controller.play()
        XCTAssertTrue(controller.seek(to: 20))
        XCTAssertEqual(controller.state, .playing)
        XCTAssertEqual(controller.currentTime, 20)
        XCTAssertTrue(engine.isPlaying)
    }

    func testSeekWhilePausedKeepsPausedState() {
        let controller = makeController()
        controller.loadCurrentTrack()
        XCTAssertTrue(controller.seek(to: 33))
        XCTAssertEqual(controller.state, .paused)
        XCTAssertEqual(controller.currentTime, 33)
    }

    func testSeekWhileStoppedKeepsStoppedState() {
        let controller = makeController()
        controller.play()
        controller.stop()
        XCTAssertTrue(controller.seek(to: 12))
        XCTAssertEqual(controller.state, .stopped)
        XCTAssertEqual(controller.currentTime, 12)
    }

    func testSeekAfterFailureIsRejected() {
        let controller = makeController()
        engine.errorsByURL[tracks[0].url] = .cannotDecode
        controller.loadCurrentTrack()
        XCTAssertFalse(controller.seek(to: 5))
        XCTAssertEqual(controller.state, .failed(.corruptedFile))
    }

    func testSeekUsesEngineDurationRatherThanMetadataDuration() {
        let controller = makeController()
        engine.durationsByURL[tracks[0].url] = 50
        controller.loadCurrentTrack()
        controller.seek(to: 80)
        XCTAssertEqual(controller.currentTime, 50)
        XCTAssertEqual(controller.duration, 50)
    }

    func testLoadingAnotherTrackResetsPositionToStart() {
        let controller = makeController()
        controller.loadCurrentTrack()
        controller.seek(to: 40)
        controller.load(trackID: tracks[1].id)
        XCTAssertEqual(controller.currentTime, 0)
        XCTAssertEqual(controller.currentTrack, tracks[1])
    }

    func testRateSetBeforeAnyLoadAppliesWhenTrackLoads() {
        let controller = makeController()
        controller.setRate(1.5)
        controller.loadCurrentTrack()
        XCTAssertEqual(engine.rate, 1.5)
    }

    func testRateIsClampedInControllerAndEngineTogether() {
        let controller = makeController()
        controller.setRate(.nan)
        XCTAssertEqual(controller.rate.value, 1.0)
        XCTAssertEqual(engine.rate, 1.0)
        controller.setRate(-2)
        XCTAssertEqual(controller.rate.value, 0.5)
        XCTAssertEqual(engine.rate, 0.5)
    }

    func testRateSurvivesStopAndReplay() {
        let controller = makeController()
        controller.play()
        controller.setRate(1.25)
        controller.stop()
        controller.play()
        XCTAssertEqual(controller.rate.value, 1.25)
        XCTAssertEqual(engine.rate, 1.25)
    }

    func testPreviousWhilePlayingKeepsPlaying() {
        let controller = makeController(selected: 2)
        controller.play()
        XCTAssertEqual(controller.previous(), .moved(tracks[1]))
        XCTAssertEqual(controller.state, .playing)
    }

    func testNextAtEndOfQueueKeepsCurrentState() {
        let controller = makeController(selected: 2)
        controller.play()
        let loadsBefore = engine.loadedURLs.count
        XCTAssertEqual(controller.next(), .reachedBoundary)
        XCTAssertEqual(controller.state, .playing)
        XCTAssertEqual(engine.loadedURLs.count, loadsBefore)
    }

    func testNextFromNoSelectionStartsAtFirstTrack() {
        let controller = makeController(selected: nil)
        XCTAssertEqual(controller.next(), .moved(tracks[0]))
        XCTAssertEqual(controller.state, .paused)
    }

    func testPreviousFromNoSelectionStartsAtLastTrack() {
        let controller = makeController(selected: nil)
        XCTAssertEqual(controller.previous(), .moved(tracks[2]))
        XCTAssertEqual(controller.currentTrack, tracks[2])
    }

    func testNavigationOnEmptyPlaylistReachesBoundary() {
        let controller = PlaybackController(engine: engine)
        XCTAssertEqual(controller.next(), .reachedBoundary)
        XCTAssertEqual(controller.previous(), .reachedBoundary)
        XCTAssertFalse(controller.loadCurrentTrack())
        XCTAssertEqual(controller.state, .idle)
    }

    func testWrappingThroughWholeQueueReturnsToStart() {
        let controller = makeController()
        controller.wrapsAtBoundaries = true
        controller.loadCurrentTrack()
        controller.next()
        controller.next()
        XCTAssertEqual(controller.next(), .moved(tracks[0]))
        XCTAssertEqual(controller.previous(), .moved(tracks[2]))
    }

    func testTrackDidFinishDoesNotAdvanceAutomatically() {
        let controller = makeController()
        controller.play()
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack, tracks[0])
        XCTAssertEqual(controller.state, .stopped)
    }

    func testPlayAfterFinishRestartsSameTrack() {
        let controller = makeController()
        controller.play()
        controller.trackDidFinish()
        XCTAssertTrue(controller.play())
        XCTAssertEqual(controller.state, .playing)
        XCTAssertEqual(controller.currentTrack, tracks[0])
    }

    func testNothingLoadedEngineErrorMapsToUnknownFailure() {
        let controller = makeController()
        engine.errorsByURL[tracks[0].url] = .nothingLoaded
        XCTAssertFalse(controller.loadCurrentTrack())
        guard case .failed(.unknown) = controller.state else {
            return XCTFail("expected unknown failure, got \(controller.state)")
        }
    }

    func testRetryingSameTrackAfterFailureRecovers() {
        let controller = makeController()
        engine.errorsByURL[tracks[0].url] = .fileNotFound
        controller.loadCurrentTrack()
        XCTAssertEqual(controller.state, .failed(.fileNotFound))
        engine.errorsByURL[tracks[0].url] = nil
        XCTAssertTrue(controller.loadCurrentTrack())
        XCTAssertEqual(controller.state, .paused)
    }

    func testStopAfterFailureIsRejected() {
        let controller = makeController()
        engine.errorsByURL[tracks[0].url] = .unsupportedFormat
        controller.loadCurrentTrack()
        XCTAssertFalse(controller.stop())
        XCTAssertEqual(controller.state, .failed(.unsupportedFormat))
    }

    func testSetPlaylistStopsEngine() {
        let controller = makeController()
        controller.play()
        let stopsBefore = engine.stopCallCount
        controller.setPlaylist(Playlist())
        XCTAssertEqual(engine.stopCallCount, stopsBefore + 1)
        XCTAssertNil(controller.currentTrack)
        XCTAssertFalse(controller.play())
    }

    func testToggleFromStoppedStartsPlayback() {
        let controller = makeController()
        controller.play()
        controller.stop()
        XCTAssertTrue(controller.togglePlayPause())
        XCTAssertEqual(controller.state, .playing)
    }
}
