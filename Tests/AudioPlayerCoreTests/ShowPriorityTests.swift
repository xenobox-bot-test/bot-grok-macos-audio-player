import XCTest
@testable import AudioPlayerCore

@MainActor
final class ShowPriorityTests: XCTestCase {
    private func episode(
        _ title: String,
        show: String,
        duration: TimeInterval = 600,
        resume: TimeInterval = 0,
        status: ListeningStatus = .unplayed,
        index: Int
    ) -> ShowPriorityEpisodeInput {
        ShowPriorityEpisodeInput(
            trackID: UUID(),
            title: title,
            showKey: "album:" + show.lowercased(),
            showName: show,
            duration: duration,
            resumePosition: resume,
            status: status,
            libraryIndex: index
        )
    }

    func testBuildQueuePlanOrdersShowsByTierThenName() {
        let low = episode("Low 1", show: "Alpha Low", index: 0)
        let normal = episode("Normal 1", show: "Beta Normal", index: 1)
        let high = episode("High 1", show: "Zed High", index: 2)
        let settings = ShowPrioritySettings(rules: [
            ShowPriorityRule(showKey: "album:alpha low", showName: "Alpha Low", tier: .low),
            ShowPriorityRule(showKey: "album:zed high", showName: "Zed High", tier: .high)
        ])

        let plan = ShowPriorityLog.buildQueuePlan(settings: settings, episodes: [low, normal, high])
        XCTAssertEqual(plan.episodes.map(\.trackID), [high.trackID, normal.trackID, low.trackID])
        XCTAssertEqual(plan.countsByTier[.high], 1)
        XCTAssertEqual(plan.countsByTier[.normal], 1)
        XCTAssertEqual(plan.countsByTier[.low], 1)
        XCTAssertEqual(plan.totalRemainingSeconds, 1800)
        XCTAssertEqual(plan.skippedByBudgetCount, 0)
    }

    func testPerShowCapAndNewestFirstOrderAreApplied() {
        let ep1 = episode("Ep 1", show: "Daily News", index: 0)
        let ep2 = episode("Ep 2", show: "Daily News", index: 1)
        let ep3 = episode("Ep 3", show: "Daily News", index: 2)
        let settings = ShowPrioritySettings(rules: [
            ShowPriorityRule(showKey: "album:daily news", showName: "Daily News", tier: .high, maxEpisodes: 2, order: .newestFirst)
        ])

        let plan = ShowPriorityLog.buildQueuePlan(settings: settings, episodes: [ep1, ep2, ep3])
        XCTAssertEqual(plan.episodes.map(\.trackID), [ep3.trackID, ep2.trackID])
    }

    func testPreferInProgressFirstPlacesStartedEpisodeAheadOfUnplayed() {
        let ep1 = episode("Ep 1", show: "Daily News", duration: 600, resume: 0, status: .unplayed, index: 0)
        let ep2 = episode("Ep 2", show: "Daily News", duration: 600, resume: 240, status: .inProgress, index: 1)
        let played = episode("Ep 3", show: "Daily News", duration: 600, resume: 600, status: .played, index: 2)

        let preferOn = ShowPrioritySettings(preferInProgressFirst: true)
        let planOn = ShowPriorityLog.buildQueuePlan(settings: preferOn, episodes: [ep1, ep2, played])
        XCTAssertEqual(planOn.episodes.map(\.trackID), [ep2.trackID, ep1.trackID])
        XCTAssertEqual(planOn.totalRemainingSeconds, 960)

        let preferOff = ShowPrioritySettings(preferInProgressFirst: false)
        let planOff = ShowPriorityLog.buildQueuePlan(settings: preferOff, episodes: [ep1, ep2, played])
        XCTAssertEqual(planOff.episodes.map(\.trackID), [ep1.trackID, ep2.trackID])
    }

