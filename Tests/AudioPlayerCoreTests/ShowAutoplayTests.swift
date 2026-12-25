import XCTest
@testable import AudioPlayerCore

@MainActor
final class ShowAutoplayTests: XCTestCase {
    private func episode(_ title: String, show: String = "Daily News", status: ListeningStatus = .unplayed, index: Int, resume: TimeInterval = 0) -> FollowedShowEpisodeInput {
        FollowedShowEpisodeInput(
            trackID: UUID(),
            title: title,
            showKey: "album:" + show.lowercased(),
            showName: show,
            duration: 600,
            status: status,
            resumePosition: resume,
            libraryIndex: index
        )
    }

    func testSeriesOrderPlaysTheNextLaterUnplayedEpisode() {
        let one = episode("Episode 1", status: .played, index: 0)
        let two = episode("Episode 2", status: .played, index: 1)
        let three = episode("Episode 3", index: 2)
        let four = episode("Episode 4", index: 3)
        let next = ShowAutoplayLog.nextEpisode(after: two.trackID, in: [four, one, three, two], order: .series)
        XCTAssertEqual(next?.trackID, three.trackID)
    }

    func testSeriesOrderPrefersALaterEpisodeThatIsInProgress() {
        let one = episode("Episode 1", status: .played, index: 0)
        let two = episode("Episode 2", index: 1)
        let three = episode("Episode 3", status: .inProgress, index: 2, resume: 120)
        let next = ShowAutoplayLog.nextEpisode(after: one.trackID, in: [one, two, three], order: .series)
        XCTAssertEqual(next?.trackID, three.trackID)
    }

    func testSeriesOrderFallsBackToAnEarlierUnplayedEpisodeAfterTheLastEpisode() {
        let one = episode("Episode 1", index: 0)
        let two = episode("Episode 2", status: .played, index: 1)
        let three = episode("Episode 3", status: .played, index: 2)
        let next = ShowAutoplayLog.nextEpisode(after: three.trackID, in: [one, two, three], order: .series)
        XCTAssertEqual(next?.trackID, one.trackID)
    }

    func testOldestAndNewestOrdersIgnoreSeriesPositionOfTheFinishedEpisode() {
        let one = episode("Episode 1", index: 0)
        let two = episode("Episode 2", status: .played, index: 1)
        let three = episode("Episode 3", index: 2)
        XCTAssertEqual(ShowAutoplayLog.nextEpisode(after: two.trackID, in: [one, two, three], order: .oldestUnfinished)?.trackID, one.trackID)
        XCTAssertEqual(ShowAutoplayLog.nextEpisode(after: two.trackID, in: [one, two, three], order: .newestUnfinished)?.trackID, three.trackID)
        XCTAssertEqual(ShowAutoplayLog.nextEpisode(after: one.trackID, in: [one, two, three], order: .newestUnfinished)?.trackID, three.trackID)
    }

    func testOutcomeIsNotEnabledForShowsWithoutARule() {
        let one = episode("Episode 1", status: .played, index: 0)
        let outcome = ShowAutoplayLog.outcome(finishedTrackID: one.trackID, finishedShowKey: one.showKey, settings: .empty, followed: [], episodes: [one])
        XCTAssertEqual(outcome, .notEnabled)
        let noShow = ShowAutoplayLog.outcome(finishedTrackID: one.trackID, finishedShowKey: nil, settings: .empty, followed: [], episodes: [one])
        XCTAssertEqual(noShow, .notEnabled)
    }

    func testOutcomeReportsTheShowFinishedWhenNothingUnplayedRemains() {
        let one = episode("Episode 1", status: .played, index: 0)
        let settings = ShowAutoplaySettings(rules: [ShowAutoplayRule(showKey: "album:daily news", showName: "Daily News")])
        let outcome = ShowAutoplayLog.outcome(finishedTrackID: one.trackID, finishedShowKey: one.showKey, settings: settings, followed: [], episodes: [one])
        XCTAssertEqual(outcome, .showFinished(showName: "Daily News"))
    }

    func testCaughtUpShowContinuesWithTheNextFollowedShowByNameWhenEnabled() {
        let daily = episode("Episode 1", status: .played, index: 0)
        let alpha = episode("Alpha 1", show: "Alpha Hour", index: 1)
        let zed = episode("Zed 1", show: "Zed Cast", index: 2)
        let followed = [
            FollowedShow(showKey: "album:alpha hour", showName: "Alpha Hour"),
            FollowedShow(showKey: "album:zed cast", showName: "Zed Cast"),
            FollowedShow(showKey: "album:daily news", showName: "Daily News")
        ]
        let rules = [ShowAutoplayRule(showKey: "album:daily news", showName: "Daily News")]
        let off = ShowAutoplaySettings(rules: rules)
        XCTAssertEqual(
            ShowAutoplayLog.outcome(finishedTrackID: daily.trackID, finishedShowKey: daily.showKey, settings: off, followed: followed, episodes: [daily, alpha, zed]),
            .showFinished(showName: "Daily News")
        )
        let on = ShowAutoplaySettings(rules: rules, continuesAcrossFollowedShows: true)
        XCTAssertEqual(
            ShowAutoplayLog.outcome(finishedTrackID: daily.trackID, finishedShowKey: daily.showKey, settings: on, followed: followed, episodes: [daily, alpha, zed]),
            .play(trackID: zed.trackID, title: "Zed 1", showKey: "album:zed cast", showName: "Zed Cast", continuesAnotherShow: true)
        )
    }

