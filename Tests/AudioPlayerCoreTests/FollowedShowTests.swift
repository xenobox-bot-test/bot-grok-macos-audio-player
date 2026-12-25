import XCTest
@testable import AudioPlayerCore

@MainActor
final class FollowedShowTests: XCTestCase {
    private func episode(
        _ title: String,
        show: String?,
        status: ListeningStatus = .unplayed,
        duration: TimeInterval = 600,
        resume: TimeInterval = 0,
        index: Int,
        playedAt: Date? = nil,
        id: UUID = UUID()
    ) -> FollowedShowEpisodeInput {
        FollowedShowEpisodeInput(
            trackID: id,
            title: title,
            showKey: show.map { "album:" + ShowIdentity.normalized($0) },
            showName: show,
            duration: duration,
            status: status,
            resumePosition: resume,
            libraryIndex: index,
            lastPlayedAt: playedAt
        )
    }

    private func key(_ show: String) -> String { "album:" + ShowIdentity.normalized(show) }

    func testFollowingKeepsFirstFollowAndUnfollowRemovesOnlyThatShow() {
        let daily = FollowedShow(showKey: key("Daily News"), showName: "Daily News", followedAt: Date(timeIntervalSinceReferenceDate: 10))
        let tech = FollowedShow(showKey: key("Tech Talk"), showName: "Tech Talk", followedAt: Date(timeIntervalSinceReferenceDate: 20))
        var shows = FollowedShowLog.following(daily, in: [])
        shows = FollowedShowLog.following(tech, in: shows)
        shows = FollowedShowLog.following(FollowedShow(showKey: key("daily news"), showName: "Daily News"), in: shows)
        XCTAssertEqual(shows.map(\.showKey), [daily.showKey, tech.showKey])
        XCTAssertTrue(FollowedShowLog.isFollowed(daily.showKey, in: shows))
        XCTAssertEqual(FollowedShowLog.unfollowing(daily.showKey, in: shows).map(\.showKey), [tech.showKey])
        XCTAssertEqual(FollowedShowLog.normalized([daily, daily, FollowedShow(showKey: " ", showName: "x")]), [daily])
    }

    func testNextEpisodeContinuesAnInProgressEpisodeBeforeTheEarliestUnplayed() {
        let episodes = [
            episode("Episode 3", show: "Daily News", index: 0),
            episode("Episode 1", show: "Daily News", status: .played, index: 1),
            episode("Episode 2", show: "Daily News", index: 2),
            episode("Episode 4", show: "Daily News", status: .inProgress, resume: 100, index: 3)
        ]
        XCTAssertEqual(FollowedShowLog.nextEpisode(in: episodes)?.title, "Episode 4")
        let withoutStarted = episodes.filter { $0.status != .inProgress }
        XCTAssertEqual(FollowedShowLog.nextEpisode(in: withoutStarted)?.title, "Episode 2")
        XCTAssertNil(FollowedShowLog.nextEpisode(in: [episode("Episode 1", show: "Daily News", status: .played, index: 0)]))
        XCTAssertEqual(FollowedShowLog.unfinishedEpisodes(in: episodes).map(\.title), ["Episode 2", "Episode 3", "Episode 4"])
    }

