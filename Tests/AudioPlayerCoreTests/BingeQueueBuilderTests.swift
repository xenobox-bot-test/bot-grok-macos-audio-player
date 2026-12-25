import XCTest
@testable import AudioPlayerCore

@MainActor
final class BingeQueueBuilderTests: XCTestCase {
    private func input(
        _ title: String,
        show: String = "album:daily",
        showName: String = "Daily",
        duration: TimeInterval = 600,
        resume: TimeInterval = 0,
        status: ListeningStatus = .unplayed,
        index: Int
    ) -> BingeEpisodeInput {
        BingeEpisodeInput(
            trackID: UUID(),
            title: title,
            showKey: show,
            showName: showName,
            duration: duration,
            resumePosition: resume,
            status: status,
            libraryIndex: index
        )
    }

    func testParserReadsSeasonEpisodeEpisodeAndLeadingNumberForms() {
        XCTAssertEqual(EpisodeNumberParser.parse("S02E05 The Return"), EpisodeNumber(season: 2, episode: 5))
        XCTAssertEqual(EpisodeNumberParser.parse("s1 e12 Pilot"), EpisodeNumber(season: 1, episode: 12))
        XCTAssertEqual(EpisodeNumberParser.parse("Season 3, Episode 7 Finale"), EpisodeNumber(season: 3, episode: 7))
        XCTAssertEqual(EpisodeNumberParser.parse("2x09 Crossover"), EpisodeNumber(season: 2, episode: 9))
        XCTAssertEqual(EpisodeNumberParser.parse("Episode 42 Answers"), EpisodeNumber(season: nil, episode: 42))
        XCTAssertEqual(EpisodeNumberParser.parse("Ep. 8 Notes"), EpisodeNumber(season: nil, episode: 8))
        XCTAssertEqual(EpisodeNumberParser.parse("Weekly #17"), EpisodeNumber(season: nil, episode: 17))
        XCTAssertEqual(EpisodeNumberParser.parse("12 - Opening"), EpisodeNumber(season: nil, episode: 12))
        XCTAssertNil(EpisodeNumberParser.parse("2024 - Year in Review"))
        XCTAssertNil(EpisodeNumberParser.parse("Interview with a guest"))
        XCTAssertEqual(EpisodeNumber(season: 2, episode: 5).label, "S2 E5")
        XCTAssertEqual(EpisodeNumber(season: nil, episode: 5).label, "E5")
    }

    func testSeriesOrderSortsBySeasonThenEpisodeAndPutsUnnumberedLast() {
        let inputs = [
            input("Bonus chat", index: 0),
            input("S2E01 Next season", index: 1),
            input("S1E10 Ten", index: 2),
            input("S1E02 Two", index: 3)
        ]
        XCTAssertEqual(
            BingeQueueBuilder.seriesSorted(inputs).map(\.title),
            ["S1E02 Two", "S1E10 Ten", "S2E01 Next season", "Bonus chat"]
        )
        XCTAssertEqual(
            BingeQueueBuilder.ordered(inputs, by: .newestFirst).map(\.title),
            ["S2E01 Next season", "S1E10 Ten", "S1E02 Two", "Bonus chat"]
        )
        XCTAssertEqual(
            BingeQueueBuilder.ordered(inputs, by: .libraryOrder).map(\.title),
            ["Bonus chat", "S2E01 Next season", "S1E10 Ten", "S1E02 Two"]
        )
    }

    func testPlanDefaultsToShowWithMostUnfinishedAndSkipsPlayedEpisodes() {
        let inputs = [
            input("Episode 1", status: .played, index: 0),
            input("Episode 2", resume: 300, status: .inProgress, index: 1),
            input("Episode 3", index: 2),
            input("Other 1", show: "album:other", showName: "Other", index: 3)
        ]
        let plan = BingeQueueBuilder.buildPlan(inputs: inputs, preferences: .standard, startFromTrackID: nil)
        XCTAssertEqual(plan.shows.map { $0.showName }, ["Daily", "Other"])
        XCTAssertEqual(plan.selectedShowName, "Daily")
        XCTAssertEqual(plan.episodes.map(\.title), ["Episode 2", "Episode 3"])
        XCTAssertEqual(plan.episodes[0].remainingSeconds, 300, accuracy: 0.01)
        XCTAssertEqual(plan.totalRemainingSeconds, 900, accuracy: 0.01)
        XCTAssertEqual(plan.startChoices.count, 3)
    }

