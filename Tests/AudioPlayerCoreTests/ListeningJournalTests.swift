import XCTest
@testable import AudioPlayerCore

@MainActor
final class ListeningJournalTests: XCTestCase {
    private func entry(_ text: String, day: String = "2026-12-20", created: TimeInterval = 100, trackID: UUID? = nil, id: UUID = UUID()) -> ListeningJournalEntry {
        ListeningJournalEntry(id: id, dayKey: day, text: text, trackID: trackID, createdAt: Date(timeIntervalSince1970: created))
    }

    private func makeDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("journal-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func testValidationRejectsEmptyLongAndInvalidDays() {
        XCTAssertEqual(ListeningJournalLog.validate(text: "   \n ", dayKey: "2026-12-20"), .emptyText)
        XCTAssertEqual(ListeningJournalLog.validate(text: String(repeating: "a", count: ListeningJournalLog.maximumTextLength + 1), dayKey: "2026-12-20"), .textTooLong)
        XCTAssertNil(ListeningJournalLog.validate(text: String(repeating: "a", count: ListeningJournalLog.maximumTextLength), dayKey: "2026-12-20"))
        XCTAssertEqual(ListeningJournalLog.validate(text: "Note", dayKey: "2026-02-30"), .invalidDay)
        XCTAssertEqual(ListeningJournalLog.validate(text: "Note", dayKey: "2026-13-01"), .invalidDay)
        XCTAssertEqual(ListeningJournalLog.validate(text: "Note", dayKey: "26-12-01"), .invalidDay)
        XCTAssertEqual(ListeningJournalLog.validate(text: "Note", dayKey: "2026-1a-01"), .invalidDay)
        XCTAssertTrue(ListeningJournalLog.isValidDayKey("2024-02-29"))
        XCTAssertFalse(ListeningJournalLog.isValidDayKey("2025-02-29"))
    }

    func testNormalizationDropsBadEntriesAndSortsNewestDayFirst() {
        let shared = UUID()
        let entries = [
            entry("Older", day: "2026-12-01", created: 10),
            entry("Newest", day: "2026-12-20", created: 50),
            entry("Earlier same day", day: "2026-12-20", created: 20),
            entry("   ", day: "2026-12-21"),
            entry("Bad day", day: "yesterday"),
            entry("First id", day: "2026-12-02", id: shared),
            entry("Duplicate id", day: "2026-12-03", id: shared)
        ]
        let normalized = ListeningJournalLog.normalized(entries)
        XCTAssertEqual(normalized.map(\.text), ["Newest", "Earlier same day", "First id", "Older"])
    }

    func testAddingUpdatingAndRemoving() {
        let first = entry("First", created: 10)
        var entries = ListeningJournalLog.adding(first, to: [])
        entries = ListeningJournalLog.adding(entry("Second", day: "2026-12-21", created: 20), to: entries)
        XCTAssertEqual(entries.map(\.text), ["Second", "First"])

        entries = ListeningJournalLog.updating(id: first.id, text: "  Edited  ", dayKey: "2026-12-22", at: Date(timeIntervalSince1970: 99), in: entries)
        XCTAssertEqual(entries.first?.text, "Edited")
        XCTAssertEqual(entries.first?.updatedAt, Date(timeIntervalSince1970: 99))

        let missing = ListeningJournalLog.updating(id: UUID(), text: "Nope", dayKey: "2026-12-22", at: Date(), in: entries)
        XCTAssertEqual(missing, entries)

        entries = ListeningJournalLog.removing(id: first.id, from: entries)
        XCTAssertEqual(entries.map(\.text), ["Second"])
    }

    func testMissingTracksAreUnlinkedButEntriesStay() {
        let kept = UUID()
        let gone = UUID()
        let entries = [entry("Kept", trackID: kept), entry("Gone", created: 50, trackID: gone), entry("Plain", created: 10)]
        let result = ListeningJournalLog.keepingTracks(present: [kept], in: entries)
        XCTAssertEqual(result.count, 3)
        XCTAssertEqual(result.first { $0.text == "Gone" }?.trackID, nil)
        XCTAssertEqual(result.first { $0.text == "Kept" }?.trackID, kept)
        XCTAssertEqual(ListeningJournalLog.clearingTrack(kept, in: result).first { $0.text == "Kept" }?.trackID, nil)
    }

