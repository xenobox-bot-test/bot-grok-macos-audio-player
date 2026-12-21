import XCTest
@testable import AudioPlayerCore

@MainActor
final class PlaybackControllerTests: XCTestCase {
    private var engine: MockAudioEngine!
    private var tracks: [AudioTrack] = []

    override func setUp() async throws {
        engine = MockAudioEngine()
        tracks = ["a", "b", "c"].map { AudioTrack(url: URL(fileURLWithPath: "/lib/\($0).mp3"), duration: 100) }
    }

    private func makeController(selectFirst: Bool = true) -> PlaybackController {
        let playlist = Playlist(tracks: tracks, currentTrackID: selectFirst ? tracks[0].id : nil)
        return PlaybackController(playlist: playlist, engine: engine)
    }

    func testStartsIdle() {
        let controller = makeController()
        XCTAssertEqual(controller.state, .idle)
        XCTAssertFalse(controller.isPlaying)
    }

    func testLoadSelectsTrackAndEndsPaused() {
        let controller = makeController()
        XCTAssertTrue(controller.load(trackID: tracks[1].id))
        XCTAssertEqual(controller.state, .paused)
        XCTAssertEqual(controller.currentTrack, tracks[1])
        XCTAssertEqual(engine.loadedURLs, [tracks[1].url])
    }

    func testLoadUnknownTrackFails() {
        let controller = makeController()
        XCTAssertFalse(controller.load(trackID: UUID()))
        XCTAssertEqual(controller.state, .idle)
        XCTAssertTrue(engine.loadedURLs.isEmpty)
    }

    func testPlayFromIdleLoadsCurrentTrackAndPlays() {
        let controller = makeController()
        XCTAssertTrue(controller.play())
        XCTAssertEqual(controller.state, .playing)
        XCTAssertTrue(controller.isPlaying)
        XCTAssertEqual(engine.loadedURLs, [tracks[0].url])
    }

    func testPlayWithoutSelectionOrTracksDoesNothing() {
        let controller = makeController(selectFirst: false)
        XCTAssertFalse(controller.play())
        XCTAssertEqual(controller.state, .idle)
    }

    func testPlayReportsEngineFailureButKeepsPlayingState() {
        let controller = makeController()
        engine.playResult = false
        XCTAssertFalse(controller.play())
        XCTAssertEqual(controller.state, .playing)
    }

    func testPauseAndResume() {
        let controller = makeController()
        controller.play()
        XCTAssertTrue(controller.pause())
        XCTAssertEqual(controller.state, .paused)
        XCTAssertEqual(engine.pauseCallCount, 1)
        XCTAssertTrue(controller.play())
        XCTAssertEqual(controller.state, .playing)
    }

    func testPauseWhileIdleIsRejected() {
        let controller = makeController()
        XCTAssertFalse(controller.pause())
        XCTAssertEqual(engine.pauseCallCount, 0)
    }

    func testTogglePlayPauseSwitchesBothWays() {
        let controller = makeController()
        XCTAssertTrue(controller.togglePlayPause())
        XCTAssertEqual(controller.state, .playing)
        XCTAssertTrue(controller.togglePlayPause())
        XCTAssertEqual(controller.state, .paused)
    }

    func testStopRewindsEngineAndKeepsTrack() {
        let controller = makeController()
        controller.play()
        engine.currentTime = 40
        XCTAssertTrue(controller.stop())
        XCTAssertEqual(controller.state, .stopped)
        XCTAssertEqual(controller.currentTime, 0)
        XCTAssertEqual(controller.currentTrack, tracks[0])
    }

    func testStopWhileIdleIsRejected() {
        let controller = makeController()
        XCTAssertFalse(controller.stop())
    }

    func testSeekMovesWithinDuration() {
        let controller = makeController()
        controller.loadCurrentTrack()
        XCTAssertTrue(controller.seek(to: 42))
        XCTAssertEqual(controller.currentTime, 42)
    }

    func testSeekClampsToTrackBounds() {
        let controller = makeController()
        controller.loadCurrentTrack()
        controller.seek(to: -10)
        XCTAssertEqual(controller.currentTime, 0)
        controller.seek(to: 500)
        XCTAssertEqual(controller.currentTime, 100)
        controller.seek(to: .infinity)
        XCTAssertEqual(controller.currentTime, 100)
        controller.seek(to: -.infinity)
        XCTAssertEqual(controller.currentTime, 0)
        controller.seek(to: .nan)
        XCTAssertEqual(controller.currentTime, 0)
    }

    func testSeekBeforeLoadingIsRejected() {
        let controller = makeController()
        XCTAssertFalse(controller.seek(to: 10))
    }

    func testSkipMovesRelativeToCurrentTimeAndClamps() {
        let controller = makeController()
        controller.loadCurrentTrack()
        controller.seek(to: 30)
        XCTAssertTrue(controller.skip(by: 15))
        XCTAssertEqual(controller.currentTime, 45)
        controller.skip(by: -60)
        XCTAssertEqual(controller.currentTime, 0)
        controller.skip(by: 1_000)
        XCTAssertEqual(controller.currentTime, 100)
        XCTAssertFalse(controller.skip(by: .nan))
    }

