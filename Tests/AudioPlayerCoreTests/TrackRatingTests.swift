import XCTest
@testable import AudioPlayerCore

@MainActor
final class TrackRatingTests: XCTestCase {
    private let first = UUID()
    private let second = UUID()
    private let third = UUID()

    func testNormalizeDropsInvalidStarsAndKeepsTheFirstRatingPerTrack() {
        let ratings = [
            TrackRating(trackID: first, stars: 4),
            TrackRating(trackID: first, stars: 2),
            TrackRating(trackID: second, stars: 0),
            TrackRating(trackID: third, stars: 6)
        ]
        XCTAssertEqual(TrackRatingLog.normalized(ratings), [TrackRating(trackID: first, stars: 4)])
    }

    func testSettingARatingReplacesThePreviousStarsForThatTrack() {
        var ratings = TrackRatingLog.setting(2, for: first, in: [])
        ratings = TrackRatingLog.setting(5, for: first, in: ratings)
        ratings = TrackRatingLog.setting(3, for: second, in: ratings)
        XCTAssertEqual(TrackRatingLog.stars(for: first, in: ratings), 5)
        XCTAssertEqual(TrackRatingLog.stars(for: second, in: ratings), 3)
        XCTAssertEqual(ratings.count, 2)
    }

    func testSettingStarsOutsideOneToFiveLeavesRatingsUnchanged() {
        let ratings = [TrackRating(trackID: first, stars: 3)]
        XCTAssertEqual(TrackRatingLog.setting(0, for: first, in: ratings), ratings)
        XCTAssertEqual(TrackRatingLog.setting(9, for: second, in: ratings), ratings)
    }

    func testClearingAndKeepingRemoveRatings() {
        let ratings = [TrackRating(trackID: first, stars: 1), TrackRating(trackID: second, stars: 5)]
        XCTAssertEqual(TrackRatingLog.clearing(first, in: ratings), [TrackRating(trackID: second, stars: 5)])
        XCTAssertEqual(TrackRatingLog.keeping(trackIDs: [first], in: ratings), [TrackRating(trackID: first, stars: 1)])
    }

    func testBadgeAndChoiceTitles() {
        XCTAssertEqual(TrackRatingLog.badgeText(stars: 3), "★★★")
        XCTAssertEqual(TrackRatingLog.starsText(1), "1 star")
        XCTAssertEqual(TrackRatingLog.starsText(4), "4 stars")
        XCTAssertEqual(TrackRatingLog.choiceTitle(stars: 4, current: 4), "★★★★ 4 stars (current)")
        XCTAssertEqual(TrackRatingLog.choiceTitle(stars: 2, current: 4), "★★ 2 stars")
    }

    func testRatingFilterMatchesUnratedAndMinimumStars() {
        XCTAssertTrue(LibraryRatingFilter.anyRating.includes(stars: nil))
        XCTAssertTrue(LibraryRatingFilter.unrated.includes(stars: nil))
        XCTAssertFalse(LibraryRatingFilter.unrated.includes(stars: 1))
        XCTAssertTrue(LibraryRatingFilter.threeStarsOrMore.includes(stars: 3))
        XCTAssertFalse(LibraryRatingFilter.threeStarsOrMore.includes(stars: 2))
        XCTAssertFalse(LibraryRatingFilter.fourStarsOrMore.includes(stars: nil))
        XCTAssertTrue(LibraryRatingFilter.fiveStars.includes(stars: 5))
        XCTAssertFalse(LibraryRatingFilter.fiveStars.includes(stars: 4))
        XCTAssertEqual(LibraryRatingFilter.stored("fiveStars"), .fiveStars)
        XCTAssertEqual(LibraryRatingFilter.stored("broken"), .anyRating)
        XCTAssertEqual(LibraryRatingFilter.stored(nil), .anyRating)
    }

    func testRatingSortPutsHighestOrLowestFirstAndUnratedLast() {
        let a = AudioTrack(url: URL(fileURLWithPath: "/a.mp3"), title: "A")
        let b = AudioTrack(url: URL(fileURLWithPath: "/b.mp3"), title: "B")
        let c = AudioTrack(url: URL(fileURLWithPath: "/c.mp3"), title: "C")
        let d = AudioTrack(url: URL(fileURLWithPath: "/d.mp3"), title: "D")
        let stars: [UUID: Int] = [a.id: 2, c.id: 5, d.id: 2]
        let lookup: (UUID) -> Int? = { stars[$0] }
        XCTAssertEqual(LibrarySortOrder.highestRatedFirst.sorted([a, b, c, d], stars: lookup).map(\.title), ["C", "A", "D", "B"])
        XCTAssertEqual(LibrarySortOrder.lowestRatedFirst.sorted([a, b, c, d], stars: lookup).map(\.title), ["A", "D", "C", "B"])
        XCTAssertEqual(LibrarySortOrder.stored("highestRatedFirst"), .highestRatedFirst)
    }

    func testFileStoreKeepsRatingsAcrossSavingOtherLibraryData() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("track-ratings-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/a.mp3"), title: "A")
        let store = FileLibraryStore(fileURL: url)
        store.saveLibrary([track])
        store.saveTrackRatings([TrackRating(trackID: track.id, stars: 4), TrackRating(trackID: UUID(), stars: 8)])
        store.saveFavoriteTrackIDs([track.id])
        XCTAssertEqual(FileLibraryStore(fileURL: url).loadTrackRatings(), [TrackRating(trackID: track.id, stars: 4)])
        XCTAssertEqual(FileLibraryStore(fileURL: url).loadLibrary(), [track])
    }

    func testOlderLibraryFileWithoutRatingsLoadsNoRatings() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("track-ratings-legacy-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        try Data("{\"version\":1,\"tracks\":[]}".utf8).write(to: url)
        XCTAssertTrue(FileLibraryStore(fileURL: url).loadTrackRatings().isEmpty)
    }

    func testRatingFilterPreferenceRoundTripsAndDefaultsForOlderFiles() throws {
        let data = try JSONEncoder().encode(PlaybackPreferences(libraryRatingFilter: LibraryRatingFilter.fourStarsOrMore.rawValue))
        XCTAssertEqual(try JSONDecoder().decode(PlaybackPreferences.self, from: data).libraryRatingFilter, "fourStarsOrMore")
        let legacy = try JSONDecoder().decode(PlaybackPreferences.self, from: Data("{}".utf8))
        XCTAssertEqual(legacy.libraryRatingFilter, LibraryRatingFilter.anyRating.rawValue)
    }
}
