import XCTest
@testable import AudioPlayerCore

final class MiniPlayerSkipTrimTests: XCTestCase {
    func testStoredSkipSecondsKeepsOnlyPresets() {
        XCTAssertEqual(MiniPlayerSkipTrim.storedSkipSeconds(5), 5)
        XCTAssertEqual(MiniPlayerSkipTrim.storedSkipSeconds(45), 45)
        XCTAssertNil(MiniPlayerSkipTrim.storedSkipSeconds(20))
        XCTAssertNil(MiniPlayerSkipTrim.storedSkipSeconds(nil))
    }

    func testEffectiveSkipSecondsFallsBackToTheSharedInterval() {
        XCTAssertEqual(MiniPlayerSkipTrim.effectiveSkipSeconds(stored: nil, shared: .thirty), 30)
        XCTAssertEqual(MiniPlayerSkipTrim.effectiveSkipSeconds(stored: 5, shared: .thirty), 5)
        XCTAssertEqual(MiniPlayerSkipTrim.effectiveSkipSeconds(stored: 7, shared: .fifteen), 15)
    }

    func testFiveSecondSkipUsesThePlainSymbol() {
        XCTAssertEqual(MiniPlayerSkipTrim.symbolName(backward: true, seconds: 5), "gobackward")
        XCTAssertEqual(MiniPlayerSkipTrim.symbolName(backward: false, seconds: 45), "goforward.45")
    }

    func testPlayableRangeDescribesTheWholeEpisodeWithoutTrim() {
        XCTAssertEqual(
            MiniPlayerSkipTrim.playableRangeText(introSeconds: 0, outroSeconds: 0, duration: 300),
            "Plays the whole episode, 5:00 long"
        )
    }

    func testPlayableRangeShrinksByIntroAndOutro() {
        XCTAssertEqual(MiniPlayerSkipTrim.playableStart(introSeconds: 30, outroSeconds: 60, duration: 300), 30)
        XCTAssertEqual(MiniPlayerSkipTrim.playableEnd(introSeconds: 30, outroSeconds: 60, duration: 300), 240)
        XCTAssertEqual(
            MiniPlayerSkipTrim.playableRangeText(introSeconds: 30, outroSeconds: 60, duration: 300),
            "Plays 0:30 to 4:00, 3:30 of 5:00"
        )
    }

    func testPlayableRangeIgnoresTrimThatWouldOverlap() {
        XCTAssertEqual(MiniPlayerSkipTrim.playableStart(introSeconds: 280, outroSeconds: 60, duration: 300), 0)
        XCTAssertEqual(MiniPlayerSkipTrim.playableEnd(introSeconds: 280, outroSeconds: 60, duration: 300), 300)
    }

    func testPlayableRangeAsksForPlaybackWhenDurationIsUnknown() {
        XCTAssertEqual(
            MiniPlayerSkipTrim.playableRangeText(introSeconds: 30, outroSeconds: 0, duration: 0),
            MiniPlayerSkipTrimText.rangeUnknown
        )
    }

    func testBadgeShowsSkipSecondsAndTrimClocks() {
        XCTAssertEqual(
            MiniPlayerSkipTrim.badgeText(backwardSeconds: 10, forwardSeconds: 30, introSeconds: 0, outroSeconds: 0),
            "-10/+30"
        )
        XCTAssertEqual(
            MiniPlayerSkipTrim.badgeText(backwardSeconds: 15, forwardSeconds: 15, introSeconds: 30, outroSeconds: 45),
            "-15/+15 I 0:30 O 0:45"
        )
    }

    func testHighlightFollowsCustomSkipOrTrim() {
        XCTAssertFalse(MiniPlayerSkipTrim.isHighlighted(backwardSeconds: 15, forwardSeconds: 15, shared: .fifteen, introSeconds: 0, outroSeconds: 0))
        XCTAssertTrue(MiniPlayerSkipTrim.isHighlighted(backwardSeconds: 5, forwardSeconds: 15, shared: .fifteen, introSeconds: 0, outroSeconds: 0))
        XCTAssertTrue(MiniPlayerSkipTrim.isHighlighted(backwardSeconds: 15, forwardSeconds: 15, shared: .fifteen, introSeconds: 0, outroSeconds: 10))
    }

