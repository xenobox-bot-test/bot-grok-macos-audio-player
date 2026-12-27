import Foundation
import XCTest
@testable import AudioPlayerCore

final class PodcastGlossaryTests: XCTestCase {
    private let date = Date(timeIntervalSince1970: 1_800_000_000)

    private func track(_ title: String = "Ancient Philosophy", show: String = "History") -> AudioTrack {
        AudioTrack(url: URL(fileURLWithPath: "/tmp/" + title + ".mp3"), title: title, album: show, duration: 600, kind: .podcast)
    }

    func testNormalizationDuplicatesAndValidation() throws {
        var state = PodcastGlossaryState()
        let entry = PodcastGlossaryEntry(term: "  Socrates  ", phonetic: " SOH-kruh-teez ", definition: " Greek philosopher ", category: .person, shows: ["History", "history", " "], createdAt: date)
        try state.upsert(entry, now: date)
        XCTAssertEqual(state.entries.first?.term, "Socrates")
        XCTAssertEqual(state.entries.first?.phonetic, "SOH-kruh-teez")
        XCTAssertEqual(state.entries.first?.shows, ["History"])

        let before = state
        XCTAssertThrowsError(try state.upsert(PodcastGlossaryEntry(term: "SOCRATES", definition: "Duplicate"), now: date))
        XCTAssertThrowsError(try state.upsert(PodcastGlossaryEntry(term: "", definition: "Missing term"), now: date))
        XCTAssertThrowsError(try state.upsert(PodcastGlossaryEntry(term: "Plato", definition: " "), now: date))
        XCTAssertThrowsError(try state.upsert(PodcastGlossaryEntry(term: "Plato", definition: "Philosopher", language: "bad language!"), now: date))
        XCTAssertEqual(state, before)

        try state.upsert(PodcastGlossaryEntry(term: "Socrates", definition: "Another language", language: "fr-FR"), now: date)
        XCTAssertEqual(state.entries.count, 2)
        var edited = try XCTUnwrap(state.entries.first)
        edited.definition = "Athenian philosopher"
        try state.upsert(edited, now: date.addingTimeInterval(10))
        XCTAssertEqual(state.entries.first?.definition, "Athenian philosopher")
        XCTAssertEqual(state.entries.first?.updatedAt, date.addingTimeInterval(10))
    }

    func testTimestampParsingAndEpisodeBounds() throws {
        XCTAssertEqual(try PodcastGlossaryText.parseTimestamp("90"), 90)
        XCTAssertEqual(try PodcastGlossaryText.parseTimestamp("1:30"), 90)
        XCTAssertEqual(try PodcastGlossaryText.parseTimestamp("1:02:03.5"), 3723.5)
        XCTAssertEqual(PodcastGlossaryText.timestamp(3723), "1:02:03")
        XCTAssertEqual(PodcastGlossaryText.timestamp(65), "1:05")
        for invalid in ["", "-1", "1:60", "1::2", "nan", "1.2:03", "1:2:3:4", "1000001"] {
            XCTAssertThrowsError(try PodcastGlossaryText.parseTimestamp(invalid), invalid)
        }
        let episode = track()
        XCTAssertThrowsError(try PodcastGlossarySource(track: episode, timestamp: 601))
        XCTAssertThrowsError(try PodcastGlossarySource(track: episode, timestamp: .infinity))
        XCTAssertEqual(try PodcastGlossarySource(track: episode, timestamp: 600).timestamp, 600)
    }

    func testReferencesFilteringAndSorting() throws {
        var state = PodcastGlossaryState()
        let history = track()
        let science = track("Cells", show: "Science")
        let first = PodcastGlossaryEntry(term: "Café", definition: "A place serving coffee", createdAt: date)
        let second = PodcastGlossaryEntry(term: "Mitochondria", phonetic: "my-tuh-KON-dree-uh", definition: "Cell organelle", favorite: true, createdAt: date)
        try state.upsert(first, now: date)
        try state.upsert(second, now: date)
        let source = try PodcastGlossarySource(track: history, timestamp: 30)
        try state.addSource(source, to: first.id, now: date.addingTimeInterval(5))
        XCTAssertThrowsError(try state.addSource(PodcastGlossarySource(track: history, timestamp: 30.5), to: first.id, now: date))
        try state.addSource(PodcastGlossarySource(track: science, timestamp: 10), to: second.id, now: date)

        XCTAssertEqual(state.filtered(PodcastGlossaryFilter(query: "cafe coffee")).map(\.id), [first.id])
        XCTAssertEqual(state.filtered(PodcastGlossaryFilter(show: "history")).map(\.id), [first.id])
        XCTAssertEqual(state.filtered(PodcastGlossaryFilter(favoritesOnly: true)).map(\.id), [second.id])
        XCTAssertEqual(state.filtered(PodcastGlossaryFilter(missingPronunciation: true)).map(\.id), [first.id])
        XCTAssertEqual(state.filtered(PodcastGlossaryFilter(trackID: science.id)).map(\.id), [second.id])
        XCTAssertEqual(state.filtered(PodcastGlossaryFilter(category: .place)), [])
        XCTAssertEqual(state.filtered(PodcastGlossaryFilter()).map(\.id), [second.id, first.id])
        XCTAssertEqual(state.shows, ["History", "Science"])

        try state.removeSource(source.id, from: first.id, now: date)
        XCTAssertTrue(state.filtered(PodcastGlossaryFilter(show: "History")).isEmpty)
        XCTAssertThrowsError(try state.removeSource(source.id, from: first.id, now: date))
    }

