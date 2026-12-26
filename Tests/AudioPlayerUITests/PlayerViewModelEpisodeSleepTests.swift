import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelEpisodeSleepTests: XCTestCase {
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

    func testStartingEpisodeSleepShowsHowManyEpisodesRemain() {
        XCTAssertTrue(model.startSleepTimerAfterEpisodes(3))
        XCTAssertTrue(model.isSleepTimerCountingEpisodes)
        XCTAssertEqual(model.sleepTimerRemainingText, "Stops after 3 episodes")
        XCTAssertEqual(model.menuBarPlayerSleepText, "Sleep timer: Stops after 3 episodes")
    }

    func testStatusCountsDownAsEpisodesFinish() {
        XCTAssertTrue(model.togglePlayPause())
        model.startSleepTimerAfterEpisodes(2)
        model.controller.trackDidFinish()
        XCTAssertEqual(model.currentTrack?.id, tracks[1].id)
        XCTAssertEqual(model.sleepTimerRemainingText, "Stops after this episode")
        XCTAssertTrue(model.isPlaying)
    }

    func testStatusClearsWhenTheEpisodeCountRunsOutAndPlaybackPauses() {
        XCTAssertTrue(model.togglePlayPause())
        model.startSleepTimerAfterEpisodes(2)
        model.controller.trackDidFinish()
        model.controller.trackDidFinish()
        XCTAssertEqual(model.currentTrack?.id, tracks[1].id)
        XCTAssertFalse(model.isPlaying)
        XCTAssertNil(model.sleepTimerRemainingText)
        XCTAssertFalse(model.isSleepTimerCountingEpisodes)
    }

    func testAddingAnEpisodeUpdatesTheStatus() {
        model.startSleepTimerAfterEpisodes(1)
        XCTAssertEqual(model.sleepTimerRemainingText, "Stops after this episode")
        XCTAssertTrue(model.canAddEpisodeToSleepTimer)
        XCTAssertTrue(model.addEpisodeToSleepTimer())
        XCTAssertEqual(model.sleepTimerRemainingText, "Stops after 2 episodes")
    }

    func testAddingAnEpisodeIsUnavailableWithoutAnEpisodeSleepTimer() {
        XCTAssertFalse(model.canAddEpisodeToSleepTimer)
        model.startSleepTimer(minutes: 15)
        XCTAssertFalse(model.canAddEpisodeToSleepTimer)
        XCTAssertFalse(model.addEpisodeToSleepTimer())
    }

    func testCancellingEpisodeSleepClearsTheStatus() {
        model.startSleepTimerAfterEpisodes(2)
        model.cancelSleepTimer()
        XCTAssertNil(model.sleepTimerRemainingText)
        XCTAssertFalse(model.canAddEpisodeToSleepTimer)
    }

    func testEpisodeSleepMenuOffersPresetCountsWithReadableTitles() {
        XCTAssertEqual(model.episodeSleepPresetCounts, [1, 2, 3, 5])
        XCTAssertEqual(model.episodeSleepMenuTitle(for: 1), "After this episode")
        XCTAssertEqual(model.episodeSleepMenuTitle(for: 5), "After 5 episodes")
    }

    func testInvalidEpisodeCountDoesNotStartEpisodeSleep() {
        XCTAssertFalse(model.startSleepTimerAfterEpisodes(0))
        XCTAssertNil(model.sleepTimerRemainingText)
    }
}
