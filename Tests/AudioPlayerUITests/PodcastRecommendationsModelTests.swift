import Foundation
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastRecommendationsModelTests: XCTestCase {
    private var directory: URL!
    private var track: AudioTrack!
    private var player: PlayerViewModel!
    private let date = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("recommendations-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        track = AudioTrack(url: directory.appendingPathComponent("episode.mp3"), title: "Space Science", album: "Science", duration: 600, kind: .podcast)
        player = PlayerViewModel(
            library: [track],
            controller: PlaybackController(playlist: Playlist(tracks: [track], currentTrackID: track.id), engine: StubAudioEngine())
        )
        let fixed = date
        player.currentDate = { fixed }
        player.podcastRecommendations.attach(store())
        player.podcastRecommendations.open(player: player)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> StudyFileStore<PodcastRecommendationState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("recommendations.json"))
    }

    private func addContact() throws -> UUID {
        let model = player.podcastRecommendations
        model.beginContact()
        model.contactDraft?.name = "Sam"
        model.interestText = "Science, Space"
        XCTAssertTrue(model.saveContact())
        return try XCTUnwrap(model.saved.contacts.first?.id)
    }

    private func addRecommendation() throws -> UUID {
        let model = player.podcastRecommendations
        XCTAssertTrue(model.beginRecommendation())
        model.draft?.message = "Listen to this episode"
        model.draftTime = "1:30"
        XCTAssertTrue(model.saveDraft())
        return try XCTUnwrap(model.saved.recommendations.first?.id)
    }

    func testSuggestionsCreationEditingAndPersistence() throws {
        let model = player.podcastRecommendations
        XCTAssertFalse(model.beginRecommendation())
        let contact = try addContact()
        XCTAssertEqual(model.contactFilter, contact)
        XCTAssertEqual(model.suggestions.map(\.id), [track.id])
        let id = try addRecommendation()
        XCTAssertTrue(model.suggestions.isEmpty)
        model.beginEditing(id)
        model.draft?.message = "Updated reason"
        XCTAssertTrue(model.saveDraft())
        let restored = PodcastRecommendationsModel()
        restored.attach(store())
        XCTAssertEqual(restored.saved, model.saved)
        XCTAssertEqual(restored.saved.recommendations.first?.source.timestamp, 90)
        XCTAssertEqual(restored.saved.recommendations.first?.message, "Updated reason")
    }

    func testInvalidTimeAndDuplicateKeepDraft() throws {
        let model = player.podcastRecommendations
        _ = try addContact()
        XCTAssertTrue(model.beginRecommendation())
        model.draft?.message = "Reason"
        model.draftTime = "11:00"
        XCTAssertFalse(model.saveDraft())
        XCTAssertNotNil(model.draft)
        model.draft = nil
        _ = try addRecommendation()
        XCTAssertTrue(model.beginRecommendation())
        model.draft?.message = "Duplicate"
        XCTAssertFalse(model.saveDraft())
        XCTAssertEqual(model.saved.recommendations.count, 1)
        XCTAssertNotNil(model.errorText)
    }

    func testFeedbackPlaybackAndUndo() throws {
        let model = player.podcastRecommendations
        let contact = try addContact()
        let id = try addRecommendation()
        XCTAssertTrue(model.markExchanged(id, followUpDays: 1))
        player.currentDate = { Date(timeIntervalSince1970: 1_800_000_000 + 86_400) }
        XCTAssertEqual(model.dueCount, 1)
        model.filter = .due
        XCTAssertEqual(model.visible.map(\.id), [id])
        XCTAssertTrue(model.play(try XCTUnwrap(model.saved.recommendations.first)))
        XCTAssertEqual(player.currentTime, 90, accuracy: 0.01)
        XCTAssertTrue(model.recordFeedback(id, rating: 5, feedback: "Loved it"))
        XCTAssertEqual(model.dueCount, 0)
        XCTAssertTrue(model.deleteContact(contact))
        XCTAssertNil(model.contactFilter)
        XCTAssertTrue(model.saved.recommendations.isEmpty)
        XCTAssertTrue(model.undo())
        XCTAssertEqual(model.saved.recommendations.first?.rating, 5)
    }

    func testExportAndRestoreBackup() throws {
        let model = player.podcastRecommendations
        _ = try addContact()
        let id = try addRecommendation()
        let backup = directory.appendingPathComponent("backup.json")
        let report = directory.appendingPathComponent("report.md")
        XCTAssertTrue(model.export(to: backup, backup: true))
        XCTAssertTrue(model.export(to: report))
        XCTAssertTrue(try String(contentsOf: report, encoding: .utf8).contains("Listen to this episode"))
        XCTAssertFalse(model.export(to: store().fileURL, backup: true))
        XCTAssertTrue(model.delete(id))
        XCTAssertTrue(model.restoreBackup(from: backup))
        XCTAssertEqual(model.saved.recommendations.first?.id, id)
        let before = model.saved
        try Data("invalid".utf8).write(to: backup)
        XCTAssertFalse(model.restoreBackup(from: backup))
        XCTAssertEqual(model.saved, before)
    }

    func testCorruptStorageRecovery() throws {
        let model = player.podcastRecommendations
        let corrupt = Data("{broken".utf8)
        try corrupt.write(to: store().fileURL)
        model.attach(store())
        XCTAssertTrue(model.loadFailed)
        model.beginContact()
        model.contactDraft?.name = "Sam"
        XCTAssertFalse(model.saveContact())
        XCTAssertEqual(try Data(contentsOf: store().fileURL), corrupt)
        XCTAssertTrue(model.recover())
        XCTAssertEqual(try Data(contentsOf: store().backupURL), corrupt)
        XCTAssertTrue(model.saveContact())
    }

    func testWriteFailureDoesNotChangeState() throws {
        let model = player.podcastRecommendations
        _ = try addContact()
        let id = try addRecommendation()
        let before = model.saved
        try FileManager.default.removeItem(at: store().fileURL)
        try FileManager.default.createDirectory(at: store().fileURL, withIntermediateDirectories: true)
        XCTAssertFalse(model.markExchanged(id))
        XCTAssertEqual(model.saved, before)
        XCTAssertNotNil(model.errorText)
    }
}
