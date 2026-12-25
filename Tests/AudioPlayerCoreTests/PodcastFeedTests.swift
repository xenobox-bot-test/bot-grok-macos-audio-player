import XCTest
@testable import AudioPlayerCore

@MainActor
final class PodcastFeedTests: XCTestCase {
    private let rss = """
    <?xml version="1.0" encoding="UTF-8"?>
    <rss version="2.0" xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd" xmlns:content="http://purl.org/rss/1.0/modules/content/">
      <channel>
        <title>Daily Build</title>
        <link>https://example.com/daily</link>
        <description>A show about &lt;building&gt; apps</description>
        <itunes:author>Host A</itunes:author>
        <image><title>Daily Build image</title></image>
        <item>
          <title><![CDATA[Episode 3: Queues & Stacks]]></title>
          <guid isPermaLink="false">daily-3</guid>
          <pubDate>Tue, 22 Dec 2026 06:00:00 +0000</pubDate>
          <itunes:duration>1:02:03</itunes:duration>
          <description><![CDATA[<p>Third <b>episode</b> notes</p>]]></description>
          <enclosure url="https://cdn.example.com/audio/daily-3.mp3" length="123" type="audio/mpeg"/>
          <link>https://example.com/daily/3</link>
        </item>
        <item>
          <title>Episode 2</title>
          <guid>daily-2</guid>
          <pubDate>Mon, 21 Dec 2026 06:00:00 GMT</pubDate>
          <itunes:duration>1830</itunes:duration>
          <enclosure url="https://cdn.example.com/audio/daily-2.m4a" type="audio/x-m4a"/>
        </item>
        <item>
          <title>Episode 2 duplicate</title>
          <guid>daily-2</guid>
        </item>
        <item>
          <description>No title and no audio</description>
        </item>
      </channel>
    </rss>
    """

    private let atom = """
    <?xml version="1.0" encoding="utf-8"?>
    <feed xmlns="http://www.w3.org/2005/Atom">
      <title>Atom Notes</title>
      <subtitle>Short notes</subtitle>
      <link rel="self" href="https://example.com/atom.xml"/>
      <link rel="alternate" href="https://example.com/atom"/>
      <author><name>Host B</name></author>
      <entry>
        <title>Note One</title>
        <id>tag:example.com,2026:1</id>
        <updated>2026-12-20T10:00:00Z</updated>
        <published>2026-12-19T10:00:00Z</published>
        <link rel="alternate" href="https://example.com/atom/1"/>
        <link rel="enclosure" type="audio/mpeg" href="https://cdn.example.com/atom-1.mp3"/>
        <summary>First note</summary>
      </entry>
      <entry>
        <title>Note Two</title>
        <id>tag:example.com,2026:2</id>
        <updated>2026-12-21T10:00:00.500Z</updated>
        <content type="html">&lt;p&gt;Second&lt;/p&gt;</content>
      </entry>
    </feed>
    """

    private func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("podcast-feed-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func write(_ text: String, named name: String, in directory: URL) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try Data(text.utf8).write(to: url)
        return url
    }

    func testParsesRSSChannelAndEpisodes() throws {
        let feed = try PodcastFeedParser.parse(Data(rss.utf8), sourceName: "daily.xml")
        XCTAssertEqual(feed.format, .rss)
        XCTAssertEqual(feed.title, "Daily Build")
        XCTAssertEqual(feed.author, "Host A")
        XCTAssertEqual(feed.summary, "A show about apps")
        XCTAssertEqual(feed.websiteURL?.absoluteString, "https://example.com/daily")
        XCTAssertEqual(feed.episodes.map(\.id), ["daily-3", "daily-2"])
        let first = feed.episodes[0]
        XCTAssertEqual(first.title, "Episode 3: Queues & Stacks")
        XCTAssertEqual(first.summary, "Third episode notes")
        XCTAssertEqual(first.duration, 3723)
        XCTAssertEqual(first.enclosureURL?.absoluteString, "https://cdn.example.com/audio/daily-3.mp3")
        XCTAssertEqual(first.enclosureFileName, "daily-3.mp3")
        XCTAssertEqual(first.link?.absoluteString, "https://example.com/daily/3")
        XCTAssertEqual(first.inboxState, .inbox)
        XCTAssertEqual(first.publishedAt, Date(timeIntervalSince1970: 1_797_919_200))
        XCTAssertEqual(feed.episodes[1].duration, 1830)
    }

