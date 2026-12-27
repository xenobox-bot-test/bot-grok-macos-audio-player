import Foundation
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastPredictionsModelTests: XCTestCase {
    private var directory: URL!
    private var episode: AudioTrack!
    private var player: PlayerViewModel!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("podcast-predictions-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        episode = AudioTrack(url: directory.appendingPathComponent("episode.mp3"), title: "Future Hour", album: "Daily", duration: 1_200, kind: .podcast)
        player = PlayerViewModel(
            library: [episode],
            controller: PlaybackController(playlist: Playlist(tracks: [episode], currentTrackID: episode.id), engine: StubAudioEngine())
        )
        player.currentDate = { Date(timeIntervalSince1970: 1_800_000_000) }
        player.podcastPredictions.attach(store())
        XCTAssertTrue(player.selectQueueTrack(id: episode.id))
        player.podcastPredictions.open(player: player)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> StudyFileStore<PodcastPredictionState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("predictions.json"))
    }

    @discardableResult
    private func createPrediction(_ title: String = "Solar capacity doubles") throws -> UUID {
        let predictions = player.podcastPredictions
        XCTAssertTrue(predictions.beginNew(trackID: episode.id, timeText: nil))
        predictions.draft?.title = title
        predictions.draft?.speaker = "Alex"
        predictions.draft?.listenerConfidence = 40
        XCTAssertTrue(predictions.saveDraft())
        return try XCTUnwrap(predictions.selectedID)
    }

    func testCapturePersistAndPlayback() throws {
        let predictions = player.podcastPredictions
        XCTAssertTrue(player.seek(to: 90))
        let id = try createPrediction()
        XCTAssertEqual(predictions.selected?.deadline, Date(timeIntervalSince1970: 1_800_000_000 + 30 * 86_400))
        XCTAssertEqual(predictions.selected?.sources.first?.timestamp, 90)
        let restored = PodcastPredictionsModel()
        restored.attach(store())
        XCTAssertEqual(restored.saved, predictions.saved)
        XCTAssertEqual(restored.selectedID, id)
        XCTAssertTrue(player.seek(to: 0))
        XCTAssertTrue(predictions.play(try XCTUnwrap(predictions.selected?.sources.first)))
        XCTAssertEqual(player.currentTime, 90, accuracy: 0.01)
        XCTAssertFalse(predictions.play(PodcastGlossarySource(trackID: UUID(), episodeTitle: "Missing", show: "", timestamp: 0)))
    }

    func testDraftValidationAndReferences() throws {
        let predictions = player.podcastPredictions
        XCTAssertFalse(predictions.beginNew(trackID: nil, timeText: "0"))
        XCTAssertFalse(predictions.beginNew(trackID: episode.id, timeText: "21:00"))
        XCTAssertTrue(predictions.beginNew(trackID: episode.id, timeText: "1:00"))
        XCTAssertFalse(predictions.saveDraft())
        XCTAssertNotNil(predictions.draft)
        XCTAssertTrue(predictions.addReference(trackID: episode.id, timeText: "2:00"))
        XCTAssertFalse(predictions.addReference(trackID: episode.id, timeText: "2:00"))
        let first = try XCTUnwrap(predictions.draft?.sources.first?.id)
        XCTAssertTrue(predictions.removeReference(first))
        XCTAssertFalse(predictions.removeReference(try XCTUnwrap(predictions.draft?.sources.first?.id)))
        predictions.cancelDraft()
        XCTAssertTrue(predictions.saved.items.isEmpty)

        let id = try createPrediction()
        predictions.beginEditing(id)
        predictions.draft?.title = "Changed"
        XCTAssertFalse(predictions.snooze(id, days: 1))
        predictions.cancelDraft()
        XCTAssertEqual(predictions.selected?.title, "Solar capacity doubles")
    }

    func testReviewResolveArchiveAndUndo() throws {
        let predictions = player.podcastPredictions
        let id = try createPrediction()
        player.currentDate = { Date(timeIntervalSince1970: 1_800_000_000 + 31 * 86_400) }
        predictions.filter.scope = .due
        XCTAssertEqual(predictions.visible.map(\.id), [id])
        XCTAssertTrue(predictions.snooze(id, days: 7))
        XCTAssertTrue(predictions.visible.isEmpty)
        XCTAssertFalse(predictions.resolve(id, outcome: .correct, resolution: ""))
        XCTAssertTrue(predictions.resolve(id, outcome: .incorrect, resolution: "Capacity grew slowly"))
        XCTAssertTrue(predictions.archiveResolved())
        XCTAssertEqual(predictions.selected?.archived, true)
        XCTAssertEqual(predictions.statusText, "Archived 1 resolved predictions")
        XCTAssertTrue(predictions.undo())
        XCTAssertEqual(predictions.selected?.archived, false)
        XCTAssertEqual(try store().load(), predictions.saved)
    }

    func testRenameSpeakerUpdatesFilter() throws {
        let predictions = player.podcastPredictions
        try createPrediction("First")
        try createPrediction("Second")
        predictions.filter.speaker = "Alex"
        XCTAssertFalse(predictions.renameSpeaker("Alex", to: ""))
        XCTAssertEqual(predictions.filter.speaker, "Alex")
        XCTAssertTrue(predictions.renameSpeaker("Alex", to: "  Alexandra  "))
        XCTAssertEqual(predictions.filter.speaker, "Alexandra")
        XCTAssertEqual(predictions.visible.count, 2)
        XCTAssertTrue(predictions.saved.items.allSatisfy { $0.speaker == "Alexandra" })
    }

    func testExportsAndRestore() throws {
        let predictions = player.podcastPredictions
        let id = try createPrediction()
        let markdown = directory.appendingPathComponent("predictions.md")
        XCTAssertTrue(predictions.export(to: markdown, format: .markdown))
        XCTAssertTrue(try String(contentsOf: markdown, encoding: .utf8).contains("Solar capacity doubles"))
        let csv = directory.appendingPathComponent("predictions.csv")
        XCTAssertTrue(predictions.export(to: csv, format: .csv))
        XCTAssertTrue(try String(contentsOf: csv, encoding: .utf8).contains("\"Alex\""))
        let backup = directory.appendingPathComponent("backup.json")
        XCTAssertTrue(predictions.export(to: backup, format: .backup))
        XCTAssertFalse(predictions.export(to: store().fileURL, format: .backup))
        XCTAssertTrue(predictions.change("Deleted") { try $0.remove(id) })
        XCTAssertTrue(predictions.restoreBackup(from: backup))
        XCTAssertEqual(predictions.saved.items.first?.id, id)
        try Data("bad".utf8).write(to: backup)
        XCTAssertFalse(predictions.restoreBackup(from: backup))
        XCTAssertEqual(predictions.saved.items.count, 1)
    }

    func testCorruptFileRecovery() throws {
        let predictions = player.podcastPredictions
        let corrupt = Data("broken".utf8)
        try corrupt.write(to: store().fileURL)
        predictions.attach(store())
        XCTAssertTrue(predictions.loadFailed)
        XCTAssertFalse(predictions.beginNew(trackID: episode.id, timeText: "0"))
        XCTAssertEqual(try Data(contentsOf: store().fileURL), corrupt)
        XCTAssertTrue(predictions.recover())
        XCTAssertFalse(predictions.loadFailed)
        XCTAssertEqual(try Data(contentsOf: store().backupURL), corrupt)
        _ = try createPrediction()
    }

    func testSaveFailurePreservesDraft() throws {
        let predictions = player.podcastPredictions
        let id = try createPrediction()
        let before = predictions.saved
        try FileManager.default.removeItem(at: store().fileURL)
        try FileManager.default.createDirectory(at: store().fileURL, withIntermediateDirectories: true)
        predictions.beginEditing(id)
        predictions.draft?.title = "Changed"
        XCTAssertFalse(predictions.saveDraft())
        XCTAssertEqual(predictions.saved, before)
        XCTAssertEqual(predictions.draft?.title, "Changed")
        XCTAssertNotNil(predictions.errorText)
    }
}