    func testRowsCountStatusesRemainingTimeAndKeepMissingShows() {
        let playedAt = Date(timeIntervalSinceReferenceDate: 500)
        let inputs = [
            episode("Episode 1", show: "Daily News", status: .played, index: 0, playedAt: playedAt),
            episode("Episode 2", show: "Daily News", status: .inProgress, duration: 600, resume: 150, index: 1),
            episode("Episode 3", show: "Daily News", duration: 300, index: 2),
            episode("Tech 1", show: "Tech Talk", status: .played, index: 3)
        ]
        let followed = [
            FollowedShow(showKey: key("Daily News"), showName: "Daily News"),
            FollowedShow(showKey: key("Tech Talk"), showName: "Tech Talk"),
            FollowedShow(showKey: key("Gone Show"), showName: "Gone Show")
        ]
        let rows = FollowedShowLog.rows(followed: followed, episodes: inputs)
        XCTAssertEqual(rows.map(\.showName), ["Daily News", "Tech Talk", "Gone Show"])
        XCTAssertEqual(rows[0].episodeCount, 3)
        XCTAssertEqual(rows[0].unplayedCount, 1)
        XCTAssertEqual(rows[0].inProgressCount, 1)
        XCTAssertEqual(rows[0].playedCount, 1)
        XCTAssertEqual(rows[0].remainingSeconds, 750)
        XCTAssertEqual(rows[0].lastPlayedAt, playedAt)
        XCTAssertEqual(rows[0].nextEpisodeTitle, "Episode 2")
        XCTAssertEqual(FollowedShowLog.detailText(for: rows[0]), "3 episodes, 1 unplayed, 1 in progress, 12 min left")
        XCTAssertEqual(FollowedShowLog.nextEpisodeText(for: rows[0]), "Continue Episode 2")
        XCTAssertTrue(rows[1].isCaughtUp)
        XCTAssertEqual(FollowedShowLog.detailText(for: rows[1]), "1 episode, Caught up")
        XCTAssertNil(FollowedShowLog.nextEpisodeText(for: rows[1]))
        XCTAssertTrue(rows[2].isMissingFromLibrary)
        XCTAssertEqual(FollowedShowLog.detailText(for: rows[2]), "No episodes in the library")
        XCTAssertEqual(FollowedShowLog.summaryText(rows: rows), "3 followed shows, 2 episodes to hear")
        XCTAssertEqual(FollowedShowLog.summaryText(rows: [rows[1]]), "1 followed show, all caught up")
        XCTAssertEqual(FollowedShowLog.summaryText(rows: []), "No followed shows")
        XCTAssertEqual(FollowedShowLog.sidebarTitle(count: 0), "Followed Shows")
        XCTAssertEqual(FollowedShowLog.sidebarTitle(count: 2), "Followed Shows (2)")
    }

