import XCTest
@testable import AudioPlayerCore

final class SeekReturnHistoryTests: XCTestCase {
    func testJumpRemembersWherePlaybackWasBeforeTheJump() {
        var history = SeekReturnHistory()
        let track = UUID()
        history.recordJump(trackID: track, from: 42, to: 200)
        XCTAssertEqual(history.latestPoint(for: track), SeekReturnPoint(trackID: track, time: 42))
        XCTAssertEqual(history.points.count, 1)
    }

    func testJumpsShorterThanOneSecondAreNotRemembered() {
        var history = SeekReturnHistory()
        let track = UUID()
        history.recordJump(trackID: track, from: 42, to: 42.5)
        history.recordJump(trackID: track, from: 42, to: 42)
        XCTAssertTrue(history.isEmpty)
        history.recordJump(trackID: track, from: 42, to: 41)
        XCTAssertEqual(history.points.count, 1)
    }

    func testNonFinitePositionsAreNotRemembered() {
        var history = SeekReturnHistory()
        let track = UUID()
        history.recordJump(trackID: track, from: .nan, to: 10)
        history.recordJump(trackID: track, from: 10, to: .infinity)
        XCTAssertTrue(history.isEmpty)
        XCTAssertEqual(SeekReturnPoint(trackID: track, time: -5).time, 0)
        XCTAssertEqual(SeekReturnPoint(trackID: track, time: .nan).time, 0)
    }

    func testTakingTheLatestPointWalksBackThroughEarlierJumps() {
        var history = SeekReturnHistory()
        let track = UUID()
        history.recordJump(trackID: track, from: 10, to: 100)
        history.recordJump(trackID: track, from: 100, to: 250)
        XCTAssertEqual(history.takeLatestPoint(for: track)?.time, 100)
        XCTAssertEqual(history.takeLatestPoint(for: track)?.time, 10)
        XCTAssertNil(history.takeLatestPoint(for: track))
        XCTAssertTrue(history.isEmpty)
    }

    func testPointsOfAnotherTrackAreHiddenAndDroppedByTheNextJump() {
        var history = SeekReturnHistory()
        let first = UUID()
        let second = UUID()
        history.recordJump(trackID: first, from: 10, to: 100)
        XCTAssertNil(history.latestPoint(for: second))
        XCTAssertNil(history.latestPoint(for: nil))
        XCTAssertNil(history.takeLatestPoint(for: second))
        XCTAssertEqual(history.points.count, 1)
        history.recordJump(trackID: second, from: 5, to: 60)
        XCTAssertEqual(history.points, [SeekReturnPoint(trackID: second, time: 5)])
    }

    func testHistoryKeepsOnlyTheMostRecentTwentyJumps() {
        var history = SeekReturnHistory()
        let track = UUID()
        for index in 0..<25 {
            history.recordJump(trackID: track, from: TimeInterval(index * 10), to: TimeInterval(index * 10 + 5))
        }
        XCTAssertEqual(history.points.count, SeekReturnHistory.capacity)
        XCTAssertEqual(history.points.first?.time, 50)
        XCTAssertEqual(history.latestPoint(for: track)?.time, 240)
    }

    func testRemoveAllForgetsEveryPoint() {
        var history = SeekReturnHistory()
        let track = UUID()
        history.recordJump(trackID: track, from: 10, to: 100)
        history.removeAll()
        XCTAssertTrue(history.isEmpty)
        XCTAssertNil(history.latestPoint(for: track))
    }
}
