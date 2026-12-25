import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelGoToTimeTests: XCTestCase {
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
    }

    func testGoToTimeIsUnavailableWhileTheSelectedTrackIsNotLoaded() {
        XCTAssertEqual(model.currentTrack?.title, "One")
        XCTAssertFalse(model.canGoToTime)
        XCTAssertEqual(model.goToTimeButtonHelp, "One has no known length")
        XCTAssertFalse(model.goToTime("1:00"))
        XCTAssertEqual(model.goToTimeError, "This track has no known length")
        XCTAssertNil(model.goToTimeStatus)
    }

    func testGoToTimeAsksToLoadATrackWhenTheLibraryIsEmpty() {
        let empty = PlayerViewModel(library: [], controller: PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine()))
        XCTAssertNil(empty.currentTrack)
        XCTAssertFalse(empty.canGoToTime)
        XCTAssertEqual(empty.goToTimeButtonHelp, "Load a track to go to a time")
        XCTAssertFalse(empty.goToTime("1:00"))
        XCTAssertEqual(empty.goToTimeError, "Load a track to go to a time")
        XCTAssertNil(empty.goToTimeStatus)
    }

    func testGoToTimeBecomesAvailableAfterPlaybackStarts() {
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
        XCTAssertTrue(model.canGoToTime)
        XCTAssertEqual(model.goToTimeButtonHelp, "Go to a time in One")
        XCTAssertEqual(model.goToTimeRangeText, "Between 0:00 and 5:00")
    }

    func testMinutesAndSecondsMovePlaybackToThatTime() {
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
        XCTAssertTrue(model.goToTime("2:05"))
        XCTAssertEqual(model.currentTime, 125, accuracy: 0.001)
        XCTAssertEqual(model.goToTimeStatus, "Jumped to 2:05")
        XCTAssertNil(model.goToTimeError)
    }

    func testHoursMinutesAndSecondsMovePlaybackToThatTime() {
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
        XCTAssertTrue(model.goToTime("0:04:30"))
        XCTAssertEqual(model.currentTime, 270, accuracy: 0.001)
        XCTAssertEqual(model.goToTimeStatus, "Jumped to 4:30")
    }

    func testPlainSecondsMovePlaybackToThatTime() {
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
        XCTAssertTrue(model.goToTime("45"))
        XCTAssertEqual(model.currentTime, 45, accuracy: 0.001)
        XCTAssertEqual(model.goToTimeStatus, "Jumped to 0:45")
    }

    func testTimeAtTheEndOfTheTrackIsAccepted() {
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
        XCTAssertTrue(model.goToTime("5:00"))
        XCTAssertEqual(model.currentTime, 300, accuracy: 0.001)
    }

    func testTimePastTheEndIsRejectedAndPlaybackStaysPut() {
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
        XCTAssertTrue(model.seek(to: 20))
        XCTAssertFalse(model.goToTime("5:01"))
        XCTAssertEqual(model.currentTime, 20, accuracy: 0.001)
        XCTAssertEqual(model.goToTimeError, "That time is past the end of this track (5:00)")
        XCTAssertNil(model.goToTimeStatus)
    }

    func testInvalidInputIsRejectedAndPlaybackStaysPut() {
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
        XCTAssertTrue(model.seek(to: 20))
        XCTAssertFalse(model.goToTime("later"))
        XCTAssertEqual(model.currentTime, 20, accuracy: 0.001)
        XCTAssertEqual(model.goToTimeError, "Use a time such as 90, 12:34 or 1:02:03")
    }

    func testBlankInputAsksForATime() {
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
        XCTAssertFalse(model.goToTime("  "))
        XCTAssertEqual(model.goToTimeError, "Enter a time such as 12:34 or 1:02:03")
    }

    func testPausedPlaybackKeepsPausedAfterGoingToATime() {
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
        XCTAssertTrue(model.togglePlayPause())
        XCTAssertTrue(model.goToTime("1:00"))
        XCTAssertEqual(model.currentTime, 60, accuracy: 0.001)
        XCTAssertFalse(model.isPlaying)
    }

    func testPreviewShowsTheParsedTimeOnlyWhenItIsReachable() {
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
        XCTAssertEqual(model.goToTimePreview(for: "1:02:03"), nil)
        XCTAssertEqual(model.goToTimePreview(for: "3:10"), "Jumps to 3:10")
        XCTAssertNil(model.goToTimePreview(for: "nope"))
        XCTAssertNil(model.goToTimePreview(for: ""))
    }

    func testValidationMessageAppearsWhileTypingInvalidOrLateTimes() {
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
        XCTAssertNil(model.goToTimeValidationMessage(for: ""))
        XCTAssertNil(model.goToTimeValidationMessage(for: "1:00"))
        XCTAssertEqual(model.goToTimeValidationMessage(for: "1:99"), "Use a time such as 90, 12:34 or 1:02:03")
        XCTAssertEqual(model.goToTimeValidationMessage(for: "9:00"), "That time is past the end of this track (5:00)")
    }

    func testSuccessfulJumpClearsAnEarlierError() {
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
        XCTAssertFalse(model.goToTime("bad"))
        XCTAssertNotNil(model.goToTimeError)
        XCTAssertTrue(model.goToTime("0:30"))
        XCTAssertNil(model.goToTimeError)
        XCTAssertEqual(model.goToTimeStatus, "Jumped to 0:30")
    }

    func testClearingFeedbackRemovesStatusAndError() {
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
        XCTAssertTrue(model.goToTime("0:30"))
        model.clearGoToTimeFeedback()
        XCTAssertNil(model.goToTimeStatus)
        XCTAssertFalse(model.goToTime("bad"))
        model.clearGoToTimeFeedback()
        XCTAssertNil(model.goToTimeError)
    }
}