    func testSetRateClampsAndAppliesToEngine() {
        let controller = makeController()
        controller.loadCurrentTrack()
        controller.setRate(1.5)
        XCTAssertEqual(controller.rate.value, 1.5)
        XCTAssertEqual(engine.rate, 1.5)
        controller.setRate(4)
        XCTAssertEqual(controller.rate.value, 2.0)
        XCTAssertEqual(engine.rate, 2.0)
        controller.setRate(0.25)
        XCTAssertEqual(engine.rate, 0.5)
    }

    func testRatePersistsAcrossTrackLoads() {
        let controller = makeController()
        controller.loadCurrentTrack()
        controller.setRate(1.75)
        controller.next()
        XCTAssertEqual(engine.rate, 1.75)
    }

    func testNextWhilePausedLoadsNextTrackPaused() {
        let controller = makeController()
        controller.loadCurrentTrack()
        XCTAssertEqual(controller.next(), .moved(tracks[1]))
        XCTAssertEqual(controller.currentTrack, tracks[1])
        XCTAssertEqual(controller.state, .paused)
    }

    func testNextWhilePlayingKeepsPlaying() {
        let controller = makeController()
        controller.play()
        XCTAssertEqual(controller.next(), .moved(tracks[1]))
        XCTAssertEqual(controller.state, .playing)
    }

    func testNextAtEndStopsAtBoundaryUnlessWrapping() {
        let controller = makeController()
        controller.load(trackID: tracks[2].id)
        XCTAssertEqual(controller.next(), .reachedBoundary)
        XCTAssertEqual(controller.currentTrack, tracks[2])
        controller.wrapsAtBoundaries = true
        XCTAssertEqual(controller.next(), .moved(tracks[0]))
    }

    func testPreviousMovesBackAndStopsAtStartUnlessWrapping() {
        let controller = makeController()
        controller.load(trackID: tracks[1].id)
        XCTAssertEqual(controller.previous(), .moved(tracks[0]))
        XCTAssertEqual(controller.previous(), .reachedBoundary)
        controller.wrapsAtBoundaries = true
        XCTAssertEqual(controller.previous(), .moved(tracks[2]))
    }

    func testMissingFileMovesToFileNotFoundFailure() {
        let controller = makeController()
        engine.errorsByURL[tracks[0].url] = .fileNotFound
        XCTAssertFalse(controller.loadCurrentTrack())
        XCTAssertEqual(controller.state, .failed(.fileNotFound))
    }

    func testUnsupportedAndCorruptFilesMapToFailures() {
        let controller = makeController()
        engine.errorsByURL[tracks[0].url] = .unsupportedFormat
        controller.loadCurrentTrack()
        XCTAssertEqual(controller.state, .failed(.unsupportedFormat))
        engine.errorsByURL[tracks[0].url] = .cannotDecode
        controller.loadCurrentTrack()
        XCTAssertEqual(controller.state, .failed(.corruptedFile))
    }

    func testPlayIsRejectedAfterFailureUntilAnotherTrackLoads() {
        let controller = makeController()
        engine.errorsByURL[tracks[0].url] = .cannotDecode
        controller.loadCurrentTrack()
        XCTAssertFalse(controller.play())
        XCTAssertEqual(controller.state, .failed(.corruptedFile))
        XCTAssertEqual(controller.next(), .moved(tracks[1]))
        XCTAssertEqual(controller.state, .paused)
    }

    func testNextIntoBrokenTrackReportsFailure() {
        let controller = makeController()
        controller.loadCurrentTrack()
        engine.errorsByURL[tracks[1].url] = .fileNotFound
        XCTAssertEqual(controller.next(), .failed(.fileNotFound))
        XCTAssertEqual(controller.state, .failed(.fileNotFound))
        XCTAssertEqual(controller.currentTrack, tracks[1])
    }

    func testTrackDidFinishStopsPlayback() {
        let controller = makeController()
        controller.play()
        controller.trackDidFinish()
        XCTAssertEqual(controller.state, .stopped)
        XCTAssertEqual(controller.currentTime, 0)
    }

    func testTrackDidFinishWhilePausedIsIgnored() {
        let controller = makeController()
        controller.loadCurrentTrack()
        controller.trackDidFinish()
        XCTAssertEqual(controller.state, .paused)
    }

    func testSetPlaylistResetsState() {
        let controller = makeController()
        controller.play()
        controller.setPlaylist(Playlist(tracks: [tracks[2]], currentTrackID: tracks[2].id))
        XCTAssertEqual(controller.state, .idle)
        XCTAssertEqual(controller.currentTrack, tracks[2])
    }

    func testAppendAddsTrackToPlaylist() {
        let controller = PlaybackController(engine: engine)
        XCTAssertTrue(controller.append(tracks[0]))
        XCTAssertFalse(controller.append(tracks[0]))
        XCTAssertEqual(controller.playlist.count, 1)
    }

    func testPlaybackTimeClamping() {
        XCTAssertEqual(PlaybackTime.clamped(5, duration: 10), 5)
        XCTAssertEqual(PlaybackTime.clamped(-1, duration: 10), 0)
        XCTAssertEqual(PlaybackTime.clamped(11, duration: 10), 10)
        XCTAssertEqual(PlaybackTime.clamped(.nan, duration: 10), 0)
        XCTAssertEqual(PlaybackTime.clamped(3, duration: -4), 0)
    }
}
