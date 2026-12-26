import XCTest
@testable import AudioPlayerCore

final class MiniPlayerShowNotesTests: XCTestCase {
    func testBareMinuteSecondStampsAreDetectedWithTheirLabels() {
        let stamps = MiniPlayerShowNotesParser.timestamps(in: "12:34 Guest intro\n45:00 - Wrap up")
        XCTAssertEqual(stamps.map(\.time), [754, 2700])
        XCTAssertEqual(stamps.map(\.stamp), ["12:34", "45:00"])
        XCTAssertEqual(stamps.map(\.label), ["Guest intro", "Wrap up"])
        XCTAssertEqual(stamps.map(\.lineIndex), [0, 1])
    }

    func testHourStampsAndBracketedStampsAreDetected() {
        let stamps = MiniPlayerShowNotesParser.timestamps(in: "[1:02:03] Deep dive\nSee 0:05:09 for the demo")
        XCTAssertEqual(stamps.map(\.time), [3723, 309])
        XCTAssertEqual(stamps.map(\.stamp), ["1:02:03", "0:05:09"])
        XCTAssertEqual(stamps.map(\.label), ["Deep dive", "See for the demo"])
    }

    func testMinutesAboveFiftyNineAreAllowedInMinuteSecondStamps() {
        let stamps = MiniPlayerShowNotesParser.timestamps(in: "75:10 Bonus")
        XCTAssertEqual(stamps.map(\.time), [4510])
    }

    func testRatiosVersionsAndInvalidSecondsAreNotTimestamps() {
        XCTAssertTrue(MiniPlayerShowNotesParser.timestamps(in: "Version 1.2:30 release").isEmpty)
        XCTAssertTrue(MiniPlayerShowNotesParser.timestamps(in: "Ends at 12:75").isEmpty)
        XCTAssertTrue(MiniPlayerShowNotesParser.timestamps(in: "Clock 1:60:00").isEmpty)
        XCTAssertTrue(MiniPlayerShowNotesParser.timestamps(in: "Ratio 3:4").isEmpty)
        XCTAssertTrue(MiniPlayerShowNotesParser.timestamps(in: "Span 1:02:03:04").isEmpty)
        XCTAssertTrue(MiniPlayerShowNotesParser.timestamps(in: "[12:34 without closing").isEmpty)
    }

    func testTwoStampsOnOneLineAreBothDetected() {
        let stamps = MiniPlayerShowNotesParser.timestamps(in: "02:00 to 03:30 debate")
        XCTAssertEqual(stamps.map(\.time), [120, 210])
    }

    func testSectionsStartAtEachTimestampLineAndKeepFollowingLines() {
        let text = "Episode about Swift\n00:30 Intro\nWelcome\n10:00 Interview\n1:00:00 Outro"
        let sections = MiniPlayerShowNotesParser.sections(in: text, at: 0)
        XCTAssertEqual(sections.count, 4)
        XCTAssertEqual(sections.map(\.start), [nil, 30, 600, 3600])
        XCTAssertEqual(sections[1].lines, ["00:30 Intro", "Welcome"])
    }

    func testCurrentSectionIsTheLatestTimestampAtOrBeforeThePlayhead() {
        let text = "Notes\n00:30 Intro\n10:00 Interview\n20:00 Outro"
        XCTAssertEqual(MiniPlayerShowNotesParser.sections(in: text, at: 5).firstIndex(where: \.isCurrent), 0)
        XCTAssertEqual(MiniPlayerShowNotesParser.sections(in: text, at: 30).firstIndex(where: \.isCurrent), 1)
        XCTAssertEqual(MiniPlayerShowNotesParser.sections(in: text, at: 1199).firstIndex(where: \.isCurrent), 2)
        XCTAssertEqual(MiniPlayerShowNotesParser.sections(in: text, at: 5000).firstIndex(where: \.isCurrent), 3)
    }

    func testCurrentSectionWithoutAPreambleIsTheFirstSectionBeforeItsTimestamp() {
        let sections = MiniPlayerShowNotesParser.sections(in: "00:30 Intro\n10:00 Interview", at: 0)
        XCTAssertEqual(sections.firstIndex(where: \.isCurrent), 0)
    }

    func testEmptyNotesHaveNoSections() {
        XCTAssertTrue(MiniPlayerShowNotesParser.sections(in: "  \n ", at: 10).isEmpty)
    }

    func testFilterKeepsSectionsMatchingIgnoringCaseAndDiacritics() {
        let sections = MiniPlayerShowNotesParser.sections(in: "00:30 Café chat\n10:00 Interview", at: 0)
        XCTAssertEqual(MiniPlayerShowNotesParser.filtered(sections, query: "cafe").map(\.start), [30])
        XCTAssertEqual(MiniPlayerShowNotesParser.filtered(sections, query: "INTER").map(\.start), [600])
        XCTAssertEqual(MiniPlayerShowNotesParser.filtered(sections, query: "  ").count, 2)
    }

    func testBadgeShowsNotesUntilTimestampsExist() {
        XCTAssertEqual(MiniPlayerShowNotesText.badge(timestampCount: 0), "Notes")
        XCTAssertEqual(MiniPlayerShowNotesText.badge(timestampCount: 3), "3")
        XCTAssertEqual(MiniPlayerShowNotesText.timestampCountText(1), "1 timestamp")
        XCTAssertEqual(MiniPlayerShowNotesText.timestampCountText(2), "2 timestamps")
        XCTAssertEqual(MiniPlayerShowNotesText.jumpedStatus(stamp: "12:34", label: "Guest intro"), "Jumped to 12:34 Guest intro")
    }
}
