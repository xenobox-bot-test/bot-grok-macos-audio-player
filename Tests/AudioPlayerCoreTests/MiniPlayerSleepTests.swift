import XCTest
@testable import AudioPlayerCore

final class MiniPlayerSleepTests: XCTestCase {
    func testChoicesOfferFourCountdownsAndThreeStopPoints() {
        XCTAssertEqual(MiniPlayerSleepChoice.allCases.map(\.title), [
            "15 Minutes", "30 Minutes", "45 Minutes", "1 Hour", "End of Track", "End of Chapter", "End of Queue"
        ])
        XCTAssertEqual(MiniPlayerSleepChoice.allCases.compactMap(\.minutes), [15, 30, 45, 60])
    }

    func testEachChoiceDescribesWhatItStarted() {
        XCTAssertEqual(MiniPlayerSleepChoice.fifteenMinutes.startedStatusText, "Sleep timer set to 15 minutes from the Mini Player")
        XCTAssertEqual(MiniPlayerSleepChoice.sixtyMinutes.startedStatusText, "Sleep timer set to 1 hour from the Mini Player")
        XCTAssertEqual(MiniPlayerSleepChoice.endOfTrack.startedStatusText, "Sleep timer stops at the end of this track")
        XCTAssertEqual(MiniPlayerSleepChoice.endOfChapter.startedStatusText, "Sleep timer stops at the end of this chapter")
        XCTAssertEqual(MiniPlayerSleepChoice.endOfQueue.startedStatusText, "Sleep timer stops at the end of the queue")
    }

    func testButtonHelpShowsTheRemainingTimeOnlyWhileTheTimerRuns() {
        XCTAssertEqual(MiniPlayerSleepText.buttonHelp(isActive: false, remainingText: "15:00"), "Sleep Timer")
        XCTAssertEqual(MiniPlayerSleepText.buttonHelp(isActive: true, remainingText: nil), "Sleep Timer")
        XCTAssertEqual(MiniPlayerSleepText.buttonHelp(isActive: true, remainingText: "14:59"), "Sleep Timer, 14:59")
    }

    func testExtendedStatusIncludesTheNewTimeLeftWhenKnown() {
        XCTAssertEqual(MiniPlayerSleepText.extendMinutes, 5)
        XCTAssertEqual(MiniPlayerSleepText.extendedStatusText(remainingText: "20:00"), "Added 5 minutes to the sleep timer, 20:00 left")
        XCTAssertEqual(MiniPlayerSleepText.extendedStatusText(remainingText: nil), "Added 5 minutes to the sleep timer")
    }
}
