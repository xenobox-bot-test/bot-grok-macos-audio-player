import XCTest
@testable import AudioPlayerCore

final class UpNextSortTests: XCTestCase {
    private let a = UUID()
    private let b = UUID()
    private let c = UUID()
    private let d = UUID()

    func testReverseTurnsUpcomingOrderAround() {
        let result = UpNextSort.sortedIDs([a, b, c, d], by: .reverse, duration: { _ in 0 }, isPlayed: { _ in false })
        XCTAssertEqual(result, [d, c, b, a])
    }

    func testShortestFirstOrdersByDuration() {
        let durations: [UUID: TimeInterval] = [a: 900, b: 300, c: 1200, d: 600]
        let result = UpNextSort.sortedIDs([a, b, c, d], by: .shortestFirst, duration: { durations[$0] ?? 0 }, isPlayed: { _ in false })
        XCTAssertEqual(result, [b, d, a, c])
    }

    func testLongestFirstOrdersByDuration() {
        let durations: [UUID: TimeInterval] = [a: 900, b: 300, c: 1200, d: 600]
        let result = UpNextSort.sortedIDs([a, b, c, d], by: .longestFirst, duration: { durations[$0] ?? 0 }, isPlayed: { _ in false })
        XCTAssertEqual(result, [c, a, d, b])
    }

    func testEqualDurationsKeepTheirUpcomingOrder() {
        let durations: [UUID: TimeInterval] = [a: 600, b: 300, c: 600, d: 300]
        XCTAssertEqual(UpNextSort.sortedIDs([a, b, c, d], by: .shortestFirst, duration: { durations[$0] ?? 0 }, isPlayed: { _ in false }), [b, d, a, c])
        XCTAssertEqual(UpNextSort.sortedIDs([a, b, c, d], by: .longestFirst, duration: { durations[$0] ?? 0 }, isPlayed: { _ in false }), [a, c, b, d])
    }

    func testUnplayedFirstMovesPlayedTracksBehindAndKeepsOrderInsideEachGroup() {
        let played: Set<UUID> = [a, c]
        let result = UpNextSort.sortedIDs([a, b, c, d], by: .unplayedFirst, duration: { _ in 0 }, isPlayed: played.contains)
        XCTAssertEqual(result, [b, d, a, c])
    }

    func testUnplayedFirstLeavesAnAllUnplayedListUnchanged() {
        let result = UpNextSort.sortedIDs([a, b, c], by: .unplayedFirst, duration: { _ in 0 }, isPlayed: { _ in false })
        XCTAssertEqual(result, [a, b, c])
    }

    func testSortingShortListsKeepsThem() {
        for order in UpNextSortOrder.allCases {
            XCTAssertEqual(UpNextSort.sortedIDs([], by: order, duration: { _ in 0 }, isPlayed: { _ in true }), [])
            XCTAssertEqual(UpNextSort.sortedIDs([a], by: order, duration: { _ in 0 }, isPlayed: { _ in true }), [a])
        }
    }

    func testEverySortKeepsTheSameTracks() {
        for order in UpNextSortOrder.allCases {
            let result = UpNextSort.sortedIDs([a, b, c, d], by: order, duration: { id in Double(id.uuidString.utf8.reduce(0) { $0 + Int($1) } % 7) }, isPlayed: { $0 == b })
            XCTAssertEqual(Set(result), Set([a, b, c, d]))
            XCTAssertEqual(result.count, 4)
        }
    }

    func testMenuTitlesAndStatusTexts() {
        XCTAssertEqual(UpNextSortOrder.allCases.map(\.title), ["Reverse Order", "Shortest First", "Longest First", "Unplayed First"])
        XCTAssertEqual(UpNextSort.sortedText(order: .reverse, count: 4), "Reversed Up Next (4 tracks)")
        XCTAssertEqual(UpNextSort.sortedText(order: .shortestFirst, count: 1), "Sorted Up Next by shortest first (1 track)")
        XCTAssertEqual(UpNextSort.sortedText(order: .unplayedFirst, count: 3), "Moved unplayed tracks to the front of Up Next (3 tracks)")
        XCTAssertEqual(UpNextSort.menuHelp(upcomingCount: 1), "Up Next needs at least two tracks to sort")
        XCTAssertEqual(UpNextSort.menuHelp(upcomingCount: 3), "Reorder the 3 tracks in Up Next without changing the track playing")
    }
}