    func testMergeCombinesDefinitionsAndReferences() throws {
        var state = PodcastGlossaryState()
        let episode = track()
        let shared = try PodcastGlossarySource(track: episode, timestamp: 20)
        let target = PodcastGlossaryEntry(term: "ATP", definition: "Energy molecule", sources: [shared], createdAt: date)
        let source = PodcastGlossaryEntry(
            term: "Adenosine triphosphate",
            phonetic: "uh-DEN-uh-seen",
            definition: "Carries energy in cells",
            context: "Biology episode",
            shows: ["Science"],
            sources: [shared, try PodcastGlossarySource(track: episode, timestamp: 100)],
            favorite: true,
            createdAt: date
        )
        try state.upsert(target, now: date)
        try state.upsert(source, now: date)
        XCTAssertThrowsError(try state.merge(target.id, into: target.id, now: date))
        try state.merge(source.id, into: target.id, now: date)
        let merged = try XCTUnwrap(state.entries.first)
        XCTAssertEqual(state.entries.count, 1)
        XCTAssertEqual(merged.sources.count, 2)
        XCTAssertEqual(merged.phonetic, "uh-DEN-uh-seen")
        XCTAssertTrue(merged.definition.contains("Carries energy"))
        XCTAssertEqual(merged.shows, ["Science"])
        XCTAssertTrue(merged.favorite)
        XCTAssertNoThrow(try state.validate())
    }

    func testExportsAndBackupImport() throws {
        var state = PodcastGlossaryState()
        let episode = track()
        let entry = PodcastGlossaryEntry(
            term: "=Formula",
            definition: "A \"quoted\", definition",
            sources: [try PodcastGlossarySource(track: episode, timestamp: 75)],
            createdAt: date
        )
        try state.upsert(entry, now: date)
        let csv = PodcastGlossaryState.csv(state.entries)
        XCTAssertTrue(csv.contains("\"'=Formula\""))
        XCTAssertTrue(csv.contains("\"A \"\"quoted\"\", definition\""))
        let markdown = PodcastGlossaryState.markdown(state.entries)
        XCTAssertTrue(markdown.contains("## =Formula"))
        XCTAssertTrue(markdown.contains("Ancient Philosophy at 1:15"))

        var imported = PodcastGlossaryState()
        let backup = try state.backup()
        XCTAssertEqual(try imported.importBackup(backup), PodcastGlossaryImportResult(added: 1, skipped: 0))
        XCTAssertEqual(try imported.importBackup(backup), PodcastGlossaryImportResult(added: 0, skipped: 1))
        XCTAssertEqual(imported, state)
        XCTAssertThrowsError(try imported.importBackup(Data("invalid".utf8)))
        XCTAssertEqual(imported, state)

        var future = state
        future.version = 2
        let futureData = try JSONEncoder().encode(future)
        XCTAssertThrowsError(try imported.importBackup(futureData))
        XCTAssertEqual(imported, state)
    }

    func testPersistencePreservesCorruptFileDuringRecovery() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = StudyFileStore<PodcastGlossaryState>(fileURL: directory.appendingPathComponent("glossary.json"))
        XCTAssertNil(try store.load())
        var state = PodcastGlossaryState()
        try state.upsert(PodcastGlossaryEntry(term: "Kyoto", definition: "City in Japan", category: .place, createdAt: date), now: date)
        try store.save(state)
        XCTAssertEqual(try store.load(), state)
        let corrupt = Data("broken".utf8)
        try corrupt.write(to: store.fileURL)
        XCTAssertThrowsError(try store.load())
        try store.save(PodcastGlossaryState())
        XCTAssertEqual(try Data(contentsOf: store.backupURL), corrupt)
        XCTAssertEqual(try store.load(), PodcastGlossaryState())
    }
}
