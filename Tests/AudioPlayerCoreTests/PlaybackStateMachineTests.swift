import XCTest
@testable import AudioPlayerCore

final class PlaybackStateMachineTests: XCTestCase {
    private func loadedMachine() throws -> PlaybackStateMachine {
        var machine = PlaybackStateMachine()
        try machine.handle(.load(trackID: UUID()))
        try machine.handle(.loaded)
        return machine
    }

    func testStartsIdleWithoutTrack() {
        let machine = PlaybackStateMachine()
        XCTAssertEqual(machine.state, .idle)
        XCTAssertNil(machine.currentTrackID)
    }

    func testLoadMovesToLoadingAndStoresTrack() throws {
        var machine = PlaybackStateMachine()
        let id = UUID()
        XCTAssertEqual(try machine.handle(.load(trackID: id)), .loading)
        XCTAssertEqual(machine.currentTrackID, id)
        XCTAssertEqual(try machine.handle(.loaded), .paused)
    }

    func testPlayPauseStopCycle() throws {
        var machine = try loadedMachine()
        XCTAssertEqual(try machine.handle(.play), .playing)
        XCTAssertTrue(machine.isPlaying)
        XCTAssertEqual(try machine.handle(.pause), .paused)
        XCTAssertEqual(try machine.handle(.play), .playing)
        XCTAssertEqual(try machine.handle(.stop), .stopped)
        XCTAssertEqual(try machine.handle(.play), .playing)
    }

    func testFinishedReturnsToStopped() throws {
        var machine = try loadedMachine()
        try machine.handle(.play)
        XCTAssertEqual(try machine.handle(.finished), .stopped)
    }

    func testRepeatedPlayAndPauseAreIdempotent() throws {
        var machine = try loadedMachine()
        try machine.handle(.play)
        XCTAssertEqual(try machine.handle(.play), .playing)
        try machine.handle(.pause)
        XCTAssertEqual(try machine.handle(.pause), .paused)
    }

    func testPlayFromIdleThrowsAndKeepsState() {
        var machine = PlaybackStateMachine()
        XCTAssertThrowsError(try machine.handle(.play)) { error in
            XCTAssertEqual(error as? InvalidTransition, InvalidTransition(state: .idle, event: .play))
        }
        XCTAssertEqual(machine.state, .idle)
    }

    func testPauseWhileStoppedIsRejected() throws {
        var machine = try loadedMachine()
        try machine.handle(.stop)
        XCTAssertFalse(machine.canHandle(.pause))
        XCTAssertThrowsError(try machine.handle(.pause))
    }

    func testFailureDuringLoadingRecordsReason() throws {
        var machine = PlaybackStateMachine()
        try machine.handle(.load(trackID: UUID()))
        XCTAssertEqual(try machine.handle(.fail(.corruptedFile)), .failed(.corruptedFile))
        XCTAssertFalse(machine.canHandle(.play))
    }

    func testLoadingAnotherTrackRecoversFromFailure() throws {
        var machine = PlaybackStateMachine()
        try machine.handle(.load(trackID: UUID()))
        try machine.handle(.fail(.unsupportedFormat))
        let next = UUID()
        XCTAssertEqual(try machine.handle(.load(trackID: next)), .loading)
        XCTAssertEqual(machine.currentTrackID, next)
    }

    func testResetClearsTrackFromAnyState() throws {
        var machine = try loadedMachine()
        try machine.handle(.play)
        XCTAssertEqual(try machine.handle(.reset), .idle)
        XCTAssertNil(machine.currentTrackID)
    }

    func testLoadedEventOutsideLoadingIsRejected() {
        var machine = PlaybackStateMachine()
        XCTAssertThrowsError(try machine.handle(.loaded))
    }
}