    func testMiniPlayerSettingsRoundTripDirectionalSkipSeconds() throws {
        var settings = MiniPlayerSettings(skipInterval: .thirty, backwardSkipSeconds: 5, forwardSkipSeconds: 45)
        settings.backwardSkipSeconds = 5
        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(MiniPlayerSettings.self, from: data)
        XCTAssertEqual(decoded.backwardSkipSeconds, 5)
        XCTAssertEqual(decoded.forwardSkipSeconds, 45)
        XCTAssertEqual(decoded.skipInterval, .thirty)
    }

    func testOlderMiniPlayerSettingsDecodeWithoutDirectionalSkipSeconds() throws {
        let json = Data(#"{"skipInterval":30}"#.utf8)
        let decoded = try JSONDecoder().decode(MiniPlayerSettings.self, from: json)
        XCTAssertEqual(decoded.skipInterval, .thirty)
        XCTAssertNil(decoded.backwardSkipSeconds)
        XCTAssertNil(decoded.forwardSkipSeconds)
    }

    func testInvalidDirectionalSkipSecondsAreDropped() {
        let settings = MiniPlayerSettings(backwardSkipSeconds: 12, forwardSkipSeconds: 60)
        XCTAssertNil(settings.backwardSkipSeconds)
        XCTAssertEqual(settings.forwardSkipSeconds, 60)
    }


    func testOverlappingIntroAndOutroAreReportedAsIgnored() {
        XCTAssertEqual(
            MiniPlayerSkipTrim.playableRangeText(introSeconds: 200, outroSeconds: 150, duration: 300),
            "Intro and outro skip overlap, so the whole episode plays, 5:00 long"
        )
    }

    func testIntroPastTheEndIsReportedAsIgnored() {
        XCTAssertEqual(
            MiniPlayerSkipTrim.playableRangeText(introSeconds: 300, outroSeconds: 0, duration: 300),
            "Intro skip is not shorter than this episode, so the whole episode plays, 5:00 long"
        )
    }

    func testOutroPastTheEndKeepsAnAppliedIntro() {
        XCTAssertEqual(
            MiniPlayerSkipTrim.playableRangeText(introSeconds: 30, outroSeconds: 400, duration: 300),
            "Outro skip is not shorter than this episode, so it plays from 0:30 to the end"
        )
        XCTAssertEqual(
            MiniPlayerSkipTrim.playableRangeText(introSeconds: 0, outroSeconds: 300, duration: 300),
            "Outro skip is not shorter than this episode, so the whole episode plays, 5:00 long"
        )
    }

    func testRejectedIntroTextExplainsOverlapAndLength() {
        XCTAssertEqual(
            MiniPlayerSkipTrim.rejectedIntroText(introSeconds: 250, outroSeconds: 60, duration: 300),
            "Intro skip of 4:10 would overlap the outro skip, so it was not changed"
        )
        XCTAssertEqual(
            MiniPlayerSkipTrim.rejectedIntroText(introSeconds: 300, outroSeconds: 0, duration: 300),
            "Intro skip of 5:00 is not shorter than this 5:00 episode, so it was not changed"
        )
        XCTAssertNil(MiniPlayerSkipTrim.rejectedIntroText(introSeconds: 30, outroSeconds: 60, duration: 300))
        XCTAssertNil(MiniPlayerSkipTrim.rejectedIntroText(introSeconds: 0, outroSeconds: 60, duration: 300))
        XCTAssertNil(MiniPlayerSkipTrim.rejectedIntroText(introSeconds: 290, outroSeconds: 60, duration: 0))
    }

    func testRejectedOutroTextExplainsOverlapAndLength() {
        XCTAssertEqual(
            MiniPlayerSkipTrim.rejectedOutroText(outroSeconds: 120, introSeconds: 200, duration: 300),
            "Outro skip of 2:00 would overlap the intro skip, so it was not changed"
        )
        XCTAssertEqual(
            MiniPlayerSkipTrim.rejectedOutroText(outroSeconds: 360, introSeconds: 0, duration: 300),
            "Outro skip of 6:00 is not shorter than this 5:00 episode, so it was not changed"
        )
        XCTAssertNil(MiniPlayerSkipTrim.rejectedOutroText(outroSeconds: 60, introSeconds: 30, duration: 300))
        XCTAssertNil(MiniPlayerSkipTrim.rejectedOutroText(outroSeconds: 0, introSeconds: 290, duration: 300))
    }
}
