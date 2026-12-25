import XCTest
@testable import AudioPlayerCore

@MainActor
final class EpisodeSpeedOverrideTests: XCTestCase {
    private let first = UUID()
    private let second = UUID()

    func testNormalizeDropsDuplicateTracksAndKeepsTheFirst() {
        let normalized = EpisodeSpeedOverrideLog.normalized([
            EpisodeSpeedOverride(trackID: first, rate: 1.5),
            EpisodeSpeedOverride(trackID: first, rate: 0.75),
            EpisodeSpeedOverride(trackID: second, rate: 1.25)
        ])
        XCTAssertEqual(normalized.map(\.trackID), [first, second])
        XCTAssertEqual(normalized.map(\.rate), [1.5, 1.25])
    }

    func testSettingReplacesAnExistingOverrideAndClampsStoredRates() {
        var overrides = EpisodeSpeedOverrideLog.setting(1.5, for: first, in: [])
        overrides = EpisodeSpeedOverrideLog.setting(1.75, for: first, in: overrides)
        XCTAssertEqual(overrides.count, 1)
        XCTAssertEqual(EpisodeSpeedOverrideLog.rate(for: first, in: overrides), PlaybackRate(1.75))
        XCTAssertNil(EpisodeSpeedOverrideLog.rate(for: second, in: overrides))
        XCTAssertEqual(EpisodeSpeedOverride(trackID: second, rate: 3).rate, 2)
        XCTAssertEqual(EpisodeSpeedOverrideLog.removing(trackID: first, from: overrides), [])
        XCTAssertEqual(EpisodeSpeedOverrideLog.keeping(trackIDs: [second], in: overrides), [])
    }

    func testRateValidationAcceptsOnlyTheSupportedRange() {
        XCTAssertTrue(EpisodeSpeedOverrideLog.isValid(0.5))
        XCTAssertTrue(EpisodeSpeedOverrideLog.isValid(2))
        XCTAssertFalse(EpisodeSpeedOverrideLog.isValid(0.25))
        XCTAssertFalse(EpisodeSpeedOverrideLog.isValid(2.5))
        XCTAssertFalse(EpisodeSpeedOverrideLog.isValid(.nan))
        XCTAssertFalse(EpisodeSpeedOverrideLog.isValid(.infinity))
    }

    func testRowsSkipMissingTracksSortByTitleAndSearchShows() {
        let alpha = AudioTrack(id: first, url: URL(fileURLWithPath: "/lib/b.mp3"), title: "Beta Episode", album: "Daily News", duration: 60, kind: .podcast)
        let beta = AudioTrack(id: second, url: URL(fileURLWithPath: "/lib/a.mp3"), title: "Alpha Episode", album: "Tech Talk", duration: 60, kind: .podcast)
        let rows = EpisodeSpeedOverrideLog.rows(
            overrides: [
                EpisodeSpeedOverride(trackID: first, rate: 1.5),
                EpisodeSpeedOverride(trackID: second, rate: 0.75),
                EpisodeSpeedOverride(trackID: UUID(), rate: 2)
            ],
            tracks: [alpha, beta],
            title: { $0.title },
            showRate: { $0.id == first ? 1.25 : nil }
        )
        XCTAssertEqual(rows.map(\.title), ["Alpha Episode", "Beta Episode"])
        XCTAssertEqual(rows[1].showRate, 1.25)
        XCTAssertEqual(EpisodeSpeedOverrideLog.detailText(for: rows[1]), "Daily News, Plays at 1.5x, show remembers 1.25x")
        XCTAssertEqual(EpisodeSpeedOverrideLog.detailText(for: rows[0]), "Tech Talk, Plays at 0.75x")
        XCTAssertEqual(EpisodeSpeedOverrideLog.matching(search: "daily", in: rows).map(\.title), ["Beta Episode"])
        XCTAssertEqual(EpisodeSpeedOverrideLog.matching(search: "  ", in: rows).count, 2)
        XCTAssertEqual(EpisodeSpeedOverrideLog.summaryText(count: 0), "No episode speeds")
        XCTAssertEqual(EpisodeSpeedOverrideLog.summaryText(count: 1), "1 episode speed")
        XCTAssertEqual(EpisodeSpeedOverrideLog.summaryText(count: 3), "3 episode speeds")
        XCTAssertEqual(EpisodeSpeedOverrideLog.savedStatusText(title: "Beta Episode", rate: 1.5), "Saved 1.5x for Beta Episode only")
    }

    func testDecodingRejectsBrokenRatesAndKeepsValidOverrides() throws {
        let decoded = try JSONDecoder().decode([EpisodeSpeedOverride].self, from: Data("[{\"trackID\": \"\(first.uuidString)\", \"rate\": 1.5}]".utf8))
        XCTAssertEqual(decoded.first?.rate, 1.5)
        XCTAssertThrowsError(try JSONDecoder().decode(EpisodeSpeedOverride.self, from: Data("{\"trackID\": \"\(second.uuidString)\", \"rate\": -1}".utf8)))
    }

    func testStoresKeepEpisodeSpeedsAndSkipBrokenEntries() throws {
        let memory = InMemoryLibraryStore()
        memory.saveEpisodeSpeedOverrides([EpisodeSpeedOverride(trackID: first, rate: 1.5)])
        memory.saveAllBookmarksPreferences(AllBookmarksPreferences(sort: .title, showsOnlyWithNotes: false))
        XCTAssertEqual(memory.loadEpisodeSpeedOverrides().map(\.rate), [1.5])
        XCTAssertEqual(memory.loadAllBookmarksPreferences().sort, .title)

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("episode-speed-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        let file = FileLibraryStore(fileURL: url)
        XCTAssertTrue(file.loadEpisodeSpeedOverrides().isEmpty)
        file.saveWeeklyListeningTargetPreferences(WeeklyListeningTargetPreferences(targetMinutes: 120))
        file.saveEpisodeSpeedOverrides([
            EpisodeSpeedOverride(trackID: first, rate: 1.25),
            EpisodeSpeedOverride(trackID: second, rate: 0.75)
        ])
        let reloaded = FileLibraryStore(fileURL: url)
        XCTAssertEqual(Set(reloaded.loadEpisodeSpeedOverrides().map(\.trackID)), [first, second])
        XCTAssertEqual(reloaded.loadWeeklyListeningTargetPreferences().targetMinutes, 120)

        let broken = """
        {"version": 1, "tracks": [], "episodeSpeedOverrides": [{"trackID": "\(first.uuidString)", "rate": 1.5}, {"trackID": "bad"}, "junk", {"trackID": "\(second.uuidString)", "rate": 0.75}]}
        """
        try Data(broken.utf8).write(to: url)
        let recovered = FileLibraryStore(fileURL: url).loadEpisodeSpeedOverrides()
        XCTAssertEqual(recovered.map(\.trackID), [first, second])
    }
}