    func testParsesAtomFeedWithEnclosureLinks() throws {
        let feed = try PodcastFeedParser.parse(Data(atom.utf8), sourceName: "atom.xml")
        XCTAssertEqual(feed.format, .atom)
        XCTAssertEqual(feed.title, "Atom Notes")
        XCTAssertEqual(feed.author, "Host B")
        XCTAssertEqual(feed.summary, "Short notes")
        XCTAssertEqual(feed.websiteURL?.absoluteString, "https://example.com/atom")
        XCTAssertEqual(feed.episodes.map(\.title), ["Note One", "Note Two"])
        XCTAssertEqual(feed.episodes[0].enclosureURL?.absoluteString, "https://cdn.example.com/atom-1.mp3")
        XCTAssertEqual(feed.episodes[0].link?.absoluteString, "https://example.com/atom/1")
        XCTAssertEqual(feed.episodes[0].publishedAt, PodcastFeedText.date(from: "2026-12-19T10:00:00Z"))
        XCTAssertEqual(feed.episodes[1].summary, "Second")
        XCTAssertNil(feed.episodes[1].enclosureURL)
        XCTAssertNotNil(feed.episodes[1].publishedAt)
    }

    func testUntitledEpisodeFallsBackToEnclosureFileName() throws {
        let xml = """
        <rss version="2.0"><channel><title>Files</title>
        <item><enclosure url="https://cdn.example.com/bonus-episode.mp3"/></item>
        </channel></rss>
        """
        let feed = try PodcastFeedParser.parse(Data(xml.utf8), sourceName: "files.xml")
        XCTAssertEqual(feed.episodes.map(\.title), ["bonus-episode"])
        XCTAssertEqual(feed.episodes[0].id, "https://cdn.example.com/bonus-episode.mp3")
    }

    func testUntitledFeedUsesFileName() throws {
        let xml = "<rss version=\"2.0\"><channel><item><title>Only Episode</title></item></channel></rss>"
        let feed = try PodcastFeedParser.parse(Data(xml.utf8), sourceName: "My Saved Feed.rss")
        XCTAssertEqual(feed.title, "My Saved Feed")
    }

    func testParseErrorsAreDescribed() throws {
        XCTAssertThrowsError(try PodcastFeedParser.parse(Data(), sourceName: "empty.xml")) { error in
            XCTAssertEqual(error as? PodcastFeedError, .emptyFile)
        }
        XCTAssertThrowsError(try PodcastFeedParser.parse(Data("<rss><channel><title>Broken".utf8), sourceName: "broken.xml")) { error in
            XCTAssertEqual(error as? PodcastFeedError, .invalidXML("broken.xml"))
        }
        XCTAssertThrowsError(try PodcastFeedParser.parse(Data("this is not xml".utf8), sourceName: "notes.txt")) { error in
            XCTAssertEqual(error as? PodcastFeedError, .invalidXML("notes.txt"))
        }
        XCTAssertThrowsError(try PodcastFeedParser.parse(Data("<html><body>Hi</body></html>".utf8), sourceName: "page.html")) { error in
            XCTAssertEqual(error as? PodcastFeedError, .unsupportedFormat("page.html"))
        }
        XCTAssertThrowsError(try PodcastFeedParser.parse(Data("<rss version=\"2.0\"><channel><title>Empty Show</title></channel></rss>".utf8), sourceName: "none.xml")) { error in
            XCTAssertEqual(error as? PodcastFeedError, .noEpisodes("none.xml"))
        }
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("missing-\(UUID().uuidString).xml")
        XCTAssertThrowsError(try PodcastFeedParser.parseFile(at: missing)) { error in
            XCTAssertEqual(error as? PodcastFeedError, .unreadableFile(missing.lastPathComponent))
        }
        XCTAssertEqual(PodcastFeedError.duplicateSubscription("Daily Build").errorDescription, "You already subscribe to Daily Build")
        XCTAssertEqual(PodcastFeedError.episodeNotInLibrary("Episode 2").errorDescription, "Episode 2 is not in your library yet. Import its audio file first")
        XCTAssertEqual(PodcastFeedError.emptyTitle.errorDescription, "Enter a show name")
    }

