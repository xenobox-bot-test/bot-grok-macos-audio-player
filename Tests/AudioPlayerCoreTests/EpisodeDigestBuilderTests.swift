import XCTest
@testable import AudioPlayerCore

final class EpisodeDigestBuilderTests: XCTestCase {
    func testFilterItemsAcrossScopesAndSorting() {
        let t1 = UUID()
        let t2 = UUID()
        let t3 = UUID()
        let now = Date(timeIntervalSince1970: 1_750_000_000)

        let items = [
            EpisodeDigestItemInput(
                trackID: t1,
                title: "Ep 1",
                showKey: "album:tech",
                showName: "Tech Show",
                duration: 1800,
                rating: 5,
                lastPlayedAt: now.addingTimeInterval(-3600),
                noteText: "Great architecture notes"
            ),
            EpisodeDigestItemInput(
                trackID: t2,
                title: "Ep 2",
                showKey: "album:history",
                showName: "History Pod",
                duration: 2400,
                rating: 3,
                lastPlayedAt: now
            ),
            EpisodeDigestItemInput(
                trackID: t3,
                title: "Ep 3",
                showKey: "album:tech",
                showName: "Tech Show",
                duration: 1200,
                rating: 4,
                bookmarks: [Bookmark(trackID: t3, title: "Key Quote", time: 120)]
            )
        ]

        let annotated = EpisodeDigestBuilder.filterItems(
            items,
            scope: .allWithNotesOrBookmarks,
            currentTrackID: nil,
            selectedShowKey: nil,
            customTrackIDs: [],
            sortNewestFirst: true
        )
        XCTAssertEqual(annotated.map(\.trackID), [t1, t3])

        let starred = EpisodeDigestBuilder.filterItems(
            items,
            scope: .starredEpisodes,
            currentTrackID: nil,
            selectedShowKey: nil,
            customTrackIDs: [],
            sortNewestFirst: true
        )
        XCTAssertEqual(starred.map(\.trackID), [t1, t3])

        let showOnly = EpisodeDigestBuilder.filterItems(
            items,
            scope: .selectedShow,
            currentTrackID: nil,
            selectedShowKey: "album:history",
            customTrackIDs: [],
            sortNewestFirst: true
        )
        XCTAssertEqual(showOnly.map(\.trackID), [t2])
    }

    func testBuildRendersMarkdownPlainTextAndValidJSON() throws {
        let trackID = UUID()
        let item = EpisodeDigestItemInput(
            trackID: trackID,
            title: "Concurrency Deep Dive",
            showKey: "album:swift",
            showName: "Swift Weekly",
            duration: 1850,
            rating: 5,
            listeningStatus: .played,
            chapters: [Chapter(trackID: trackID, title: "Actors", startTime: 300)],
            bookmarks: [Bookmark(trackID: trackID, title: "Sendable Rule", time: 420, note: "Avoid shared mutable state")],
            noteText: "Use structured concurrency.",
            links: [EpisodeLink(trackID: trackID, title: "Swift Evolution", urlString: "https://swift.org", timestamp: 500, category: .article)],
            tags: ["swift", "concurrency"]
        )

        let md = EpisodeDigestBuilder.build(items: [item], format: .markdown, sections: .all)
        XCTAssertEqual(md.includedEpisodeCount, 1)
        XCTAssertEqual(md.totalBookmarkCount, 1)
        XCTAssertEqual(md.totalChapterCount, 1)
        XCTAssertEqual(md.totalNoteCount, 1)
        XCTAssertTrue(md.renderedText.contains("## Concurrency Deep Dive"))
        XCTAssertTrue(md.renderedText.contains("[7:00] **Sendable Rule**: Avoid shared mutable state"))
        XCTAssertTrue(md.renderedText.contains("#swift #concurrency"))

        let txt = EpisodeDigestBuilder.build(items: [item], format: .plainText, sections: .all)
        XCTAssertTrue(txt.renderedText.contains("=== Concurrency Deep Dive ==="))
        XCTAssertTrue(txt.renderedText.contains("Swift Evolution: https://swift.org"))

        let jsonOut = EpisodeDigestBuilder.build(items: [item], format: .json, sections: .all)
        let jsonObject = try JSONSerialization.jsonObject(with: Data(jsonOut.renderedText.utf8)) as? [String: Any]
        XCTAssertEqual(jsonObject?["episodeCount"] as? Int, 1)
    }

    func testPresetValidationAndCodableDefaults() throws {
        XCTAssertEqual(
            EpisodeDigestBuilder.savePreset(name: "  ", format: .markdown, scope: .currentTrack, sections: .all, sortNewestFirst: true, existing: []),
            .failure(.emptyPresetName)
        )
        guard case .success(let preset) = EpisodeDigestBuilder.savePreset(
            name: "Weekly Notes",
            format: .markdown,
            scope: .allWithNotesOrBookmarks,
            sections: .all,
            sortNewestFirst: true,
            existing: []
        ) else {
            return XCTFail("Expected preset creation")
        }
        XCTAssertEqual(
            EpisodeDigestBuilder.savePreset(name: "weekly notes", format: .json, scope: .currentTrack, sections: .all, sortNewestFirst: true, existing: [preset]),
            .failure(.duplicatePresetName)
        )

        let decoded = try JSONDecoder().decode(EpisodeDigestPreferences.self, from: Data("{}".utf8))
        XCTAssertEqual(decoded, EpisodeDigestPreferences.standard)
    }
}
