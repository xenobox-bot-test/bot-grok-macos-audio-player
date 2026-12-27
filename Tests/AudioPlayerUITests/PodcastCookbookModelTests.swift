import Foundation
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastCookbookModelTests: XCTestCase {
    private var directory: URL!
    private var episode: AudioTrack!
    private var player: PlayerViewModel!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("podcast-cookbook-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        episode = AudioTrack(url: directory.appendingPathComponent("episode.mp3"), title: "Food Hour", album: "Daily Kitchen", duration: 1_200, kind: .podcast)
        player = PlayerViewModel(
            library: [episode],
            controller: PlaybackController(playlist: Playlist(tracks: [episode], currentTrackID: episode.id), engine: StubAudioEngine())
        )
        player.currentDate = { Date(timeIntervalSince1970: 1_800_000_000) }
        player.podcastCookbook.attach(store())
        XCTAssertTrue(player.selectQueueTrack(id: episode.id))
        player.podcastCookbook.open(player: player)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> StudyFileStore<PodcastCookbookState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("cookbook.json"))
    }

    @discardableResult
    private func createRecipe() throws -> UUID {
        let cookbook = player.podcastCookbook
        XCTAssertTrue(cookbook.beginNew(trackID: episode.id, timeText: nil))
        cookbook.draft?.title = "Lentil Soup"
        cookbook.ingredientText = "200 g | lentils\nto taste | salt"
        cookbook.stepsText = "Rinse lentils\nSimmer\nServe"
        XCTAssertTrue(cookbook.saveDraft())
        return try XCTUnwrap(cookbook.selectedID)
    }

    func testCaptureSavePersistAndPlay() throws {
        let cookbook = player.podcastCookbook
        XCTAssertTrue(player.seek(to: 45))
        let id = try createRecipe()
        XCTAssertEqual(cookbook.selected?.sources.first?.timestamp, 45)
        let restored = PodcastCookbookModel()
        restored.attach(store())
        XCTAssertEqual(restored.saved, cookbook.saved)
        XCTAssertEqual(restored.selectedID, id)
        XCTAssertTrue(player.seek(to: 0))
        XCTAssertTrue(cookbook.play(try XCTUnwrap(cookbook.selected?.sources.first)))
        XCTAssertEqual(player.currentTime, 45, accuracy: 0.01)
        let missing = PodcastGlossarySource(trackID: UUID(), episodeTitle: "Missing", show: "", timestamp: 0)
        XCTAssertFalse(cookbook.play(missing))
    }

    func testDraftValidationAndReferences() throws {
        let cookbook = player.podcastCookbook
        XCTAssertFalse(cookbook.beginNew(trackID: nil, timeText: "0"))
        XCTAssertFalse(cookbook.beginNew(trackID: episode.id, timeText: "30:00"))
        XCTAssertTrue(cookbook.beginNew(trackID: episode.id, timeText: "1:00"))
        cookbook.draft?.title = "Bread"
        cookbook.ingredientText = "invalid"
        XCTAssertFalse(cookbook.saveDraft())
        XCTAssertNotNil(cookbook.draft)
        XCTAssertTrue(cookbook.saved.items.isEmpty)
        XCTAssertTrue(cookbook.addReference(trackID: episode.id, timeText: "2:00"))
        XCTAssertFalse(cookbook.addReference(trackID: episode.id, timeText: "2:00"))
        let first = try XCTUnwrap(cookbook.draft?.sources.first?.id)
        XCTAssertTrue(cookbook.removeReference(first))
        XCTAssertFalse(cookbook.removeReference(try XCTUnwrap(cookbook.draft?.sources.first?.id)))
        cookbook.ingredientText = "300 g | flour"
        XCTAssertTrue(cookbook.saveDraft())
        let id = try XCTUnwrap(cookbook.selectedID)
        cookbook.beginEditing(id)
        cookbook.draft?.title = "Changed"
        XCTAssertFalse(cookbook.setPantry(quantityText: "1", unit: .kilogram, name: "flour"))
        cookbook.cancelDraft()
        XCTAssertEqual(cookbook.selected?.title, "Bread")
    }

    func testGuidedCookingPantryAndUndo() throws {
        let cookbook = player.podcastCookbook
        let id = try createRecipe()
        XCTAssertTrue(cookbook.startCooking(id))
        cookbook.moveCookingStep(by: -1)
        XCTAssertEqual(cookbook.cookingStep, 0)
        cookbook.moveCookingStep(by: 10)
        XCTAssertEqual(cookbook.cookingStep, 2)
        XCTAssertFalse(cookbook.setPantry(quantityText: "bad", unit: .gram, name: "lentils"))
        XCTAssertTrue(cookbook.setPantry(quantityText: "100", unit: .gram, name: "lentils"))
        XCTAssertTrue(cookbook.change("Planned") { _ = try $0.planMeal(id, date: Date(timeIntervalSince1970: 1_800_000_000), servings: 2) })
        XCTAssertEqual(cookbook.saved.shoppingList.first(where: { $0.id == "lentils|gram" })?.quantity, 100)
        XCTAssertTrue(cookbook.duplicate(id))
        XCTAssertEqual(cookbook.saved.items.count, 2)
        XCTAssertNil(cookbook.cookingRecipeID)
        XCTAssertTrue(cookbook.change("Deleted") { try $0.remove(id) })
        XCTAssertTrue(cookbook.saved.meals.isEmpty)
        XCTAssertTrue(cookbook.undo())
        XCTAssertEqual(cookbook.saved.meals.count, 1)
        XCTAssertEqual(try store().load(), cookbook.saved)
    }

    func testExportsAndBackupRestoration() throws {
        let cookbook = player.podcastCookbook
        let id = try createRecipe()
        let markdown = directory.appendingPathComponent("recipes.md")
        XCTAssertTrue(cookbook.export(to: markdown, format: .markdown))
        XCTAssertTrue(try String(contentsOf: markdown, encoding: .utf8).contains("Lentil Soup"))
        XCTAssertTrue(cookbook.export(to: markdown, format: .shopping))
        XCTAssertTrue(try String(contentsOf: markdown, encoding: .utf8).contains("Shopping List"))
        let backup = directory.appendingPathComponent("backup.json")
        XCTAssertTrue(cookbook.export(to: backup, format: .backup))
        XCTAssertFalse(cookbook.export(to: store().fileURL, format: .backup))
        XCTAssertFalse(cookbook.export(to: episode.url, format: .markdown))
        XCTAssertTrue(cookbook.change("Deleted") { try $0.remove(id) })
        XCTAssertTrue(cookbook.restoreBackup(from: backup))
        XCTAssertEqual(cookbook.saved.items.first?.id, id)
        try Data("bad".utf8).write(to: backup)
        XCTAssertFalse(cookbook.restoreBackup(from: backup))
        XCTAssertEqual(cookbook.saved.items.count, 1)
    }

    func testCorruptFileRecovery() throws {
        let cookbook = player.podcastCookbook
        let corrupt = Data("broken".utf8)
        try corrupt.write(to: store().fileURL)
        cookbook.attach(store())
        XCTAssertTrue(cookbook.loadFailed)
        XCTAssertFalse(cookbook.beginNew(trackID: episode.id, timeText: "0"))
        XCTAssertEqual(try Data(contentsOf: store().fileURL), corrupt)
        XCTAssertTrue(cookbook.recover())
        XCTAssertFalse(cookbook.loadFailed)
        XCTAssertEqual(try Data(contentsOf: store().backupURL), corrupt)
        _ = try createRecipe()
    }

    func testSaveFailurePreservesDraftAndState() throws {
        let cookbook = player.podcastCookbook
        let id = try createRecipe()
        let before = cookbook.saved
        try FileManager.default.removeItem(at: store().fileURL)
        try FileManager.default.createDirectory(at: store().fileURL, withIntermediateDirectories: true)
        cookbook.beginEditing(id)
        cookbook.draft?.title = "Changed"
        XCTAssertFalse(cookbook.saveDraft())
        XCTAssertEqual(cookbook.saved, before)
        XCTAssertEqual(cookbook.draft?.title, "Changed")
        XCTAssertNotNil(cookbook.errorText)
    }
}
