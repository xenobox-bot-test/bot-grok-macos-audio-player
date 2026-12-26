import XCTest
@testable import AudioPlayerCore

final class EpisodeResearchWorkspaceTests: XCTestCase {
    private func assertFailure<T>(
        _ result: Result<T, EpisodeResearchError>,
        expected: EpisodeResearchError,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        switch result {
        case .success:
            XCTFail("Expected failure \(expected), got success", file: file, line: line)
        case .failure(let actual):
            XCTAssertEqual(actual, expected, file: file, line: line)
        }
    }

    func testAddValidateCycleStatusFilterStatsAndExports() throws {
        var prefs = EpisodeResearchPreferences.standard
        let trackID = UUID()

        assertFailure(
            EpisodeResearchEngine.addItem(trackID: trackID, trackTitle: "Ep 1", timestampSeconds: 10, headline: "   ", in: prefs),
            expected: .emptyHeadline
        )
        assertFailure(
            EpisodeResearchEngine.addItem(trackID: trackID, trackTitle: "Ep 1", timestampSeconds: -5, headline: "Negative", in: prefs),
            expected: .invalidTimestamp
        )
        assertFailure(
            EpisodeResearchEngine.addItem(trackID: trackID, trackTitle: "Ep 1", timestampSeconds: 10, headline: "Bad URL", sourceURLString: "ftp://bad", in: prefs),
            expected: .invalidSourceURL
        )

        let first = try EpisodeResearchEngine.addItem(
            trackID: trackID,
            trackTitle: "Ep 1",
            showName: "Science Weekly",
            timestampSeconds: 145,
            kind: .paper,
            priority: .high,
            headline: "Attention Is All You Need",
            detail: "Mentioned during scaling discussion, check section 3.",
            sourceURLString: "https://arxiv.org/abs/1706.03762",
            tags: ["ML", "ml", "Transformers"],
            in: prefs
        ).get()
        prefs = first.preferences
        XCTAssertEqual(first.item.tags, ["ML", "Transformers"])

        assertFailure(
            EpisodeResearchEngine.addItem(
                trackID: trackID,
                trackTitle: "Ep 1",
                timestampSeconds: 145.4,
                headline: "attention is all you need",
                in: prefs
            ),
            expected: .duplicateItem
        )

        let second = try EpisodeResearchEngine.addItem(
            trackID: trackID,
            trackTitle: "Ep 1",
            showName: "Science Weekly",
            timestampSeconds: 420,
            kind: .claim,
            priority: .low,
            headline: "Battery density doubled in 5 years",
            in: prefs
        ).get()
        prefs = second.preferences

        prefs = try EpisodeResearchEngine.cycleStatus(id: first.item.id, in: prefs).get()
        XCTAssertEqual(prefs.items.first(where: { $0.id == first.item.id })?.status, .verified)

        prefs = try EpisodeResearchEngine.setStatus(id: second.item.id, status: .disputed, in: prefs).get()
        let stats = EpisodeResearchEngine.stats(for: prefs.items)
        XCTAssertEqual(stats.totalCount, 2)
        XCTAssertEqual(stats.verifiedCount, 1)
        XCTAssertEqual(stats.disputedCount, 1)
        XCTAssertEqual(stats.highPriorityOpenCount, 1)

        prefs.sortOrder = .priorityHighFirst
        let sorted = EpisodeResearchEngine.filteredItems(preferences: prefs)
        XCTAssertEqual(sorted.first?.id, first.item.id)

        let md = try EpisodeResearchEngine.exportMarkdown(items: sorted).get()
        XCTAssertTrue(md.contains("Attention Is All You Need"))
        XCTAssertTrue(md.contains("https://arxiv.org/abs/1706.03762"))

        let csv = try EpisodeResearchEngine.exportCSV(items: sorted).get()
        XCTAssertTrue(csv.contains("\"Mentioned during scaling discussion, check section 3.\""))

        let json = try EpisodeResearchEngine.exportJSON(from: prefs).get()
        let reimported = try EpisodeResearchEngine.importJSON(json, into: .standard).get()
        XCTAssertEqual(reimported.importedCount, 2)

        assertFailure(
            EpisodeResearchEngine.importJSON("{bad}", into: .standard),
            expected: .invalidJSON
        )
    }
}
