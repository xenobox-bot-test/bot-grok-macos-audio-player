import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelShowPriorityTests: XCTestCase {
    private var store: InMemoryLibraryStore!
    private var dailyOne: AudioTrack!
    private var dailyTwo: AudioTrack!
    private var techOne: AudioTrack!
    private var chatOne: AudioTrack!

    override func setUp() async throws {
        dailyOne = AudioTrack(url: URL(fileURLWithPath: "/lib/daily1.mp3"), title: "Daily 1", album: "Daily News", duration: 600, kind: .podcast)
        dailyTwo = AudioTrack(url: URL(fileURLWithPath: "/lib/daily2.mp3"), title: "Daily 2", album: "Daily News", duration: 600, kind: .podcast)
        techOne = AudioTrack(url: URL(fileURLWithPath: "/lib/tech1.mp3"), title: "Tech 1", album: "Tech Talk", duration: 900, kind: .podcast)
        chatOne = AudioTrack(url: URL(fileURLWithPath: "/lib/chat1.mp3"), title: "Chat 1", album: "Casual Chat", duration: 1200, kind: .podcast)
        store = InMemoryLibraryStore(tracks: [dailyOne, dailyTwo, techOne, chatOne])
    }

    private func makeModel(libraryStore: (any LibraryStore)? = nil) -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(
            library: [dailyOne, dailyTwo, techOne, chatOne],
            controller: controller,
            libraryStore: libraryStore ?? store
        )
    }

    private var dailyKey: String { ShowIdentity.key(for: dailyOne)! }
    private var techKey: String { ShowIdentity.key(for: techOne)! }
    private var chatKey: String { ShowIdentity.key(for: chatOne)! }

    func testSettingTierCapOrderAndBudgetPersistsAndUpdatesQueuePlan() {
        let model = makeModel()
        XCTAssertEqual(model.showPriorityButtonTitle, "Priorities")
        XCTAssertFalse(model.setShowPriorityTier(.high, forShow: "album:missing"))
        XCTAssertEqual(model.showPriorityErrorText, "That show is not in the library")

        XCTAssertTrue(model.setShowPriorityTier(.high, forShow: techKey))
        XCTAssertTrue(model.setShowPriorityTier(.low, forShow: chatKey))
        XCTAssertTrue(model.setShowPriorityMaxEpisodes(1, forShow: dailyKey))
        XCTAssertTrue(model.setShowPriorityOrder(.newestFirst, forShow: dailyKey))
        XCTAssertFalse(model.setShowPriorityMaxEpisodes(99, forShow: dailyKey))
        XCTAssertEqual(model.showPriorityErrorText, "Episode cap must be between 0 and 20")

        XCTAssertEqual(model.showPriorityButtonTitle, "Priorities (3)")
        XCTAssertEqual(model.showPriorityQueuePlan.episodes.map(\.trackID), [techOne.id, dailyTwo.id, chatOne.id])

        model.setShowPriorityDurationBudget(.thirtyMinutes)
        XCTAssertEqual(model.showPriorityQueuePlan.episodes.map(\.trackID), [techOne.id, dailyTwo.id])
        XCTAssertEqual(model.showPriorityQueuePlan.skippedByBudgetCount, 1)

        let reloaded = makeModel()
        XCTAssertEqual(reloaded.priorityTier(forShow: techKey), .high)
        XCTAssertEqual(reloaded.priorityTier(forShow: chatKey), .low)
        XCTAssertEqual(reloaded.showPriorities.durationBudget, .thirtyMinutes)
    }

    func testPlayReplaceAndAddPriorityQueueActionsWorkAndReportStatus() {
        let model = makeModel()
        XCTAssertTrue(model.setShowPriorityTier(.high, forShow: techKey))
        XCTAssertTrue(model.setShowPriorityTier(.low, forShow: chatKey))

        let added = model.addShowPriorityQueueToUpNext()
        XCTAssertEqual(added, 4)
        XCTAssertEqual(model.queue.map(\.id), [techOne.id, dailyOne.id, dailyTwo.id, chatOne.id])

        let duplicateAdd = model.addShowPriorityQueueToUpNext()
        XCTAssertEqual(duplicateAdd, 0)

        XCTAssertTrue(model.playShowPriorityQueue())
        XCTAssertEqual(model.currentTrack?.id, techOne.id)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.queue.map(\.id), [techOne.id, dailyOne.id, dailyTwo.id, chatOne.id])

        XCTAssertTrue(model.setShowPriorityMaxEpisodes(1, forShow: dailyKey))
        let replaced = model.replaceUpNextWithShowPriorityQueue()
        XCTAssertEqual(replaced, 2)
        XCTAssertEqual(model.queue.map(\.id), [techOne.id, dailyOne.id, chatOne.id])
    }

    func testResetAllShowPrioritiesClearsRulesAndBudget() {
        let model = makeModel()
        XCTAssertFalse(model.canResetShowPriorities)
        model.setShowPriorityTier(.high, forShow: techKey)
        model.setShowPriorityDurationBudget(.oneHour)
        XCTAssertTrue(model.canResetShowPriorities)

        let cleared = model.resetAllShowPriorities()
        XCTAssertEqual(cleared, 1)
        XCTAssertEqual(model.showPriorities, .empty)
        XCTAssertFalse(model.canResetShowPriorities)
        XCTAssertEqual(store.loadShowPriorities(), .empty)
    }

    func testCorruptedFileStoreIsNotOverwrittenWhenSavingShowPriorities() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("library.json")
        let corrupted = Data("{bad json".utf8)
        try corrupted.write(to: fileURL)

        let fileStore = FileLibraryStore(fileURL: fileURL)
        _ = fileStore.loadLibrary()
        XCTAssertNotNil(fileStore.corruptionBackupURL)

        let model = makeModel(libraryStore: fileStore)
        XCTAssertTrue(model.setShowPriorityTier(.high, forShow: techKey))
        XCTAssertEqual(try Data(contentsOf: fileURL), corrupted)
    }
}
