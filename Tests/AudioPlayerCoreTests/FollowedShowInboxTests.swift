import XCTest
@testable import AudioPlayerCore

final class FollowedShowInboxTests: XCTestCase {
    private let daily = FollowedShow(showKey: "album:daily news", showName: "Daily News", followedAt: Date(timeIntervalSince1970: 0))
    private let tech = FollowedShow(showKey: "album:tech talk", showName: "Tech Talk", followedAt: Date(timeIntervalSince1970: 0))
    private let start = Date(timeIntervalSince1970: 1_000_000)

    private func episode(_ title: String, show: String?, index: Int, id: UUID = UUID(), hidden: Bool = false, status: ListeningStatus = .unplayed, duration: TimeInterval = 600) -> FollowedShowInboxEpisode {
        FollowedShowInboxEpisode(
            trackID: id,
            title: title,
            showKey: show,
            showName: show.map { $0.replacingOccurrences(of: "album:", with: "").capitalized },
            duration: duration,
            status: status,
            libraryIndex: index,
            isHidden: hidden
        )
    }

    func testBaselineTreatsExistingEpisodesAsAlreadyKnown() {
        let existing = [episode("Episode 1", show: daily.showKey, index: 0), episode("Episode 2", show: daily.showKey, index: 1)]
        let state = FollowedShowInboxLog.reconciled(.empty, followed: [daily], episodes: existing, now: start)
        XCTAssertTrue(state.hasBaseline)
        XCTAssertEqual(Set(state.knownTrackIDs), Set(existing.map(\.trackID)))
        XCTAssertTrue(state.entries.isEmpty)
        XCTAssertTrue(FollowedShowInboxLog.rows(state: state, followed: [daily], episodes: existing).isEmpty)
    }

    func testEpisodeAddedToFollowedShowAfterBaselineBecomesNew() {
        let existing = [episode("Episode 1", show: daily.showKey, index: 0)]
        let baseline = FollowedShowInboxLog.reconciled(.empty, followed: [daily], episodes: existing, now: start)
        let added = episode("Episode 2", show: daily.showKey, index: 1)
        let later = start.addingTimeInterval(3600)
        let state = FollowedShowInboxLog.reconciled(baseline, followed: [daily], episodes: existing + [added], now: later)
        let rows = FollowedShowInboxLog.rows(state: state, followed: [daily], episodes: existing + [added])
        XCTAssertEqual(rows.map(\.trackID), [added.trackID])
        XCTAssertEqual(rows.first?.discoveredAt, later)
        XCTAssertEqual(rows.first?.showName, "Daily News")
        let again = FollowedShowInboxLog.reconciled(state, followed: [daily], episodes: existing + [added], now: later.addingTimeInterval(60))
        XCTAssertEqual(again, state)
    }

    func testEpisodeAddedToUnfollowedShowIsNotNewEvenAfterFollowingLater() {
        let baseline = FollowedShowInboxLog.reconciled(.empty, followed: [daily], episodes: [], now: start)
        let added = episode("Tech 1", show: tech.showKey, index: 0)
        let unfollowed = FollowedShowInboxLog.reconciled(baseline, followed: [daily], episodes: [added], now: start)
        XCTAssertTrue(unfollowed.entries.isEmpty)
        let followedLater = FollowedShowInboxLog.reconciled(unfollowed, followed: [daily, tech], episodes: [added], now: start)
        XCTAssertTrue(FollowedShowInboxLog.rows(state: followedLater, followed: [daily, tech], episodes: [added]).isEmpty)
    }

    func testUnfollowingShowAndRemovingEpisodeDropTheirNewEntries() {
        let baseline = FollowedShowInboxLog.reconciled(.empty, followed: [daily, tech], episodes: [], now: start)
        let a = episode("Episode 1", show: daily.showKey, index: 0)
        let b = episode("Tech 1", show: tech.showKey, index: 1)
        let state = FollowedShowInboxLog.reconciled(baseline, followed: [daily, tech], episodes: [a, b], now: start)
        XCTAssertEqual(state.entries.count, 2)
        let unfollowed = FollowedShowInboxLog.reconciled(state, followed: [tech], episodes: [a, b], now: start)
        XCTAssertEqual(unfollowed.entries.map(\.trackID), [b.trackID])
        let removed = FollowedShowInboxLog.reconciled(unfollowed, followed: [tech], episodes: [a], now: start)
        XCTAssertTrue(removed.entries.isEmpty)
    }

    func testHiddenNewEpisodeKeepsItsEntryButIsNotListed() {
        let baseline = FollowedShowInboxLog.reconciled(.empty, followed: [daily], episodes: [], now: start)
        let added = episode("Episode 9", show: daily.showKey, index: 0)
        let state = FollowedShowInboxLog.reconciled(baseline, followed: [daily], episodes: [added], now: start)
        let hidden = episode("Episode 9", show: daily.showKey, index: 0, id: added.trackID, hidden: true)
        XCTAssertEqual(state.entries.count, 1)
        XCTAssertTrue(FollowedShowInboxLog.rows(state: state, followed: [daily], episodes: [hidden]).isEmpty)
        XCTAssertEqual(FollowedShowInboxLog.rows(state: state, followed: [daily], episodes: [added]).count, 1)
    }

