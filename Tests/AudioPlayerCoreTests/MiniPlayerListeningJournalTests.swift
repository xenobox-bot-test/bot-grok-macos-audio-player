import XCTest
@testable import AudioPlayerCore

final class MiniPlayerListeningJournalTests: XCTestCase {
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

    func testPositionIsKeptAndInvalidPositionsAreDropped() {
        XCTAssertEqual(entry("A", track: episode, position: 95).position, 95)
        XCTAssertNil(entry("A", track: episode, position: -3).position)
        XCTAssertNil(entry("A", track: episode, position: .infinity).position)
        XCTAssertNil(entry("A", track: episode).position)
    }

    func testPositionSurvivesEncodingAndOlderEntriesDecodeWithoutIt() throws {
        let saved = entry("Saved moment", track: episode, position: 150)
        let data = try JSONEncoder().encode(saved)
        XCTAssertEqual(try JSONDecoder().decode(ListeningJournalEntry.self, from: data).position, 150)

        let older = "{\"id\":\"" + UUID().uuidString + "\",\"dayKey\":\"2026-12-20\",\"text\":\"Old\",\"createdAt\":0,\"updatedAt\":0}"
        let decoded = try JSONDecoder().decode(ListeningJournalEntry.self, from: Data(older.utf8))
        XCTAssertNil(decoded.position)
        XCTAssertEqual(decoded.text, "Old")
    }

    func testCurrentEpisodeScopeKeepsOnlyEntriesOfTheCurrentEpisode() {
        let entries = [entry("Mine", track: episode), entry("Other", track: other), entry("Day only", track: nil)]
        let current = MiniPlayerListeningJournalList.filtered(entries, scope: .currentEpisode, currentTrackID: episode, search: "", title: title)
        XCTAssertEqual(current.map(\.text), ["Mine"])
        XCTAssertTrue(MiniPlayerListeningJournalList.filtered(entries, scope: .currentEpisode, currentTrackID: nil, search: "", title: title).isEmpty)
        let all = MiniPlayerListeningJournalList.filtered(entries, scope: .allEpisodes, currentTrackID: episode, search: "", title: title)
        XCTAssertEqual(Set(all.map(\.text)), ["Mine", "Other", "Day only"])
        XCTAssertEqual(MiniPlayerListeningJournalList.currentEpisodeCount(entries, currentTrackID: episode), 1)
        XCTAssertEqual(MiniPlayerListeningJournalList.currentEpisodeCount(entries, currentTrackID: nil), 0)
    }

    func testSearchMatchesTextEpisodeTitleDayAndMoment() {
        let entries = [
            entry("Great guest", track: episode, position: 150),
            entry("Sponsor talk", track: other, position: 30, day: "2026-12-21")
        ]
        func search(_ query: String) -> [String] {
            MiniPlayerListeningJournalList.filtered(entries, scope: .allEpisodes, currentTrackID: episode, search: query, title: title).map(\.text)
        }
        XCTAssertEqual(search("guest"), ["Great guest"])
        XCTAssertEqual(search("episode 2"), ["Sponsor talk"])
        XCTAssertEqual(search("2026-12-21"), ["Sponsor talk"])
        XCTAssertEqual(search("2:30"), ["Great guest"])
        XCTAssertTrue(search("nothing here").isEmpty)
    }

    func testRowsDescribeMomentEpisodeAndJumpAction() {
        let mine = MiniPlayerListeningJournalList.row(for: entry("Mine", track: episode, position: 150), currentTrackID: episode, todayKey: "2026-12-20", title: title)
        XCTAssertEqual(mine.positionText, "2:30")
        XCTAssertEqual(mine.dayText, "Today")
        XCTAssertTrue(mine.isCurrentEpisode)
        XCTAssertTrue(mine.canJump)
        XCTAssertEqual(mine.jumpTitle, "Jump to 2:30")

        let otherRow = MiniPlayerListeningJournalList.row(for: entry("Other", track: other), currentTrackID: episode, todayKey: "2026-12-27", title: title)
        XCTAssertEqual(otherRow.episodeText, "Episode 2")
        XCTAssertEqual(otherRow.dayText, "2026-12-20")
        XCTAssertNil(otherRow.positionText)
        XCTAssertTrue(otherRow.canJump)
        XCTAssertEqual(otherRow.jumpTitle, "Open Episode")

        let currentWithoutMoment = MiniPlayerListeningJournalList.row(for: entry("Plain", track: episode), currentTrackID: episode, todayKey: "2026-12-20", title: title)
        XCTAssertFalse(currentWithoutMoment.canJump)
        XCTAssertEqual(currentWithoutMoment.jumpTitle, "No Moment")

        let unlinked = MiniPlayerListeningJournalList.row(for: entry("Loose", track: nil, position: 10), currentTrackID: episode, todayKey: "2026-12-20", title: title)
        XCTAssertNil(unlinked.episodeText)
        XCTAssertFalse(unlinked.canJump)
    }

