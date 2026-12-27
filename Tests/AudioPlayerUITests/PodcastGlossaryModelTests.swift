import Foundation
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastGlossaryModelTests: XCTestCase {
    private var directory: URL!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var player: PlayerViewModel!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("glossary-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        first = AudioTrack(url: directory.appendingPathComponent("first.mp3"), title: "First Episode", album: "Science", duration: 600, kind: .podcast)
        second = AudioTrack(url: directory.appendingPathComponent("second.mp3"), title: "Second Episode", album: "History", duration: 900, kind: .podcast)
        player = PlayerViewModel(
            library: [first, second],
            controller: PlaybackController(playlist: Playlist(tracks: [first, second], currentTrackID: first.id), engine: StubAudioEngine())
        )
        player.currentDate = { Date(timeIntervalSince1970: 1_800_000_000) }
        player.podcastGlossary.attach(store())
        player.podcastGlossary.open(player: player)
    }

    override func tearDown() async throws {
        player.podcastGlossary.stopSpeaking()
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> StudyFileStore<PodcastGlossaryState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("glossary.json"))
    }

    @discardableResult
    private func create(_ term: String = "Entropy") -> UUID? {
        let glossary = player.podcastGlossary
        glossary.beginNew()
        glossary.draft?.term = term
        glossary.draft?.definition = "A measure of disorder"
        glossary.draft?.phonetic = "EN-truh-pee"
        guard glossary.saveDraft() else { return nil }
        return glossary.selectedID
    }

    func testCreateEditPersistDeleteAndUndo() throws {
        let glossary = player.podcastGlossary
        let id = try XCTUnwrap(create())
        XCTAssertEqual(glossary.selected?.sources.first?.trackID, first.id)
        XCTAssertEqual(glossary.selected?.shows, ["Science"])
        glossary.beginEditing(id)
        glossary.draft?.definition = "Thermodynamic quantity"
        glossary.draftShows = "Science, Physics"
        XCTAssertTrue(glossary.saveDraft())
        XCTAssertTrue(glossary.toggleFavorite(id))

        let restored = PodcastGlossaryModel()
        restored.attach(store())
        XCTAssertEqual(restored.saved, glossary.saved)
        XCTAssertEqual(restored.saved.entries.first?.shows, ["Science", "Physics"])
        XCTAssertEqual(restored.saved.entries.first?.favorite, true)

        XCTAssertTrue(glossary.delete(id))
        XCTAssertTrue(glossary.saved.entries.isEmpty)
        XCTAssertNil(glossary.selectedID)
        XCTAssertTrue(glossary.undo())
        XCTAssertEqual(glossary.saved.entries.first?.id, id)
    }

    func testInvalidDraftRemainsEditableAndDuplicateIsRejected() throws {
        let glossary = player.podcastGlossary
        glossary.beginNew()
        XCTAssertFalse(glossary.saveDraft())
        XCTAssertNotNil(glossary.draft)
        XCTAssertNotNil(glossary.errorText)
        glossary.cancelDraft()
        XCTAssertNil(glossary.draft)
        _ = try XCTUnwrap(create())
        glossary.beginNew()
        glossary.draft?.term = "entropy"
        glossary.draft?.definition = "Duplicate"
        XCTAssertFalse(glossary.saveDraft())
        XCTAssertEqual(glossary.saved.entries.count, 1)
        glossary.cancelDraft()
    }

    func testReferencesPlaybackAndMerging() throws {
        let glossary = player.podcastGlossary
        let id = try XCTUnwrap(create())
        XCTAssertTrue(glossary.addReference(to: id, trackID: second.id, timeText: "2:00"))
        XCTAssertFalse(glossary.addReference(to: id, trackID: second.id, timeText: "2:00"))
        XCTAssertFalse(glossary.addReference(to: id, trackID: second.id, timeText: "20:00"))
        XCTAssertFalse(glossary.addReference(to: id, trackID: second.id, timeText: nil))
        let reference = try XCTUnwrap(glossary.selected?.sources.first { $0.trackID == second.id })
        XCTAssertTrue(glossary.play(reference))
        XCTAssertEqual(player.currentTrack?.id, second.id)
        XCTAssertEqual(player.currentTime, 120, accuracy: 0.01)

        let missing = PodcastGlossarySource(trackID: UUID(), episodeTitle: "Removed", show: "Science", timestamp: 0)
        XCTAssertFalse(glossary.isAvailable(missing))
        XCTAssertFalse(glossary.play(missing))

        let other = try XCTUnwrap(create("Disorder"))
        XCTAssertTrue(glossary.merge(other, into: id))
        XCTAssertEqual(glossary.saved.entries.count, 1)
        XCTAssertTrue(glossary.removeReference(reference.id, from: id))
        XCTAssertFalse(glossary.selected?.sources.contains(where: { $0.id == reference.id }) ?? true)
    }

    func testDraftReferencesAreOnlySavedWithDraft() throws {
        let glossary = player.podcastGlossary
        glossary.beginNew()
        let id = try XCTUnwrap(glossary.draft?.id)
        XCTAssertTrue(glossary.addReference(to: id, trackID: second.id, timeText: "30"))
        XCTAssertEqual(glossary.draft?.sources.count, 2)
        XCTAssertTrue(glossary.saved.entries.isEmpty)
        glossary.cancelDraft()
        XCTAssertTrue(glossary.saved.entries.isEmpty)
    }

    func testExportImportAndProtectedDestinations() throws {
        let glossary = player.podcastGlossary
        let id = try XCTUnwrap(create())
        _ = try XCTUnwrap(create("Momentum"))
        glossary.filter.query = "Entropy"
        let csv = directory.appendingPathComponent("terms.csv")
        XCTAssertTrue(glossary.export(to: csv, format: .csv))
        let text = try String(contentsOf: csv, encoding: .utf8)
        XCTAssertTrue(text.contains("Entropy"))
        XCTAssertFalse(text.contains("Momentum"))

        let backup = directory.appendingPathComponent("backup.json")
        XCTAssertTrue(glossary.export(to: backup, format: .backup))
        XCTAssertFalse(glossary.export(to: store().fileURL, format: .backup))
        XCTAssertFalse(glossary.export(to: first.url, format: .markdown))
        XCTAssertTrue(glossary.delete(id))
        XCTAssertTrue(glossary.importBackup(from: backup))
        XCTAssertEqual(glossary.saved.entries.count, 2)
        XCTAssertFalse(glossary.importBackup(from: directory.appendingPathComponent("missing.json")))
        XCTAssertEqual(glossary.saved.entries.count, 2)
    }

    func testLoadFailureBlocksChangesUntilRecovery() throws {
        let glossary = player.podcastGlossary
        let corrupt = Data("not json".utf8)
        try corrupt.write(to: store().fileURL)
        glossary.attach(store())
        XCTAssertTrue(glossary.loadFailed)
        glossary.beginNew()
        glossary.draft?.term = "Term"
        glossary.draft?.definition = "Definition"
        XCTAssertFalse(glossary.saveDraft())
        XCTAssertEqual(try Data(contentsOf: store().fileURL), corrupt)
        XCTAssertTrue(glossary.recover())
        XCTAssertFalse(glossary.loadFailed)
        XCTAssertEqual(try Data(contentsOf: store().backupURL), corrupt)
        XCTAssertTrue(glossary.saveDraft())
    }

    func testSaveFailureKeepsPreviousStateAndDraft() throws {
        let glossary = player.podcastGlossary
        let id = try XCTUnwrap(create())
        let before = glossary.saved
        try FileManager.default.removeItem(at: store().fileURL)
        try FileManager.default.createDirectory(at: store().fileURL, withIntermediateDirectories: true)
        glossary.beginEditing(id)
        glossary.draft?.definition = "Changed definition"
        XCTAssertFalse(glossary.saveDraft())
        XCTAssertEqual(glossary.saved, before)
        XCTAssertEqual(glossary.draft?.definition, "Changed definition")
        XCTAssertNotNil(glossary.errorText)
    }
}