    func testParseFileReadsSavedFeed() throws {
        let directory = try makeDirectory()
        let url = try write(rss, named: "daily.rss", in: directory)
        let feed = try PodcastFeedParser.parseFile(at: url)
        XCTAssertEqual(feed.episodes.count, 2)
    }

    func testDurationAndDateTextParsing() {
        XCTAssertEqual(PodcastFeedText.duration(from: "45"), 45)
        XCTAssertEqual(PodcastFeedText.duration(from: "30:15"), 1815)
        XCTAssertEqual(PodcastFeedText.duration(from: "02:00:00"), 7200)
        XCTAssertNil(PodcastFeedText.duration(from: ""))
        XCTAssertNil(PodcastFeedText.duration(from: "abc"))
        XCTAssertNil(PodcastFeedText.duration(from: "1:75"))
        XCTAssertNil(PodcastFeedText.duration(from: "1:2:3:4"))
        XCTAssertNil(PodcastFeedText.duration(from: "0"))
        XCTAssertEqual(PodcastFeedText.durationText(3723), "1:02:03")
        XCTAssertEqual(PodcastFeedText.durationText(65), "1:05")
        XCTAssertNil(PodcastFeedText.durationText(nil))
        XCTAssertNotNil(PodcastFeedText.date(from: "2026-12-19T10:00:00Z"))
        XCTAssertNotNil(PodcastFeedText.date(from: "Tue, 22 Dec 2026 06:00:00 +0000"))
        XCTAssertNotNil(PodcastFeedText.date(from: "2026-12-19"))
        XCTAssertNil(PodcastFeedText.date(from: "yesterday"))
        XCTAssertEqual(PodcastFeedText.plainText(fromHTML: "<p>Hello&nbsp;&amp; bye</p>"), "Hello & bye")
    }

    func testRefreshKeepsInboxStatesAndCountsNewEpisodes() throws {
        let feed = try PodcastFeedParser.parse(Data(rss.utf8), sourceName: "daily.xml")
        var subscription = PodcastSubscriptionCollection.subscription(from: feed, sourcePath: "/feeds/daily.xml", now: Date(timeIntervalSince1970: 100))
        subscription.episodes[0].inboxState = .archived
        subscription.episodes[1].inboxState = .queued
        let updatedXML = rss.replacingOccurrences(of: "</channel>", with: "<item><title>Episode 4</title><guid>daily-4</guid></item></channel>")
        let updatedFeed = try PodcastFeedParser.parse(Data(updatedXML.utf8), sourceName: "daily.xml")
        let result = PodcastSubscriptionCollection.refreshed(subscription, with: updatedFeed, sourcePath: "/feeds/daily-copy.xml", now: Date(timeIntervalSince1970: 200))
        XCTAssertEqual(result.newEpisodeCount, 1)
        XCTAssertEqual(result.subscription.id, subscription.id)
        XCTAssertEqual(result.subscription.sourcePath, "/feeds/daily-copy.xml")
        XCTAssertEqual(result.subscription.lastRefreshedAt, Date(timeIntervalSince1970: 200))
        let states = Dictionary(uniqueKeysWithValues: result.subscription.episodes.map { ($0.id, $0.inboxState) })
        XCTAssertEqual(states["daily-3"], .archived)
        XCTAssertEqual(states["daily-2"], .queued)
        XCTAssertEqual(states["daily-4"], .inbox)
        XCTAssertEqual(result.subscription.inboxCount, 1)
    }

    func testRefreshKeepsEpisodesMissingFromTheFeed() throws {
        let feed = try PodcastFeedParser.parse(Data(rss.utf8), sourceName: "daily.xml")
        var subscription = PodcastSubscriptionCollection.subscription(from: feed, sourcePath: nil, now: Date())
        subscription.episodes.append(PodcastFeedEpisode(id: "daily-1", title: "Episode 1", inboxState: .archived))
        let result = PodcastSubscriptionCollection.refreshed(subscription, with: feed, sourcePath: nil, now: Date())
        XCTAssertEqual(result.newEpisodeCount, 0)
        XCTAssertEqual(result.subscription.episodes.map(\.id), ["daily-3", "daily-2", "daily-1"])
    }