    func testMarkingSeenRemovesOnlyChosenEntries() {
        let baseline = FollowedShowInboxLog.reconciled(.empty, followed: [daily], episodes: [], now: start)
        let a = episode("Episode 1", show: daily.showKey, index: 0)
        let b = episode("Episode 2", show: daily.showKey, index: 1)
        let state = FollowedShowInboxLog.reconciled(baseline, followed: [daily], episodes: [a, b], now: start)
        let seen = FollowedShowInboxLog.markingSeen([a.trackID], in: state)
        XCTAssertEqual(seen.entries.map(\.trackID), [b.trackID])
        let reconciled = FollowedShowInboxLog.reconciled(seen, followed: [daily], episodes: [a, b], now: start)
        XCTAssertEqual(reconciled.entries.map(\.trackID), [b.trackID])
    }

    func testSortSearchAndShowFilterNarrowVisibleRows() {
        let rows = [
            FollowedShowInboxRow(trackID: UUID(), title: "Episode 10", showKey: daily.showKey, showName: "Daily News", duration: 600, status: .unplayed, discoveredAt: start, libraryIndex: 0),
            FollowedShowInboxRow(trackID: UUID(), title: "Episode 2", showKey: daily.showKey, showName: "Daily News", duration: 600, status: .unplayed, discoveredAt: start, libraryIndex: 1),
            FollowedShowInboxRow(trackID: UUID(), title: "Tech Special", showKey: tech.showKey, showName: "Tech Talk", duration: 600, status: .played, discoveredAt: start.addingTimeInterval(10), libraryIndex: 2)
        ]
        XCTAssertEqual(FollowedShowInboxLog.sorted(rows, by: .newestFirst).map(\.title), ["Tech Special", "Episode 10", "Episode 2"])
        XCTAssertEqual(FollowedShowInboxLog.sorted(rows, by: .episodeOrder).map(\.title), ["Episode 2", "Episode 10", "Tech Special"])
        XCTAssertEqual(FollowedShowInboxLog.sorted(rows, by: .showName).map(\.showName), ["Daily News", "Daily News", "Tech Talk"])
        let filtered = FollowedShowInboxLog.visible(rows, search: "", preferences: FollowedShowInboxPreferences(sort: .episodeOrder, showFilter: daily.showKey))
        XCTAssertEqual(filtered.map(\.title), ["Episode 2", "Episode 10"])
        XCTAssertEqual(FollowedShowInboxLog.visible(rows, search: "special", preferences: .standard).map(\.title), ["Tech Special"])
        XCTAssertNil(FollowedShowInboxLog.effectiveShowFilter("album:missing", rows: rows))
        XCTAssertEqual(FollowedShowInboxLog.showFilters(rows: rows).map(\.title), ["Daily News (2)", "Tech Talk (1)"])
    }

    func testSummaryAndSidebarTextCountNewEpisodes() {
        XCTAssertEqual(FollowedShowInboxLog.sidebarTitle(count: 0), "New Episodes")
        XCTAssertEqual(FollowedShowInboxLog.sidebarTitle(count: 3), "New Episodes (3)")
        XCTAssertEqual(FollowedShowInboxLog.summaryText(rows: [], followedShowCount: 0), "No followed shows")
        XCTAssertEqual(FollowedShowInboxLog.summaryText(rows: [], followedShowCount: 2), "No new episodes from followed shows")
        let row = FollowedShowInboxRow(trackID: UUID(), title: "Episode 2", showKey: daily.showKey, showName: "Daily News", duration: 3900, status: .inProgress, discoveredAt: start, libraryIndex: 0)
        XCTAssertEqual(FollowedShowInboxLog.summaryText(rows: [row], followedShowCount: 1), "1 new episode from 1 show, 1 hr 5 min")
        XCTAssertEqual(FollowedShowInboxLog.detailText(for: row), "Daily News, 1 hr 5 min, In Progress")
    }

    func testStateDecodingSkipsBrokenEntriesAndDefaultsPreferences() throws {
        let id = UUID()
        let json = """
        {"hasBaseline": true, "knownTrackIDs": ["\(id.uuidString)", "\(id.uuidString)"], "entries": [{"trackID": "bad"}, {"trackID": "\(id.uuidString)", "showKey": "album:daily news"}], "preferences": {"sort": "unknown"}}
        """
        let state = try JSONDecoder().decode(FollowedShowInboxState.self, from: Data(json.utf8))
        XCTAssertTrue(state.hasBaseline)
        XCTAssertEqual(state.knownTrackIDs, [id])
        XCTAssertEqual(state.entries.map(\.trackID), [id])
        XCTAssertEqual(state.preferences, .standard)
        let encoded = try JSONEncoder().encode(state)
        XCTAssertEqual(try JSONDecoder().decode(FollowedShowInboxState.self, from: encoded), state)
    }
}
