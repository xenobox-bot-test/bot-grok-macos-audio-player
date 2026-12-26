import XCTest
@testable import AudioPlayerCore

final class QueuePlayedRemovalTests: XCTestCase {
    func testRemovesPlayedTracksExceptCurrentTrack() {
        let a = UUID(), b = UUID(), c = UUID(), d = UUID()
        let played: Set<UUID> = [a, b, d]
        let result = QueuePlayedRemoval.trackIDsToRemove(queueTrackIDs: [a, b, c, d], currentTrackID: b, isPlayed: played.contains)
        XCTAssertEqual(result, [a, d])
    }

    func testKeepsUnplayedAndInProgressTracks() {
        let a = UUID(), b = UUID()
        XCTAssertEqual(QueuePlayedRemoval.trackIDsToRemove(queueTrackIDs: [a, b], currentTrackID: nil, isPlayed: { _ in false }), [])
    }

    func testRemovesPlayedTracksWhenNothingIsCurrent() {
        let a = UUID(), b = UUID()
        XCTAssertEqual(QueuePlayedRemoval.trackIDsToRemove(queueTrackIDs: [a, b], currentTrackID: nil, isPlayed: { $0 == b }), [b])
    }

    func testKeepsQueueOrderAndDropsDuplicateIDs() {
        let a = UUID(), b = UUID(), c = UUID()
        let result = QueuePlayedRemoval.trackIDsToRemove(queueTrackIDs: [c, a, c, b], currentTrackID: nil, isPlayed: { _ in true })
        XCTAssertEqual(result, [c, a, b])
    }

    func testRemovedTextUsesSingularAndPlural() {
        XCTAssertEqual(QueuePlayedRemoval.removedText(count: 1), "Removed 1 played track from the queue")
        XCTAssertEqual(QueuePlayedRemoval.removedText(count: 3), "Removed 3 played tracks from the queue")
    }

    func testButtonTitlesShowCountOnlyWhenPositive() {
        XCTAssertEqual(QueuePlayedRemoval.buttonTitle(count: 0), "Remove Played")
        XCTAssertEqual(QueuePlayedRemoval.buttonTitle(count: 2), "Remove Played (2)")
        XCTAssertEqual(QueuePlayedRemoval.undoTitle(count: 0), "Undo Remove Played")
        XCTAssertEqual(QueuePlayedRemoval.undoTitle(count: 2), "Undo Remove Played (2)")
    }
}
