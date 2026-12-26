import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class MiniPlayerChapterStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1

    func load(url: URL) throws {
        isLoaded = true
        duration = 240
        currentTime = 0
    }

    func play() -> Bool {
        isPlaying = true
        return true
    }

    func pause() { isPlaying = false }

    func stop() {
        isPlaying = false
        currentTime = 0
    }

    func seek(to time: TimeInterval) {
        currentTime = min(max(time, 0), duration)
    }
}

@MainActor
final class PlayerViewModelMiniPlayerChaptersTests: XCTestCase {
    private var track: AudioTrack!
    private var other: AudioTrack!
    private var intro: Chapter!
    private var interview: Chapter!
    private var outro: Chapter!
    private var model: PlayerViewModel!

    private func makeModel(withChapters: Bool = true, withCurrentTrack: Bool = true) {
        track = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", duration: 240, kind: .podcast)
        other = AudioTrack(url: URL(fileURLWithPath: "/lib/other.m4a"), title: "Other", duration: 240, kind: .podcast)
        intro = Chapter(trackID: track.id, title: "Intro", startTime: 0)
        interview = Chapter(trackID: track.id, title: "Interview", startTime: 60)
        outro = Chapter(trackID: track.id, title: "Outro", startTime: 180)
        let chapters = withChapters ? [intro!, interview!, outro!] : []
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track, other], currentTrackID: withCurrentTrack ? track.id : nil),
            engine: MiniPlayerChapterStubEngine()
        )
        model = PlayerViewModel(library: [track, other], controller: controller, chapters: chapters)
        if withCurrentTrack {
            model.selectQueueTrack(id: track.id)
        }
    }

    override func setUp() async throws {
        makeModel()
    }

    func testChapterRowsShowTheCurrentChapterAndItsProgress() {
        XCTAssertTrue(model.seek(to: 90))
        let rows = model.miniPlayerChapterRows
        XCTAssertEqual(rows.map(\.title), ["Intro", "Interview", "Outro"])
        XCTAssertEqual(model.miniPlayerCurrentChapterRow?.title, "Interview")
        XCTAssertEqual(model.miniPlayerCurrentChapterRow?.progressText, "0:30 of 2:00")
        XCTAssertEqual(model.miniPlayerChapterPositionText, "Chapter 2 of 3")
        XCTAssertEqual(model.miniPlayerChapterHeadlineText, "Interview")
        XCTAssertEqual(model.miniPlayerChapterButtonHelp, "Chapters, now in Interview")
        XCTAssertNil(model.miniPlayerChapterEmptyText)
    }

    func testChoosingAChapterSeeksThereAndReportsTheJump() {
        XCTAssertTrue(model.jumpToMiniPlayerChapter(outro.id))
        XCTAssertEqual(model.currentTime, 180, accuracy: 0.001)
        XCTAssertEqual(model.miniPlayerChapterStatusText, "Jumped to Outro from the Mini Player")
        XCTAssertEqual(model.miniPlayerCurrentChapterRow?.title, "Outro")
    }

    func testChoosingTheCurrentChapterRestartsIt() {
        XCTAssertTrue(model.seek(to: 100))
        XCTAssertTrue(model.jumpToMiniPlayerChapter(interview.id))
        XCTAssertEqual(model.currentTime, 60, accuracy: 0.001)
        XCTAssertEqual(model.miniPlayerChapterStatusText, "Restarted Interview from the Mini Player")
    }

    func testNextChapterMovesToTheFollowingChapter() {
        XCTAssertTrue(model.seek(to: 20))
        XCTAssertTrue(model.canJumpToNextChapterFromMiniPlayer)
        XCTAssertTrue(model.jumpToNextChapterFromMiniPlayer())
        XCTAssertEqual(model.currentTime, 60, accuracy: 0.001)
        XCTAssertEqual(model.miniPlayerChapterStatusText, "Jumped to Interview from the Mini Player")
    }

    func testNextChapterAtTheLastChapterExplainsThatNoneFollows() {
        XCTAssertTrue(model.seek(to: 200))
        XCTAssertFalse(model.canJumpToNextChapterFromMiniPlayer)
        XCTAssertFalse(model.jumpToNextChapterFromMiniPlayer())
        XCTAssertEqual(model.currentTime, 200, accuracy: 0.001)
        XCTAssertEqual(model.miniPlayerChapterStatusText, "There is no later chapter")
    }

    func testPreviousChapterRestartsTheCurrentChapterAfterTheRestartThreshold() {
        XCTAssertTrue(model.seek(to: 100))
        XCTAssertTrue(model.jumpToPreviousChapterFromMiniPlayer())
        XCTAssertEqual(model.currentTime, 60, accuracy: 0.001)
        XCTAssertEqual(model.miniPlayerChapterStatusText, "Restarted Interview from the Mini Player")
    }

    func testPreviousChapterNearTheStartMovesToTheEarlierChapter() {
        XCTAssertTrue(model.seek(to: 62))
        XCTAssertTrue(model.jumpToPreviousChapterFromMiniPlayer())
        XCTAssertEqual(model.currentTime, 0, accuracy: 0.001)
        XCTAssertEqual(model.miniPlayerChapterStatusText, "Jumped to Intro from the Mini Player")
    }

    func testUnknownChapterIsRejectedWithoutSeeking() {
        XCTAssertTrue(model.seek(to: 30))
        XCTAssertFalse(model.jumpToMiniPlayerChapter(UUID()))
        XCTAssertEqual(model.currentTime, 30, accuracy: 0.001)
        XCTAssertEqual(model.miniPlayerChapterStatusText, "That chapter is not in this track")
        XCTAssertFalse(model.canJumpToMiniPlayerChapter(UUID()))
    }

    func testTrackWithoutChaptersShowsAnEmptyMessageAndDisablesJumps() {
        makeModel(withChapters: false)
        XCTAssertTrue(model.miniPlayerChapterRows.isEmpty)
        XCTAssertEqual(model.miniPlayerChapterEmptyText, "This track has no chapters")
        XCTAssertEqual(model.miniPlayerChapterButtonHelp, "Chapters, none in this track")
        XCTAssertFalse(model.canJumpToNextChapterFromMiniPlayer)
        XCTAssertFalse(model.canJumpToPreviousChapterFromMiniPlayer)
        XCTAssertFalse(model.jumpToNextChapterFromMiniPlayer())
        XCTAssertEqual(model.miniPlayerChapterStatusText, "This track has no chapters")
    }

    func testNoLoadedTrackAsksToPlayOneBeforeShowingChapters() {
        makeModel(withCurrentTrack: false)
        XCTAssertNil(model.currentTrack)
        XCTAssertEqual(model.miniPlayerChapterEmptyText, "Play a track to see its chapters in the Mini Player")
        XCTAssertFalse(model.jumpToPreviousChapterFromMiniPlayer())
        XCTAssertEqual(model.miniPlayerChapterStatusText, "Play a track before jumping to a chapter from the Mini Player")
    }

    func testSkippedChapterStaysListedAndMarked() {
        XCTAssertTrue(model.toggleChapterSkip(interview))
        let rows = model.miniPlayerChapterRows
        XCTAssertEqual(rows.map(\.title), ["Intro", "Interview", "Outro"])
        XCTAssertEqual(rows.map(\.isSkipped), [false, true, false])
        XCTAssertTrue(model.canJumpToMiniPlayerChapter(interview.id))
    }

    func testDismissingChapterStatusClearsIt() {
        XCTAssertTrue(model.jumpToMiniPlayerChapter(outro.id))
        model.dismissMiniPlayerChapterStatus()
        XCTAssertNil(model.miniPlayerChapterStatusText)
    }

    func testPlayheadBeforeTheFirstChapterHasNoCurrentChapterHeadline() {
        makeModel(withChapters: false)
        let lateStart = Chapter(trackID: track.id, title: "Opening", startTime: 30)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track], currentTrackID: track.id),
            engine: MiniPlayerChapterStubEngine()
        )
        model = PlayerViewModel(library: [track], controller: controller, chapters: [lateStart])
        model.selectQueueTrack(id: track.id)
        XCTAssertTrue(model.seek(to: 10))
        XCTAssertNil(model.miniPlayerCurrentChapterRow)
        XCTAssertEqual(model.miniPlayerChapterHeadlineText, "Before the first chapter")
        XCTAssertEqual(model.miniPlayerChapterPositionText, "1 chapter")
        XCTAssertTrue(model.canJumpToNextChapterFromMiniPlayer)
    }
}
