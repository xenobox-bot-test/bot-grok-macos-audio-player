import XCTest
@testable import AudioPlayerCore

final class MiniPlayerTranscriptExportTests: XCTestCase {
    private let trackID = UUID()
    private let cues = [
        TranscriptCue(id: 0, startTime: 1, endTime: 4, text: "Welcome back"),
        TranscriptCue(id: 1, startTime: 65.25, endTime: 69.5, text: "Sleep & rest"),
        TranscriptCue(id: 2, startTime: 3661, endTime: 3663, text: "The end")
    ]

    private func rows(_ selected: [TranscriptCue]? = nil) -> [MiniPlayerTranscriptRow] {
        MiniPlayerTranscriptList.rows(cues: selected ?? cues, search: "", currentCueID: nil)
    }

    private func make(
        _ format: MiniPlayerTranscriptExportFormat,
        selected: [TranscriptCue]? = nil,
        filter: MiniPlayerTranscriptSavedFilter = .all,
        search: String = "",
        offset: TimeInterval = 0
    ) throws -> MiniPlayerTranscriptExportDocument {
        try MiniPlayerTranscriptExport.document(
            trackID: trackID,
            episodeTitle: "My Episode",
            rows: rows(selected),
            cues: cues,
            format: format,
            filter: filter,
            search: search,
            timingOffset: offset,
            bookmarkedCueIDs: [1],
            journalCueIDs: [1]
        )
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("transcript-export-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: url)
        }
        return url
    }

    func testEpisodeSessionResetsOnlyWhenTheEpisodeChanges() {
        var session = MiniPlayerTranscriptEpisodeSession()
        let first = UUID()
        let second = UUID()
        XCTAssertFalse(session.update(trackID: first))
        XCTAssertFalse(session.update(trackID: first))
        XCTAssertTrue(session.update(trackID: second))
        XCTAssertEqual(session.trackID, second)
        XCTAssertTrue(session.update(trackID: nil))
        XCTAssertFalse(session.update(trackID: nil))
        XCTAssertTrue(session.update(trackID: first))
    }

    func testMarkdownIncludesOnlySelectedRowsAndSavedLabels() throws {
        let document = try make(.markdown, selected: [cues[1]], filter: .bookmarked, search: " sleep ")
        XCTAssertEqual(document.content, "# My Episode\n\nFilter: Bookmarked, Search: sleep\n\n- **1:05** Sleep & rest (Bookmarked, In Journal)\n")
        XCTAssertEqual(document.lineCount, 1)
        XCTAssertEqual(document.fileName, "my-episode-transcript-bookmarked-search.md")
        XCTAssertEqual(document.trackID, trackID)
    }

    func testMarkdownEscapesFormattingCharacters() {
        XCTAssertEqual(MiniPlayerTranscriptExport.markdownEscaped("*bold* [link]\nnext"), "\\*bold\\* \\[link\\] next")
    }

    func testPlainTextIncludesTitleAndTimestampedLines() throws {
        let document = try make(.plainText)
        XCTAssertEqual(document.content, "My Episode\n\n[0:01] Welcome back\n[1:05] Sleep & rest\n[1:01:01] The end\n")
        XCTAssertEqual(document.fileName, "my-episode-transcript.txt")
        XCTAssertEqual(document.lineCount, 3)
    }

    func testWebVTTRoundTripsThroughTheTranscriptParser() throws {
        let special = [
            TranscriptCue(id: 0, startTime: 0.5, endTime: 2, text: "A < B & C > D\n\nnext --> line"),
            TranscriptCue(id: 1, startTime: 59.9996, endTime: 61, text: "NOTE this")
        ]
        let document = try MiniPlayerTranscriptExport.document(
            trackID: trackID, episodeTitle: "Episode", rows: rows(special), cues: special,
            format: .webVTT, filter: .all, search: ""
        )
        XCTAssertTrue(document.content.hasPrefix("WEBVTT\n\n1\n00:00:00.500 --> 00:00:02.000\n"))
        XCTAssertTrue(document.content.contains("A &lt; B &amp; C &gt; D next --&gt; line"))
        XCTAssertTrue(document.content.contains("00:01:00.000 --> 00:01:01.000"))
        let parsed = TranscriptParser.parse(document.content, format: .webVTT)
        XCTAssertEqual(parsed.count, 2)
        XCTAssertEqual(parsed.first?.text, "A < B & C > D next --> line")
        XCTAssertEqual(parsed.last?.text, "NOTE this")
    }

    func testTimingOffsetMovesAndDropsLinesBeforeTheStart() throws {
        let earlier = try make(.webVTT, offset: 2)
        XCTAssertEqual(earlier.lineCount, 3)
        XCTAssertTrue(earlier.content.contains("00:00:00.000 --> 00:00:02.000\nWelcome back"))
        XCTAssertTrue(earlier.content.contains("00:01:03.250 --> 00:01:07.500\nSleep &amp; rest"))
        let dropped = try make(.webVTT, offset: 4)
        XCTAssertEqual(dropped.lineCount, 2)
        XCTAssertFalse(dropped.content.contains("Welcome back"))
        XCTAssertTrue(dropped.content.contains("00:01:01.250 --> 00:01:05.500\nSleep &amp; rest"))
        let later = try make(.webVTT, selected: [cues[0]], offset: -1)
        XCTAssertTrue(later.content.contains("00:00:02.000 --> 00:00:05.000"))
        XCTAssertThrowsError(try make(.webVTT, selected: [cues[0]], offset: 5)) {
            XCTAssertEqual($0 as? MiniPlayerTranscriptExportError, .noLines)
        }
    }

