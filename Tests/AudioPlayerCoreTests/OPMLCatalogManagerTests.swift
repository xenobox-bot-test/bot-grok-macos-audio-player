import XCTest
@testable import AudioPlayerCore

final class OPMLCatalogManagerTests: XCTestCase {
    private func assertFailure<T>(
        _ result: Result<T, OPMLCatalogError>,
        expected: OPMLCatalogError,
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

    func testCRUDValidationAndDuplicateFeedGuard() throws {
        var prefs = OPMLCatalogPreferences.standard
        assertFailure(
            OPMLCatalogEngine.addEntry(title: "  ", feedURL: "https://example.com/rss", in: prefs),
            expected: .emptyTitle
        )
        assertFailure(
            OPMLCatalogEngine.addEntry(title: "Bad Feed", feedURL: "ftp://example.com/rss", in: prefs),
            expected: .invalidFeedURL
        )
        assertFailure(
            OPMLCatalogEngine.addEntry(title: "Bad Site", feedURL: "https://example.com/rss", siteURL: "not-a-url", in: prefs),
            expected: .invalidSiteURL
        )

        let added = try OPMLCatalogEngine.addEntry(
            title: "Swift Talk",
            feedURL: "https://example.com/swift.xml/",
            siteURL: "https://example.com",
            folderName: "Programming",
            in: prefs
        ).get()
        prefs = added.preferences
        XCTAssertEqual(prefs.entries.count, 1)

        assertFailure(
            OPMLCatalogEngine.addEntry(
                title: "Swift Talk Duplicate",
                feedURL: "HTTPS://EXAMPLE.COM/swift.xml",
                in: prefs
            ),
            expected: .duplicateFeedURL("HTTPS://EXAMPLE.COM/swift.xml")
        )

        prefs = try OPMLCatalogEngine.toggleMuted(id: added.entry.id, in: prefs).get()
        XCTAssertTrue(prefs.entries[0].isMuted)

        prefs = try OPMLCatalogEngine.updateEntry(
            id: added.entry.id,
            title: "Swift Weekly",
            feedURL: "https://example.com/swift-weekly.xml",
            siteURL: "",
            folderName: "Dev",
            notes: "Great show",
            in: prefs
        ).get()
        XCTAssertEqual(prefs.entries[0].title, "Swift Weekly")

        prefs = try OPMLCatalogEngine.deleteEntry(id: added.entry.id, in: prefs).get()
        XCTAssertTrue(prefs.entries.isEmpty)
    }

    func testOPMLParseImportExportRoundTripAndAudit() throws {
        let sampleOPML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <opml version="2.0">
          <head><title>My Podcasts</title></head>
          <body>
            <outline text="Tech">
              <outline type="rss" text="ATP &amp; Friends" xmlUrl="https://atp.fm/rss" htmlUrl="https://atp.fm" />
              <outline type="rss" text="Legacy Feed" xmlUrl="http://legacy.example.com/feed.xml" />
            </outline>
            <outline type="rss" text="Standalone Pod" xmlUrl="https://standalone.example.com/rss" />
            <outline type="rss" text="Broken" xmlUrl="not-a-url" />
          </body>
        </opml>
        """

        let firstImport = try OPMLCatalogEngine.applyImport(opmlXML: sampleOPML, into: .standard).get()
        XCTAssertEqual(firstImport.preview.totalParsed, 3)
        XCTAssertEqual(firstImport.preview.newEntries.count, 3)
        XCTAssertEqual(firstImport.preview.invalidCount, 1)

        let secondImport = try OPMLCatalogEngine.previewImport(opmlXML: sampleOPML, existing: firstImport.preferences).get()
        XCTAssertEqual(secondImport.newEntries.count, 0)
        XCTAssertEqual(secondImport.duplicateFeedURLs.count, 3)

        let linked = OPMLCatalogEngine.autoLinkLocalShows(
            knownShows: [(key: "standalone-pod", name: "Standalone Pod")],
            in: firstImport.preferences
        )
        XCTAssertEqual(linked.linkedCount, 1)

        let audit = OPMLCatalogEngine.auditCatalog(
            entries: linked.preferences.entries,
            knownShowKeys: ["standalone-pod"]
        )
        XCTAssertTrue(audit.contains(where: { $0.kind == .insecureHTTP }))
        XCTAssertTrue(audit.contains(where: { $0.kind == .missingFolder }))
        XCTAssertTrue(audit.contains(where: { $0.kind == .unlinkedShow }))

        let exported = try OPMLCatalogEngine.exportOPML(from: linked.preferences).get()
        XCTAssertTrue(exported.contains("ATP &amp; Friends"))
        XCTAssertTrue(exported.contains("<outline text=\"Tech\" title=\"Tech\">"))

        let reimported = try OPMLCatalogEngine.previewImport(opmlXML: exported, existing: .standard).get()
        XCTAssertEqual(reimported.newEntries.count, 3)

        assertFailure(
            OPMLCatalogEngine.previewImport(opmlXML: "   ", existing: .standard),
            expected: .emptyOPML
        )
        assertFailure(
            OPMLCatalogEngine.previewImport(opmlXML: "<notopml></notopml>", existing: .standard),
            expected: .malformedOPML
        )
    }
}
