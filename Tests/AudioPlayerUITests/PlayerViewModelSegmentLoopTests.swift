import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelSegmentLoopTests: XCTestCase {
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

    private func playAndMark(start: TimeInterval, end: TimeInterval?) {
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
        XCTAssertTrue(model.seek(to: start))
        XCTAssertTrue(model.markSegmentLoopStart())
        if let end {
            XCTAssertTrue(model.seek(to: end))
            XCTAssertTrue(model.markSegmentLoopEnd())
        }
    }

    func testLoopButtonStartsAsPlainABLabel() {
        XCTAssertEqual(model.segmentLoopButtonTitle, "A-B")
        XCTAssertEqual(model.segmentLoopHelp, "A-B loop")
        XCTAssertEqual(model.segmentLoopStartButtonTitle, "Set Loop Start (A)")
        XCTAssertEqual(model.segmentLoopEndButtonTitle, "Set Loop End (B)")
        XCTAssertNil(model.segmentLoopStatusText)
        XCTAssertFalse(model.canMarkSegmentLoop)
        XCTAssertFalse(model.canMarkSegmentLoopEnd)
        XCTAssertFalse(model.hasSegmentLoopMarks)
    }

    func testMarkingStartShowsASetStateAndEnablesEnd() {
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
        XCTAssertTrue(model.seek(to: 65))
        XCTAssertTrue(model.markSegmentLoopStart())
        XCTAssertEqual(model.segmentLoopButtonTitle, "A Set")
        XCTAssertEqual(model.segmentLoopStatusText, "A 1:05")
        XCTAssertEqual(model.segmentLoopHelp, "A-B loop: A 1:05")
        XCTAssertEqual(model.segmentLoopStartButtonTitle, "Set Loop Start (A) at 1:05")
        XCTAssertTrue(model.canMarkSegmentLoopEnd)
        XCTAssertTrue(model.hasSegmentLoopMarks)
        XCTAssertFalse(model.isSegmentLoopActive)
    }

    func testMarkingEndShowsActiveLoopRangeOnTimeline() {
        playAndMark(start: 30, end: 150)
        XCTAssertEqual(model.segmentLoopButtonTitle, "A-B On")
        XCTAssertEqual(model.segmentLoopStatusText, "A 0:30  B 2:30")
        XCTAssertEqual(model.segmentLoopEndButtonTitle, "Set Loop End (B) at 2:30")
        XCTAssertTrue(model.isSegmentLoopActive)
        XCTAssertEqual(model.segmentLoopStartProgress ?? -1, 0.1, accuracy: 0.0001)
        XCTAssertEqual(model.segmentLoopEndProgress ?? -1, 0.5, accuracy: 0.0001)
    }

    func testMarkingEndBeforeStartIsRejectedByViewModel() {
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
        XCTAssertTrue(model.seek(to: 40))
        XCTAssertFalse(model.markSegmentLoopEnd())
        XCTAssertNil(model.segmentLoopStatusText)
    }

    func testRefreshSeeksBackToLoopStartWhenPlaybackPassesEnd() {
        playAndMark(start: 30, end: 60)
        engine.currentTime = 60.2
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(model.currentTime, 30)
        XCTAssertTrue(model.isPlaying)
    }

    func testRefreshBeforeLoopEndKeepsCurrentTime() {
        playAndMark(start: 30, end: 60)
        engine.currentTime = 45
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(model.currentTime, 45)
    }

    func testRefreshBumpsRevisionWhilePlayingSoTimelineRedraws() {
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
        let before = model.revision
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertGreaterThan(model.revision, before)
    }

    func testClearLoopButtonRemovesRangeIndicator() {
        playAndMark(start: 30, end: 60)
        model.clearSegmentLoop()
        XCTAssertFalse(model.hasSegmentLoopMarks)
        XCTAssertEqual(model.segmentLoopButtonTitle, "A-B")
        XCTAssertNil(model.segmentLoopStartProgress)
        XCTAssertNil(model.segmentLoopEndProgress)
        engine.currentTime = 90
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(model.currentTime, 90)
    }

    func testPlayingAnotherTrackClearsLoopIndicator() {
        playAndMark(start: 30, end: 60)
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[1].id))
        XCTAssertFalse(model.hasSegmentLoopMarks)
        XCTAssertNil(model.segmentLoopStatusText)
    }

    func testSelectingNextTrackClearsLoopIndicator() {
        playAndMark(start: 30, end: 60)
        XCTAssertEqual(model.next(), .moved(tracks[1]))
        XCTAssertFalse(model.hasSegmentLoopMarks)
    }
}
