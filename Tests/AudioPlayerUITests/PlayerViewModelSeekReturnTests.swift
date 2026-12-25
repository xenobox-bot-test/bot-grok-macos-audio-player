import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelSeekReturnTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var tracks: [AudioTrack] = []
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = StubAudioEngine()
        tracks = ["One", "Two"].map {
            AudioTrack(url: URL(fileURLWithPath: "/lib/\($0).m4a"), title: $0, duration: 300, kind: .podcast)
        }
        let controller = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: tracks[0].id),
            engine: engine
        )
        model = PlayerViewModel(library: tracks, controller: controller)
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
    }

    func testNoBackButtonBeforeAnyJump() {
        XCTAssertNil(model.returnToPreviousSeekPositionTitle)
        XCTAssertFalse(model.canReturnToPreviousSeekPosition)
        XCTAssertFalse(model.returnToPreviousSeekPosition())
        XCTAssertEqual(model.returnToPreviousSeekPositionHelp, "Available after jumping to another time in this track")
    }

    func testSliderJumpShowsBackButtonWithTheEarlierTime() {
        XCTAssertTrue(model.seek(to: 30))
        XCTAssertTrue(model.seek(toProgress: 0.5))
        XCTAssertEqual(model.currentTime, 150)
        XCTAssertEqual(model.returnToPreviousSeekPositionTitle, "Back to 0:30")
        XCTAssertTrue(model.canReturnToPreviousSeekPosition)
        XCTAssertTrue(model.returnToPreviousSeekPosition())
        XCTAssertEqual(model.currentTime, 30)
        XCTAssertEqual(model.returnToPreviousSeekPositionTitle, "Back to 0:00")
    }

    func testGoingBackDoesNotCreateANewJumpToUndo() {
        XCTAssertTrue(model.seek(to: 120))
        XCTAssertTrue(model.returnToPreviousSeekPosition())
        XCTAssertEqual(model.currentTime, 0)
        XCTAssertNil(model.returnToPreviousSeekPositionTitle)
    }

    func testGoingBackWalksThroughSeveralJumpsInOrder() {
        XCTAssertTrue(model.seek(to: 40))
        XCTAssertTrue(model.seek(to: 90))
        XCTAssertTrue(model.seek(to: 200))
        XCTAssertEqual(model.returnToPreviousSeekPositionHelp, "Return to 1:30, where playback was before the last jump, 2 earlier jumps after that")
        XCTAssertTrue(model.returnToPreviousSeekPosition())
        XCTAssertEqual(model.currentTime, 90)
        XCTAssertEqual(model.returnToPreviousSeekPositionHelp, "Return to 0:40, where playback was before the last jump, 1 earlier jump after that")
        XCTAssertTrue(model.returnToPreviousSeekPosition())
        XCTAssertEqual(model.currentTime, 40)
        XCTAssertTrue(model.returnToPreviousSeekPosition())
        XCTAssertEqual(model.currentTime, 0)
        XCTAssertFalse(model.returnToPreviousSeekPosition())
    }

    func testSkipButtonsAreRememberedAsJumps() {
        XCTAssertTrue(model.seek(to: 100))
        XCTAssertTrue(model.returnToPreviousSeekPosition())
        XCTAssertTrue(model.skipForward())
        XCTAssertEqual(model.returnToPreviousSeekPositionTitle, "Back to 0:00")
        XCTAssertTrue(model.skipBackward())
        XCTAssertTrue(model.returnToPreviousSeekPosition())
        XCTAssertEqual(model.currentTime, TimeInterval(model.forwardSkipSeconds))
        XCTAssertTrue(model.returnToPreviousSeekPosition())
        XCTAssertEqual(model.currentTime, 0)
    }

    func testTinyJumpDoesNotShowTheBackButton() {
        XCTAssertTrue(model.seek(to: 0.4))
        XCTAssertNil(model.returnToPreviousSeekPositionTitle)
    }

    func testGoToTimeJumpCanBeUndone() {
        XCTAssertTrue(model.seek(to: 20))
        XCTAssertTrue(model.goToTime("2:30"))
        XCTAssertEqual(model.currentTime, 150)
        XCTAssertEqual(model.returnToPreviousSeekPositionTitle, "Back to 0:20")
    }

    func testChapterAndBookmarkJumpsCanBeUndone() {
        let trackID = tracks[0].id
        let chapter = Chapter(trackID: trackID, title: "Middle", startTime: 120)
        let bookmark = Bookmark(trackID: trackID, title: "Note", time: 210)
        let controller = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: trackID),
            engine: engine
        )
        model = PlayerViewModel(library: tracks, controller: controller, chapters: [chapter], bookmarks: [bookmark])
        XCTAssertTrue(model.playFromLibrary(trackID: trackID))
        XCTAssertTrue(model.seek(to: 15))
        XCTAssertTrue(model.jump(toChapter: chapter))
        XCTAssertEqual(model.returnToPreviousSeekPositionTitle, "Back to 0:15")
        XCTAssertTrue(model.jump(toBookmark: bookmark))
        XCTAssertEqual(model.returnToPreviousSeekPositionTitle, "Back to 2:00")
        XCTAssertTrue(model.returnToPreviousSeekPosition())
        XCTAssertEqual(model.currentTime, 120)
    }

    func testChangingTrackHidesTheBackButton() {
        XCTAssertTrue(model.seek(to: 80))
        XCTAssertNotNil(model.returnToPreviousSeekPositionTitle)
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[1].id))
        XCTAssertNil(model.returnToPreviousSeekPositionTitle)
        XCTAssertFalse(model.returnToPreviousSeekPosition())
        XCTAssertTrue(model.seek(to: 50))
        XCTAssertEqual(model.seekReturnHistory.points.map(\.trackID), [tracks[1].id])
        XCTAssertEqual(model.returnToPreviousSeekPositionTitle, "Back to 0:00")
    }

    func testFailedJumpIsNotRemembered() {
        XCTAssertFalse(model.seek(toProgress: .nan))
        XCTAssertNil(model.returnToPreviousSeekPositionTitle)
    }

    func testClearEarlierPositionsHidesTheBackButton() {
        XCTAssertTrue(model.seek(to: 30))
        XCTAssertTrue(model.seek(to: 60))
        model.clearPreviousSeekPositions()
        XCTAssertNil(model.returnToPreviousSeekPositionTitle)
        XCTAssertTrue(model.seekReturnHistory.isEmpty)
    }

    func testEpisodeNoteTimestampJumpCanBeUndone() {
        XCTAssertTrue(model.seek(to: 25))
        XCTAssertTrue(model.presentEpisodeNoteEditor(for: tracks[0].id))
        XCTAssertTrue(model.playEpisodeNoteTimestamp(180))
        XCTAssertEqual(model.currentTime, 180)
        XCTAssertEqual(model.returnToPreviousSeekPositionTitle, "Back to 0:25")
    }

    func testStopHidesTheBackButtonBecauseStopReturnsToTheStart() {
        XCTAssertTrue(model.seek(to: 30))
        XCTAssertTrue(model.seek(to: 120))
        XCTAssertEqual(model.returnToPreviousSeekPositionTitle, "Back to 0:30")
        XCTAssertTrue(model.stop())
        XCTAssertEqual(model.currentTime, 0)
        XCTAssertNil(model.returnToPreviousSeekPositionTitle)
        XCTAssertFalse(model.canReturnToPreviousSeekPosition)
        XCTAssertFalse(model.returnToPreviousSeekPosition())
        XCTAssertEqual(model.currentTime, 0)
        XCTAssertTrue(model.seekReturnHistory.isEmpty)
    }

    func testStopThroughTheKeyboardShortcutAlsoHidesTheBackButton() {
        XCTAssertTrue(model.seek(to: 90))
        XCTAssertNotNil(model.returnToPreviousSeekPositionTitle)
        XCTAssertTrue(model.performShortcut(.stop))
        XCTAssertNil(model.returnToPreviousSeekPositionTitle)
    }

    func testJumpAfterStopStartsAFreshHistoryFromTheStart() {
        XCTAssertTrue(model.seek(to: 30))
        XCTAssertTrue(model.seek(to: 120))
        XCTAssertTrue(model.stop())
        XCTAssertTrue(model.togglePlayPause())
        XCTAssertTrue(model.seek(to: 60))
        XCTAssertEqual(model.returnToPreviousSeekPositionTitle, "Back to 0:00")
        XCTAssertEqual(model.returnToPreviousSeekPositionHelp, "Return to 0:00, where playback was before the last jump")
        XCTAssertEqual(model.seekReturnHistory.points.map(\.time), [0])
        XCTAssertTrue(model.returnToPreviousSeekPosition())
        XCTAssertEqual(model.currentTime, 0)
        XCTAssertNil(model.returnToPreviousSeekPositionTitle)
    }

    func testPauseKeepsTheBackButton() {
        XCTAssertTrue(model.seek(to: 45))
        XCTAssertTrue(model.togglePlayPause())
        XCTAssertFalse(model.controller.isPlaying)
        XCTAssertEqual(model.returnToPreviousSeekPositionTitle, "Back to 0:00")
        XCTAssertTrue(model.togglePlayPause())
        XCTAssertEqual(model.returnToPreviousSeekPositionTitle, "Back to 0:00")
    }

    func testFinishedTrackHidesTheBackButton() {
        XCTAssertTrue(model.seek(to: 30))
        XCTAssertTrue(model.seek(to: 200))
        XCTAssertNotNil(model.returnToPreviousSeekPositionTitle)
        model.controller.trackDidFinish()
        XCTAssertEqual(model.currentTime, 0)
        XCTAssertNil(model.returnToPreviousSeekPositionTitle)
        XCTAssertFalse(model.returnToPreviousSeekPosition())
    }

    func testRepeatOneRestartDoesNotOfferJumpsFromThePreviousPlaythrough() {
        model.setRepeatMode(.one)
        XCTAssertTrue(model.seek(to: 30))
        XCTAssertTrue(model.seek(to: 200))
        model.controller.trackDidFinish()
        XCTAssertTrue(model.controller.isPlaying)
        XCTAssertEqual(model.currentTrack?.id, tracks[0].id)
        XCTAssertEqual(model.currentTime, 0)
        XCTAssertNil(model.returnToPreviousSeekPositionTitle)
        XCTAssertTrue(model.seek(to: 50))
        XCTAssertEqual(model.returnToPreviousSeekPositionTitle, "Back to 0:00")
        XCTAssertEqual(model.seekReturnHistory.points.map(\.time), [0])
    }

    func testHelpTextAfterStopDoesNotCountJumpsFromBeforeTheStop() {
        XCTAssertTrue(model.seek(to: 30))
        XCTAssertTrue(model.stop())
        XCTAssertEqual(model.returnToPreviousSeekPositionHelp, "Available after jumping to another time in this track")
    }
}