    func testRefreshMatchesRenamedIdentifiersByTitle() throws {
        let feed = try PodcastFeedParser.parse(Data(rss.utf8), sourceName: "daily.xml")
        var subscription = PodcastSubscriptionCollection.subscription(from: feed, sourcePath: nil, now: Date())
        subscription.episodes[1].inboxState = .archived
        let renamedXML = rss.replacingOccurrences(of: "<guid>daily-2</guid>", with: "<guid>new-daily-2</guid>")
        let renamedFeed = try PodcastFeedParser.parse(Data(renamedXML.utf8), sourceName: "daily.xml")
        let result = PodcastSubscriptionCollection.refreshed(subscription, with: renamedFeed, sourcePath: nil, now: Date())
        XCTAssertEqual(result.subscription.episodes.first { $0.id == "new-daily-2" }?.inboxState, .archived)
    }

    func testLocalTrackMatchingPrefersEnclosureFileNameThenShowTitle() {
        let byFile = AudioTrack(url: URL(fileURLWithPath: "/lib/daily-3.mp3"), title: "Different Name", duration: 10, kind: .podcast)
        let byShow = AudioTrack(url: URL(fileURLWithPath: "/lib/ep2.m4a"), title: "Episode 2", album: "Daily Build", duration: 10, kind: .podcast)
        let otherShow = AudioTrack(url: URL(fileURLWithPath: "/lib/other.m4a"), title: "Episode 2", album: "Other Show", duration: 10, kind: .podcast)
        let lone = AudioTrack(url: URL(fileURLWithPath: "/lib/lone.m4a"), title: "Lone Episode", duration: 10, kind: .podcast)
        let library = [byFile, otherShow, byShow, lone]
        let enclosureEpisode = PodcastFeedEpisode(id: "a", title: "Episode 3", enclosureURL: URL(string: "https://cdn.example.com/DAILY-3.mp3"))
        XCTAssertEqual(PodcastSubscriptionCollection.localTrack(for: enclosureEpisode, showTitle: "Daily Build", in: library)?.id, byFile.id)
        XCTAssertEqual(PodcastSubscriptionCollection.localTrack(for: PodcastFeedEpisode(id: "b", title: "episode 2"), showTitle: "Daily Build", in: library)?.id, byShow.id)
        XCTAssertEqual(PodcastSubscriptionCollection.localTrack(for: PodcastFeedEpisode(id: "c", title: "Lone Episode"), showTitle: "Daily Build", in: library)?.id, lone.id)
        XCTAssertNil(PodcastSubscriptionCollection.localTrack(for: PodcastFeedEpisode(id: "d", title: "Episode 2"), showTitle: "Unknown", in: [otherShow, byShow]))
        XCTAssertNil(PodcastSubscriptionCollection.localTrack(for: PodcastFeedEpisode(id: "e", title: "Missing"), showTitle: "Daily Build", in: library))
    }

    func testNormalizationDropsDuplicateAndUntitledSubscriptions() {
        let first = PodcastSubscription(title: "Daily Build")
        let duplicateTitle = PodcastSubscription(title: "daily  build".replacingOccurrences(of: "  ", with: " "))
        let duplicateID = PodcastSubscription(id: first.id, title: "Another")
        let untitled = PodcastSubscription(title: "   ")
        let other = PodcastSubscription(title: "Atom Notes")
        let normalized = PodcastSubscriptionCollection.normalized([first, duplicateTitle, duplicateID, untitled, other])
        XCTAssertEqual(normalized.map(\.title), ["Daily Build", "Atom Notes"])
        let episodes = PodcastSubscriptionCollection.deduplicatedEpisodes([
            PodcastFeedEpisode(id: "x", title: "X"),
            PodcastFeedEpisode(id: "x", title: "X again"),
            PodcastFeedEpisode(id: "y", title: "Y")
        ])
        XCTAssertEqual(episodes.map(\.id), ["x", "y"])
    }

    func testEpisodeFilterIncludesStates() {
        XCTAssertTrue(PodcastEpisodeFilter.inbox.includes(.inbox))
        XCTAssertFalse(PodcastEpisodeFilter.inbox.includes(.queued))
        XCTAssertTrue(PodcastEpisodeFilter.queued.includes(.queued))
        XCTAssertTrue(PodcastEpisodeFilter.archived.includes(.archived))
        XCTAssertTrue(PodcastEpisodeFilter.all.includes(.archived))
        XCTAssertEqual(PodcastEpisodeFilter.allCases.map(\.title), ["Inbox", "Queued", "Archived", "All Episodes"])
        XCTAssertEqual(PodcastEpisodeInboxState.allCases.map(\.title), ["Inbox", "Queued", "Archived"])
        XCTAssertEqual(PodcastFeedFormat.atom.title, "Atom")
    }

