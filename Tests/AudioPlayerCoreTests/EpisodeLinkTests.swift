import XCTest
@testable import AudioPlayerCore

@MainActor
final class EpisodeLinkTests: XCTestCase {
    private let trackA = UUID()
    private let trackB = UUID()
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    func testAddValidatesURLTitleNoteTimestampAndDuplicates() {
        var links: [EpisodeLink] = []

        if case .failure(let error) = EpisodeLinkLog.add(
            to: links,
            trackID: trackA,
            title: "Book",
            urlString: "ftp://example.com/file",
            timestamp: nil,
            category: .book,
            note: "",
            now: now
        ) {
            XCTAssertEqual(error, .invalidURL)
        } else {
            XCTFail("Expected invalidURL")
        }

        if case .failure(let error) = EpisodeLinkLog.add(
            to: links,
            trackID: trackA,
            title: "   ",
            urlString: "https://example.com/book",
            timestamp: nil,
            category: .book,
            note: "",
            now: now
        ) {
            XCTAssertEqual(error, .emptyTitle)
        } else {
            XCTFail("Expected emptyTitle")
        }

        if case .failure(let error) = EpisodeLinkLog.add(
            to: links,
            trackID: trackA,
            title: String(repeating: "a", count: 161),
            urlString: "https://example.com/book",
            timestamp: nil,
            category: .book,
            note: "",
            now: now
        ) {
            XCTAssertEqual(error, .titleTooLong(maxLength: 160))
        } else {
            XCTFail("Expected titleTooLong")
        }

        if case .failure(let error) = EpisodeLinkLog.add(
            to: links,
            trackID: trackA,
            title: "Book",
            urlString: "https://example.com/book",
            timestamp: -5,
            category: .book,
            note: "",
            now: now
        ) {
            XCTAssertEqual(error, .negativeTimestamp)
        } else {
            XCTFail("Expected negativeTimestamp")
        }

        let added = EpisodeLinkLog.add(
            to: links,
            trackID: trackA,
            title: "Swift Concurrency Guide",
            urlString: "https://www.swift.org/documentation/",
            timestamp: 95,
            category: .article,
            note: "Mentioned in intro",
            now: now
        )
        guard case .success(let payload) = added else {
            return XCTFail("Expected success")
        }
        links = payload.links
        XCTAssertEqual(payload.link.hostLabel, "swift.org")
        XCTAssertEqual(payload.link.timestamp, 95)

        if case .failure(let error) = EpisodeLinkLog.add(
            to: links,
            trackID: trackA,
            title: "Duplicate",
            urlString: "HTTPS://WWW.SWIFT.ORG/documentation",
            timestamp: nil,
            category: .article,
            note: "",
            now: now
        ) {
            XCTAssertEqual(error, .duplicateURL)
        } else {
            XCTFail("Expected duplicateURL")
        }

        let otherTrackAdd = EpisodeLinkLog.add(
            to: links,
            trackID: trackB,
            title: "Same URL other track",
            urlString: "https://www.swift.org/documentation/",
            timestamp: nil,
            category: .article,
            note: "",
            now: now
        )
        if case .failure(let error) = otherTrackAdd {
            XCTFail("Unexpected error for different track: \(error)")
        }
    }

    func testUpdateRemoveAndPrune() throws {
        let first = try EpisodeLinkLog.add(
            to: [],
            trackID: trackA,
            title: "Tool",
            urlString: "https://example.com/tool",
            timestamp: 120,
            category: .tool,
            note: "Old note",
            now: now
        ).get()
        let second = try EpisodeLinkLog.add(
            to: first.links,
            trackID: trackB,
            title: "Article",
            urlString: "https://example.com/article",
            timestamp: nil,
            category: .article,
            note: "",
            now: now
        ).get()

        let updated = try EpisodeLinkLog.update(
            in: second.links,
            id: first.link.id,
            title: "Updated Tool",
            urlString: "https://example.com/tool-v2",
            timestamp: 240,
            category: .resource,
            note: "New note",
            now: now.addingTimeInterval(60)
        ).get()
        XCTAssertEqual(updated.link.title, "Updated Tool")
        XCTAssertEqual(updated.link.timestamp, 240)
        XCTAssertEqual(updated.link.category, .resource)

        let pruned = EpisodeLinkLog.prune(updated.links, keeping: [trackA])
        XCTAssertEqual(pruned.map(\.id), [first.link.id])

        let removed = try EpisodeLinkLog.remove(from: pruned, id: first.link.id).get()
        XCTAssertTrue(removed.isEmpty)

        if case .failure(let error) = EpisodeLinkLog.remove(from: removed, id: first.link.id) {
            XCTAssertEqual(error, .linkNotFound)
        } else {
            XCTFail("Expected linkNotFound")
        }
    }

    func testExtractFromShowNotesParsesMarkdownBareURLsAndTimestamps() {
        let notes = """
        01:30 [Design Patterns Book](https://example.com/patterns)
        [12:45] Audio Engineering Guide - https://audio.example.org/guide.
        1:02:05 https://tools.example.net/eq-presets
        Duplicate link https://example.com/patterns/
        Not a link: ftp://ignored.example.com/file
        """
        let extracted = EpisodeLinkLog.extractFromShowNotes(notes)
        XCTAssertEqual(extracted.count, 3)

        XCTAssertEqual(extracted[0].title, "Design Patterns Book")
        XCTAssertEqual(extracted[0].urlString, "https://example.com/patterns")
        XCTAssertEqual(extracted[0].timestamp, 90)

        XCTAssertEqual(extracted[1].title, "Audio Engineering Guide")
        XCTAssertEqual(extracted[1].urlString, "https://audio.example.org/guide")
        XCTAssertEqual(extracted[1].timestamp, 765)

        XCTAssertEqual(extracted[2].urlString, "https://tools.example.net/eq-presets")
        XCTAssertEqual(extracted[2].timestamp, 3725)
    }

