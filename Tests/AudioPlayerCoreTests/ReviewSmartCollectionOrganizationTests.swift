import Foundation
import XCTest
@testable import AudioPlayerCore

final class ReviewSmartCollectionOrganizationTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func clip(_ title: String, notes: String = "", tags: [String]? = nil) -> ReviewReplayClip {
        var value = ReviewReplayClip(
            title: title,
            source: PodcastGlossarySource(trackID: UUID(), episodeTitle: title + " Episode", show: "Daily Podcast", timestamp: 10),
            notes: notes,
            start: 10,
            end: 40
        )
        value.tags = tags
        return value
    }

    private func fixture() -> ReviewReplayState {
        var value = ReviewReplayState()
        let playlist = ReviewReplayPlaylist(title: "Morning", clips: [
            clip("Alpha", notes: "Deep focus", tags: ["focus", "study"]),
            clip("Beta", notes: "System design", tags: ["design"]),
            clip("Gamma", notes: "Leadership notes", tags: ["leadership"])
        ], createdAt: now)
        value.playlists = [playlist]
        value.selectedID = playlist.id
        return value
    }

    func testBackwardCompatibleCodableDefaultsAndRoundTrip() throws {
        let id = UUID()
        let legacyJSON = """
        {"id":"\(id.uuidString)","name":"Legacy","query":{"content":"All Clips","sort":"Playlist Order","status":"Any Review Status","tagMatch":"Match All Tags","tags":["focus"],"text":"","untaggedOnly":false}}
        """
        let decoded = try JSONDecoder().decode(ReviewSmartCollection.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decoded.id, id)
        XCTAssertEqual(decoded.name, "Legacy")
        XCTAssertFalse(decoded.isPinned)
        XCTAssertEqual(decoded.openCount, 0)
        XCTAssertNil(decoded.lastOpenedAt)

        var updated = decoded
        updated.isPinned = true
        updated.openCount = 4
        updated.lastOpenedAt = now
        let encoded = try JSONEncoder().encode(updated)
        let roundTripped = try JSONDecoder().decode(ReviewSmartCollection.self, from: encoded)
        XCTAssertEqual(roundTripped, updated)
    }

    func testPinningSortingAndSearchFilteringKeepPinnedFirst() throws {
        var state = fixture()
        var focusQuery = ReviewNotesQuery()
        focusQuery.tags = ["focus"]
        var designQuery = ReviewNotesQuery()
        designQuery.tags = ["design"]
        var leadershipQuery = ReviewNotesQuery()
        leadershipQuery.tags = ["leadership"]

        let zeta = try state.saveSmartCollection(name: "Zeta Focus", query: focusQuery)
        let alpha = try state.saveSmartCollection(name: "Alpha Design", query: designQuery)
        let mid = try state.saveSmartCollection(name: "Mid Leadership", query: leadershipQuery)

        try state.recordSmartCollectionOpen(alpha, at: now.addingTimeInterval(60))
        try state.recordSmartCollectionOpen(alpha, at: now.addingTimeInterval(120))
        try state.recordSmartCollectionOpen(mid, at: now.addingTimeInterval(300))
        XCTAssertTrue(try state.togglePinSmartCollection(zeta))

        let manual = state.orderedSmartCollectionSummaries(at: now, sort: .manual)
        XCTAssertEqual(manual.map(\.id), [zeta, alpha, mid])

        let mostUsed = state.orderedSmartCollectionSummaries(at: now, sort: .mostUsed)
        XCTAssertEqual(mostUsed.map(\.id), [zeta, alpha, mid])

        let recent = state.orderedSmartCollectionSummaries(at: now, sort: .recentlyOpened)
        XCTAssertEqual(recent.map(\.id), [zeta, mid, alpha])

        let byName = state.orderedSmartCollectionSummaries(at: now, sort: .name)
        XCTAssertEqual(byName.map(\.id), [zeta, alpha, mid])

        let filteredByTag = state.orderedSmartCollectionSummaries(at: now, sort: .manual, searchText: "design")
        XCTAssertEqual(filteredByTag.map(\.id), [alpha])

        XCTAssertFalse(try state.togglePinSmartCollection(zeta))
        let unpinnedByName = state.orderedSmartCollectionSummaries(at: now, sort: .name)
        XCTAssertEqual(unpinnedByName.map(\.id), [alpha, mid, zeta])
        XCTAssertNoThrow(try state.validate())
    }

    func testDuplicateSmartCollectionCreatesUniqueNameAndResetsUsage() throws {
        var state = fixture()
        var query = ReviewNotesQuery()
        query.tags = ["focus"]
        query.text = "deep"

        let original = try state.saveSmartCollection(name: "Focus", query: query)
        try state.setSmartCollectionPinned(original, true)
        try state.recordSmartCollectionOpen(original, at: now)

        let firstCopy = try state.duplicateSmartCollection(original)
        let secondCopy = try state.duplicateSmartCollection(original)
        let customCopy = try state.duplicateSmartCollection(original, named: "  Focus Variant  ")

        XCTAssertEqual(state.smartCollection(firstCopy)?.name, "Focus Copy")
        XCTAssertEqual(state.smartCollection(secondCopy)?.name, "Focus Copy 2")
        XCTAssertEqual(state.smartCollection(customCopy)?.name, "Focus Variant")
        XCTAssertEqual(state.smartCollection(firstCopy)?.query, state.smartCollection(original)?.query)
        XCTAssertEqual(state.smartCollection(firstCopy)?.isPinned, false)
        XCTAssertEqual(state.smartCollection(firstCopy)?.openCount, 0)
        XCTAssertNil(state.smartCollection(firstCopy)?.lastOpenedAt)
        XCTAssertNoThrow(try state.validate())
    }

    func testValidationRejectsNegativeOpenCountAndInfiniteOpenDate() throws {
        var state = fixture()
        let id = try state.saveSmartCollection(name: "Focus", query: ReviewNotesQuery())
        state.smartCollections?[0].openCount = -1
        XCTAssertThrowsError(try state.validate())

        state.smartCollections?[0].openCount = 0
        state.smartCollections?[0].lastOpenedAt = Date(timeIntervalSince1970: .infinity)
        XCTAssertThrowsError(try state.validate())

        state.smartCollections?[0].lastOpenedAt = nil
        XCTAssertThrowsError(try state.recordSmartCollectionOpen(id, at: Date(timeIntervalSince1970: .nan)))
        XCTAssertThrowsError(try state.duplicateSmartCollection(UUID()))
        XCTAssertThrowsError(try state.togglePinSmartCollection(UUID()))
    }
}