    func testInvalidAndEmptyTranscriptsThrowErrors() {
        XCTAssertThrowsError(try make(.plainText, selected: [])) {
            XCTAssertEqual($0 as? MiniPlayerTranscriptExportError, .noLines)
        }
        let foreign = TranscriptCue(id: 99, startTime: 1, endTime: 2, text: "Other")
        XCTAssertThrowsError(try make(.plainText, selected: [foreign])) {
            XCTAssertEqual($0 as? MiniPlayerTranscriptExportError, .missingCue)
        }
        for bad in [Double.nan, Double.infinity, -1, 1e20] {
            XCTAssertThrowsError(try MiniPlayerTranscriptExport.webVTTTimestamp(bad)) {
                XCTAssertEqual($0 as? MiniPlayerTranscriptExportError, .invalidTiming)
            }
        }
        let reversed = TranscriptCue(id: 0, startTime: 5, endTime: 4, text: "Bad")
        XCTAssertThrowsError(try MiniPlayerTranscriptExport.document(
            trackID: trackID, episodeTitle: "Episode", rows: rows([reversed]), cues: [reversed],
            format: .webVTT, filter: .all, search: ""
        )) {
            XCTAssertEqual($0 as? MiniPlayerTranscriptExportError, .invalidTiming)
        }
    }

    func testFileNamesAreSanitizedAndLimited() {
        XCTAssertEqual(
            MiniPlayerTranscriptExport.fileName(episodeTitle: "../../My: Episode?", format: .webVTT, filter: .inJournal, search: "  "),
            "my-episode-transcript-journal.vtt"
        )
        XCTAssertEqual(
            MiniPlayerTranscriptExport.fileName(episodeTitle: "../", format: .plainText, filter: .all, search: ""),
            "episode-transcript.txt"
        )
        let long = MiniPlayerTranscriptExport.fileName(
            episodeTitle: String(repeating: "한", count: 200), format: .markdown, filter: .saved, search: "x"
        )
        XCTAssertLessThan(long.utf8.count, 160)
        XCTAssertTrue(long.hasSuffix("-transcript-saved-search.md"))
    }

    func testDestinationValidationRejectsUnsafeFiles() throws {
        let directory = try temporaryDirectory()
        let source = directory.appendingPathComponent("Episode.vtt")
        try Data("source".utf8).write(to: source)
        XCTAssertThrowsError(try MiniPlayerTranscriptExport.validateDestination(source, format: .webVTT, protectedURLs: [source])) {
            XCTAssertEqual($0 as? MiniPlayerTranscriptExportError, .protectedFile)
        }
        let link = directory.appendingPathComponent("link.vtt")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: source)
        XCTAssertThrowsError(try MiniPlayerTranscriptExport.validateDestination(link, format: .webVTT, protectedURLs: [source])) {
            XCTAssertEqual($0 as? MiniPlayerTranscriptExportError, .protectedFile)
        }
        XCTAssertThrowsError(try MiniPlayerTranscriptExport.validateDestination(
            directory.appendingPathComponent("out.txt"), format: .markdown, protectedURLs: []
        )) {
            XCTAssertEqual($0 as? MiniPlayerTranscriptExportError, .wrongExtension("md"))
        }
        let folder = directory.appendingPathComponent("folder.md", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        XCTAssertThrowsError(try MiniPlayerTranscriptExport.validateDestination(folder, format: .markdown, protectedURLs: [])) {
            XCTAssertEqual($0 as? MiniPlayerTranscriptExportError, .invalidDestination)
        }
        let remote = try XCTUnwrap(URL(string: "https:example.com/out.md"))
        XCTAssertThrowsError(try MiniPlayerTranscriptExport.validateDestination(remote, format: .markdown, protectedURLs: [])) {
            XCTAssertEqual($0 as? MiniPlayerTranscriptExportError, .invalidDestination)
        }
        XCTAssertNoThrow(try MiniPlayerTranscriptExport.validateDestination(
            directory.appendingPathComponent("out.MD"), format: .markdown, protectedURLs: [source]
        ))
    }

    func testWritingAndPreferenceStorePreserveCorruptDataAsBackup() throws {
        let directory = try temporaryDirectory()
        let document = try make(.markdown)
        let output = directory.appendingPathComponent(document.fileName)
        try MiniPlayerTranscriptExport.write(document, to: output)
        XCTAssertEqual(try String(contentsOf: output, encoding: .utf8), document.content)

        let store = MiniPlayerJSONFileStore<MiniPlayerTranscriptExportPreferences>(
            fileURL: directory.appendingPathComponent("nested").appendingPathComponent("preferences.json")
        )
        XCTAssertNil(try store.load())
        let preferences = MiniPlayerTranscriptExportPreferences(format: .webVTT, scope: .entireTranscript, appliesTimingOffset: true, lastDirectoryPath: directory.path)
        try store.save(preferences)
        XCTAssertEqual(try store.load(), preferences)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.backupURL.path))
        try Data("broken".utf8).write(to: store.fileURL)
        XCTAssertThrowsError(try store.load())
        try store.save(preferences)
        XCTAssertEqual(try String(contentsOf: store.backupURL, encoding: .utf8), "broken")
        XCTAssertEqual(try store.load(), preferences)
    }
}
