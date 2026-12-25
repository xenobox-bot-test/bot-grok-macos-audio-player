import XCTest
@testable import AudioPlayerCore

final class LibraryDurationFilterTests: XCTestCase {
    private func track(_ title: String, duration: TimeInterval) -> AudioTrack {
        AudioTrack(url: URL(fileURLWithPath: "/lib/\(title).m4a"), title: title, duration: duration, kind: .podcast)
    }

    func testAnyLengthIncludesEveryDuration() {
        for seconds in [0, 1, 899, 900, 2699, 2700, 7200] as [TimeInterval] {
            XCTAssertTrue(LibraryDurationFilter.anyLength.includes(duration: seconds))
        }
        XCTAssertFalse(LibraryDurationFilter.anyLength.isActive)
    }

    func testUnder15MinutesStopsJustBefore15Minutes() {
        XCTAssertTrue(LibraryDurationFilter.under15Minutes.includes(duration: 0))
        XCTAssertTrue(LibraryDurationFilter.under15Minutes.includes(duration: 899.9))
        XCTAssertFalse(LibraryDurationFilter.under15Minutes.includes(duration: 900))
    }

    func test15To45MinutesIncludes15MinutesAndStopsBefore45Minutes() {
        XCTAssertFalse(LibraryDurationFilter.from15To45Minutes.includes(duration: 899.9))
        XCTAssertTrue(LibraryDurationFilter.from15To45Minutes.includes(duration: 900))
        XCTAssertTrue(LibraryDurationFilter.from15To45Minutes.includes(duration: 2699.9))
        XCTAssertFalse(LibraryDurationFilter.from15To45Minutes.includes(duration: 2700))
    }

    func test45MinutesOrLongerStartsAt45Minutes() {
        XCTAssertFalse(LibraryDurationFilter.over45Minutes.includes(duration: 2699.9))
        XCTAssertTrue(LibraryDurationFilter.over45Minutes.includes(duration: 2700))
        XCTAssertTrue(LibraryDurationFilter.over45Minutes.includes(duration: 10_000))
    }

    func testEveryDurationBelongsToExactlyOneActiveRange() {
        for seconds in stride(from: 0.0, through: 3600.0, by: 30.0) {
            let matches = LibraryDurationFilter.allCases.filter { $0.isActive && $0.includes(duration: seconds) }
            XCTAssertEqual(matches.count, 1, "duration \(seconds)")
        }
    }

    func testInvalidDurationsCountAsZeroLength() {
        XCTAssertTrue(LibraryDurationFilter.under15Minutes.includes(duration: .nan))
        XCTAssertTrue(LibraryDurationFilter.under15Minutes.includes(duration: -50))
        XCTAssertFalse(LibraryDurationFilter.over45Minutes.includes(duration: .infinity))
    }

    func testFilteredKeepsMatchingTracksInTheirOrder() {
        let tracks = [track("Long", duration: 3600), track("Short", duration: 300), track("Medium", duration: 1800), track("Tiny", duration: 60)]
        XCTAssertEqual(LibraryDurationFilter.anyLength.filtered(tracks).map(\.title), ["Long", "Short", "Medium", "Tiny"])
        XCTAssertEqual(LibraryDurationFilter.under15Minutes.filtered(tracks).map(\.title), ["Short", "Tiny"])
        XCTAssertEqual(LibraryDurationFilter.from15To45Minutes.filtered(tracks).map(\.title), ["Medium"])
        XCTAssertEqual(LibraryDurationFilter.over45Minutes.filtered(tracks).map(\.title), ["Long"])
    }

    func testTitlesDescribeEachRange() {
        XCTAssertEqual(LibraryDurationFilter.allCases.map(\.title), ["Any Length", "Under 15 min", "15-45 min", "45 min or Longer"])
    }

    func testStoredFallsBackToAnyLengthForUnknownValues() {
        XCTAssertEqual(LibraryDurationFilter.stored("over45Minutes"), .over45Minutes)
        XCTAssertEqual(LibraryDurationFilter.stored("byMood"), .anyLength)
        XCTAssertEqual(LibraryDurationFilter.stored(nil), .anyLength)
    }

    func testPreferencesRoundTripTheDurationFilter() throws {
        let preferences = PlaybackPreferences(libraryDurationFilter: LibraryDurationFilter.from15To45Minutes.rawValue)
        let data = try JSONEncoder().encode(preferences)
        let decoded = try JSONDecoder().decode(PlaybackPreferences.self, from: data)
        XCTAssertEqual(decoded.libraryDurationFilter, "from15To45Minutes")
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["libraryDurationFilter"] as? String, "from15To45Minutes")
    }

    func testPreferencesOmitTheDefaultDurationFilterAndReadOlderFiles() throws {
        let data = try JSONEncoder().encode(PlaybackPreferences())
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertNil(object["libraryDurationFilter"])
        let legacy = try JSONDecoder().decode(PlaybackPreferences.self, from: Data(#"{"rate":1.5,"librarySortOrder":"titleAscending"}"#.utf8))
        XCTAssertEqual(legacy.libraryDurationFilter, "anyLength")
        XCTAssertEqual(legacy.librarySortOrder, "titleAscending")
    }

    func testPreferencesNormalizeUnknownOrMistypedDurationFilters() throws {
        XCTAssertEqual(PlaybackPreferences(libraryDurationFilter: "byMood").libraryDurationFilter, "anyLength")
        let mistyped = try JSONDecoder().decode(PlaybackPreferences.self, from: Data(#"{"libraryDurationFilter": 12}"#.utf8))
        XCTAssertEqual(mistyped.libraryDurationFilter, "anyLength")
    }
}
