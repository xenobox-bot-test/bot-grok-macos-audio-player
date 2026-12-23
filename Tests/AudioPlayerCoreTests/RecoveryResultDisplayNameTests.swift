import XCTest
@testable import AudioPlayerCore

final class RecoveryResultDisplayNameTests: XCTestCase {
    func testEveryRecoveryResultHasDisplayName() {
        XCTAssertEqual(RecoveryResult.pending.displayName, "waiting for recovery")
        XCTAssertEqual(RecoveryResult.skippedToNextTrack.displayName, "skipped to the next track")
        XCTAssertEqual(RecoveryResult.retriedSuccessfully.displayName, "retried successfully")
        XCTAssertEqual(RecoveryResult.stoppedNoPlayableTrack.displayName, "no playable track remains")
        XCTAssertEqual(RecoveryResult.stoppedAtFailureLimit.displayName, "stopped after repeated failures")
        XCTAssertEqual(RecoveryResult.stoppedByPolicy.displayName, "stopped on the failed track")
    }
}
