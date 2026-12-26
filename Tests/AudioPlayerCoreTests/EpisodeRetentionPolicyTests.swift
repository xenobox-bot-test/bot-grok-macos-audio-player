import XCTest
@testable import AudioPlayerCore

final class EpisodeRetentionPolicyTests: XCTestCase {
    func testEvaluatesPlayedAgeLimitAndMaxEpisodesWithProtections() {
        let now = Date(timeIntervalSince1970: 1_750_000_000)
        let oldPlayedDate = now.addingTimeInterval(-40 * 86_400)
        let recentPlayedDate = now.addingTimeInterval(-5 * 86_400)

        let ep1Old = EpisodeRetentionTrackInput(
            trackID: UUID(),
            title: "Ep 1 Old",
            showKey: "show-a",
            showName: "Show A",
            duration: 1800,
            status: .played,
            lastPlayedAt: oldPlayedDate,
            libraryOrderIndex: 0
        )
        let ep2Pinned = EpisodeRetentionTrackInput(
            trackID: UUID(),
            title: "Ep 2 Pinned",
            showKey: "show-a",
            showName: "Show A",
            duration: 1200,
            status: .played,
            lastPlayedAt: oldPlayedDate,
            libraryOrderIndex: 1,
            isPinned: true
        )
        let ep3Bookmarked = EpisodeRetentionTrackInput(
            trackID: UUID(),
            title: "Ep 3 Bookmarked",
            showKey: "show-a",
            showName: "Show A",
            duration: 1200,
            status: .unplayed,
            libraryOrderIndex: 2,
            bookmarkCount: 2
        )
        let ep4HighRated = EpisodeRetentionTrackInput(
            trackID: UUID(),
            title: "Ep 4 Rated",
            showKey: "show-a",
            showName: "Show A",
            duration: 1200,
            status: .played,
            lastPlayedAt: oldPlayedDate,
            libraryOrderIndex: 3,
            ratingStars: 5
        )
        let ep5InProgress = EpisodeRetentionTrackInput(
            trackID: UUID(),
            title: "Ep 5 Progress",
            showKey: "show-a",
            showName: "Show A",
            duration: 1200,
            status: .inProgress,
            libraryOrderIndex: 4
        )
        let ep6Newest = EpisodeRetentionTrackInput(
            trackID: UUID(),
            title: "Ep 6 Newest",
            showKey: "show-a",
            showName: "Show A",
            duration: 1200,
            status: .played,
            lastPlayedAt: recentPlayedDate,
            libraryOrderIndex: 5
        )

        let preferences = EpisodeRetentionPreferences(
            defaultMaxEpisodes: .keep1,
            defaultPlayedAgeLimit: .days30,
            archiveAction: .hideFromLibrary,
            protectPinned: true,
            protectBookmarked: true,
            protectHighRated: true,
            protectInProgress: true
        )

        let report = EpisodeRetentionEvaluator.evaluate(
            inputs: [ep1Old, ep2Pinned, ep3Bookmarked, ep4HighRated, ep5InProgress, ep6Newest],
            preferences: preferences,
            now: now
        )

        XCTAssertEqual(report.totalEpisodes, 6)
        XCTAssertEqual(report.candidates.map(\.trackID), [ep1Old.trackID])
        XCTAssertEqual(report.candidates.first?.reason, .both)
        XCTAssertEqual(report.candidates.first?.daysSincePlayed, 40)
        XCTAssertEqual(report.protectedEntries.count, 4)
        XCTAssertTrue(report.protectedEntries.contains { $0.trackID == ep2Pinned.trackID && $0.reasons.contains(.pinned) })
        XCTAssertTrue(report.protectedEntries.contains { $0.trackID == ep3Bookmarked.trackID && $0.reasons.contains(.bookmarked) })
        XCTAssertTrue(report.protectedEntries.contains { $0.trackID == ep4HighRated.trackID && $0.reasons.contains(.highRated) })
        XCTAssertTrue(report.protectedEntries.contains { $0.trackID == ep5InProgress.trackID && $0.reasons.contains(.inProgress) })
    }

    func testCurrentlyPlayingIsAlwaysProtectedAndHiddenSkippedForHideAction() {
        let now = Date(timeIntervalSince1970: 1_750_000_000)
        let oldPlayed = now.addingTimeInterval(-60 * 86_400)
        let playing = EpisodeRetentionTrackInput(
            trackID: UUID(),
            title: "Playing Now",
            showKey: "show-a",
            showName: "Show A",
            duration: 900,
            status: .played,
            lastPlayedAt: oldPlayed,
            libraryOrderIndex: 0,
            isCurrentlyPlaying: true
        )
        let alreadyHidden = EpisodeRetentionTrackInput(
            trackID: UUID(),
            title: "Already Hidden",
            showKey: "show-a",
            showName: "Show A",
            duration: 900,
            status: .played,
            lastPlayedAt: oldPlayed,
            libraryOrderIndex: 1,
            isHidden: true
        )

        let hidePrefs = EpisodeRetentionPreferences(
            defaultMaxEpisodes: .unlimited,
            defaultPlayedAgeLimit: .days7,
            archiveAction: .hideFromLibrary,
            protectPinned: false,
            protectBookmarked: false,
            protectHighRated: false,
            protectInProgress: false
        )
        let hideReport = EpisodeRetentionEvaluator.evaluate(inputs: [playing, alreadyHidden], preferences: hidePrefs, now: now)
        XCTAssertEqual(hideReport.totalEpisodes, 1)
        XCTAssertTrue(hideReport.candidates.isEmpty)
        XCTAssertEqual(hideReport.protectedEntries.first?.reasons, [.currentlyPlaying])

        var removePrefs = hidePrefs
        removePrefs.archiveAction = .removeFromLibrary
        let removeReport = EpisodeRetentionEvaluator.evaluate(inputs: [playing, alreadyHidden], preferences: removePrefs, now: now)
        XCTAssertEqual(removeReport.totalEpisodes, 2)
        XCTAssertEqual(removeReport.candidates.map(\.trackID), [alreadyHidden.trackID])
    }

