import XCTest
@testable import AudioPlayerCore

final class PlaybackStateMachineEdgeCaseTests: XCTestCase {
    private let allFailures: [PlaybackFailure] = [.fileNotFound, .unsupportedFormat, .corruptedFile, .unknown("disk")]

    private func machine(in state: PlaybackState, trackID: UUID? = UUID()) -> PlaybackStateMachine {
        PlaybackStateMachine(state: state, currentTrackID: trackID)
    }

    private func assertRejected(
        _ state: PlaybackState,
        _ event: PlaybackEvent,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let trackID = UUID()
        var subject = machine(in: state, trackID: trackID)
        XCTAssertFalse(subject.canHandle(event), "\(state) should reject \(event)", file: file, line: line)
        XCTAssertThrowsError(try subject.handle(event), file: file, line: line) { error in
            XCTAssertEqual(error as? InvalidTransition, InvalidTransition(state: state, event: event), file: file, line: line)
        }
        XCTAssertEqual(subject.state, state, file: file, line: line)
        XCTAssertEqual(subject.currentTrackID, trackID, file: file, line: line)
    }

    func testIdleRejectsLoadedPlayPauseStopFinishedAndFail() {
        for event: PlaybackEvent in [.loaded, .play, .pause, .stop, .finished, .fail(.fileNotFound)] {
            assertRejected(.idle, event)
        }
    }

    func testLoadingRejectsPlayPauseStopAndFinished() {
        for event: PlaybackEvent in [.play, .pause, .stop, .finished] {
            assertRejected(.loading, event)
        }
    }

    func testPlayingRejectsLoaded() {
        assertRejected(.playing, .loaded)
    }

    func testPausedRejectsLoadedAndFinished() {
        assertRejected(.paused, .loaded)
        assertRejected(.paused, .finished)
    }

    func testStoppedRejectsLoadedPauseFinishedAndFail() {
        for event: PlaybackEvent in [.loaded, .pause, .finished, .fail(.corruptedFile)] {
            assertRejected(.stopped, event)
        }
    }

    func testFailedRejectsEveryEventExceptLoadAndReset() {
        for failure in allFailures {
            for event: PlaybackEvent in [.loaded, .play, .pause, .stop, .finished, .fail(.fileNotFound)] {
                assertRejected(.failed(failure), event)
            }
        }
    }

    func testResetFromEveryStateReturnsToIdleAndClearsTrack() throws {
        let states: [PlaybackState] = [.idle, .loading, .playing, .paused, .stopped] + allFailures.map { .failed($0) }
        for state in states {
            var subject = machine(in: state)
            XCTAssertTrue(subject.canHandle(.reset))
            XCTAssertEqual(try subject.handle(.reset), .idle)
            XCTAssertNil(subject.currentTrackID)
        }
    }

    func testLoadFromEveryStateEntersLoadingWithNewTrack() throws {
        let states: [PlaybackState] = [.idle, .loading, .playing, .paused, .stopped] + allFailures.map { .failed($0) }
        for state in states {
            var subject = machine(in: state)
            let next = UUID()
            XCTAssertEqual(try subject.handle(.load(trackID: next)), .loading)
            XCTAssertEqual(subject.currentTrackID, next)
        }
    }

    func testFailureWhilePlayingOrPausedRecordsEachReason() throws {
        for failure in allFailures {
            var playing = machine(in: .playing)
            XCTAssertEqual(try playing.handle(.fail(failure)), .failed(failure))
            var paused = machine(in: .paused)
            XCTAssertEqual(try paused.handle(.fail(failure)), .failed(failure))
        }
    }

    func testStopKeepsCurrentTrack() throws {
        let trackID = UUID()
        var subject = machine(in: .playing, trackID: trackID)
        XCTAssertEqual(try subject.handle(.stop), .stopped)
        XCTAssertEqual(subject.currentTrackID, trackID)
        XCTAssertEqual(try subject.handle(.stop), .stopped)
        XCTAssertFalse(subject.isPlaying)
    }

    func testFinishedKeepsCurrentTrackForReplay() throws {
        let trackID = UUID()
        var subject = machine(in: .playing, trackID: trackID)
        try subject.handle(.finished)
        XCTAssertEqual(subject.currentTrackID, trackID)
        XCTAssertEqual(try subject.handle(.play), .playing)
    }

    func testLoadedFromLoadingKeepsTrackPausedAndNotPlaying() throws {
        let trackID = UUID()
        var subject = machine(in: .loading, trackID: trackID)
        XCTAssertEqual(try subject.handle(.loaded), .paused)
        XCTAssertEqual(subject.currentTrackID, trackID)
        XCTAssertFalse(subject.isPlaying)
    }
}