    func testDurationBudgetTrimsEpisodesThatExceedLimitAndKeepsShorterMatches() {
        let highLong = episode("High Long", show: "Top Show", duration: 1500, index: 0)
        let highTooLong = episode("High Too Long", show: "Top Show", duration: 1200, index: 1)
        let normalShort = episode("Normal Short", show: "Quick Cast", duration: 300, index: 2)
        let settings = ShowPrioritySettings(
            rules: [ShowPriorityRule(showKey: "album:top show", showName: "Top Show", tier: .high)],
            durationBudget: .thirtyMinutes
        )

        let plan = ShowPriorityLog.buildQueuePlan(settings: settings, episodes: [highLong, highTooLong, normalShort])
        XCTAssertEqual(plan.episodes.map(\.trackID), [highLong.trackID, normalShort.trackID])
        XCTAssertEqual(plan.totalRemainingSeconds, 1800)
        XCTAssertEqual(plan.skippedByBudgetCount, 1)
    }

    func testUpsertingDefaultRuleRemovesRedundantStoredEntry() {
        let rule = ShowPriorityRule(showKey: "album:daily", showName: "Daily", tier: .high, maxEpisodes: 2)
        let added = ShowPriorityLog.upserting(rule, in: [])
        XCTAssertEqual(added.count, 1)

        let resetToDefault = ShowPriorityRule(showKey: "album:daily", showName: "Daily", tier: .normal, maxEpisodes: 0, order: .oldestFirst)
        let cleared = ShowPriorityLog.upserting(resetToDefault, in: added)
        XCTAssertTrue(cleared.isEmpty)
    }

    func testRowsAndFilterIncludeMissingRuleShowsAndSearchByName() {
        let ep = episode("Ep 1", show: "Tech Talk", duration: 900, index: 0)
        let settings = ShowPrioritySettings(rules: [
            ShowPriorityRule(showKey: "album:archived show", showName: "Archived Show", tier: .high)
        ])

        let rows = ShowPriorityLog.rows(settings: settings, episodes: [ep])
        XCTAssertEqual(rows.map(\.showName), ["Archived Show", "Tech Talk"])
        XCTAssertTrue(rows[0].isMissingFromLibrary)
        XCTAssertFalse(rows[1].isMissingFromLibrary)

        let highOnly = ShowPriorityLog.matching(rows, filter: .high, search: "")
        XCTAssertEqual(highOnly.map(\.showKey), ["album:archived show"])

        let searched = ShowPriorityLog.matching(rows, filter: .all, search: "tech")
        XCTAssertEqual(searched.map(\.showKey), ["album:tech talk"])
    }

    func testSettingsDecodeSkipsCorruptEntriesAndClampsMaxEpisodes() throws {
        let json = """
        {
            "rules": [
                {"showKey": "album:a", "showName": "Alpha", "tier": "high", "maxEpisodes": 99, "order": "newestFirst"},
                42,
                {"showName": "Missing Key"},
                {"showKey": "album:b", "tier": "invalid", "maxEpisodes": -5, "order": "sideways"}
            ],
            "durationBudget": "oneHour",
            "preferInProgressFirst": false
        }
        """
        let decoded = try JSONDecoder().decode(ShowPrioritySettings.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.durationBudget, .oneHour)
        XCTAssertFalse(decoded.preferInProgressFirst)
        XCTAssertEqual(decoded.rules.count, 2)
        XCTAssertEqual(decoded.rules[0].tier, .high)
        XCTAssertEqual(decoded.rules[0].maxEpisodes, ShowPriorityLog.maximumEpisodesPerShow)
        XCTAssertEqual(decoded.rules[0].order, .newestFirst)
        XCTAssertEqual(decoded.rules[1].tier, .normal)
        XCTAssertEqual(decoded.rules[1].maxEpisodes, 0)
        XCTAssertEqual(decoded.rules[1].order, .oldestFirst)
    }

    func testFileLibraryStorePersistsAndBackwardDecodesShowPriorities() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("library.json")
        let legacyJSON = """
        {"version": 1, "tracks": []}
        """
        try Data(legacyJSON.utf8).write(to: fileURL)

        let store = FileLibraryStore(fileURL: fileURL)
        XCTAssertEqual(store.loadShowPriorities(), .empty)

        let settings = ShowPrioritySettings(
            rules: [ShowPriorityRule(showKey: "album:daily", showName: "Daily", tier: .high, maxEpisodes: 3, order: .newestFirst)],
            durationBudget: .twoHours,
            preferInProgressFirst: false
        )
        store.saveShowPriorities(settings)

        let reloaded = FileLibraryStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.loadShowPriorities(), settings)
    }
}
