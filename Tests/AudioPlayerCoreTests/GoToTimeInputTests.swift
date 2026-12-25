import XCTest
@testable import AudioPlayerCore

final class GoToTimeInputTests: XCTestCase {
    func testPlainSecondsAreParsed() {
        XCTAssertEqual(GoToTimeInput.parse("90"), .time(90))
        XCTAssertEqual(GoToTimeInput.parse("0"), .time(0))
    }

    func testFractionalSecondsAreParsed() {
        XCTAssertEqual(GoToTimeInput.parse("90.5"), .time(90.5))
        XCTAssertEqual(GoToTimeInput.parse("1:30.25"), .time(90.25))
    }

    func testMinutesAndSecondsAreParsed() {
        XCTAssertEqual(GoToTimeInput.parse("12:34"), .time(754))
        XCTAssertEqual(GoToTimeInput.parse("1:02"), .time(62))
        XCTAssertEqual(GoToTimeInput.parse("1:2"), .time(62))
    }

    func testMinutesBeyondFiftyNineAreAllowedWithoutHours() {
        XCTAssertEqual(GoToTimeInput.parse("75:00"), .time(4500))
    }

    func testHoursMinutesAndSecondsAreParsed() {
        XCTAssertEqual(GoToTimeInput.parse("1:02:03"), .time(3723))
        XCTAssertEqual(GoToTimeInput.parse("0:00:05"), .time(5))
    }

    func testSurroundingWhitespaceIsIgnored() {
        XCTAssertEqual(GoToTimeInput.parse("  2:05 \n"), .time(125))
    }

    func testBlankInputIsEmpty() {
        XCTAssertEqual(GoToTimeInput.parse(""), .empty)
        XCTAssertEqual(GoToTimeInput.parse("   "), .empty)
    }

    func testSecondsOfSixtyOrMoreAfterAColonAreInvalid() {
        XCTAssertEqual(GoToTimeInput.parse("1:60"), .invalid)
        XCTAssertEqual(GoToTimeInput.parse("1:00:60"), .invalid)
    }

    func testMinutesOfSixtyOrMoreWithHoursAreInvalid() {
        XCTAssertEqual(GoToTimeInput.parse("1:60:00"), .invalid)
    }

    func testMissingComponentsAreInvalid() {
        XCTAssertEqual(GoToTimeInput.parse("1:"), .invalid)
        XCTAssertEqual(GoToTimeInput.parse(":30"), .invalid)
        XCTAssertEqual(GoToTimeInput.parse("1::02"), .invalid)
        XCTAssertEqual(GoToTimeInput.parse("1:02:"), .invalid)
    }

    func testTooManyColonsAreInvalid() {
        XCTAssertEqual(GoToTimeInput.parse("1:02:03:04"), .invalid)
    }

    func testLettersSignsAndExtraDotsAreInvalid() {
        XCTAssertEqual(GoToTimeInput.parse("abc"), .invalid)
        XCTAssertEqual(GoToTimeInput.parse("-5"), .invalid)
        XCTAssertEqual(GoToTimeInput.parse("+5"), .invalid)
        XCTAssertEqual(GoToTimeInput.parse("1.2.3"), .invalid)
        XCTAssertEqual(GoToTimeInput.parse("1."), .invalid)
        XCTAssertEqual(GoToTimeInput.parse("1.5:30"), .invalid)
        XCTAssertEqual(GoToTimeInput.parse("12m"), .invalid)
    }
}