    func testPerShowCustomRuleAndExemptShowOverrideDefaults() {
        let now = Date(timeIntervalSince1970: 1_750_000_000)
        let oldPlayed = now.addingTimeInterval(-45 * 86_400)
        let newsOld = EpisodeRetentionTrackInput(
            trackID: UUID(),
            title: "News 1",
            showKey: "news",
            showName: "Daily News",
            duration: 600,
            status: .unplayed,
            libraryOrderIndex: 0
        )
        let newsNew = EpisodeRetentionTrackInput(
            trackID: UUID(),
            title: "News 2",
            showKey: "news",
            showName: "Daily News",
            duration: 600,
            status: .unplayed,
            libraryOrderIndex: 1
        )
        let historyOld = EpisodeRetentionTrackInput(
            trackID: UUID(),
            title: "History 1",
            showKey: "history",
            showName: "History Show",
            duration: 3600,
            status: .played,
            lastPlayedAt: oldPlayed,
            libraryOrderIndex: 0
        )

        var prefs = EpisodeRetentionPreferences(defaultMaxEpisodes: .unlimited, defaultPlayedAgeLimit: .days30)
        prefs = EpisodeRetentionEvaluator.upsertRule(
            ShowRetentionRule(showKey: "news", showName: "Daily News", maxEpisodes: .keep1, playedAgeLimit: .never, exemptFromGlobalPolicy: false),
            in: prefs
        )
        prefs = EpisodeRetentionEvaluator.upsertRule(
            ShowRetentionRule(showKey: "history", showName: "History Show", maxEpisodes: .unlimited, playedAgeLimit: .never, exemptFromGlobalPolicy: true),
            in: prefs
        )

        let report = EpisodeRetentionEvaluator.evaluate(inputs: [newsOld, newsNew, historyOld], preferences: prefs, now: now)
        XCTAssertEqual(report.candidates.map(\.trackID), [newsOld.trackID])
        XCTAssertEqual(report.protectedEntries.map(\.trackID), [historyOld.trackID])
        XCTAssertEqual(report.protectedEntries.first?.reasons, [.showExempt])

        let markdown = EpisodeRetentionEvaluator.exportMarkdown(report: report, preferences: prefs)
        XCTAssertTrue(markdown.contains("# Episode Retention Audit"))
        XCTAssertTrue(markdown.contains("Daily News"))
        XCTAssertTrue(markdown.contains("Exempt"))
    }

    func testPreferencesCodableBackwardCompatibilityAndRuleNormalization() throws {
        let legacyJSON = Data("{}".utf8)
        let decoded = try JSONDecoder().decode(EpisodeRetentionPreferences.self, from: legacyJSON)
        XCTAssertEqual(decoded, .standard)

        let duplicateRules = [
            ShowRetentionRule(showKey: "show-a", showName: "Show A", maxEpisodes: .keep3),
            ShowRetentionRule(showKey: "  ", showName: "Blank", maxEpisodes: .keep1),
            ShowRetentionRule(showKey: "show-a", showName: "Show A Updated", maxEpisodes: .keep5, exemptFromGlobalPolicy: true)
        ]
        let prefs = EpisodeRetentionPreferences(showRules: duplicateRules)
        XCTAssertEqual(prefs.showRules.count, 1)
        XCTAssertEqual(prefs.showRules.first?.maxEpisodes, .keep5)
        XCTAssertEqual(prefs.showRules.first?.exemptFromGlobalPolicy, true)

        let encoded = try JSONEncoder().encode(prefs)
        let roundTripped = try JSONDecoder().decode(EpisodeRetentionPreferences.self, from: encoded)
        XCTAssertEqual(roundTripped, prefs)
    }

    func testLibrarySnapshotDecodesMissingRetentionPreferencesAsStandard() throws {
        let track = AudioTrack(url: URL(fileURLWithPath: "/tmp/ret-ep.mp3"), title: "Ret Ep", album: "Show", duration: 600, kind: .podcast)
        let snapshot = LibrarySnapshot(tracks: [track])
        let data = try JSONEncoder().encode(snapshot)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json.removeValue(forKey: "retentionPreferences")
        let stripped = try JSONSerialization.data(withJSONObject: json)
        let decoded = try JSONDecoder().decode(LibrarySnapshot.self, from: stripped)
        XCTAssertEqual(decoded.retentionPreferences, .standard)
    }
}
