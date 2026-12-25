import Foundation
import XCTest
@testable import AudioPlayerCore

final class CatchUpPlannerTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        calendar.locale = Locale(identifier: "en_US_POSIX")
        return calendar
    }()

    private func date(_ dayKey: String) -> Date {
        ListeningStatisticsLog.date(forDayKey: dayKey, calendar: calendar)!
    }

    func testBuildPlanSubtractsResumePositionAndAppliesShowPlaybackSpeeds() {
        let ep1 = CatchUpEpisodeInput(
            trackID: UUID(),
            title: "Halfway Episode",
            showKey: "album:swift",
            showName: "Swift Talk",
            rawDuration: 3600,
            resumePosition: 1800,
            playbackRate: 1.5,
            status: .inProgress
        )
        let ep2 = CatchUpEpisodeInput(
            trackID: UUID(),
            title: "Fresh Episode",
            showKey: "album:swift",
            showName: "Swift Talk",
            rawDuration: 1800,
            resumePosition: 0,
            playbackRate: 1.0,
            status: .unplayed
        )
        let finished = CatchUpEpisodeInput(
            trackID: UUID(),
            title: "Already Played",
            showKey: "album:swift",
            showName: "Swift Talk",
            rawDuration: 2400,
            resumePosition: 0,
            playbackRate: 1.0,
            status: .played
        )

        let plan = CatchUpPlanner.buildPlan(
            inputs: [ep1, ep2, finished],
            preferences: CatchUpPlannerPreferences(dailyMinutes: 60, scope: .unplayedAndInProgress, priority: .almostFinishedFirst, usePlaybackSpeeds: true),
            startDate: date("2026-12-26"),
            calendar: calendar
        )

        XCTAssertEqual(plan.episodes.count, 2)
        XCTAssertEqual(plan.inProgressCount, 1)
        XCTAssertEqual(plan.unplayedCount, 1)
        XCTAssertEqual(plan.totalRawRemainingSeconds, 3600, accuracy: 0.01)
        XCTAssertEqual(plan.totalEffectiveRemainingSeconds, 3000, accuracy: 0.01)
        XCTAssertEqual(plan.estimatedDays, 1)
        XCTAssertEqual(plan.days.first?.dayKey, "2026-12-26")
        XCTAssertEqual(plan.episodes.first?.trackID, ep1.trackID)
        XCTAssertEqual(plan.episodes.first?.progressFraction ?? 0, 0.5, accuracy: 0.001)

        let unsped = CatchUpPlanner.buildPlan(
            inputs: [ep1, ep2, finished],
            preferences: CatchUpPlannerPreferences(dailyMinutes: 60, scope: .unplayedAndInProgress, priority: .almostFinishedFirst, usePlaybackSpeeds: false),
            startDate: date("2026-12-26"),
            calendar: calendar
        )
        XCTAssertEqual(unsped.totalEffectiveRemainingSeconds, 3600, accuracy: 0.01)
    }

    func testMultiDayPackingMovesWholeEpisodeToNextDayAndSplitsOversizedEpisode() {
        let epShort = CatchUpEpisodeInput(
            trackID: UUID(),
            title: "Morning Brief",
            showKey: "album:news",
            showName: "Daily News",
            rawDuration: 1800,
            status: .unplayed
        )
        let epMedium = CatchUpEpisodeInput(
            trackID: UUID(),
            title: "Tech Deep Dive",
            showKey: "album:tech",
            showName: "Tech Show",
            rawDuration: 2400,
            status: .unplayed
        )
        let epLong = CatchUpEpisodeInput(
            trackID: UUID(),
            title: "Three Hour Interview",
            showKey: "album:long",
            showName: "Longform",
            rawDuration: 6000,
            status: .unplayed
        )

        let plan = CatchUpPlanner.buildPlan(
            inputs: [epShort, epMedium, epLong],
            preferences: CatchUpPlannerPreferences(dailyMinutes: 45, scope: .unplayedOnly, priority: .shortestFirst, usePlaybackSpeeds: false),
            startDate: date("2026-12-26"),
            calendar: calendar
        )

        XCTAssertEqual(plan.days.count, 5)
        XCTAssertEqual(plan.days[0].dayKey, "2026-12-26")
        XCTAssertEqual(plan.days[0].episodeIDs, [epShort.trackID])
        XCTAssertEqual(plan.days[1].dayKey, "2026-12-27")
        XCTAssertEqual(plan.days[1].episodeIDs, [epMedium.trackID, epLong.trackID])
        XCTAssertEqual(plan.days[1].slices[1].partNumber, 1)
        XCTAssertEqual(plan.days[1].slices[1].totalParts, 4)
        XCTAssertEqual(plan.days[1].slices[1].allocatedSeconds, 300, accuracy: 0.01)
        XCTAssertEqual(plan.days[2].slices[0].partNumber, 2)
        XCTAssertEqual(plan.days[2].slices[0].allocatedSeconds, 2700, accuracy: 0.01)
        XCTAssertEqual(plan.days[3].slices[0].partNumber, 3)
        XCTAssertEqual(plan.days[3].slices[0].allocatedSeconds, 2700, accuracy: 0.01)
        XCTAssertEqual(plan.days[4].slices[0].partNumber, 4)
        XCTAssertEqual(plan.days[4].slices[0].allocatedSeconds, 300, accuracy: 0.01)
        XCTAssertEqual(plan.days[4].dayKey, "2026-12-30")
    }

    func testShowBreakdownRemainsAvailableWhenFilteringToOneShow() {
        let epA = CatchUpEpisodeInput(
            trackID: UUID(),
            title: "Alpha 1",
            showKey: "album:alpha",
            showName: "Alpha",
            rawDuration: 1800,
            status: .unplayed
        )
        let epB = CatchUpEpisodeInput(
            trackID: UUID(),
            title: "Beta 1",
            showKey: "album:beta",
            showName: "Beta",
            rawDuration: 3600,
            status: .inProgress
        )

        let plan = CatchUpPlanner.buildPlan(
            inputs: [epA, epB],
            preferences: CatchUpPlannerPreferences(dailyMinutes: 30, scope: .unplayedAndInProgress, priority: .byShow, usePlaybackSpeeds: false),
            selectedShowKey: "album:alpha",
            startDate: date("2026-12-26"),
            calendar: calendar
        )

        XCTAssertEqual(plan.shows.count, 2)
        XCTAssertEqual(plan.shows.first?.showKey, "album:beta")
        XCTAssertEqual(plan.episodes.map(\.trackID), [epA.trackID])
        XCTAssertEqual(plan.estimatedDays, 1)
    }

    func testPreferencesClampDailyMinutesAndFallbackOnCorruptJSON() throws {
        let low = CatchUpPlannerPreferences(dailyMinutes: 1)
        let high = CatchUpPlannerPreferences(dailyMinutes: 9999)
        XCTAssertEqual(low.dailyMinutes, CatchUpPlanner.minimumDailyMinutes)
        XCTAssertEqual(high.dailyMinutes, CatchUpPlanner.maximumDailyMinutes)
        XCTAssertNil(CatchUpPlanner.parseDailyMinutes("0"))
        XCTAssertNil(CatchUpPlanner.parseDailyMinutes("abc"))
        XCTAssertNil(CatchUpPlanner.parseDailyMinutes("700"))
        XCTAssertEqual(CatchUpPlanner.parseDailyMinutes(" 50 "), 50)

        let json = Data("{\"dailyMinutes\":2,\"scope\":\"unknown\",\"priority\":\"bogus\",\"usePlaybackSpeeds\":false}".utf8)
        let decoded = try JSONDecoder().decode(CatchUpPlannerPreferences.self, from: json)
        XCTAssertEqual(decoded.dailyMinutes, CatchUpPlanner.minimumDailyMinutes)
        XCTAssertEqual(decoded.scope, .unplayedAndInProgress)
        XCTAssertEqual(decoded.priority, .almostFinishedFirst)
        XCTAssertFalse(decoded.usePlaybackSpeeds)
    }

    func testExportTextIncludesHeadingSummaryAndDaySlices() {
        let ep = CatchUpEpisodeInput(
            trackID: UUID(),
            title: "Episode One",
            showKey: "album:show",
            showName: "Pod Show",
            rawDuration: 1800,
            status: .unplayed
        )
        let plan = CatchUpPlanner.buildPlan(
            inputs: [ep],
            preferences: CatchUpPlannerPreferences(dailyMinutes: 45, scope: .unplayedOnly, priority: .alphabetical, usePlaybackSpeeds: false),
            startDate: date("2026-12-26"),
            calendar: calendar
        )
        let text = CatchUpPlanner.exportText(for: plan, selectedShowName: "Pod Show", startDate: date("2026-12-26"), calendar: calendar)
        XCTAssertTrue(text.contains("Catch-Up Plan: Pod Show"))
        XCTAssertTrue(text.contains("1 episode"))
        XCTAssertTrue(text.contains("Day 1 — Today"))
        XCTAssertTrue(text.contains("- Episode One (Pod Show) — 30 min"))
    }

    @MainActor
    func testFileLibraryStorePersistsCatchUpPlannerPreferences() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileURL = tempDir.appendingPathComponent("library.json")
        let store = FileLibraryStore(fileURL: fileURL)
        XCTAssertEqual(store.loadCatchUpPlannerPreferences(), .standard)

        let custom = CatchUpPlannerPreferences(
            dailyMinutes: 75,
            scope: .inProgressOnly,
            priority: .longestFirst,
            usePlaybackSpeeds: false
        )
        store.saveCatchUpPlannerPreferences(custom)

        let reloaded = FileLibraryStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.loadCatchUpPlannerPreferences(), custom)
    }
}
