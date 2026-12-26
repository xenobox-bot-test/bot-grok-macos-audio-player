import XCTest
@testable import AudioPlayerCore

final class ShowCadenceAnalyzerTests: XCTestCase {
    func testDetectsCadenceGrowingBacklogCatchUpAndOverdueShows() {
        let now = Date(timeIntervalSince1970: 1_750_000_000)

        let weeklyDates = [
            now.addingTimeInterval(-17 * 86_400),
            now.addingTimeInterval(-10 * 86_400),
            now.addingTimeInterval(-3 * 86_400)
        ]
        let growingShow = weeklyDates.enumerated().map { idx, date in
            ShowCadenceTrackInput(
                trackID: UUID(),
                title: "Weekly \(idx + 1)",
                showKey: "weekly",
                showName: "Weekly Tech",
                duration: 3600,
                status: .unplayed,
                releaseDate: date,
                libraryOrderIndex: idx
            )
        }

        let dailyDates = [
            now.addingTimeInterval(-3 * 86_400),
            now.addingTimeInterval(-2 * 86_400),
            now.addingTimeInterval(-1 * 86_400)
        ]
        let shrinkingShow = [
            ShowCadenceTrackInput(
                trackID: UUID(),
                title: "Daily 1",
                showKey: "daily",
                showName: "Daily Brief",
                duration: 600,
                status: .played,
                releaseDate: dailyDates[0],
                lastPlayedAt: now.addingTimeInterval(-2 * 86_400),
                libraryOrderIndex: 0
            ),
            ShowCadenceTrackInput(
                trackID: UUID(),
                title: "Daily 2",
                showKey: "daily",
                showName: "Daily Brief",
                duration: 600,
                status: .played,
                releaseDate: dailyDates[1],
                lastPlayedAt: now.addingTimeInterval(-1 * 86_400),
                libraryOrderIndex: 1
            ),
            ShowCadenceTrackInput(
                trackID: UUID(),
                title: "Daily 3",
                showKey: "daily",
                showName: "Daily Brief",
                duration: 600,
                status: .unplayed,
                releaseDate: dailyDates[2],
                libraryOrderIndex: 2
            )
        ]

        let silentShow = [
            ShowCadenceTrackInput(
                trackID: UUID(),
                title: "Silent 1",
                showKey: "silent",
                showName: "Silent Pod",
                duration: 1800,
                status: .played,
                releaseDate: now.addingTimeInterval(-37 * 86_400),
                libraryOrderIndex: 0
            ),
            ShowCadenceTrackInput(
                trackID: UUID(),
                title: "Silent 2",
                showKey: "silent",
                showName: "Silent Pod",
                duration: 1800,
                status: .unplayed,
                releaseDate: now.addingTimeInterval(-30 * 86_400),
                libraryOrderIndex: 1
            )
        ]

        let prefs = ShowCadencePreferences(lookbackWeeks: 1, overdueMultiplier: 2.0)
        let report = ShowCadenceAnalyzer.analyze(
            inputs: growingShow + shrinkingShow + silentShow,
            preferences: prefs,
            now: now
        )

        let weeklyEntry = report.entries.first { $0.showKey == "weekly" }
        XCTAssertEqual(weeklyEntry?.detectedCadence, .weekly)
        XCTAssertEqual(weeklyEntry?.health, .growing)
        XCTAssertEqual(weeklyEntry?.incomingMinutesPerWeek ?? 0, 60, accuracy: 0.1)
        XCTAssertEqual(weeklyEntry?.oldestUnplayedTrackID, growingShow[0].trackID)

        let silentEntry = report.entries.first { $0.showKey == "silent" }
        XCTAssertEqual(silentEntry?.detectedCadence, .weekly)
        XCTAssertEqual(silentEntry?.health, .overdue)
        XCTAssertEqual(silentEntry?.daysSinceLatestEpisode, 30)

        let dailyEntry = report.entries.first { $0.showKey == "daily" }
        XCTAssertEqual(dailyEntry?.detectedCadence, .daily)
        XCTAssertEqual(report.growingShowCount, 2)
        XCTAssertEqual(report.overdueShowCount, 1)
    }

    func testProjectedCatchUpDaysAndHiatusOverrideWork() {
        let now = Date(timeIntervalSince1970: 1_750_000_000)
        let inputs = [
            ShowCadenceTrackInput(
                trackID: UUID(),
                title: "Played 1",
                showKey: "catchup",
                showName: "Catch Up Show",
                duration: 3600,
                status: .played,
                releaseDate: now.addingTimeInterval(-14 * 86_400),
                lastPlayedAt: now.addingTimeInterval(-2 * 86_400),
                libraryOrderIndex: 0
            ),
            ShowCadenceTrackInput(
                trackID: UUID(),
                title: "Played 2",
                showKey: "catchup",
                showName: "Catch Up Show",
                duration: 3600,
                status: .played,
                releaseDate: now.addingTimeInterval(-7 * 86_400),
                lastPlayedAt: now.addingTimeInterval(-1 * 86_400),
                libraryOrderIndex: 1
            ),
            ShowCadenceTrackInput(
                trackID: UUID(),
                title: "Unplayed 1",
                showKey: "catchup",
                showName: "Catch Up Show",
                duration: 3600,
                status: .unplayed,
                releaseDate: now.addingTimeInterval(-1 * 86_400),
                libraryOrderIndex: 2
            )
        ]

        let prefs = ShowCadencePreferences(lookbackWeeks: 1)
        let report = ShowCadenceAnalyzer.analyze(inputs: inputs, preferences: prefs, now: now)
        let entry = report.entries.first
        XCTAssertEqual(entry?.health, .keepingUp)
        XCTAssertNotNil(entry?.projectedCatchUpDays)
        XCTAssertEqual(entry?.projectedCatchUpDays, 7)

        let hiatusPrefs = ShowCadenceAnalyzer.upsertOverride(
            ShowCadenceOverride(showKey: "catchup", showName: "Catch Up Show", cadenceOverride: .hiatus, isOnHiatus: true),
            in: prefs
        )
        let hiatusReport = ShowCadenceAnalyzer.analyze(inputs: inputs, preferences: hiatusPrefs, now: now)
        XCTAssertEqual(hiatusReport.entries.first?.health, .hiatus)
        XCTAssertEqual(hiatusReport.entries.first?.incomingMinutesPerWeek, 0)

        let markdown = ShowCadenceAnalyzer.exportMarkdown(report: hiatusReport, preferences: hiatusPrefs)
        XCTAssertTrue(markdown.contains("# Show Cadence & Backlog Forecast"))
        XCTAssertTrue(markdown.contains("On Hiatus"))
    }

    func testPreferencesCodableAndSnapshotBackwardCompatibility() throws {
        let decoded = try JSONDecoder().decode(ShowCadencePreferences.self, from: Data("{}".utf8))
        XCTAssertEqual(decoded, .standard)

        let track = AudioTrack(url: URL(fileURLWithPath: "/tmp/cad.mp3"), title: "Cad", album: "Show", duration: 600, kind: .podcast)
        let snapshot = LibrarySnapshot(tracks: [track])
        let data = try JSONEncoder().encode(snapshot)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json.removeValue(forKey: "showCadencePreferences")
        let stripped = try JSONSerialization.data(withJSONObject: json)
        let roundTripped = try JSONDecoder().decode(LibrarySnapshot.self, from: stripped)
        XCTAssertEqual(roundTripped.showCadencePreferences, .standard)
    }
}