    func testSortingSearchAndUnplayedFilterShapeTheVisibleRows() {
        let inputs = [
            episode("Daily 1", show: "Daily News", index: 0, playedAt: Date(timeIntervalSinceReferenceDate: 100)),
            episode("Daily 2", show: "Daily News", index: 1),
            episode("Tech 1", show: "Tech Talk", status: .played, index: 2, playedAt: Date(timeIntervalSinceReferenceDate: 900)),
            episode("Zen 1", show: "Zen Hour", index: 3)
        ]
        let followed = [
            FollowedShow(showKey: key("Daily News"), showName: "Daily News", followedAt: Date(timeIntervalSinceReferenceDate: 1)),
            FollowedShow(showKey: key("Tech Talk"), showName: "Tech Talk", followedAt: Date(timeIntervalSinceReferenceDate: 3)),
            FollowedShow(showKey: key("Zen Hour"), showName: "Zen Hour", followedAt: Date(timeIntervalSinceReferenceDate: 2))
        ]
        let rows = FollowedShowLog.rows(followed: followed, episodes: inputs)
        XCTAssertEqual(FollowedShowLog.sorted(rows, by: .name).map(\.showName), ["Daily News", "Tech Talk", "Zen Hour"])
        XCTAssertEqual(FollowedShowLog.sorted(rows, by: .mostUnfinished).map(\.showName), ["Daily News", "Zen Hour", "Tech Talk"])
        XCTAssertEqual(FollowedShowLog.sorted(rows, by: .recentlyPlayed).map(\.showName), ["Tech Talk", "Daily News", "Zen Hour"])
        XCTAssertEqual(FollowedShowLog.sorted(rows, by: .recentlyFollowed).map(\.showName), ["Tech Talk", "Zen Hour", "Daily News"])
        XCTAssertEqual(
            FollowedShowLog.visible(rows, search: "", preferences: FollowedShowsPreferences(sort: .name, showsOnlyWithUnfinished: true)).map(\.showName),
            ["Daily News", "Zen Hour"]
        )
        XCTAssertEqual(FollowedShowLog.visible(rows, search: "tech 1", preferences: .standard).map(\.showName), [])
        XCTAssertEqual(FollowedShowLog.visible(rows, search: "ZEN", preferences: .standard).map(\.showName), ["Zen Hour"])
        XCTAssertEqual(FollowedShowLog.visible(rows, search: "daily 1", preferences: .standard).map(\.showName), ["Daily News"]))
    }

    func testCandidatesListLibraryShowsThatAreNotFollowedYet() {
        let inputs = [
            episode("Daily 1", show: "Daily News", index: 0),
            episode("Tech 1", show: "Tech Talk", status: .played, index: 1),
            episode("Loose", show: nil, index: 2),
            episode("Zen 1", show: "Zen Hour", index: 3)
        ]
        let candidates = FollowedShowLog.candidates(
            followed: [FollowedShow(showKey: key("Daily News"), showName: "Daily News")],
            episodes: inputs
        )
        XCTAssertEqual(candidates.map(\.showName), ["Tech Talk", "Zen Hour"])
        XCTAssertEqual(candidates.map(\.unfinishedCount), [0, 1])
        XCTAssertEqual(FollowedShowLog.matching(search: "hour", in: candidates).map(\.showName), ["Zen Hour"])
    }

    func testDurationTextUsesMinutesAndHours() {
        XCTAssertEqual(FollowedShowLog.durationText(0), "0 min left")
        XCTAssertEqual(FollowedShowLog.durationText(30), "under 1 min left")
        XCTAssertEqual(FollowedShowLog.durationText(750), "12 min left")
        XCTAssertEqual(FollowedShowLog.durationText(3600), "1 hr left")
        XCTAssertEqual(FollowedShowLog.durationText(3900), "1 hr 5 min left")
    }

    func testStoresKeepFollowedShowsAndPreferencesAndTolerateBrokenValues() throws {
        let daily = FollowedShow(showKey: key("Daily News"), showName: "Daily News", followedAt: Date(timeIntervalSinceReferenceDate: 42))
        let memory = InMemoryLibraryStore()
        memory.saveFollowedShows([daily])
        memory.saveFollowedShowsPreferences(FollowedShowsPreferences(sort: .mostUnfinished, showsOnlyWithUnfinished: true))
        XCTAssertEqual(memory.loadFollowedShows(), [daily])
        XCTAssertEqual(memory.loadFollowedShowsPreferences().sort, .mostUnfinished)

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("followed-shows-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        let file = FileLibraryStore(fileURL: url)
        XCTAssertTrue(file.loadFollowedShows().isEmpty)
        XCTAssertEqual(file.loadFollowedShowsPreferences(), .standard)
        file.saveEpisodeSpeedOverrides([])
        file.saveFollowedShows([daily])
        file.saveFollowedShowsPreferences(FollowedShowsPreferences(sort: .recentlyPlayed, showsOnlyWithUnfinished: true))
        file.saveLibrary([])
        let reloaded = FileLibraryStore(fileURL: url)
        XCTAssertEqual(reloaded.loadFollowedShows(), [daily])
        XCTAssertEqual(reloaded.loadFollowedShowsPreferences(), FollowedShowsPreferences(sort: .recentlyPlayed, showsOnlyWithUnfinished: true))

        let broken = """
        {"version": 1, "tracks": [], "followedShows": [{"showKey": "\(daily.showKey)", "showName": "Daily News"}, {"showName": "No Key"}, "junk"], "followedShowsPreferences": {"sort": "unknown", "showsOnlyWithUnfinished": true}}
        """
        try Data(broken.utf8).write(to: url)
        let recovered = FileLibraryStore(fileURL: url)
        XCTAssertEqual(recovered.loadFollowedShows().map(\.showKey), [daily.showKey])
        XCTAssertEqual(recovered.loadFollowedShowsPreferences(), FollowedShowsPreferences(sort: .name, showsOnlyWithUnfinished: true))

        try Data("{\"version\": 1, \"tracks\": []}".utf8).write(to: url)
        XCTAssertTrue(FileLibraryStore(fileURL: url).loadFollowedShows().isEmpty)
    }
}
