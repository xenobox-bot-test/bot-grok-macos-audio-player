import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelMiniPlayerSkipTrimTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var episode: AudioTrack!
    private var nextEpisode: AudioTrack!
    private var otherShow: AudioTrack!
    private var plain: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = StubAudioEngine()
        episode = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", artist: "Host", album: "Daily Show", duration: 300, kind: .podcast)
        nextEpisode = AudioTrack(url: URL(fileURLWithPath: "/lib/episode2.m4a"), title: "Episode 2", artist: "Host", album: "Daily Show", duration: 300, kind: .podcast)
        otherShow = AudioTrack(url: URL(fileURLWithPath: "/lib/news.m4a"), title: "News", artist: "Host B", album: "Morning News", duration: 300, kind: .podcast)
        plain = AudioTrack(url: URL(fileURLWithPath: "/lib/plain.mp3"), title: "Plain", duration: 300, kind: .music)
        let tracks: [AudioTrack] = [episode, nextEpisode, otherShow, plain]
        let controller = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: episode.id),
            engine: engine
        )
        model = PlayerViewModel(library: tracks, controller: controller)
    }

    private func play(_ track: AudioTrack, at time: TimeInterval) {
        XCTAssertTrue(model.playFromLibrary(trackID: track.id))
        XCTAssertTrue(model.seek(to: time))
    }

    func testSkipTrimButtonStartsIdleWithTheSharedInterval() {
        XCTAssertEqual(model.miniPlayerSkipTrimBadgeText, "Skip")
        XCTAssertFalse(model.miniPlayerSkipTrimIsHighlighted)
        XCTAssertEqual(model.miniPlayerBackwardSkipSeconds, 15)
        XCTAssertEqual(model.miniPlayerForwardSkipSeconds, 15)
        XCTAssertEqual(model.miniPlayerSkipTrimSummaryText, "Back 15s, forward 15s")
        XCTAssertNil(model.miniPlayerSkipTrimStatusText)
    }

    func testSettingBackwardAndForwardSeparatelyChangesTheMiniPlayerSkipButtons() {
        play(episode, at: 100)
        XCTAssertTrue(model.setMiniPlayerSkipSeconds(5, direction: .backward))
        XCTAssertTrue(model.setMiniPlayerSkipSeconds(30, direction: .forward))
        XCTAssertEqual(model.miniPlayerBackwardSkipSeconds, 5)
        XCTAssertEqual(model.miniPlayerForwardSkipSeconds, 30)
        XCTAssertEqual(model.miniPlayerBackwardSymbolName, "gobackward")
        XCTAssertEqual(model.miniPlayerForwardSymbolName, "goforward.30")
        XCTAssertEqual(model.miniPlayerSkipTrimBadgeText, "-5/+30")
        XCTAssertTrue(model.miniPlayerSkipTrimIsHighlighted)
        XCTAssertTrue(model.miniPlayerSkipForward())
        XCTAssertEqual(model.currentTime, 130, accuracy: 0.01)
        XCTAssertTrue(model.miniPlayerSkipBackward())
        XCTAssertEqual(model.currentTime, 125, accuracy: 0.01)
        XCTAssertEqual(model.miniPlayerSkipTrimStatusText, "Mini Player skips forward 30 seconds")
    }

    func testChoosingTheCurrentSkipSecondsAgainDoesNothing() {
        XCTAssertFalse(model.setMiniPlayerSkipSeconds(15, direction: .backward))
        XCTAssertFalse(model.setMiniPlayerSkipSeconds(20, direction: .forward))
        XCTAssertNil(model.miniPlayerSkipTrimStatusText)
    }

    func testSharedSkipIntervalPickerClearsDirectionalSkipSeconds() {
        XCTAssertTrue(model.setMiniPlayerSkipSeconds(45, direction: .backward))
        XCTAssertTrue(model.canResetMiniPlayerSkipToSharedInterval)
        model.setMiniPlayerSkipInterval(.thirty)
        XCTAssertEqual(model.miniPlayerBackwardSkipSeconds, 30)
        XCTAssertEqual(model.miniPlayerForwardSkipSeconds, 30)
        XCTAssertFalse(model.canResetMiniPlayerSkipToSharedInterval)
    }

    func testResettingSkipButtonsReturnsToTheSharedInterval() {
        XCTAssertTrue(model.setMiniPlayerSkipSeconds(60, direction: .forward))
        XCTAssertTrue(model.resetMiniPlayerSkipToSharedInterval())
        XCTAssertEqual(model.miniPlayerForwardSkipSeconds, 15)
        XCTAssertEqual(model.miniPlayerSkipTrimStatusText, "Skip buttons use the shared Mini Player skip interval again")
        XCTAssertFalse(model.resetMiniPlayerSkipToSharedInterval())
    }

    func testIntroAndOutroPresetsTrimTheCurrentShowAndPreviewTheRange() {
        play(episode, at: 0)
        XCTAssertEqual(model.miniPlayerPlayableRangeText, "Plays the whole episode, 5:00 long")
        XCTAssertTrue(model.setMiniPlayerIntroSkip(30))
        XCTAssertEqual(model.miniPlayerSkipTrimStatusText, "Intro skip set to 0:30 for this show")
        XCTAssertTrue(model.setMiniPlayerOutroSkip(60))
        XCTAssertEqual(model.miniPlayerSkipTrimStatusText, "Outro skip set to the last 1:00 for this show")
        XCTAssertEqual(model.currentShowIntroSeconds, 30)
        XCTAssertEqual(model.currentShowOutroSeconds, 60)
        XCTAssertTrue(model.isMiniPlayerIntroPresetSelected(30))
        XCTAssertTrue(model.isMiniPlayerOutroPresetSelected(60))
        XCTAssertEqual(model.miniPlayerPlayableRangeText, "Plays 0:30 to 4:00, 3:30 of 5:00")
        XCTAssertEqual(model.miniPlayerSkipTrimBadgeText, "-15/+15 I 0:30 O 1:00")
        XCTAssertEqual(model.controller.introSkipSeconds, 30)
        XCTAssertEqual(model.controller.outroSkipSeconds, 60)
    }

    func testSettingIntroToNowAndOutroFromNowUsesThePlaybackPosition() {
        play(episode, at: 42)
        XCTAssertTrue(model.canSetMiniPlayerIntroToNow)
        XCTAssertTrue(model.setMiniPlayerIntroSkipToNow())
        XCTAssertEqual(model.currentShowIntroSeconds, 42)
        XCTAssertTrue(model.seek(to: 250))
        XCTAssertTrue(model.canSetMiniPlayerOutroFromNow)
        XCTAssertTrue(model.setMiniPlayerOutroSkipFromNow())
        XCTAssertEqual(model.currentShowOutroSeconds, 50)
        XCTAssertEqual(model.miniPlayerPlayableRangeText, "Plays 0:42 to 4:10, 3:28 of 5:00")
    }

    func testIntroToNowIsUnavailableAtTheStart() {
        play(episode, at: 0)
        XCTAssertFalse(model.canSetMiniPlayerIntroToNow)
        XCTAssertFalse(model.setMiniPlayerIntroSkipToNow())
        XCTAssertEqual(model.currentShowIntroSeconds, 0)
    }

    func testClearingIntroOutroAndBothRemovesTheShowTrim() {
        play(episode, at: 0)
        XCTAssertTrue(model.setMiniPlayerIntroSkip(15))
        XCTAssertTrue(model.setMiniPlayerOutroSkip(30))
        XCTAssertTrue(model.canClearMiniPlayerIntroSkip)
        XCTAssertTrue(model.clearMiniPlayerIntroSkip())
        XCTAssertEqual(model.miniPlayerSkipTrimStatusText, "Intro skip cleared for this show")
        XCTAssertEqual(model.currentShowIntroSeconds, 0)
        XCTAssertEqual(model.currentShowOutroSeconds, 30)
        XCTAssertTrue(model.clearMiniPlayerOutroSkip())
        XCTAssertEqual(model.miniPlayerSkipTrimStatusText, "Outro skip cleared for this show")
        XCTAssertFalse(model.currentShowHasTrim)
        XCTAssertTrue(model.setMiniPlayerIntroSkip(10))
        XCTAssertTrue(model.setMiniPlayerOutroSkip(20))
        XCTAssertTrue(model.clearMiniPlayerTrim())
        XCTAssertEqual(model.miniPlayerSkipTrimStatusText, "Intro and outro skip cleared for this show")
        XCTAssertFalse(model.canClearMiniPlayerTrim)
        XCTAssertEqual(model.miniPlayerPlayableRangeText, "Plays the whole episode, 5:00 long")
    }

    func testTrimFollowsTheShowAcrossItsEpisodesAndNotAnotherShow() {
        play(episode, at: 0)
        XCTAssertTrue(model.setMiniPlayerIntroSkip(20))
        play(nextEpisode, at: 0)
        XCTAssertEqual(model.currentShowIntroSeconds, 20)
        play(otherShow, at: 0)
        XCTAssertEqual(model.currentShowIntroSeconds, 0)
        XCTAssertEqual(model.miniPlayerSkipTrimTitle, "Skip and Trim for Morning News")
    }

    func testTrackWithoutAShowCannotSetTrim() {
        play(plain, at: 10)
        XCTAssertFalse(model.miniPlayerCanEditTrim)
        XCTAssertEqual(model.miniPlayerTrimUnavailableText, "This track has no show, so intro and outro skip are unavailable")
        XCTAssertFalse(model.setMiniPlayerIntroSkip(15))
    }

    func testSkipTrimStatusHidesAfterSwitchingToAnotherTrack() {
        play(episode, at: 0)
        XCTAssertTrue(model.setMiniPlayerIntroSkip(30))
        XCTAssertEqual(model.miniPlayerSkipTrimStatusText, "Intro skip set to 0:30 for this show")
        play(otherShow, at: 0)
        XCTAssertNil(model.miniPlayerSkipTrimStatusText)
    }

    func testDismissingTheSkipTrimStatusClearsIt() {
        play(episode, at: 100)
        XCTAssertTrue(model.setMiniPlayerSkipSeconds(10, direction: .backward))
        XCTAssertEqual(model.miniPlayerSkipTrimStatusText, "Mini Player skips back 10 seconds")
        model.dismissMiniPlayerSkipTrimStatus()
        XCTAssertNil(model.miniPlayerSkipTrimStatusText)
    }

    func testPlayableRangeWaitsUntilTheEpisodeIsLoaded() {
        XCTAssertEqual(model.currentTrack?.id, episode.id)
        XCTAssertEqual(model.miniPlayerPlayableRangeText, "Play this episode to preview the part that plays")
    }


    func testIntroToNowInsideTheOutroIsRejectedAndKeepsTheTrim() {
        play(episode, at: 0)
        XCTAssertTrue(model.setMiniPlayerOutroSkip(60))
        XCTAssertTrue(model.seek(to: 250))
        XCTAssertTrue(model.canSetMiniPlayerIntroToNow)
        XCTAssertFalse(model.setMiniPlayerIntroSkipToNow())
        XCTAssertEqual(model.currentShowIntroSeconds, 0)
        XCTAssertEqual(model.currentShowOutroSeconds, 60)
        XCTAssertEqual(model.miniPlayerSkipTrimStatusText, "Intro skip of 4:10 would overlap the outro skip, so it was not changed")
        XCTAssertEqual(model.miniPlayerPlayableRangeText, "Plays 0:00 to 4:00, 4:00 of 5:00")
    }

    func testOutroFromNowBeforeTheIntroEndsIsRejectedAndKeepsTheTrim() {
        play(episode, at: 0)
        XCTAssertTrue(model.setMiniPlayerIntroSkip(120))
        XCTAssertTrue(model.seek(to: 100))
        XCTAssertTrue(model.canSetMiniPlayerOutroFromNow)
        XCTAssertFalse(model.setMiniPlayerOutroSkipFromNow())
        XCTAssertEqual(model.currentShowIntroSeconds, 120)
        XCTAssertEqual(model.currentShowOutroSeconds, 0)
        XCTAssertEqual(model.miniPlayerSkipTrimStatusText, "Outro skip of 3:20 would overlap the intro skip, so it was not changed")
    }

    func testIntroPresetThatOverlapsTheOutroIsRejected() {
        play(episode, at: 0)
        XCTAssertTrue(model.seek(to: 100))
        XCTAssertTrue(model.setMiniPlayerOutroSkipFromNow())
        XCTAssertEqual(model.currentShowOutroSeconds, 200)
        XCTAssertFalse(model.setMiniPlayerIntroSkip(120))
        XCTAssertEqual(model.currentShowIntroSeconds, 0)
        XCTAssertEqual(model.miniPlayerSkipTrimStatusText, "Intro skip of 2:00 would overlap the outro skip, so it was not changed")
        XCTAssertTrue(model.setMiniPlayerIntroSkip(90))
        XCTAssertEqual(model.currentShowIntroSeconds, 90)
    }

    func testOutroPresetThatOverlapsTheIntroIsRejected() {
        play(episode, at: 0)
        XCTAssertTrue(model.seek(to: 200))
        XCTAssertTrue(model.setMiniPlayerIntroSkipToNow())
        XCTAssertEqual(model.currentShowIntroSeconds, 200)
        XCTAssertFalse(model.setMiniPlayerOutroSkip(120))
        XCTAssertEqual(model.currentShowOutroSeconds, 0)
        XCTAssertEqual(model.miniPlayerSkipTrimStatusText, "Outro skip of 2:00 would overlap the intro skip, so it was not changed")
    }

    func testClearingTrimStillWorksAfterARejectedChange() {
        play(episode, at: 0)
        XCTAssertTrue(model.seek(to: 100))
        XCTAssertTrue(model.setMiniPlayerOutroSkipFromNow())
        XCTAssertFalse(model.setMiniPlayerIntroSkip(120))
        XCTAssertTrue(model.clearMiniPlayerTrim())
        XCTAssertFalse(model.currentShowHasTrim)
    }
}
