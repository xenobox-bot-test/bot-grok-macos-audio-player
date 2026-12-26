import XCTest
@testable import AudioPlayerCore

final class MiniPlayerListeningJournalExportTests: XCTestCase {
    private let episode = UUID()
    private let other = UUID()

    private func entry(_ text: String, track: UUID?, position: TimeInterval? = nil, day: String = "2026-12-20", created: TimeInterval = 0) -> ListeningJournalEntry {
        ListeningJournalEntry(dayKey: day, text: text, trackID: track, createdAt: Date(timeIntervalSince1970: created), position: position)
    }

    private func title(_ id: UUID) -> String? {
        if id == episode { return "Episode 1" }
        if id == other { return "Episode 2" }
        return nil
    }

    func testSlugKeepsLettersAndDigitsAndReplacesEverythingElseWithSingleDashes() {
        XCTAssertEqual(MiniPlayerListeningJournalExport.slug("Episode 1: The Start / Part 2?"), "episode-1-the-start-part-2")
        XCTAssertEqual(MiniPlayerListeningJournalExport.slug("  ../secret\\path  "), "secret-path")
        XCTAssertEqual(MiniPlayerListeningJournalExport.slug("Daily Show #12"), "daily-show-12")
        XCTAssertEqual(MiniPlayerListeningJournalExport.slug("???"), "")
        XCTAssertEqual(MiniPlayerListeningJournalExport.slug("2026-12-27"), "2026-12-27")
    }

    func testSlugKeepsNonLatinLettersAndLimitsTheLength() {
        XCTAssertEqual(MiniPlayerListeningJournalExport.slug("오늘의 에피소드"), "오늘의-에피소드")
        let long = String(repeating: "ab ", count: 30)
        let slug = MiniPlayerListeningJournalExport.slug(long)
        XCTAssertLessThanOrEqual(slug.count, MiniPlayerListeningJournalExport.maximumSlugLength)
        XCTAssertFalse(slug.hasSuffix("-"))
        XCTAssertTrue(slug.hasPrefix("ab-ab"))
    }

    func testSuggestedFileNameUsesEpisodeScopeAndDayWithTheFormatExtension() {
        XCTAssertEqual(
            MiniPlayerListeningJournalExport.suggestedFileName(scope: .currentEpisode, episodeTitle: "Episode 1: Start", dayKey: "2026-12-27", format: .markdown),
            "listening-journal-episode-1-start-2026-12-27.md"
        )
        XCTAssertEqual(
            MiniPlayerListeningJournalExport.suggestedFileName(scope: .currentEpisode, episodeTitle: "Episode 1", dayKey: "2026-12-27", format: .plainText),
            "listening-journal-episode-1-2026-12-27.txt"
        )
        XCTAssertEqual(
            MiniPlayerListeningJournalExport.suggestedFileName(scope: .allEpisodes, episodeTitle: "Episode 1", dayKey: "2026-12-27", format: .markdown),
            "listening-journal-all-episodes-2026-12-27.md"
        )
    }

    func testSuggestedFileNameFallsBackWhenTheEpisodeTitleIsMissingOrUnusable() {
        XCTAssertEqual(
            MiniPlayerListeningJournalExport.suggestedFileName(scope: .currentEpisode, episodeTitle: nil, dayKey: "2026-12-27", format: .markdown),
            "listening-journal-current-episode-2026-12-27.md"
        )
        XCTAssertEqual(
            MiniPlayerListeningJournalExport.suggestedFileName(scope: .currentEpisode, episodeTitle: "///", dayKey: "2026-12-27", format: .plainText),
            "listening-journal-current-episode-2026-12-27.txt"
        )
    }

    func testPlainTextGroupsNotesByEpisodeWithoutMarkdownMarkers() {
        let entries = [
            entry("Key argument", track: episode, position: 95, day: "2026-12-21", created: 30),
            entry("Second thought", track: other, position: 3725, day: "2026-12-20", created: 20),
            entry("Loose note", track: nil, day: "2026-12-19", created: 10)
        ]
        let expected = [
            "Listening Journal",
            "",
            "Episode 1",
            "2026-12-21 at 1:35: Key argument",
            "",
            "Episode 2",
            "2026-12-20 at 1:02:05: Second thought",
            "",
            "No Episode",
            "2026-12-19: Loose note"
        ].joined(separator: "\n")
        XCTAssertEqual(MiniPlayerListeningJournalExport.plainText(entries, title: title), expected)
        XCTAssertEqual(MiniPlayerListeningJournalExport.plainText([], title: title), "")
        XCTAssertEqual(
            MiniPlayerListeningJournalExport.text(entries, format: .markdown, title: title),
            MiniPlayerListeningJournalMarkdown.text(entries, title: title)
        )
        XCTAssertEqual(MiniPlayerListeningJournalExport.text(entries, format: .plainText, title: title), expected)
    }

    func testFileContentsEndWithOneNewlineAndWriteCreatesTheFile() throws {
        XCTAssertEqual(MiniPlayerListeningJournalExport.fileContents("Notes"), "Notes\n")
        XCTAssertEqual(MiniPlayerListeningJournalExport.fileContents("Notes\n"), "Notes\n")
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("journal-export-core-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("notes.md")
        try MiniPlayerListeningJournalExport.write("# Listening Journal", to: url)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "# Listening Journal\n")
        try MiniPlayerListeningJournalExport.write("Replaced", to: url)
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "Replaced\n")
    }

    func testExportFormatTitlesAndExtensions() {
        XCTAssertEqual(MiniPlayerListeningJournalExportFormat.allCases.map(\.fileExtension), ["md", "txt"])
        XCTAssertEqual(MiniPlayerListeningJournalExportFormat.markdown.title, "Markdown\u{2026}")
        XCTAssertEqual(MiniPlayerListeningJournalExportFormat.plainText.title, "Plain Text\u{2026}")
        XCTAssertEqual(MiniPlayerListeningJournalText.exportTitle, "Export\u{2026}")
    }
}
