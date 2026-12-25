import XCTest
@testable import AudioPlayerCore

@MainActor
final class SegmentLoopTests: XCTestCase {
    private var engine: MockAudioEngine!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var controller: PlaybackController!

    override func setUp() async throws {
        engine = MockAudioEngine()
        first = AudioTrack(url: URL(fileURLWithPath: "/lib/first.m4a"), title: "First", duration: 100, kind: .podcast)
        second = AudioTrack(url: URL(fileURLWithPath: "/lib/second.m4a"), title: "Second", duration: 100, kind: .podcast)
        controller = PlaybackController(
            playlist: Playlist(tracks: [first, second], currentTrackID: first.id),
            engine: engine
        )
    }

    private func playAndMark(start: TimeInterval, end: TimeInterval?) {
        XCTAssertTrue(controller.loadCurrentTrack())
        XCTAssertTrue(controller.play())
        XCTAssertTrue(controller.seek(to: start))
        XCTAssertTrue(controller.markSegmentLoopStart())
        if let end {
            XCTAssertTrue(controller.seek(to: end))
            XCTAssertTrue(controller.markSegmentLoopEnd())
        }
    }

    func testLoopStartsWithoutMarks() {
        XCTAssertFalse(controller.segmentLoop.hasMarks)
        XCTAssertFalse(controller.segmentLoop.isActive)
        XCTAssertFalse(controller.canMarkSegmentLoop)
    }

    func testMarkingStartBeforeLoadingIsRejected() {
        XCTAssertFalse(controller.markSegmentLoopStart())
        XCTAssertFalse(controller.markSegmentLoopEnd())
        XCTAssertFalse(controller.segmentLoop.hasMarks)
    }

    func testMarkingStartStoresCurrentTimeForLoadedTrack() {
        XCTAssertTrue(controller.loadCurrentTrack())
        XCTAssertTrue(controller.seek(to: 12))
        XCTAssertTrue(controller.markSegmentLoopStart())
        XCTAssertEqual(controller.segmentLoop.start, 12)
        XCTAssertEqual(controller.segmentLoop.trackID, first.id)
        XCTAssertNil(controller.segmentLoop.end)
        XCTAssertTrue(controller.segmentLoop.hasMarks)
        XCTAssertFalse(controller.segmentLoop.isActive)
    }

    func testMarkingEndBeforeStartIsRejected() {
        XCTAssertTrue(controller.loadCurrentTrack())
        XCTAssertTrue(controller.seek(to: 30))
        XCTAssertFalse(controller.markSegmentLoopEnd())
        XCTAssertFalse(controller.segmentLoop.hasMarks)
    }

    func testMarkingEndTooCloseToStartIsRejected() {
        playAndMark(start: 10, end: nil)
        XCTAssertTrue(controller.seek(to: 10.2))
        XCTAssertFalse(controller.markSegmentLoopEnd())
        XCTAssertTrue(controller.seek(to: 9))
        XCTAssertFalse(controller.markSegmentLoopEnd())
        XCTAssertNil(controller.segmentLoop.end)
    }

    func testMarkingEndAfterStartActivatesLoop() {
        playAndMark(start: 10, end: 20)
        XCTAssertEqual(controller.segmentLoop.end, 20)
        XCTAssertTrue(controller.segmentLoop.isActive)
    }

    func testPlaybackPastEndSeeksBackToStartOnTick() {
        playAndMark(start: 10, end: 20)
        engine.currentTime = 20.1
        controller.tick(elapsed: 0.25)
        XCTAssertEqual(engine.currentTime, 10)
        XCTAssertTrue(controller.isPlaying)
    }

    func testPlaybackExactlyAtEndSeeksBackToStart() {
        playAndMark(start: 10, end: 20)
        engine.currentTime = 20
        XCTAssertTrue(controller.enforceSegmentLoop())
        XCTAssertEqual(engine.currentTime, 10)
    }

    func testPlaybackBeforeEndKeepsPlayingForward() {
        playAndMark(start: 10, end: 20)
        engine.currentTime = 19.9
        XCTAssertFalse(controller.enforceSegmentLoop())
        XCTAssertEqual(engine.currentTime, 19.9)
    }

    func testPausedPlaybackPastEndDoesNotSeekBack() {
        playAndMark(start: 10, end: 20)
        XCTAssertTrue(controller.pause())
        engine.currentTime = 25
        XCTAssertFalse(controller.enforceSegmentLoop())
        XCTAssertEqual(engine.currentTime, 25)
    }

