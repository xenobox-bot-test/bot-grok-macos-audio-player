import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelPodcastFeedTests: XCTestCase {
    private var directory: URL!
    private var engine: StubAudioEngine!
    private var episodeThree: AudioTrack!
    private var episodeTwo: AudioTrack!
    private var store: InMemoryLibraryStore!
    private var model: PlayerViewModel!
    private var feedURL: URL!

    private let rss = """
    <?xml version="1.0" encoding="UTF-8"?>
    <rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd">
      <channel>
        <title>Daily Build</title>
        <itunes:author>Host A</itunes:author>
        <item>
          <title>Episode 3</title>
          <guid>daily-3</guid>
          <pubDate>Tue, 22 Dec 2026 06:00:00 +0000</pubDate>
          <itunes:duration>30:00</itunes:duration>
          <enclosure url="https://cdn.example.com/daily-3.mp3" type="audio/mpeg"/>
        </item>
        <item>
          <title>Episode 2</title>
          <guid>daily-2</guid>
          <pubDate>Mon, 21 Dec 2026 06:00:00 +0000</pubDate>
          <description>Second episode about queues</description>
        </item>
        <item>
          <title>Episode 1</title>
          <guid>daily-1</guid>
          <pubDate>Sun, 20 Dec 2026 06:00:00 +0000</pubDate>
        </item>
      </channel>
    </rss>
    """

    private let atom = """
    <?xml version="1.0" encoding="utf-8"?>
    <feed xmlns="http://www.w3.org/2005/Atom">
      <title>Atom Notes</title>
      <entry>
        <title>Note One</title>
        <id>note-1</id>
        <published>2026-12-23T10:00:00Z</published>
      </entry>
    </feed>
    """

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("podcast-feed-ui-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        feedURL = try write(rss, named: "daily.rss")
        engine = StubAudioEngine()
        episodeThree = AudioTrack(url: directory.appendingPathComponent("daily-3.mp3"), title: "Episode 3", album: "Daily Build", duration: 1800, kind: .podcast)
        episodeTwo = AudioTrack(url: directory.appendingPathComponent("ep2.m4a"), title: "Episode 2", album: "Daily Build", duration: 1500, kind: .podcast)
        store = InMemoryLibraryStore(tracks: [episodeThree, episodeTwo])
        model = makeModel()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func write(_ text: String, named name: String) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: engine)
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(library: [episodeThree, episodeTwo], controller: controller, libraryStore: store)
    }

    @discardableResult
    private func subscribeDaily() -> UUID {
        let id = model.subscribeToPodcastFeed(at: feedURL, now: Date(timeIntervalSince1970: 10))
        XCTAssertNotNil(id)
        return id ?? UUID()
    }

    private func state(_ subscriptionID: UUID, _ episodeID: String) -> PodcastEpisodeInboxState? {
        model.podcastSubscription(id: subscriptionID)?.episodes.first { $0.id == episodeID }?.inboxState
    }

    func testLibraryStartsWithoutPodcastSubscriptions() {
        XCTAssertTrue(model.podcastSubscriptions.isEmpty)
        XCTAssertNil(model.podcastFeedSelection)
        XCTAssertFalse(model.isPodcastFeedSelectionActive)
        XCTAssertFalse(model.selectPodcastSubscription(id: UUID()))
        XCTAssertTrue(model.visiblePodcastEpisodeRows.isEmpty)
        XCTAssertEqual(model.podcastInboxSidebarTitle, "Episode Inbox")
    }

    func testSubscribingFromAFeedFileSavesEpisodesAndSelectsTheShow() {
        let id = subscribeDaily()
        XCTAssertEqual(model.podcastSubscriptions.map(\.title), ["Daily Build"])
        XCTAssertEqual(store.loadPodcastSubscriptions().map(\.title), ["Daily Build"])
        XCTAssertEqual(store.loadPodcastSubscriptions().first?.sourcePath, feedURL.path)
        XCTAssertEqual(model.podcastFeedSelection, .subscription(id))
        XCTAssertTrue(model.isPodcastFeedSelectionActive)
        XCTAssertEqual(model.podcastFeedContentTitle, "Daily Build")
        XCTAssertEqual(model.podcastFeedStatusText, "Subscribed to Daily Build with 3 episodes")
        XCTAssertNil(model.podcastFeedErrorText)
        XCTAssertEqual(model.visiblePodcastEpisodeRows.map(\.episode.title), ["Episode 3", "Episode 2", "Episode 1"])
        XCTAssertEqual(model.visiblePodcastEpisodeRows.map(\.isInLibrary), [true, true, false])
        XCTAssertEqual(model.podcastInboxCount, 3)
        XCTAssertEqual(model.podcastInboxSidebarTitle, "Episode Inbox (3)")
        XCTAssertEqual(model.podcastSubscriptionSidebarTitle(model.podcastSubscriptions[0]), "Daily Build (3)")
    }

    func testSubscribingTwiceOrFromABrokenFileShowsAnError() throws {
        subscribeDaily()
        XCTAssertNil(model.subscribeToPodcastFeed(at: feedURL))
        XCTAssertEqual(model.podcastFeedErrorText, "You already subscribe to Daily Build")
        XCTAssertEqual(model.podcastSubscriptions.count, 1)
        let broken = try write("<rss><channel>", named: "broken.xml")
        XCTAssertNil(model.subscribeToPodcastFeed(at: broken))
        XCTAssertEqual(model.podcastFeedErrorText, "broken.xml is not valid XML")
        let missing = directory.appendingPathComponent("missing.xml")
        XCTAssertNil(model.subscribeToPodcastFeed(at: missing))
        XCTAssertEqual(model.podcastFeedErrorText, "Could not read the feed file missing.xml")
        model.clearPodcastFeedError()
        XCTAssertNil(model.podcastFeedErrorText)
    }

    func testSubscribingToSeveralFilesReportsTotalsAndFailures() throws {
        let atomURL = try write(atom, named: "notes.atom")
        let broken = try write("nope", named: "bad.xml")
        XCTAssertEqual(model.subscribeToPodcastFeeds(at: [feedURL, atomURL, broken]), 2)
        XCTAssertEqual(model.podcastSubscriptions.map(\.title), ["Daily Build", "Atom Notes"])
        XCTAssertEqual(model.podcastFeedStatusText, "Subscribed to 2 feeds")
        XCTAssertEqual(model.podcastFeedErrorText, "bad.xml is not valid XML")
    }

    func testInboxCombinesShowsAndSelectingOtherSectionsLeavesTheFeedView() throws {
        subscribeDaily()
        let atomURL = try write(atom, named: "notes.atom")
        XCTAssertNotNil(model.subscribeToPodcastFeed(at: atomURL))
        XCTAssertTrue(model.selectPodcastInbox())
        XCTAssertEqual(model.podcastFeedContentTitle, "Episode Inbox")
        XCTAssertEqual(model.visiblePodcastEpisodeRows.map(\.episode.title), ["Note One", "Episode 3", "Episode 2", "Episode 1"])
        XCTAssertEqual(model.visiblePodcastEpisodeRows.first?.showTitle, "Atom Notes")
        model.select(section: .podcasts)
        XCTAssertNil(model.podcastFeedSelection)
        XCTAssertTrue(model.selectPodcastInbox())
        model.selectSmartPlaylist(id: UUID())
        XCTAssertEqual(model.podcastFeedSelection, .inbox)
        let playlistID = model.createUserPlaylist(named: "Commute")
        if let playlistID {
            model.selectUserPlaylist(id: playlistID)
            XCTAssertNil(model.podcastFeedSelection)
        }
    }

    func testShowFiltersAndSearchNarrowEpisodes() {
        let id = subscribeDaily()
        XCTAssertTrue(model.setPodcastEpisodeState(subscriptionID: id, episodeID: "daily-1", .archived))
        XCTAssertTrue(model.setPodcastEpisodeState(subscriptionID: id, episodeID: "daily-2", .queued))
        model.podcastEpisodeFilter = .inbox
        XCTAssertEqual(model.visiblePodcastEpisodeRows.map(\.episode.title), ["Episode 3"])
        model.podcastEpisodeFilter = .queued
        XCTAssertEqual(model.visiblePodcastEpisodeRows.map(\.episode.title), ["Episode 2"])
        model.podcastEpisodeFilter = .archived
        XCTAssertEqual(model.visiblePodcastEpisodeRows.map(\.episode.title), ["Episode 1"])
        model.podcastEpisodeFilter = .all
        XCTAssertEqual(model.visiblePodcastEpisodeRows.count, 3)
        model.podcastEpisodeSearchText = "queues"
        XCTAssertEqual(model.visiblePodcastEpisodeRows.map(\.episode.title), ["Episode 2"])
        model.podcastEpisodeSearchText = "nothing here"
        XCTAssertTrue(model.visiblePodcastEpisodeRows.isEmpty)
        XCTAssertEqual(model.podcastFeedEmptyText, "No episodes match nothing here")
        model.podcastEpisodeSearchText = ""
        model.podcastEpisodeFilter = .inbox
        XCTAssertTrue(model.selectPodcastInbox())
        XCTAssertEqual(model.visiblePodcastEpisodeRows.map(\.episode.title), ["Episode 3"])
        XCTAssertEqual(model.podcastInboxCount, 1)
    }

    func testEpisodeStatesAreSavedAndCanMoveBackToInbox() {
        let id = subscribeDaily()
        XCTAssertTrue(model.setPodcastEpisodeState(subscriptionID: id, episodeID: "daily-1", .archived))
        XCTAssertFalse(model.setPodcastEpisodeState(subscriptionID: id, episodeID: "daily-1", .archived))
        XCTAssertEqual(store.loadPodcastSubscriptions().first?.episodes.first { $0.id == "daily-1" }?.inboxState, .archived)
        XCTAssertTrue(model.setPodcastEpisodeState(subscriptionID: id, episodeID: "daily-1", .inbox))
        XCTAssertFalse(model.setPodcastEpisodeState(subscriptionID: id, episodeID: "missing", .archived))
        XCTAssertEqual(model.podcastFeedErrorText, "That episode is no longer in the feed")
        XCTAssertFalse(model.setPodcastEpisodeState(subscriptionID: UUID(), episodeID: "daily-1", .archived))
        XCTAssertEqual(model.podcastFeedErrorText, "That podcast subscription no longer exists")
        XCTAssertEqual(model.archiveAllInboxEpisodes(subscriptionID: id), 3)
        XCTAssertEqual(model.podcastFeedStatusText, "Archived 3 episodes")
        XCTAssertEqual(model.podcastInboxCount, 0)
        XCTAssertFalse(model.canArchiveVisibleInboxEpisodes)
        XCTAssertEqual(model.archiveAllInboxEpisodes(), 0)
    }

    func testQueueAndPlayUseMatchingLibraryTracks() {
        let id = subscribeDaily()
        XCTAssertTrue(model.addPodcastEpisodeToQueue(subscriptionID: id, episodeID: "daily-3"))
        XCTAssertEqual(model.queue.map(\.title), ["Episode 3"])
        XCTAssertEqual(state(id, "daily-3"), .queued)
        XCTAssertEqual(model.podcastFeedStatusText, "Added Episode 3 to Up Next")
        XCTAssertTrue(model.addPodcastEpisodeToQueue(subscriptionID: id, episodeID: "daily-3"))
        XCTAssertEqual(model.queue.map(\.title), ["Episode 3"])
        XCTAssertFalse(model.addPodcastEpisodeToQueue(subscriptionID: id, episodeID: "daily-1"))
        XCTAssertEqual(model.podcastFeedErrorText, "Episode 1 is not in your library yet. Import its audio file first")
        XCTAssertEqual(state(id, "daily-1"), .inbox)
        XCTAssertFalse(model.playPodcastEpisode(subscriptionID: id, episodeID: "missing"))
        XCTAssertEqual(model.podcastFeedErrorText, "That episode is no longer in the feed")
        XCTAssertTrue(model.playPodcastEpisode(subscriptionID: id, episodeID: "daily-2"))
        XCTAssertEqual(model.currentTrack?.id, episodeTwo.id)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(state(id, "daily-2"), .queued)
    }

    func testAddingTheInboxToQueueSkipsEpisodesMissingFromTheLibrary() {
        let id = subscribeDaily()
        XCTAssertTrue(model.selectPodcastInbox())
        XCTAssertTrue(model.canAddPodcastInboxToQueue)
        XCTAssertEqual(model.addPodcastInboxToQueue(), 2)
        XCTAssertEqual(Set(model.queue.map(\.title)), ["Episode 3", "Episode 2"])
        XCTAssertEqual(state(id, "daily-1"), .inbox)
        XCTAssertEqual(model.podcastFeedStatusText, "Added 2 inbox episodes to Up Next")
        XCTAssertFalse(model.canAddPodcastInboxToQueue)
    }

    func testRefreshAddsNewEpisodesAndKeepsStates() throws {
        let id = subscribeDaily()
        XCTAssertTrue(model.setPodcastEpisodeState(subscriptionID: id, episodeID: "daily-3", .archived))
        XCTAssertTrue(model.renamePodcastSubscription(id: id, to: "Daily Build Renamed"))
        XCTAssertEqual(model.refreshPodcastSubscription(id: id), 0)
        XCTAssertEqual(model.podcastFeedStatusText, "Daily Build Renamed is up to date")
        let updated = rss.replacingOccurrences(of: "</channel>", with: "<item><title>Episode 4</title><guid>daily-4</guid><pubDate>Wed, 23 Dec 2026 06:00:00 +0000</pubDate></item></channel>")
        try Data(updated.utf8).write(to: feedURL)
        XCTAssertEqual(model.refreshPodcastSubscription(id: id, now: Date(timeIntervalSince1970: 20)), 1)
        XCTAssertEqual(model.podcastFeedStatusText, "Daily Build Renamed has 1 new episode")
        XCTAssertEqual(model.podcastSubscriptions[0].title, "Daily Build Renamed")
        XCTAssertEqual(state(id, "daily-3"), .archived)
        XCTAssertEqual(state(id, "daily-4"), .inbox)
        XCTAssertEqual(model.podcastSubscriptions[0].lastRefreshedAt, Date(timeIntervalSince1970: 20))
        XCTAssertEqual(store.loadPodcastSubscriptions().first?.episodes.count, 4)
        try FileManager.default.removeItem(at: feedURL)
        XCTAssertNil(model.refreshPodcastSubscription(id: id))
        XCTAssertEqual(model.podcastFeedErrorText, "Could not read the feed file daily.rss")
        XCTAssertEqual(model.podcastSubscriptions[0].episodes.count, 4)
        XCTAssertNil(model.refreshPodcastSubscription(id: UUID()))
        XCTAssertEqual(model.podcastFeedErrorText, "That podcast subscription no longer exists")
    }

    func testRefreshFromAnotherFileAndRefreshAll() throws {
        let id = subscribeDaily()
        let copy = try write(rss.replacingOccurrences(of: "</channel>", with: "<item><title>Episode 4</title><guid>daily-4</guid></item><item><title>Episode 5</title><guid>daily-5</guid></item></channel>"), named: "daily-new.rss")
        XCTAssertEqual(model.refreshPodcastSubscription(id: id, from: copy), 2)
        XCTAssertEqual(model.podcastFeedStatusText, "Daily Build has 2 new episodes")
        XCTAssertEqual(model.podcastSubscriptions[0].sourcePath, copy.path)
        try FileManager.default.removeItem(at: copy)
        XCTAssertEqual(model.refreshAllPodcastSubscriptions(), 0)
        XCTAssertEqual(model.podcastFeedStatusText, "Found 0 new episodes")
        XCTAssertEqual(model.podcastFeedErrorText, "Could not read the feed file daily-new.rss")
    }

    func testRenameMoveAndUnsubscribe() throws {
        let dailyID = subscribeDaily()
        let atomURL = try write(atom, named: "notes.atom")
        let atomID = try XCTUnwrap(model.subscribeToPodcastFeed(at: atomURL))
        XCTAssertFalse(model.renamePodcastSubscription(id: dailyID, to: "   "))
        XCTAssertEqual(model.podcastFeedErrorText, "Enter a show name")
        XCTAssertFalse(model.renamePodcastSubscription(id: dailyID, to: "atom notes"))
        XCTAssertEqual(model.podcastFeedErrorText, "You already subscribe to Atom Notes")
        XCTAssertTrue(model.renamePodcastSubscription(id: dailyID, to: "  Daily   Build  HD "))
        XCTAssertEqual(model.podcastSubscription(id: dailyID)?.title, "Daily Build HD")
        XCTAssertFalse(model.renamePodcastSubscription(id: UUID(), to: "Name"))
        XCTAssertFalse(model.canMovePodcastSubscription(id: dailyID, by: -1))
        XCTAssertTrue(model.canMovePodcastSubscription(id: dailyID, by: 1))
        XCTAssertTrue(model.movePodcastSubscription(id: dailyID, by: 1))
        XCTAssertEqual(model.podcastSubscriptions.map(\.id), [atomID, dailyID])
        XCTAssertFalse(model.movePodcastSubscription(id: dailyID, by: 1))
        XCTAssertEqual(store.loadPodcastSubscriptions().map(\.id), [atomID, dailyID])
        XCTAssertTrue(model.selectPodcastSubscription(id: dailyID))
        XCTAssertTrue(model.unsubscribeFromPodcast(id: dailyID))
        XCTAssertEqual(model.podcastFeedSelection, .inbox)
        XCTAssertTrue(model.unsubscribeFromPodcast(id: atomID))
        XCTAssertNil(model.podcastFeedSelection)
        XCTAssertTrue(store.loadPodcastSubscriptions().isEmpty)
        XCTAssertFalse(model.unsubscribeFromPodcast(id: atomID))
        XCTAssertEqual(model.podcastFeedErrorText, "That podcast subscription no longer exists")
    }

    func testSubscriptionsReloadFromTheStore() {
        let id = subscribeDaily()
        XCTAssertTrue(model.setPodcastEpisodeState(subscriptionID: id, episodeID: "daily-2", .queued))
        let reloaded = makeModel()
        XCTAssertEqual(reloaded.podcastSubscriptions.map(\.title), ["Daily Build"])
        XCTAssertEqual(reloaded.podcastSubscriptions[0].episodes.first { $0.id == "daily-2" }?.inboxState, .queued)
        XCTAssertNil(reloaded.podcastFeedSelection)
        XCTAssertTrue(model.selectPodcastSubscription(id: id))
        store.savePodcastSubscriptions([])
        XCTAssertTrue(model.reloadLibraryFromStore())
        XCTAssertTrue(model.podcastSubscriptions.isEmpty)
        XCTAssertNil(model.podcastFeedSelection)
    }

    func testDetailAndSummaryTextDescribeEpisodes() {
        let id = subscribeDaily()
        let rows = model.visiblePodcastEpisodeRows
        XCTAssertTrue(model.podcastEpisodeDetailText(rows[0]).hasSuffix("30:00 · In Library"))
        XCTAssertTrue(model.podcastEpisodeDetailText(rows[2]).hasSuffix("Not in Library"))
        XCTAssertTrue(model.podcastFeedSummaryText.contains("3 episodes · 2 in library"))
        XCTAssertTrue(model.podcastFeedSummaryText.hasPrefix("Host A"))
        XCTAssertTrue(model.selectPodcastInbox())
        XCTAssertTrue(model.podcastEpisodeDetailText(model.visiblePodcastEpisodeRows[0]).hasPrefix("Daily Build · "))
        model.podcastEpisodeFilter = .archived
        XCTAssertEqual(model.archiveAllInboxEpisodes(subscriptionID: id), 3)
        XCTAssertEqual(model.podcastFeedEmptyText, "Your episode inbox is empty")
        XCTAssertTrue(model.selectPodcastSubscription(id: id))
        XCTAssertEqual(model.podcastFeedEmptyText, "No archived episodes for this show")
    }
}
