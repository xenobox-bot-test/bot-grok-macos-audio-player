import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelChapterSkipTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var track: AudioTrack!
    private var nextTrack: AudioTrack!
    private var store: InMemoryLibraryStore!
    private var model: PlayerViewModel!
    private var intro: Chapter!
    private var sponsor: Chapter!
    private var interview: Chapter!
    private var adBreak: Chapter!
    private var secondAd: Chapter!
    private var outro: Chapter!

    override func setUp() async throws {
        engine = StubAudioEngine()
        track = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", duration: 300, kind: .podcast)
        nextTrack = AudioTrack(url: URL(fileURLWithPath: "/lib/next.m4a"), title: "Next", duration: 300, kind: .podcast)
        intro = Chapter(trackID: track.id, title: "Intro", startTime: 0)
        sponsor = Chapter(trackID: track.id, title: "Sponsor Read", startTime: 60)
        interview = Chapter(trackID: track.id, title: "Interview", startTime: 120)
        adBreak = Chapter(trackID: track.id, title: "Ad Break", startTime: 200)
        secondAd = Chapter(trackID: track.id, title: "Second Ad", startTime: 230)
        outro = Chapter(trackID: track.id, title: "Outro", startTime: 260)
        store = InMemoryLibraryStore(tracks: [track, nextTrack])
        makeModel(chapters: [intro, sponsor, interview, adBreak, secondAd, outro])
    }

    private func makeModel(chapters: [Chapter]) {
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track, nextTrack], currentTrackID: track.id),
            engine: engine
        )
        model = PlayerViewModel(library: [track, nextTrack], controller: controller, chapters: chapters, libraryStore: store)
        model.selectQueueTrack(id: track.id)
    }

    private func startPlaying() {
        if !model.isPlaying {
            XCTAssertTrue(model.togglePlayPause())
        }
        XCTAssertTrue(model.isPlaying)
    }

    private func advancePlayback(to time: TimeInterval) {
        engine.currentTime = time
        model.refreshPlaybackProgress(elapsed: 0.25)
    }

    func testChapterIsNotSkippedUntilTheListenerMarksIt() {
        XCTAssertFalse(model.isChapterSkipped(sponsor))
        XCTAssertEqual(model.chapterSkipMenuTitle(sponsor), "Skip This Chapter")
        XCTAssertNil(model.skippedChapterCountText)
        startPlaying()
        advancePlayback(to: 61)
        XCTAssertEqual(engine.currentTime, 61)
        XCTAssertNil(model.chapterSkipStatus)
    }

    func testMarkingAChapterShowsTheSkippedBadgeCountAndSavesIt() {
        XCTAssertTrue(model.toggleChapterSkip(sponsor))
        XCTAssertTrue(model.isChapterSkipped(sponsor))
        XCTAssertEqual(model.chapterSkipMenuTitle(sponsor), "Stop Skipping This Chapter")
        XCTAssertEqual(model.chapterSkipButtonHelp(sponsor), "Stop skipping Sponsor Read")
        XCTAssertEqual(model.skippedChapterCountText, "1 skipped chapter")
        XCTAssertEqual(model.chapterSkipStatus, "Will skip Sponsor Read")
        XCTAssertEqual(store.loadSkippedChapters(), [SkippedChapterMark(chapter: sponsor)])
        XCTAssertTrue(model.toggleChapterSkip(adBreak))
        XCTAssertEqual(model.skippedChapterCountText, "2 skipped chapters")
    }

    func testUnmarkingAChapterLetsItPlayAgain() {
        XCTAssertTrue(model.toggleChapterSkip(sponsor))
        XCTAssertTrue(model.toggleChapterSkip(sponsor))
        XCTAssertFalse(model.isChapterSkipped(sponsor))
        XCTAssertEqual(model.chapterSkipStatus, "Will play Sponsor Read")
        XCTAssertTrue(store.loadSkippedChapters().isEmpty)
        startPlaying()
        advancePlayback(to: 70)
        XCTAssertEqual(engine.currentTime, 70)
    }

    func testPlaybackJumpsPastASkippedChapterToTheNextChapter() {
        XCTAssertTrue(model.toggleChapterSkip(sponsor))
        startPlaying()
        advancePlayback(to: 59)
        XCTAssertEqual(engine.currentTime, 59)
        advancePlayback(to: 60.2)
        XCTAssertEqual(engine.currentTime, 120)
        XCTAssertEqual(model.chapterSkipStatus, "Skipped Sponsor Read")
        XCTAssertEqual(model.chapterSkipCount, 1)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.activeChapter?.title, "Interview")
    }

    func testPlaybackJumpsPastTwoSkippedChaptersInARow() {
        XCTAssertTrue(model.toggleChapterSkip(adBreak))
        XCTAssertTrue(model.toggleChapterSkip(secondAd))
        startPlaying()
        advancePlayback(to: 205)
        XCTAssertEqual(engine.currentTime, 260)
        XCTAssertEqual(model.chapterSkipStatus, "Skipped Ad Break and 1 more chapter")
    }

    func testSkippedLastChapterFinishesTheTrack() {
        XCTAssertTrue(model.toggleChapterSkip(outro))
        startPlaying()
        advancePlayback(to: 270)
        XCTAssertEqual(model.chapterSkipStatus, "Skipped Outro and finished the track")
        XCTAssertEqual(model.chapterSkipCount, 1)
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.controller.finishedPlaybackCount, 1)
    }

    func testPausedPlaybackStaysInsideASkippedChapterUntilItPlays() {
        XCTAssertTrue(model.toggleChapterSkip(sponsor))
        engine.currentTime = 70
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(engine.currentTime, 70)
        startPlaying()
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(engine.currentTime, 120)
    }

    func testListenerWhoSeeksIntoASkippedChapterCanListenToIt() {
        XCTAssertTrue(model.toggleChapterSkip(sponsor))
        startPlaying()
        XCTAssertTrue(model.seek(to: 80))
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(engine.currentTime, 80)
        advancePlayback(to: 100)
        XCTAssertEqual(engine.currentTime, 100)
        advancePlayback(to: 121)
        XCTAssertEqual(engine.currentTime, 121)
        XCTAssertEqual(model.chapterSkipCount, 0)
    }

    func testJumpingToASkippedChapterFromTheChapterListPlaysIt() {
        XCTAssertTrue(model.toggleChapterSkip(sponsor))
        startPlaying()
        XCTAssertTrue(model.jump(toChapter: sponsor))
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(engine.currentTime, 60)
    }

    func testSkippedChapterIsSkippedAgainOnTheNextPassAfterLeavingIt() {
        XCTAssertTrue(model.toggleChapterSkip(sponsor))
        startPlaying()
        XCTAssertTrue(model.seek(to: 80))
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertTrue(model.seek(to: 10))
        model.refreshPlaybackProgress(elapsed: 0.25)
        advancePlayback(to: 62)
        XCTAssertEqual(engine.currentTime, 120)
        XCTAssertEqual(model.chapterSkipCount, 1)
    }

    func testMarkingTheChapterBeingPlayedSkipsItRightAway() {
        startPlaying()
        advancePlayback(to: 70)
        XCTAssertTrue(model.toggleChapterSkip(sponsor))
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(engine.currentTime, 120)
    }

    func testSegmentLoopInsideASkippedChapterIsNotInterrupted() {
        XCTAssertTrue(model.toggleChapterSkip(sponsor))
        startPlaying()
        engine.currentTime = 70
        XCTAssertTrue(model.markSegmentLoopStart())
        engine.currentTime = 90
        XCTAssertTrue(model.markSegmentLoopEnd())
        engine.currentTime = 75
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertTrue(model.segmentLoop.isActive)
        XCTAssertEqual(engine.currentTime, 75)
        XCTAssertEqual(model.chapterSkipCount, 0)
    }

    func testSkippedMarksComeBackWhenTheLibraryIsReopened() {
        XCTAssertTrue(model.toggleChapterSkip(sponsor))
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track, nextTrack], currentTrackID: track.id),
            engine: StubAudioEngine()
        )
        let reopened = PlayerViewModel(
            library: [track, nextTrack],
            controller: controller,
            chapters: [intro, sponsor, interview, adBreak, secondAd, outro],
            libraryStore: store
        )
        reopened.selectQueueTrack(id: track.id)
        XCTAssertTrue(reopened.isChapterSkipped(sponsor))
        XCTAssertEqual(reopened.skippedChapterCountText, "1 skipped chapter")
    }

    func testChapterOfAnotherTrackCannotBeMarkedFromTheCurrentTrack() {
        let foreign = Chapter(trackID: nextTrack.id, title: "Other", startTime: 5)
        XCTAssertFalse(model.toggleChapterSkip(foreign))
        XCTAssertTrue(model.skippedChapters.isEmpty)
    }

    func testSynchronizePlaybackAlsoSkipsMarkedChapters() {
        XCTAssertTrue(model.toggleChapterSkip(sponsor))
        startPlaying()
        engine.currentTime = 65
        model.synchronizePlayback(elapsed: 0.25)
        XCTAssertEqual(engine.currentTime, 120)
    }
}