    func testLoopRepeatsEveryTimePlaybackReachesEnd() {
        playAndMark(start: 5, end: 8)
        for _ in 0..<3 {
            engine.currentTime = 8.4
            XCTAssertTrue(controller.enforceSegmentLoop())
            XCTAssertEqual(engine.currentTime, 5)
        }
    }

    func testOnlyStartMarkedNeverLoopsBack() {
        playAndMark(start: 10, end: nil)
        engine.currentTime = 50
        XCTAssertFalse(controller.enforceSegmentLoop())
        XCTAssertEqual(engine.currentTime, 50)
    }

    func testClearRemovesMarksAndStopsLooping() {
        playAndMark(start: 10, end: 20)
        controller.clearSegmentLoop()
        XCTAssertFalse(controller.segmentLoop.hasMarks)
        engine.currentTime = 30
        XCTAssertFalse(controller.enforceSegmentLoop())
        XCTAssertEqual(engine.currentTime, 30)
    }

    func testMovingStartPastEndDropsEnd() {
        playAndMark(start: 10, end: 20)
        XCTAssertTrue(controller.seek(to: 25))
        XCTAssertTrue(controller.markSegmentLoopStart())
        XCTAssertEqual(controller.segmentLoop.start, 25)
        XCTAssertNil(controller.segmentLoop.end)
        XCTAssertFalse(controller.segmentLoop.isActive)
    }

    func testMovingStartBeforeEndKeepsEnd() {
        playAndMark(start: 10, end: 20)
        XCTAssertTrue(controller.seek(to: 15))
        XCTAssertTrue(controller.markSegmentLoopStart())
        XCTAssertEqual(controller.segmentLoop.start, 15)
        XCTAssertEqual(controller.segmentLoop.end, 20)
    }

    func testLoadingAnotherTrackClearsLoop() {
        playAndMark(start: 10, end: 20)
        XCTAssertTrue(controller.load(trackID: second.id))
        XCTAssertFalse(controller.segmentLoop.hasMarks)
    }

    func testNextTrackClearsLoop() {
        playAndMark(start: 10, end: 20)
        XCTAssertEqual(controller.next(), .moved(second))
        XCTAssertFalse(controller.segmentLoop.hasMarks)
    }

    func testReloadingSameTrackKeepsLoop() {
        playAndMark(start: 10, end: 20)
        XCTAssertTrue(controller.load(trackID: first.id))
        XCTAssertTrue(controller.segmentLoop.isActive)
    }

    func testRepeatOneKeepsLoopAfterTrackFinishes() {
        playAndMark(start: 10, end: 20)
        controller.setRepeatMode(.one)
        controller.trackDidFinish()
        XCTAssertEqual(controller.currentTrack?.id, first.id)
        XCTAssertTrue(controller.segmentLoop.isActive)
    }

    func testRemovingPlayingTrackFromQueueClearsLoop() {
        playAndMark(start: 10, end: 20)
        XCTAssertTrue(controller.removeFromQueue(id: first.id))
        XCTAssertFalse(controller.segmentLoop.hasMarks)
    }

    func testRemovingOtherTrackFromQueueKeepsLoop() {
        playAndMark(start: 10, end: 20)
        XCTAssertTrue(controller.removeFromQueue(id: second.id))
        XCTAssertTrue(controller.segmentLoop.isActive)
    }

    func testReplacingPlaylistClearsLoop() {
        playAndMark(start: 10, end: 20)
        controller.setPlaylist(Playlist(tracks: [second], currentTrackID: second.id))
        XCTAssertFalse(controller.segmentLoop.hasMarks)
    }

    func testSegmentLoopValueRejectsNonFiniteTimes() {
        var loop = SegmentLoop()
        loop.markStart(at: .nan, trackID: first.id)
        XCTAssertFalse(loop.hasMarks)
        loop.markStart(at: 4, trackID: first.id)
        XCTAssertFalse(loop.markEnd(at: .infinity, trackID: first.id))
        XCTAssertNil(loop.end)
    }

    func testSegmentLoopValueRejectsEndForDifferentTrack() {
        var loop = SegmentLoop()
        loop.markStart(at: 4, trackID: first.id)
        XCTAssertFalse(loop.markEnd(at: 9, trackID: second.id))
        XCTAssertNil(loop.loopBackTarget(at: 10, trackID: second.id))
        XCTAssertEqual(loop.loopBackTarget(at: 10, trackID: first.id), nil)
        XCTAssertTrue(loop.markEnd(at: 9, trackID: first.id))
        XCTAssertEqual(loop.loopBackTarget(at: 10, trackID: first.id), 4)
    }
}
