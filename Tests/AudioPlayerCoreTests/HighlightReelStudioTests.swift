import XCTest
@testable import AudioPlayerCore

final class HighlightReelStudioTests: XCTestCase {
    private func assertFailure<T>(
        _ result: Result<T, HighlightReelError>,
        expected: HighlightReelError,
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

    func testCreateRenameDuplicateDeleteReel() throws {
        var prefs = HighlightReelPreferences.standard
        let created = try HighlightReelEngine.createReel(
            title: "Best Product Insights",
            subtitle: "2026 highlights",
            category: .insights,
            in: prefs
        ).get()
        prefs = created.preferences
        XCTAssertEqual(prefs.reels.count, 1)
        XCTAssertEqual(prefs.selectedReelID, created.reel.id)

        assertFailure(
            HighlightReelEngine.createReel(title: "best product insights", in: prefs),
            expected: .duplicateTitle("best product insights")
        )
        assertFailure(
            HighlightReelEngine.createReel(title: "   ", in: prefs),
            expected: .emptyTitle
        )
        assertFailure(
            HighlightReelEngine.createReel(title: "Fast", defaultPlaybackRate: 4.5, in: prefs),
            expected: .invalidPlaybackRate
        )

        prefs = try HighlightReelEngine.renameReel(
            id: created.reel.id,
            title: "Product Insights",
            subtitle: "Updated",
            category: .quotes,
            in: prefs
        ).get()
        XCTAssertEqual(prefs.reels[0].title, "Product Insights")
        XCTAssertEqual(prefs.reels[0].category, .quotes)

        let dup = try HighlightReelEngine.duplicateReel(id: created.reel.id, in: prefs).get()
        prefs = dup.preferences
        XCTAssertEqual(prefs.reels.count, 2)
        XCTAssertEqual(dup.reel.title, "Product Insights Copy")

        prefs = try HighlightReelEngine.deleteReel(id: dup.reel.id, in: prefs).get()
        XCTAssertEqual(prefs.reels.count, 1)
        XCTAssertEqual(prefs.selectedReelID, created.reel.id)
    }

    func testSegmentValidationReorderMarkdownAndJSONRoundTrip() throws {
        var prefs = HighlightReelPreferences.standard
        let created = try HighlightReelEngine.createReel(title: "Study Clips", category: .study, in: prefs).get()
        prefs = created.preferences
        let reelID = created.reel.id
        let trackA = UUID()
        let trackB = UUID()

        assertFailure(
            HighlightReelEngine.addSegment(
                toReelID: reelID,
                trackID: trackA,
                trackTitle: "Ep 1",
                trackDuration: 600,
                startTime: 120,
                endTime: 100,
                in: prefs
            ),
            expected: .invalidTimeRange
        )

        assertFailure(
            HighlightReelEngine.addSegment(
                toReelID: reelID,
                trackID: trackA,
                trackTitle: "Ep 1",
                trackDuration: 600,
                startTime: 580,
                endTime: 650,
                in: prefs
            ),
            expected: .segmentOutOfBounds(600)
        )

        let seg1 = try HighlightReelEngine.addSegment(
            toReelID: reelID,
            trackID: trackA,
            trackTitle: "Ep 1",
            showName: "Deep Tech",
            trackDuration: 600,
            startTime: 60,
            endTime: 95,
            quoteText: "Latency is a feature.",
            speakerName: "Alice",
            label: "Intro",
            in: prefs
        ).get()
        prefs = seg1.preferences

        assertFailure(
            HighlightReelEngine.addSegment(
                toReelID: reelID,
                trackID: trackA,
                trackTitle: "Ep 1",
                trackDuration: 600,
                startTime: 60.1,
                endTime: 95.0,
                in: prefs
            ),
            expected: .duplicateSegment
        )

        let seg2 = try HighlightReelEngine.addSegment(
            toReelID: reelID,
            trackID: trackB,
            trackTitle: "Ep 2",
            showName: "Systems Pod",
            trackDuration: 900,
            startTime: 200,
            endTime: 245,
            quoteText: "Measure before optimizing.",
            in: prefs
        ).get()
        prefs = seg2.preferences

        prefs = try HighlightReelEngine.moveSegment(
            segmentID: seg2.segment.id,
            inReelID: reelID,
            direction: -1,
            in: prefs
        ).get()
        XCTAssertEqual(prefs.reels[0].segments.map(\.id), [seg2.segment.id, seg1.segment.id])

        let reel = prefs.reels[0]
        XCTAssertEqual(reel.uniqueTrackCount, 2)
        XCTAssertEqual(reel.uniqueShowCount, 2)
        XCTAssertEqual(HighlightReelEngine.playbackPlan(for: reel).count, 2)

        let markdown = try HighlightReelEngine.exportMarkdown(for: reel).get()
        XCTAssertTrue(markdown.contains("# Study Clips"))
        XCTAssertTrue(markdown.contains("Latency is a feature."))

        let json = try HighlightReelEngine.exportJSON(for: reel).get()
        let imported = try HighlightReelEngine.importJSON(json, into: prefs).get()
        XCTAssertEqual(imported.reel.title, "Study Clips (2)")
        XCTAssertEqual(imported.reel.segments.count, 2)

        assertFailure(
            HighlightReelEngine.importJSON("not json", into: prefs),
            expected: .invalidJSON
        )
    }

    func testBookmarkImportSkipsDuplicates() throws {
        var prefs = HighlightReelPreferences.standard
        let created = try HighlightReelEngine.createReel(title: "From Bookmarks", in: prefs).get()
        prefs = created.preferences

        let track = AudioTrack(url: URL(fileURLWithPath: "/tmp/ep1.mp3"), title: "Episode One", album: "Daily Dev", duration: 500, kind: .podcast)
        let b1 = Bookmark(trackID: track.id, title: "Key Point", time: 45, note: "Remember this")
        let b2 = Bookmark(trackID: track.id, title: "Key Point Dup", time: 45, note: "Same spot")

        let imported = try HighlightReelEngine.importBookmarks(
            [b1, b2],
            trackLookup: [track.id: track],
            titleProvider: { $0.title },
            toReelID: created.reel.id,
            clipLengthSeconds: 30,
            in: prefs
        ).get()
        XCTAssertEqual(imported.importedCount, 1)
        XCTAssertEqual(imported.preferences.reels[0].segments.count, 1)
        XCTAssertEqual(imported.preferences.reels[0].segments[0].endTime, 75)
    }
}