    func testStartFromUsesSeriesPositionEvenWhenOrderedNewestFirstAndLimitApplies() {
        let inputs = (1...6).map { input("Episode \($0)", index: $0) }
        var preferences = BingeBuilderPreferences(scope: .allEpisodes, order: .newestFirst, episodeLimit: 2)
        let plan = BingeQueueBuilder.buildPlan(inputs: inputs, preferences: preferences, startFromTrackID: inputs[2].trackID)
        XCTAssertEqual(plan.startFromTrackID, inputs[2].trackID)
        XCTAssertEqual(plan.matchingCountBeforeLimit, 4)
        XCTAssertEqual(plan.episodes.map(\.title), ["Episode 6", "Episode 5"])

        preferences.episodeLimit = 0
        preferences.order = .seriesOrder
        let full = BingeQueueBuilder.buildPlan(inputs: inputs, preferences: preferences, startFromTrackID: inputs[2].trackID)
        XCTAssertEqual(full.episodes.map(\.title), ["Episode 3", "Episode 4", "Episode 5", "Episode 6"])

        let staleStart = BingeQueueBuilder.buildPlan(inputs: inputs, preferences: preferences, startFromTrackID: UUID())
        XCTAssertNil(staleStart.startFromTrackID)
        XCTAssertEqual(staleStart.episodes.count, 6)
    }

    func testGapsReportMissingEpisodeNumbersPerSeason() {
        let inputs = [
            input("S1E01", index: 0),
            input("S1E02", index: 1),
            input("S1E05", index: 2),
            input("S2E03", index: 3),
            input("S2E04", index: 4)
        ]
        let plan = BingeQueueBuilder.buildPlan(inputs: inputs, preferences: .standard, startFromTrackID: nil)
        XCTAssertEqual(plan.gaps, [BingeSeasonGap(season: 1, missingEpisodes: [3, 4])])
        XCTAssertEqual(BingeQueueBuilder.gapText(plan.gaps), "Missing episodes Season 1: 3, 4")
        XCTAssertEqual(plan.numberedEpisodeCount, 5)

        let text = BingeQueueBuilder.exportText(for: plan, order: .seriesOrder)
        XCTAssertTrue(text.hasPrefix("Binge: Daily (Series Order)"))
        XCTAssertTrue(text.contains("Missing episodes Season 1: 3, 4"))
        XCTAssertTrue(text.contains("Total left:"))
    }

    func testPreferencesDecodeFallsBackAndClampsLimit() throws {
        let decoded = try JSONDecoder().decode(BingeBuilderPreferences.self, from: Data("{\"scope\":\"weird\",\"episodeLimit\":-4}".utf8))
        XCTAssertEqual(decoded.scope, .unfinished)
        XCTAssertEqual(decoded.order, .seriesOrder)
        XCTAssertEqual(decoded.episodeLimit, 0)
        XCTAssertEqual(BingeQueueBuilder.sanitizedLimit(9000), BingeQueueBuilder.maximumLimit)
        XCTAssertEqual(BingeQueueBuilder.limitTitle(0), "No Limit")
        XCTAssertEqual(BingeQueueBuilder.limitTitle(5), "Next 5")

        let store = InMemoryLibraryStore()
        XCTAssertEqual(store.loadBingeBuilderPreferences(), .standard)
        let saved = BingeBuilderPreferences(scope: .allEpisodes, order: .newestFirst, episodeLimit: 3, selectedShowKey: "album:daily")
        store.saveBingeBuilderPreferences(saved)
        store.saveCatchUpPlannerPreferences(.standard)
        XCTAssertEqual(store.loadBingeBuilderPreferences(), saved)
    }
}