    func testSubscriptionsRoundTripThroughFileStore() throws {
        let directory = try makeDirectory()
        let store = FileLibraryStore(fileURL: directory.appendingPathComponent("library.json"))
        let feed = try PodcastFeedParser.parse(Data(rss.utf8), sourceName: "daily.xml")
        var subscription = PodcastSubscriptionCollection.subscription(from: feed, sourcePath: "/feeds/daily.xml", now: Date(timeIntervalSince1970: 50))
        subscription.episodes[1].inboxState = .queued
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/daily-3.mp3"), title: "Episode 3", duration: 10, kind: .podcast)
        store.saveLibrary([track])
        store.savePodcastSubscriptions([subscription])
        let reloaded = FileLibraryStore(fileURL: directory.appendingPathComponent("library.json"))
        XCTAssertEqual(reloaded.loadPodcastSubscriptions(), [subscription])
        XCTAssertEqual(reloaded.loadLibrary().map(\.title), ["Episode 3"])
        reloaded.saveLibrary([track])
        XCTAssertEqual(reloaded.loadPodcastSubscriptions(), [subscription])
        let memory = InMemoryLibraryStore(podcastSubscriptions: [subscription])
        XCTAssertEqual(memory.loadPodcastSubscriptions(), [subscription])
    }

    func testOlderLibraryFilesLoadWithoutSubscriptions() throws {
        let directory = try makeDirectory()
        let url = directory.appendingPathComponent("library.json")
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/a.mp3"), title: "A", duration: 10)
        let legacy = try JSONEncoder().encode([StoredTrack(track)])
        try legacy.write(to: url)
        XCTAssertTrue(FileLibraryStore(fileURL: url).loadPodcastSubscriptions().isEmpty)

        var snapshot = LibrarySnapshot(tracks: [track], smartPlaylists: [SmartPlaylist(name: "Mix", rules: [.kind(.podcast)])])
        snapshot.podcastSubscriptions = []
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot)) as? [String: Any])
        object.removeValue(forKey: "podcastSubscriptions")
        try JSONSerialization.data(withJSONObject: object).write(to: url)
        let store = FileLibraryStore(fileURL: url)
        XCTAssertTrue(store.loadPodcastSubscriptions().isEmpty)
        XCTAssertEqual(store.loadSmartPlaylists().map(\.name), ["Mix"])
    }

    func testCorruptSubscriptionsAndEpisodesAreSkipped() throws {
        let directory = try makeDirectory()
        let url = directory.appendingPathComponent("library.json")
        let good = PodcastSubscription(
            title: "Good Show",
            episodes: [PodcastFeedEpisode(id: "g1", title: "Good Episode", inboxState: .archived)]
        )
        let encoded = try JSONSerialization.jsonObject(with: JSONEncoder().encode(good))
        let object: [String: Any] = [
            "version": 1,
            "tracks": [],
            "podcastSubscriptions": [
                encoded,
                ["title": "   "],
                42,
                "text",
                [
                    "title": "Partial Show",
                    "format": "future-format",
                    "episodes": [
                        ["id": "p1", "title": "Kept", "inboxState": "unknown-state"],
                        ["id": "p2"],
                        7,
                        ["title": "From Title Only"]
                    ]
                ]
            ]
        ]
        try JSONSerialization.data(withJSONObject: object).write(to: url)
        let subscriptions = FileLibraryStore(fileURL: url).loadPodcastSubscriptions()
        XCTAssertEqual(subscriptions.map(\.title), ["Good Show", "Partial Show"])
        XCTAssertEqual(subscriptions[0].episodes[0].inboxState, .archived)
        XCTAssertEqual(subscriptions[1].format, .rss)
        XCTAssertEqual(subscriptions[1].episodes.map(\.title), ["Kept", "From Title Only"])
        XCTAssertEqual(subscriptions[1].episodes.map(\.id), ["p1", "from title only"])
        XCTAssertEqual(subscriptions[1].episodes[0].inboxState, .inbox)
    }
}
