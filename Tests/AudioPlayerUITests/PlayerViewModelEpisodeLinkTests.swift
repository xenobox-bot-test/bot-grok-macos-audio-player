import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelEpisodeLinkTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var store: InMemoryLibraryStore!
    private var model: PlayerViewModel!
    private var episodeOne: AudioTrack!
    private var episodeTwo: AudioTrack!
    private var clock = Date(timeIntervalSince1970: 1_700_000_000)

    override func setUp() async throws {
        engine = StubAudioEngine()
        episodeOne = AudioTrack(url: URL(fileURLWithPath: "/lib/ep1.mp3"), title: "Swift Show Ep 1", album: "Swift Show", duration: 600, kind: .podcast)
        episodeTwo = AudioTrack(url: URL(fileURLWithPath: "/lib/ep2.mp3"), title: "Design Chat Ep 2", album: "Design Chat", duration: 480, kind: .podcast)
        store = InMemoryLibraryStore(tracks: [episodeOne!, episodeTwo!])
        model = makeModel()
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: engine)
        controller.analyzesSilenceOnLoad = false
        let vm = PlayerViewModel(library: [episodeOne, episodeTwo], controller: controller, libraryStore: store)
        vm.currentDate = { [unowned self] in self.clock }
        return vm
    }

    func testAddUpdateDeleteAndValidation() {
        XCTAssertNil(model.addEpisodeLink(for: UUID(), title: "Missing", urlString: "https://example.com"))
        XCTAssertEqual(model.episodeLinkErrorText, EpisodeLinkError.trackMissing.message)

        XCTAssertNil(model.addEpisodeLink(for: episodeOne.id, title: "Bad", urlString: "not-a-url"))
        XCTAssertEqual(model.episodeLinkErrorText, EpisodeLinkError.invalidURL.message)

        let id = model.addEpisodeLink(
            for: episodeOne.id,
            title: "Swift Evolution",
            urlString: "https://swift.org/swift-evolution",
            timestamp: 125,
            category: .article,
            note: "Proposal review"
        )
        XCTAssertNotNil(id)
        XCTAssertNil(model.episodeLinkErrorText)
        XCTAssertEqual(model.totalEpisodeLinkCount, 1)
        XCTAssertEqual(model.episodeLinksSidebarTitle, "Saved Links (1)")
        XCTAssertEqual(store.loadEpisodeLinks().count, 1)

        XCTAssertTrue(model.updateEpisodeLink(
            id: id!,
            title: "Swift Evolution Dashboard",
            urlString: "https://swift.org/swift-evolution",
            timestamp: 180,
            category: .tool,
            note: "Updated note"
        ))
        XCTAssertEqual(model.episodeLink(id: id!)?.title, "Swift Evolution Dashboard")
        XCTAssertEqual(model.episodeLink(id: id!)?.timestamp, 180)
        XCTAssertEqual(model.episodeLink(id: id!)?.category, .tool)

        XCTAssertTrue(model.deleteEpisodeLink(id: id!))
        XCTAssertEqual(model.totalEpisodeLinkCount, 0)
        XCTAssertEqual(model.episodeLinksSidebarTitle, "Saved Links")
        XCTAssertTrue(store.loadEpisodeLinks().isEmpty)
    }

    func testImportFromShowNotesAndDuplicateSkipping() {
        let notes = """
        02:10 [Concurrency Talk](https://developer.apple.com/wwdc)
        14:30 Package Index - https://swiftpackageindex.com
        """
        let imported = model.importEpisodeLinksFromShowNotes(for: episodeOne.id, text: notes, defaultCategory: .resource)
        XCTAssertEqual(imported, 2)
        XCTAssertEqual(model.episodeLinkCount(for: episodeOne.id), 2)
        XCTAssertEqual(model.episodeLinkStatusText, "Imported 2 links")

        let reimported = model.importEpisodeLinksFromShowNotes(for: episodeOne.id, text: notes, defaultCategory: .resource)
        XCTAssertEqual(reimported, 0)
        XCTAssertEqual(model.episodeLinkStatusText, "All 2 links were already saved")
    }

    func testPlayEpisodeLinkTimestampLoadsTrackAndSeeks() {
        let id = model.addEpisodeLink(
            for: episodeOne.id,
            title: "Benchmark Link",
            urlString: "https://example.com/bench",
            timestamp: 150,
            category: .resource
        )!
        XCTAssertTrue(model.playEpisodeLinkTimestamp(id: id))
        XCTAssertEqual(model.currentTrack?.id, episodeOne.id)
        XCTAssertEqual(model.currentTime, 150, accuracy: 0.5)
    }

    func testFilteringSearchingSortingAndSummary() {
        _ = model.addEpisodeLink(for: episodeOne.id, title: "Zeta Book", urlString: "https://example.com/z", timestamp: 200, category: .book)
        clock = clock.addingTimeInterval(30)
        _ = model.addEpisodeLink(for: episodeTwo.id, title: "Alpha Tool", urlString: "https://example.com/a", timestamp: 30, category: .tool)

        model.episodeLinkFilter = .book
        XCTAssertEqual(model.visibleEpisodeLinks.map(\.title), ["Zeta Book"])
        XCTAssertEqual(model.episodeLinksSummaryText, "1 of 2 links")

        model.episodeLinkFilter = .all
        model.episodeLinkSortOrder = .titleAscending
        XCTAssertEqual(model.visibleEpisodeLinks.map(\.title), ["Alpha Tool", "Zeta Book"])

        model.episodeLinkSearchText = "Design Chat"
        XCTAssertEqual(model.visibleEpisodeLinks.map(\.title), ["Alpha Tool"])
    }

    func testSidebarSelectionExclusivityAndReloadPersistence() {
        XCTAssertTrue(model.selectEpisodeLinks())
        XCTAssertTrue(model.isEpisodeLinksSelected)
        XCTAssertFalse(model.isListeningRemindersSelected)

        model.select(section: .allTracks)
        XCTAssertFalse(model.isEpisodeLinksSelected)

        _ = model.addEpisodeLink(for: episodeOne.id, title: "Persisted", urlString: "https://example.com/p")
        let reloaded = makeModel()
        XCTAssertEqual(reloaded.totalEpisodeLinkCount, 1)
        XCTAssertEqual(reloaded.episodeLinks.first?.title, "Persisted")
    }

    func testRemovingTrackPrunesItsEpisodeLinks() {
        _ = model.addEpisodeLink(for: episodeOne.id, title: "Ep1 Link", urlString: "https://example.com/1")
        _ = model.addEpisodeLink(for: episodeTwo.id, title: "Ep2 Link", urlString: "https://example.com/2")
        model.removeFromLibrary(trackID: episodeOne.id)
        XCTAssertEqual(model.episodeLinks.count, 1)
        XCTAssertEqual(model.episodeLinks.first?.trackID, episodeTwo.id)
    }

    func testReloadingTheLibraryFromTheStoreLoadsLinksProfilesAndPresetsSavedElsewhere() {
        _ = model.addEpisodeLink(for: episodeOne.id, title: "Old Link", urlString: "https://example.com/old")
        store.saveEpisodeLinks([
            EpisodeLink(trackID: episodeTwo.id, title: "Saved Elsewhere", urlString: "https://example.com/new")
        ])
        store.saveListeningProfiles([ListeningProfile(name: "Night", settings: ListeningProfileSettings())])
        store.saveTimeBudgetPresets([TimeBudgetPreset(name: "Train", budgetMinutes: 25)])
        XCTAssertTrue(model.reloadLibraryFromStore())
        XCTAssertEqual(model.episodeLinks.map(\.title), ["Saved Elsewhere"])
        XCTAssertEqual(model.listeningProfiles.map(\.name), ["Night"])
        XCTAssertEqual(model.timeBudgetPresets.map(\.name), ["Train"])

        store.saveEpisodeLinks([])
        store.saveListeningProfiles([])
        store.saveTimeBudgetPresets([])
        XCTAssertTrue(model.reloadLibraryFromStore())
        XCTAssertTrue(model.episodeLinks.isEmpty)
        XCTAssertTrue(model.listeningProfiles.isEmpty)
        XCTAssertTrue(model.timeBudgetPresets.isEmpty)
    }
}
