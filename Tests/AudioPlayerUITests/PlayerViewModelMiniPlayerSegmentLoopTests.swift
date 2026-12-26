import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelMiniPlayerSegmentLoopTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var track: AudioTrack!
    private var other: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = StubAudioEngine()
        track = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", duration: 300, kind: .podcast)
        other = AudioTrack(url: URL(fileURLWithPath: "/lib/other.m4a"), title: "Other", duration: 300, kind: .podcast)
        let chapters = [
            Chapter(trackID: track.id, title: "Intro", startTime: 0),
            Chapter(trackID: track.id, title: "Interview", startTime: 60),
            Chapter(trackID: track.id, title: "Outro", startTime: 180)
        ]
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track, other], currentTrackID: track.id),
            engine: engine
        )
        model = PlayerViewModel(library: [track, other], controller: controller, chapters: chapters)
    }

    private func play(at time: TimeInterval) {
        XCTAssertTrue(model.playFromLibrary(trackID: track.id))
        XCTAssertTrue(model.seek(to: time))
    }

    func testLoopButtonStartsIdleWithoutMarks() {
        XCTAssertEqual(model.miniPlayerSegmentLoopBadgeText, "A-B")
        XCTAssertFalse(model.miniPlayerSegmentLoopIsHighlighted)
        XCTAssertEqual(model.miniPlayerSegmentLoopRangeText, "No loop set")
        XCTAssertNil(model.miniPlayerSegmentLoopStatusText)
        XCTAssertFalse(model.canMarkMiniPlayerSegmentLoop)
    }

    func testSettingAAndBFromTheMiniPlayerStartsTheLoop() {
        play(at: 30)
        XCTAssertTrue(model.markMiniPlayerSegmentLoopStart())
        XCTAssertEqual(model.miniPlayerSegmentLoopBadgeText, "A Set")
        XCTAssertEqual(model.miniPlayerSegmentLoopStatusText, "A set at 0:30. Play on and set B to loop")
        XCTAssertTrue(model.canMarkMiniPlayerSegmentLoopEnd)
        XCTAssertTrue(model.seek(to: 75))
        XCTAssertTrue(model.markMiniPlayerSegmentLoopEnd())
        XCTAssertTrue(model.isMiniPlayerSegmentLoopActive)
        XCTAssertEqual(model.miniPlayerSegmentLoopBadgeText, "Loop")
        XCTAssertEqual(model.miniPlayerSegmentLoopRangeText, "A 0:30  B 1:15")
        XCTAssertEqual(model.miniPlayerSegmentLoopStatusText, "Looping 0:30 to 1:15")
        engine.currentTime = 75.2
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(model.currentTime, 30, accuracy: 0.001)
    }

    func testSettingBBeforeAExplainsThatAComesFirst() {
        play(at: 30)
        XCTAssertFalse(model.markMiniPlayerSegmentLoopEnd())
        XCTAssertEqual(model.miniPlayerSegmentLoopStatusText, "Set A before setting B")
    }

    func testSettingBTooCloseToAIsRejected() {
        play(at: 30)
        XCTAssertTrue(model.markMiniPlayerSegmentLoopStart())
        XCTAssertTrue(model.seek(to: 30.2))
        XCTAssertFalse(model.markMiniPlayerSegmentLoopEnd())
        XCTAssertFalse(model.isMiniPlayerSegmentLoopActive)
        XCTAssertEqual(model.miniPlayerSegmentLoopStatusText, "Move at least half a second past A before setting B")
    }

    func testLoopingTheLastFifteenSecondsRepeatsBackToFifteenSecondsAgo() {
        play(at: 100)
        XCTAssertTrue(model.loopMiniPlayerRecentSeconds(15))
        XCTAssertEqual(model.segmentLoop.start, 85)
        XCTAssertEqual(model.segmentLoop.end, 100)
        XCTAssertEqual(model.miniPlayerSegmentLoopStatusText, "Looping the last 15 seconds, 1:25 to 1:40")
        engine.currentTime = 100.1
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(model.currentTime, 85, accuracy: 0.001)
    }

    func testLoopingTheLastThirtySecondsNearTheStartBeginsAtZero() {
        play(at: 10)
        XCTAssertTrue(model.loopMiniPlayerRecentSeconds(30))
        XCTAssertEqual(model.segmentLoop.start, 0)
        XCTAssertEqual(model.segmentLoop.end, 10)
    }

    func testLoopingTheCurrentChapterJumpsToItsStartAndLoopsUntilTheNextChapter() {
        play(at: 90)
        XCTAssertTrue(model.canLoopMiniPlayerCurrentChapter)
        XCTAssertTrue(model.loopMiniPlayerCurrentChapter())
        XCTAssertEqual(model.currentTime, 60, accuracy: 0.001)
        XCTAssertEqual(model.segmentLoop.start, 60)
        XCTAssertEqual(model.segmentLoop.end, 180)
        XCTAssertEqual(model.miniPlayerSegmentLoopStatusText, "Looping chapter Interview, 1:00 to 3:00")
    }

    func testTurningTheLoopOffKeepsTheMarksAndStopsLoopingBack() {
        play(at: 100)
        XCTAssertTrue(model.loopMiniPlayerRecentSeconds(30))
        XCTAssertTrue(model.canToggleMiniPlayerSegmentLoop)
        XCTAssertTrue(model.setMiniPlayerSegmentLoopEnabled(false))
        XCTAssertFalse(model.isSegmentLoopActive)
        XCTAssertFalse(model.isMiniPlayerSegmentLoopSwitchOn)
        XCTAssertTrue(model.isMiniPlayerSegmentLoopPaused)
        XCTAssertEqual(model.miniPlayerSegmentLoopBadgeText, "Loop Off")
        XCTAssertEqual(model.miniPlayerSegmentLoopRangeText, "Paused, A 1:10  B 1:40")
        XCTAssertEqual(model.miniPlayerSegmentLoopStatusText, "Loop paused, 1:10 to 1:40")
        engine.currentTime = 100.5
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(model.currentTime, 100.5, accuracy: 0.001)
    }

    func testTurningTheLoopBackOnRestoresTheSameRange() {
        play(at: 100)
        XCTAssertTrue(model.loopMiniPlayerRecentSeconds(30))
        XCTAssertTrue(model.setMiniPlayerSegmentLoopEnabled(false))
        XCTAssertTrue(model.setMiniPlayerSegmentLoopEnabled(true))
        XCTAssertTrue(model.isSegmentLoopActive)
        XCTAssertEqual(model.segmentLoop.start, 70)
        XCTAssertEqual(model.segmentLoop.end, 100)
        XCTAssertEqual(model.miniPlayerSegmentLoopBadgeText, "Loop")
        XCTAssertEqual(model.miniPlayerSegmentLoopStatusText, "Loop resumed, 1:10 to 1:40")
    }

    func testSettingBWhilePausedContinuesFromThePausedA() {
        play(at: 40)
        XCTAssertTrue(model.markMiniPlayerSegmentLoopStart())
        XCTAssertTrue(model.seek(to: 80))
        XCTAssertTrue(model.markMiniPlayerSegmentLoopEnd())
        XCTAssertTrue(model.setMiniPlayerSegmentLoopEnabled(false))
        XCTAssertTrue(model.seek(to: 95))
        XCTAssertTrue(model.markMiniPlayerSegmentLoopEnd())
        XCTAssertEqual(model.segmentLoop.start, 40)
        XCTAssertEqual(model.segmentLoop.end, 95)
        XCTAssertFalse(model.isMiniPlayerSegmentLoopPaused)
    }

    func testClearingTheLoopRemovesActiveAndPausedMarks() {
        play(at: 100)
        XCTAssertTrue(model.loopMiniPlayerRecentSeconds(15))
        XCTAssertTrue(model.setMiniPlayerSegmentLoopEnabled(false))
        XCTAssertTrue(model.hasMiniPlayerSegmentLoopMarks)
        XCTAssertTrue(model.clearMiniPlayerSegmentLoop())
        XCTAssertFalse(model.hasMiniPlayerSegmentLoopMarks)
        XCTAssertEqual(model.miniPlayerSegmentLoopBadgeText, "A-B")
        XCTAssertEqual(model.miniPlayerSegmentLoopStatusText, "A-B loop cleared")
        XCTAssertFalse(model.clearMiniPlayerSegmentLoop())
        XCTAssertEqual(model.miniPlayerSegmentLoopStatusText, "No A-B loop is set")
    }

    func testJumpingToAMovesThePlayheadToTheLoopStart() {
        play(at: 100)
        XCTAssertTrue(model.loopMiniPlayerRecentSeconds(15))
        XCTAssertTrue(model.seek(to: 95))
        XCTAssertTrue(model.jumpToMiniPlayerSegmentLoopStart())
        XCTAssertEqual(model.currentTime, 85, accuracy: 0.001)
        XCTAssertEqual(model.miniPlayerSegmentLoopStatusText, "Jumped back to A at 1:25")
    }

    func testLoopStatusDisappearsAfterSwitchingToAnotherTrack() {
        play(at: 100)
        XCTAssertTrue(model.loopMiniPlayerRecentSeconds(15))
        XCTAssertNotNil(model.miniPlayerSegmentLoopStatusText)
        XCTAssertTrue(model.playFromLibrary(trackID: other.id))
        XCTAssertNil(model.miniPlayerSegmentLoopStatusText)
        XCTAssertEqual(model.miniPlayerSegmentLoopBadgeText, "A-B")
        XCTAssertFalse(model.hasMiniPlayerSegmentLoopMarks)
    }

    func testPausedLoopDoesNotFollowToAnotherTrack() {
        play(at: 100)
        XCTAssertTrue(model.loopMiniPlayerRecentSeconds(15))
        XCTAssertTrue(model.setMiniPlayerSegmentLoopEnabled(false))
        XCTAssertTrue(model.playFromLibrary(trackID: other.id))
        XCTAssertFalse(model.isMiniPlayerSegmentLoopPaused)
        XCTAssertFalse(model.canToggleMiniPlayerSegmentLoop)
        XCTAssertNil(model.miniPlayerSegmentLoopStatusText)
        XCTAssertEqual(model.miniPlayerSegmentLoopRangeText, "No loop set")
    }

    func testStatusHidesWhenTheLoopIsClearedOutsideTheMiniPlayer() {
        play(at: 100)
        XCTAssertTrue(model.loopMiniPlayerRecentSeconds(15))
        model.clearSegmentLoop()
        XCTAssertNil(model.miniPlayerSegmentLoopStatusText)
    }

    func testDismissingTheLoopStatusClearsIt() {
        play(at: 100)
        XCTAssertTrue(model.loopMiniPlayerRecentSeconds(15))
        model.dismissMiniPlayerSegmentLoopStatus()
        XCTAssertNil(model.miniPlayerSegmentLoopStatusText)
        XCTAssertTrue(model.isSegmentLoopActive)
    }

    func testLoopActionsWithoutALoadedTrackAskToPlayOne() {
        XCTAssertFalse(model.loopMiniPlayerRecentSeconds(15))
        XCTAssertEqual(model.miniPlayerSegmentLoopStatusText, "Play a track to set an A-B loop")
    }
}
