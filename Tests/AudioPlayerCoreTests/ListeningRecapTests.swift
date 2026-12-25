import XCTest
@testable import AudioPlayerCore

@MainActor
final class ListeningRecapTests: XCTestCase {
    private var utcCalendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func makeDate(year: Int, month: Int, day: Int, hour: Int) -> Date {
        utcCalendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func testBuildAggregatesMetricsTopShowsHabitsAndHighlightsForSelectedPeriod() {
        let now = makeDate(year: 2026, month: 12, day: 26, hour: 15)
        let recentMorning = makeDate(year: 2026, month: 12, day: 24, hour: 8)
        let recentEvening = makeDate(year: 2026, month: 12, day: 25, hour: 20)
        let oldPlay = makeDate(year: 2026, month: 10, day: 1, hour: 14)

        let ep1 = ListeningRecapTrackInput(
            trackID: UUID(),
            title: "Morning Brief",
            showKey: "album:daily news",
            showName: "Daily News",
            duration: 1800,
            playCount: 2,
            lastPlayedAt: recentMorning,
            status: .played,
            rating: 5,
            bookmarkCount: 2
        )
        let ep2 = ListeningRecapTrackInput(
            trackID: UUID(),
            title: "Deep Dive",
            showKey: "album:tech talk",
            showName: "Tech Talk",
            duration: 1200,
            playCount: 1,
            lastPlayedAt: recentEvening,
            status: .inProgress,
            rating: 3,
            bookmarkCount: 0
        )
        let epOld = ListeningRecapTrackInput(
            trackID: UUID(),
            title: "Archive Ep",
            showKey: "album:old cast",
            showName: "Old Cast",
            duration: 3600,
            playCount: 1,
            lastPlayedAt: oldPlay,
            status: .played
        )

        let prefs = ListeningRecapPreferences(period: .last7Days, topShowLimit: 5, includeHighlightsInExport: true)
        let report = ListeningRecapBuilder.build(inputs: [ep1, ep2, epOld], preferences: prefs, now: now, calendar: utcCalendar)

        XCTAssertEqual(report.uniqueEpisodesCount, 2)
        XCTAssertEqual(report.completedEpisodesCount, 1)
        XCTAssertEqual(report.totalPlays, 3)
        XCTAssertEqual(report.estimatedListeningSeconds, 4800)
        XCTAssertEqual(report.averageEpisodeSeconds, 1500)
        XCTAssertEqual(report.completionRate, 0.5, accuracy: 0.001)
        XCTAssertEqual(report.activeDayCount, 2)
        XCTAssertEqual(report.preferredTimeOfDay, .morning)
        XCTAssertEqual(report.topShows.map(\.showName), ["Daily News", "Tech Talk"])
        XCTAssertEqual(report.topShows.first?.shareFraction ?? 0, 0.75, accuracy: 0.001)
        XCTAssertEqual(report.highlights.map(\.trackID), [ep1.trackID])

        let allTimePrefs = ListeningRecapPreferences(period: .allTime, topShowLimit: 2)
        let allTime = ListeningRecapBuilder.build(inputs: [ep1, ep2, epOld], preferences: allTimePrefs, now: now, calendar: utcCalendar)
        XCTAssertEqual(allTime.uniqueEpisodesCount, 3)
        XCTAssertEqual(allTime.topShows.count, 2)
    }

    func testExportMarkdownIncludesAndOmitsHighlightsAccordingToFlag() {
        let now = makeDate(year: 2026, month: 12, day: 26, hour: 10)
        let ep = ListeningRecapTrackInput(
            trackID: UUID(),
            title: "Star Episode",
            showKey: "album:daily",
            showName: "Daily",
            duration: 1800,
            playCount: 1,
            lastPlayedAt: now,
            status: .played,
            rating: 5,
            bookmarkCount: 1
        )
        let report = ListeningRecapBuilder.build(inputs: [ep], preferences: .standard, now: now, calendar: utcCalendar)
        let withHighlights = ListeningRecapBuilder.exportMarkdown(report: report, includeHighlights: true)
        XCTAssertTrue(withHighlights.contains("## Top Shows"))
        XCTAssertTrue(withHighlights.contains("## Highlights"))
        XCTAssertTrue(withHighlights.contains("Star Episode"))

        let withoutHighlights = ListeningRecapBuilder.exportMarkdown(report: report, includeHighlights: false)
        XCTAssertFalse(withoutHighlights.contains("## Highlights"))
    }

    func testPreferencesDecodeClampsLimitAndFileStorePersists() throws {
        let json = """
        {"period": "thisMonth", "topShowLimit": 999, "includeHighlightsInExport": false}
        """
        let decoded = try JSONDecoder().decode(ListeningRecapPreferences.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.period, .thisMonth)
        XCTAssertEqual(decoded.topShowLimit, ListeningRecapBuilder.maximumTopShowLimit)
        XCTAssertFalse(decoded.includeHighlightsInExport)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("library.json")
        try Data("{\"version\": 1, \"tracks\": []}".utf8).write(to: fileURL)

        let store = FileLibraryStore(fileURL: fileURL)
        XCTAssertEqual(store.loadListeningRecapPreferences(), .standard)
        store.saveListeningRecapPreferences(decoded)

        let reloaded = FileLibraryStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.loadListeningRecapPreferences(), decoded)
    }
}
