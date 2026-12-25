import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelChapterRemainingTests: XCTestCase {
    private var track: AudioTrack!
    private var model: PlayerViewModel!
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeModel(withChapters: Bool = true, album: String? = nil) {
        track = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", album: album, duration: 300, kind: .podcast)
        let chapters = withChapters ? [
            Chapter(trackID: track.id, title: "Intro", startTime: 0),
            Chapter(trackID: track.id, title: "Main Topic", startTime: 60),
            Chapter(trackID: track.id, title: "Wrap Up", startTime: 240)
        ] : []
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track], currentTrackID: track.id),
            engine: StubAudioEngine()
        )
        model = PlayerViewModel(library: [track], controller: controller, chapters: chapters)
        model.selectQueueTrack(id: track.id)
    }

    override func setUp() async throws {
        makeModel()
    }

    func testPlayerShowsTimeLeftInTheCurrentChapter() throws {
        XCTAssertTrue(model.seek(to: 20))
        let remaining = try XCTUnwrap(model.chapterRemaining)
        XCTAssertEqual(remaining.chapter.title, "Intro")
        XCTAssertEqual(remaining.listeningSecondsLeft, 40)
        let text = try XCTUnwrap(model.chapterRemainingText(at: now))
        XCTAssertTrue(text.hasPrefix("40 sec left in chapter · Ends "), text)
        XCTAssertEqual(model.activeChapterRemainingRowText, "40 sec left")
    }

    func testJumpingToTheNextChapterMovesTheRemainingCount() throws {
        XCTAssertTrue(model.jumpToNextChapter())
        XCTAssertEqual(model.currentTime, 60)
        XCTAssertEqual(model.chapterRemaining?.chapter.title, "Main Topic")
        XCTAssertEqual(model.chapterRemaining?.listeningSecondsLeft, 180)
        XCTAssertTrue(model.jumpToNextChapter())
        XCTAssertEqual(model.chapterRemaining?.chapter.title, "Wrap Up")
        XCTAssertEqual(model.chapterRemaining?.listeningSecondsLeft, 60)
    }

    func testPlaybackSpeedChangesTheChapterTimeLeft() {
        XCTAssertTrue(model.seek(to: 60))
        model.setRate(2)
        XCTAssertEqual(model.chapterRemaining?.listeningSecondsLeft, 90)
        XCTAssertEqual(model.activeChapterRemainingRowText, "1 min 30 sec left")
    }

    func testPausedPlaybackSaysTheChapterEndAssumesResume() throws {
        XCTAssertTrue(model.seek(to: 20))
        if !model.isPlaying {
            XCTAssertTrue(model.togglePlayPause())
        }
        XCTAssertTrue(model.isPlaying)
        let playing = try XCTUnwrap(model.chapterRemainingText(at: now))
        XCTAssertFalse(playing.hasSuffix("if resumed"))
        XCTAssertTrue(model.togglePlayPause())
        XCTAssertFalse(model.isPlaying)
        let paused = try XCTUnwrap(model.chapterRemainingText(at: now))
        XCTAssertTrue(paused.hasSuffix("if resumed"), paused)
    }

    func testSilenceSkippingShortensTheChapterTimeLeft() {
        XCTAssertTrue(model.seek(to: 60))
        model.controller.setSilenceRanges([SilenceRange(start: 100, end: 130)])
        XCTAssertEqual(model.chapterRemaining?.listeningSecondsLeft, 180)
        model.setSilenceSkipping(enabled: true)
        XCTAssertEqual(model.chapterRemaining?.listeningSecondsLeft, 150)
        XCTAssertEqual(model.chapterRemaining?.skippedSilenceSeconds, 30)
    }

    func testShowOutroSkipEndsTheChapterCountEarly() {
        makeModel(album: "Daily Tech")
        XCTAssertTrue(model.setOutroSkipForCurrentShow(30))
        XCTAssertTrue(model.seek(to: 250))
        XCTAssertEqual(model.chapterRemaining?.endsAtOutroSkip, true)
        XCTAssertEqual(model.chapterRemaining?.listeningSecondsLeft, 20)
    }

    func testTrackWithoutChaptersShowsNoChapterRemaining() {
        makeModel(withChapters: false)
        XCTAssertNil(model.chapterRemaining)
        XCTAssertNil(model.chapterRemainingText(at: now))
        XCTAssertNil(model.activeChapterRemainingRowText)
        XCTAssertNil(model.chapterRemainingDetailText(at: now))
    }

    func testNothingLoadedShowsNoChapterRemaining() {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine())
        let empty = PlayerViewModel(library: [], controller: controller)
        XCTAssertNil(empty.chapterRemaining)
        XCTAssertNil(empty.chapterRemainingText(at: now))
    }

    func testDetailTextIncludesTheChapterFinishClock() throws {
        XCTAssertTrue(model.seek(to: 20))
        let detail = try XCTUnwrap(model.chapterRemainingDetailText(at: now))
        XCTAssertTrue(detail.hasPrefix("Chapter 1 of 3: Intro, 40 sec of listening left, then Main Topic"), detail)
        XCTAssertTrue(detail.contains(", ends "), detail)
    }
}
