import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelEndOfQueueSleepTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = StubAudioEngine()
        tracks = ["First", "Second", "Third"].map {
            AudioTrack(url: URL(fileURLWithPath: "/lib/\($0).m4a"), title: $0, duration: 300, kind: .podcast)
        }
        let controller = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: tracks[0].id),
            engine: engine
        )
        model = PlayerViewModel(library: tracks, controller: controller)
        model.selectQueueTrack(id: tracks[0].id)
    }

    func testStartingEndOfQueueShowsHowManyTracksFollow() {
        model.startSleepTimerAtEndOfQueue()
        XCTAssertEqual(model.sleepTimer.mode, .endOfQueue)
        XCTAssertEqual(model.sleepTimerRemainingText, "End of queue, 2 tracks after this")
    }

    func testStatusCountsDownAsQueueTracksFinish() {
        XCTAssertTrue(model.togglePlayPause())
        model.startSleepTimerAtEndOfQueue()
        model.controller.trackDidFinish()
        XCTAssertEqual(model.currentTrack?.id, tracks[1].id)
        XCTAssertEqual(model.sleepTimerRemainingText, "End of queue, 1 track after this")
        model.controller.trackDidFinish()
        XCTAssertEqual(model.sleepTimerRemainingText, "End of queue")
        XCTAssertTrue(model.isPlaying)
    }

    func testStatusClearsWhenTheQueueEndsAndPlaybackPauses() {
        XCTAssertTrue(model.togglePlayPause())
        model.startSleepTimerAtEndOfQueue()
        for _ in 0..<3 {
            model.controller.trackDidFinish()
        }
        XCTAssertEqual(model.currentTrack?.id, tracks[2].id)
        XCTAssertFalse(model.isPlaying)
        XCTAssertNil(model.sleepTimerRemainingText)
    }

    func testCancellingEndOfQueueSleepLetsTheQueueStopNormally() {
        XCTAssertTrue(model.togglePlayPause())
        model.startSleepTimerAtEndOfQueue()
        model.cancelSleepTimer()
        XCTAssertNil(model.sleepTimerRemainingText)
        model.controller.trackDidFinish()
        XCTAssertEqual(model.currentTrack?.id, tracks[0].id)
        XCTAssertFalse(model.isPlaying)
    }

    func testSwitchingToEndOfTrackReplacesEndOfQueue() {
        model.startSleepTimerAtEndOfQueue()
        model.startSleepTimerAtEndOfTrack()
        XCTAssertEqual(model.sleepTimerRemainingText, "End of track")
    }
}