    func testEmptyTextAndBadgeTextExplainTheList() {
        XCTAssertEqual(MiniPlayerListeningJournalList.emptyText(totalCount: 3, scope: .currentEpisode, hasTrack: false, search: ""), MiniPlayerListeningJournalText.noTrack)
        XCTAssertEqual(MiniPlayerListeningJournalList.emptyText(totalCount: 3, scope: .currentEpisode, hasTrack: true, search: "x"), MiniPlayerListeningJournalText.noSearchMatches)
        XCTAssertEqual(MiniPlayerListeningJournalList.emptyText(totalCount: 3, scope: .currentEpisode, hasTrack: true, search: ""), MiniPlayerListeningJournalText.noCurrentEpisodeEntries)
        XCTAssertEqual(MiniPlayerListeningJournalList.emptyText(totalCount: 0, scope: .allEpisodes, hasTrack: true, search: ""), MiniPlayerListeningJournalText.noEntries)
        XCTAssertEqual(MiniPlayerListeningJournalText.badgeText(currentEpisodeCount: 0), "Journal")
        XCTAssertEqual(MiniPlayerListeningJournalText.badgeText(currentEpisodeCount: 2), "Journal (2)")
        XCTAssertEqual(MiniPlayerListeningJournalText.addTitle(timeText: "1:05"), "Add at 1:05")
        XCTAssertEqual(MiniPlayerListeningJournalScope.allCases.map(\.title), ["Current Episode", "All Episodes"])
    }

    func testMarkdownGroupsVisibleNotesByEpisodeWithDayAndMoment() {
        let entries = [
            entry("Key argument", track: episode, position: 95, day: "2026-12-21", created: 30),
            entry("Second thought", track: other, position: 3725, day: "2026-12-20", created: 20),
            entry("Loose note", track: nil, day: "2026-12-19", created: 10),
            entry("Gone", track: UUID(), day: "2026-12-18", created: 5)
        ]
        let expected = [
            "# Listening Journal",
            "",
            "## Episode 1",
            "- 2026-12-21 at 1:35: Key argument",
            "",
            "## Episode 2",
            "- 2026-12-20 at 1:02:05: Second thought",
            "",
            "## No Episode",
            "- 2026-12-19: Loose note",
            "",
            "## Missing Episode",
            "- 2026-12-18: Gone"
        ].joined(separator: "\n")
        XCTAssertEqual(MiniPlayerListeningJournalMarkdown.text(entries, title: title), expected)
    }

    func testMarkdownKeepsEntriesOfOneEpisodeTogetherAndFlattensLineBreaks() {
        let entries = [
            entry("Later", track: episode, day: "2026-12-22", created: 40),
            entry("Middle", track: other, position: 10, day: "2026-12-21", created: 30),
            entry("First line\nsecond line", track: episode, position: 5, day: "2026-12-20", created: 20)
        ]
        let markdown = MiniPlayerListeningJournalMarkdown.text(entries, title: title)
        XCTAssertEqual(markdown.components(separatedBy: "## ").count, 3)
        XCTAssertTrue(markdown.contains("## Episode 1\n- 2026-12-22: Later\n- 2026-12-20 at 0:05: First line second line"))
        XCTAssertEqual(MiniPlayerListeningJournalMarkdown.text([], title: title), "")
    }

    func testDeletionCanBeRestoredOnlyWhileTheJournalIsUnchangedSinceTheDelete() {
        let kept = entry("Kept", track: episode, created: 10)
        let removed = entry("Removed", track: episode, position: 42, created: 20)
        let added = entry("Added later", track: other, created: 30)
        let deletion = MiniPlayerListeningJournalDeletion(entry: removed, journalAfterDelete: [kept])
        XCTAssertTrue(deletion.canRestore(into: [kept]))
        XCTAssertFalse(deletion.canRestore(into: [kept, added]))
        XCTAssertFalse(deletion.canRestore(into: [kept, removed]))
        XCTAssertFalse(deletion.canRestore(into: []))
    }

    func testUndoPromptShortensLongNotesAndCopyStatusCountsEntries() {
        XCTAssertEqual(MiniPlayerListeningJournalText.deletedStatusWithUndo(text: "Short"), "Deleted the journal entry \u{201C}Short\u{201D}")
        let long = String(repeating: "a", count: 60)
        XCTAssertEqual(MiniPlayerListeningJournalText.shortened(long).count, 40)
        XCTAssertTrue(MiniPlayerListeningJournalText.shortened(long).hasSuffix("\u{2026}"))
        XCTAssertEqual(MiniPlayerListeningJournalText.copiedStatus(count: 1), "Copied 1 visible journal entry as Markdown")
        XCTAssertEqual(MiniPlayerListeningJournalText.copiedStatus(count: 3), "Copied 3 visible journal entries as Markdown")
    }
}
