import XCTest
@testable import AudioPlayerCore

final class LibrarySortOrderTests: XCTestCase {
    private func track(_ title: String, album: String? = nil, artist: String? = nil, duration: TimeInterval = 100) -> AudioTrack {
        AudioTrack(url: URL(fileURLWithPath: "/lib/\(title).m4a"), title: title, artist: artist, album: album, duration: duration)
    }

    private func titles(_ tracks: [AudioTrack]) -> [String] {
        tracks.map(\.title)
    }

    func testEverySortOrderHasItsOwnMenuTitle() {
        XCTAssertEqual(LibrarySortOrder.allCases.map(\.title), [
            "Library Order",
            "Title A to Z",
            "Title Z to A",
            "Show or Artist A to Z",
            "Show or Artist Z to A",
            "Shortest First",
            "Longest First",
            "Recently Played First",
            "Highest Rated First",
            "Lowest Rated First"
        ])
    }

    func testLibraryOrderKeepsTheGivenOrder() {
        let tracks = [track("Charlie"), track("Alpha"), track("Bravo")]
        XCTAssertEqual(titles(LibrarySortOrder.libraryOrder.sorted(tracks)), ["Charlie", "Alpha", "Bravo"])
    }

    func testTitleAscendingSortsCaseInsensitively() {
        let tracks = [track("banana"), track("Apple"), track("cherry")]
        XCTAssertEqual(titles(LibrarySortOrder.titleAscending.sorted(tracks)), ["Apple", "banana", "cherry"])
    }

    func testTitleAscendingUsesNaturalNumberOrder() {
        let tracks = [track("Episode 10"), track("Episode 2"), track("Episode 1")]
        XCTAssertEqual(titles(LibrarySortOrder.titleAscending.sorted(tracks)), ["Episode 1", "Episode 2", "Episode 10"])
    }

    func testTitleDescendingReversesTitleOrder() {
        let tracks = [track("Episode 2"), track("Episode 10"), track("Episode 1")]
        XCTAssertEqual(titles(LibrarySortOrder.titleDescending.sorted(tracks)), ["Episode 10", "Episode 2", "Episode 1"])
    }

    func testTracksWithTheSameTitleKeepTheirLibraryOrder() {
        let first = track("Same")
        let second = track("Same")
        let other = track("Another")
        XCTAssertEqual(LibrarySortOrder.titleAscending.sorted([first, second, other]).map(\.id), [other.id, first.id, second.id])
        XCTAssertEqual(LibrarySortOrder.titleDescending.sorted([first, second, other]).map(\.id), [first.id, second.id, other.id])
    }

    func testShowAscendingGroupsByAlbumThenArtist() {
        let tracks = [
            track("Zeta Talk", artist: "Zed"),
            track("Tech Two", album: "Daily Tech"),
            track("Alpha Song", artist: "Alpha Band"),
            track("Tech One", album: "Daily Tech")
        ]
        XCTAssertEqual(titles(LibrarySortOrder.showAscending.sorted(tracks)), ["Alpha Song", "Tech Two", "Tech One", "Zeta Talk"])
    }

    func testShowDescendingReversesShowsButKeepsTracksWithoutShowLast() {
        let tracks = [
            track("No Show"),
            track("Alpha Song", artist: "Alpha Band"),
            track("Zeta Talk", artist: "Zed")
        ]
        XCTAssertEqual(titles(LibrarySortOrder.showDescending.sorted(tracks)), ["Zeta Talk", "Alpha Song", "No Show"])
    }

    func testShowAscendingPutsTracksWithoutShowOrArtistLast() {
        let tracks = [track("No Show"), track("Zeta Talk", artist: "Zed"), track("Alpha Song", artist: "Alpha Band")]
        XCTAssertEqual(titles(LibrarySortOrder.showAscending.sorted(tracks)), ["Alpha Song", "Zeta Talk", "No Show"])
    }

    func testShortestFirstOrdersByDuration() {
        let tracks = [track("Long", duration: 3600), track("Short", duration: 60), track("Medium", duration: 600)]
        XCTAssertEqual(titles(LibrarySortOrder.shortestFirst.sorted(tracks)), ["Short", "Medium", "Long"])
    }

    func testLongestFirstOrdersByDuration() {
        let tracks = [track("Long", duration: 3600), track("Short", duration: 60), track("Medium", duration: 600)]
        XCTAssertEqual(titles(LibrarySortOrder.longestFirst.sorted(tracks)), ["Long", "Medium", "Short"])
    }

    func testEqualDurationsKeepTheirLibraryOrder() {
        let first = track("First", duration: 300)
        let second = track("Second", duration: 300)
        let short = track("Short", duration: 10)
        XCTAssertEqual(LibrarySortOrder.shortestFirst.sorted([first, second, short]).map(\.id), [short.id, first.id, second.id])
    }

    func testRecentlyPlayedFirstPutsLatestPlayFirstAndNeverPlayedLast() {
        let old = track("Old")
        let never = track("Never")
        let latest = track("Latest")
        let dates = [old.id: Date(timeIntervalSince1970: 100), latest.id: Date(timeIntervalSince1970: 900)]
        let sorted = LibrarySortOrder.recentlyPlayedFirst.sorted([old, never, latest]) { dates[$0] }
        XCTAssertEqual(titles(sorted), ["Latest", "Old", "Never"])
    }

    func testRecentlyPlayedFirstKeepsLibraryOrderWhenNothingWasPlayed() {
        let tracks = [track("Charlie"), track("Alpha"), track("Bravo")]
        XCTAssertEqual(titles(LibrarySortOrder.recentlyPlayedFirst.sorted(tracks)), ["Charlie", "Alpha", "Bravo"])
    }

    func testStoredUnknownOrMissingSortOrderFallsBackToLibraryOrder() {
        XCTAssertEqual(LibrarySortOrder.stored(nil), .libraryOrder)
        XCTAssertEqual(LibrarySortOrder.stored("byColor"), .libraryOrder)
        XCTAssertEqual(LibrarySortOrder.stored("longestFirst"), .longestFirst)
    }

    func testPreferencesRoundTripKeepsTheLibrarySortOrder() throws {
        let preferences = PlaybackPreferences(librarySortOrder: LibrarySortOrder.titleDescending.rawValue)
        let data = try JSONEncoder().encode(preferences)
        let decoded = try JSONDecoder().decode(PlaybackPreferences.self, from: data)
        XCTAssertEqual(decoded.librarySortOrder, "titleDescending")
    }

    func testPreferencesWithoutSortOrderDecodeAsLibraryOrder() throws {
        let decoded = try JSONDecoder().decode(PlaybackPreferences.self, from: Data("{}".utf8))
        XCTAssertEqual(decoded.librarySortOrder, "libraryOrder")
    }

    func testPreferencesWithUnreadableSortOrderKeepOtherSettings() throws {
        let decoded = try JSONDecoder().decode(PlaybackPreferences.self, from: Data(#"{"librarySortOrder": 7, "volume": 0.5}"#.utf8))
        XCTAssertEqual(decoded.librarySortOrder, "libraryOrder")
        XCTAssertEqual(decoded.volume, 0.5)
    }

    func testPreferencesNormalizeAnUnknownSortOrderName() {
        XCTAssertEqual(PlaybackPreferences(librarySortOrder: "byColor").librarySortOrder, "libraryOrder")
    }
}