    func testCaughtUpLastFollowedShowWrapsToTheFirstFollowedShow() {
        let zed = episode("Zed 1", show: "Zed Cast", status: .played, index: 0)
        let alpha = episode("Alpha 1", show: "Alpha Hour", index: 1)
        let followed = [
            FollowedShow(showKey: "album:alpha hour", showName: "Alpha Hour"),
            FollowedShow(showKey: "album:zed cast", showName: "Zed Cast")
        ]
        let settings = ShowAutoplaySettings(rules: [ShowAutoplayRule(showKey: "album:zed cast", showName: "Zed Cast")], continuesAcrossFollowedShows: true)
        XCTAssertEqual(
            ShowAutoplayLog.outcome(finishedTrackID: zed.trackID, finishedShowKey: zed.showKey, settings: settings, followed: followed, episodes: [zed, alpha]),
            .play(trackID: alpha.trackID, title: "Alpha 1", showKey: "album:alpha hour", showName: "Alpha Hour", continuesAnotherShow: true)
        )
    }

    func testRulesAreDeduplicatedAndOrderChangesOnlyTheChosenShow() {
        let a = ShowAutoplayRule(showKey: "album:a", showName: "A")
        let b = ShowAutoplayRule(showKey: "album:b", showName: "B")
        let rules = ShowAutoplayLog.normalized([a, b, a])
        XCTAssertEqual(rules.map(\.showKey), ["album:a", "album:b"])
        let changed = ShowAutoplayLog.settingOrder(.newestUnfinished, for: "album:b", in: rules)
        XCTAssertEqual(changed.map(\.order), [.series, .newestUnfinished])
        XCTAssertEqual(ShowAutoplayLog.disabling("album:a", in: changed).map(\.showKey), ["album:b"])
        let replaced = ShowAutoplayLog.enabling(ShowAutoplayRule(showKey: "album:a", showName: "A2"), in: changed)
        XCTAssertEqual(replaced.map(\.showName), ["B", "A2"])
    }

    func testSettingsDecodeSkipsUnreadableRulesAndUnknownOrders() throws {
        let json = """
        {"rules":[{"showKey":"album:a","showName":"A","order":"newestUnfinished"}, 7, {"showName":"No key"}, {"showKey":"album:b","order":"sideways"}], "continuesAcrossFollowedShows": true}
        """
        let settings = try JSONDecoder().decode(ShowAutoplaySettings.self, from: Data(json.utf8))
        XCTAssertEqual(settings.rules.map(\.showKey), ["album:a", "album:b"])
        XCTAssertEqual(settings.rules.map(\.order), [.newestUnfinished, .series])
        XCTAssertEqual(settings.rules[1].showName, "album:b")
        XCTAssertTrue(settings.continuesAcrossFollowedShows)
    }

    func testRowsListEnabledShowsFirstAndKeepRulesForMissingShows() {
        let daily = episode("Episode 1", index: 0)
        let tech = episode("Tech 1", show: "Tech Talk", status: .played, index: 1)
        let settings = ShowAutoplaySettings(rules: [
            ShowAutoplayRule(showKey: "album:tech talk", showName: "Tech Talk", order: .oldestUnfinished),
            ShowAutoplayRule(showKey: "album:gone", showName: "Gone Show")
        ])
        let rows = ShowAutoplayLog.rows(settings: settings, followed: [FollowedShow(showKey: "album:daily news", showName: "Daily News")], episodes: [daily, tech])
        XCTAssertEqual(rows.map(\.showName), ["Gone Show", "Tech Talk", "Daily News"])
        XCTAssertTrue(rows[0].isMissingFromLibrary)
        XCTAssertEqual(rows[1].order, .oldestUnfinished)
        XCTAssertEqual(ShowAutoplayLog.detailText(for: rows[1]), "1 episode, 0 unplayed, caught up")
        XCTAssertTrue(rows[2].isFollowed)
        XCTAssertEqual(rows[2].nextEpisodeTitle, "Episode 1")
        XCTAssertEqual(ShowAutoplayLog.summaryText(rows: rows), "2 shows autoplay")
        XCTAssertEqual(ShowAutoplayLog.matching(rows, search: "tech").map(\.showName), ["Tech Talk"])
    }

    func testFileStoreKeepsShowAutoplayAcrossReloadAndAlongsideOtherSaves() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        let store = FileLibraryStore(fileURL: url)
        XCTAssertEqual(store.loadShowAutoplay(), .empty)
        let settings = ShowAutoplaySettings(
            rules: [ShowAutoplayRule(showKey: "album:daily news", showName: "Daily News", order: .oldestUnfinished, enabledAt: Date(timeIntervalSinceReferenceDate: 100))],
            continuesAcrossFollowedShows: true
        )
        store.saveShowAutoplay(settings)
        store.saveFollowedShows([FollowedShow(showKey: "album:daily news", showName: "Daily News")])
        let reloaded = FileLibraryStore(fileURL: url)
        XCTAssertEqual(reloaded.loadShowAutoplay(), settings)
        XCTAssertEqual(reloaded.loadFollowedShows().count, 1)
    }

    func testOlderLibraryFileWithoutShowAutoplayLoadsEmptySettings() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        try Data("{\"version\":2,\"tracks\":[]}".utf8).write(to: url)
        XCTAssertEqual(FileLibraryStore(fileURL: url).loadShowAutoplay(), .empty)
    }
}