    func testSearchExportAndSummary() {
        let trackID = UUID()
        let entries = [
            entry("Loved the interview", day: "2026-12-20", created: 10, trackID: trackID),
            entry("Slow start", day: "2026-12-20", created: 5),
            entry("Commute listening", day: "2026-12-18", created: 1)
        ]
        let titles: (UUID) -> String? = { $0 == trackID ? "Daily 42" : nil }
        XCTAssertEqual(ListeningJournalLog.matching(search: "interview", in: entries, title: titles).count, 1)
        XCTAssertEqual(ListeningJournalLog.matching(search: "daily", in: entries, title: titles).count, 1)
        XCTAssertEqual(ListeningJournalLog.matching(search: "12-18", in: entries, title: titles).map(\.text), ["Commute listening"])
        XCTAssertEqual(ListeningJournalLog.matching(search: "", in: entries, title: titles).count, 3)
        XCTAssertEqual(
            ListeningJournalLog.exportText(entries, title: titles),
            "2026-12-20\n- Daily 42: Loved the interview\n- Slow start\n\n2026-12-18\n- Commute listening"
        )
        XCTAssertEqual(ListeningJournalLog.exportText([], title: titles), "")
        XCTAssertEqual(ListeningJournalLog.dayCount(in: entries), 2)
        XCTAssertEqual(ListeningJournalLog.summaryText(entryCount: 3, dayCount: 2), "3 entries across 2 days")
        XCTAssertEqual(ListeningJournalLog.summaryText(entryCount: 0, dayCount: 0), "No journal entries")
    }

    func testDecodingToleratesMissingOptionalFields() throws {
        let id = UUID()
        let json = "[{\"id\":\"\(id.uuidString)\",\"dayKey\":\"2026-12-20\"}]"
        let decoded = try JSONDecoder().decode([ListeningJournalEntry].self, from: Data(json.utf8))
        XCTAssertEqual(decoded.first?.text, "")
        XCTAssertNil(decoded.first?.trackID)
        XCTAssertTrue(ListeningJournalLog.normalized(decoded).isEmpty)
    }

    func testFileStoreRoundTripKeepsEarlierFeaturesAndSkipsCorruptEntries() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("library.json")
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/a.mp3"), title: "A", album: "Show")
        let store = FileLibraryStore(fileURL: fileURL)
        store.saveLibrary([track])
        store.saveIgnoredDuplicateGroupIDs(["file:/lib/a.mp3"])
        let saved = entry("Saved note", trackID: track.id)
        store.saveListeningJournal([saved])

        let reloaded = FileLibraryStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.loadListeningJournal(), [saved])
        XCTAssertEqual(reloaded.loadIgnoredDuplicateGroupIDs(), ["file:/lib/a.mp3"])

        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fileURL)) as? [String: Any])
        var journal = try XCTUnwrap(object["listeningJournal"] as? [[String: Any]])
        object["listeningJournal"] = journal + ["broken", ["dayKey": "2026-12-20"]]
        try JSONSerialization.data(withJSONObject: object).write(to: fileURL)
        let recovered = FileLibraryStore(fileURL: fileURL)
        XCTAssertEqual(recovered.loadListeningJournal().map(\.text), ["Saved note"])
        XCTAssertEqual(recovered.loadLibrary().map(\.id), [track.id])

        journal = []
        object["listeningJournal"] = journal
        object.removeValue(forKey: "listeningJournal")
        try JSONSerialization.data(withJSONObject: object).write(to: fileURL)
        XCTAssertEqual(FileLibraryStore(fileURL: fileURL).loadListeningJournal(), [])
    }
}