    func testImportFromShowNotesTracksAddedAndSkippedCounts() throws {
        let notes = """
        00:45 [First](https://example.com/one)
        05:00 [Second](https://example.com/two)
        """
        let firstImport = try EpisodeLinkLog.importFromShowNotes(
            into: [],
            trackID: trackA,
            text: notes,
            defaultCategory: .resource,
            now: now
        ).get()
        XCTAssertEqual(firstImport.addedCount, 2)
        XCTAssertEqual(firstImport.skippedCount, 0)

        let secondImport = try EpisodeLinkLog.importFromShowNotes(
            into: firstImport.links,
            trackID: trackA,
            text: notes + "\n10:00 [Third](https://example.com/three)",
            defaultCategory: .book,
            now: now
        ).get()
        XCTAssertEqual(secondImport.addedCount, 1)
        XCTAssertEqual(secondImport.skippedCount, 2)
        XCTAssertEqual(secondImport.links.count, 3)

        if case .failure(let error) = EpisodeLinkLog.importFromShowNotes(
            into: [],
            trackID: trackA,
            text: "No URLs here at all",
            defaultCategory: .resource,
            now: now
        ) {
            XCTAssertEqual(error, .noLinksExtracted)
        } else {
            XCTFail("Expected noLinksExtracted")
        }
    }

    func testFilterSearchAndSortOrders() {
        let link1 = EpisodeLink(
            trackID: trackA,
            title: "Zebra Reference",
            urlString: "https://example.com/z",
            timestamp: 300,
            category: .book,
            note: "Great chapter",
            createdAt: now,
            updatedAt: now
        )
        let link2 = EpisodeLink(
            trackID: trackB,
            title: "Alpha Tool",
            urlString: "https://example.com/a",
            timestamp: 45,
            category: .tool,
            note: "CLI utility",
            createdAt: now.addingTimeInterval(60),
            updatedAt: now.addingTimeInterval(60)
        )
        let link3 = EpisodeLink(
            trackID: trackA,
            title: "Sponsor Deal",
            urlString: "https://example.com/s",
            timestamp: nil,
            category: .sponsor,
            note: "",
            createdAt: now.addingTimeInterval(120),
            updatedAt: now.addingTimeInterval(120)
        )
        let all = [link1, link2, link3]

        let currentOnly = EpisodeLinkLog.filtered(all, filter: .currentTrack, currentTrackID: trackA, search: "", sort: .newestFirst, trackTitle: { _ in nil })
        XCTAssertEqual(currentOnly.map(\.id), [link3.id, link1.id])

        let timestamped = EpisodeLinkLog.filtered(all, filter: .withTimestamp, currentTrackID: nil, search: "", sort: .timestampAscending, trackTitle: { _ in nil })
        XCTAssertEqual(timestamped.map(\.id), [link2.id, link1.id])

        let byTitle = EpisodeLinkLog.filtered(all, filter: .all, currentTrackID: nil, search: "", sort: .titleAscending, trackTitle: { _ in nil })
        XCTAssertEqual(byTitle.map(\.id), [link2.id, link3.id, link1.id])

        let searchMatch = EpisodeLinkLog.filtered(all, filter: .all, currentTrackID: nil, search: "cli", sort: .newestFirst, trackTitle: { _ in nil })
        XCTAssertEqual(searchMatch.map(\.id), [link2.id])
    }

    func testSnapshotBackwardCompatibilityAndFileLibraryStoreRoundTrip() throws {
        let legacyJSON = """
        {"version":1,"tracks":[]}
        """.data(using: .utf8)!
        let decoded = try JSONDecoder().decode(LibrarySnapshot.self, from: legacyJSON)
        XCTAssertTrue(decoded.episodeLinks.isEmpty)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("library.json")
        let store = FileLibraryStore(fileURL: fileURL)
        let saved = EpisodeLink(
            trackID: trackA,
            title: "Podcast Show Notes",
            urlString: "https://example.com/notes",
            timestamp: 60,
            category: .resource,
            note: "Episode 1",
            createdAt: now,
            updatedAt: now
        )
        store.saveEpisodeLinks([saved])
        let reloaded = store.loadEpisodeLinks()
        XCTAssertEqual(reloaded.count, 1)
        XCTAssertEqual(reloaded.first?.title, "Podcast Show Notes")
        XCTAssertEqual(reloaded.first?.timestamp, 60)
    }

    func testSnapshotKeepsValidEpisodeLinksNextToAMalformedEntry() throws {
        let trackID = UUID()
        let good = EpisodeLink(trackID: trackID, title: "Good Link", urlString: "https://example.com/good")
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(good))
        let json: [String: Any] = [
            "version": 1,
            "tracks": [],
            "episodeLinks": [encoded, ["id": "not-a-uuid", "title": 42], encoded]
        ]
        let data = try JSONSerialization.data(withJSONObject: json)
        let decoded = try JSONDecoder().decode(LibrarySnapshot.self, from: data)
        XCTAssertEqual(decoded.episodeLinks.map(\.title), ["Good Link"])
    }
}
