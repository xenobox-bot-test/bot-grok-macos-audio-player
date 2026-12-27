import Foundation
import XCTest
@testable import AudioPlayerCore

final class ReviewNotesAuditTests: XCTestCase {
    private func makeState() -> (ReviewReplayState, UUID, UUID, UUID) {
        let trackID = UUID()
        let source = PodcastGlossarySource(
            trackID: trackID,
            episodeTitle: "Swift Podcast",
            show: "Swift Talk",
            timestamp: 10
        )
        var healthy = ReviewReplayClip(
            title: "Structured Concurrency",
            source: source,
            notes: "Tasks inherit cancellation cleanly.",
            impact: 5,
            start: 10,
            end: 55
        )
        healthy.playCount = 2
        healthy.status = .completed
        healthy.tags = ["swift"]

        let shortUnannotated = ReviewReplayClip(
            title: "Quick Aside",
            source: source,
            notes: "",
            impact: nil,
            start: 60,
            end: 64
        )

        var longUntagged = ReviewReplayClip(
            title: "Full Architecture Deep Dive",
            source: source,
            notes: "Important section on module boundaries.",
            impact: 4,
            start: 100,
            end: 500
        )
        longUntagged.playCount = 1
        longUntagged.status = .inProgress

        let playlist = ReviewReplayPlaylist(
            title: "Weekly Review",
            clips: [healthy, shortUnannotated, longUntagged],
            createdAt: Date(timeIntervalSince1970: 1_800_000_000)
        )
        var state = ReviewReplayState()
        state.playlists = [playlist]
        state.selectedID = playlist.id
        var cues = ReviewMemoryCueState()
        cues.cues = [
            ReviewMemoryCue(
                key: ReviewRecallKey(healthy),
                text: "What do child tasks inherit?",
                updatedAt: Date(timeIntervalSince1970: 1_800_000_000)
            )
        ]
        state.memoryCues = cues
        return (state, playlist.id, shortUnannotated.id, longUntagged.id)
    }

    func testAuditDetectsAllIssueKindsAndCalculatesHealthScore() {
        let (state, _, _, _) = makeState()
        let report = state.auditReport()

        XCTAssertEqual(report.totalClips, 3)
        XCTAssertEqual(report.healthyClips, 1)
        XCTAssertEqual(report.flaggedClips, 2)
        XCTAssertEqual(report.healthScore, 33)

        let counts = Dictionary(uniqueKeysWithValues: report.summaries.map { ($0.kind, $0.count) })
        XCTAssertEqual(counts[.missingNotes], 1)
        XCTAssertEqual(counts[.missingCue], 2)
        XCTAssertEqual(counts[.untagged], 2)
        XCTAssertEqual(counts[.tooShort], 1)
        XCTAssertEqual(counts[.tooLong], 1)
        XCTAssertEqual(counts[.unratedImpact], 1)
        XCTAssertEqual(counts[.neverPlayed], 1)
        XCTAssertEqual(report.warningCount, 3)
        XCTAssertEqual(report.suggestionCount, 6)
    }

    func testAuditPreferencesValidationAndPersistence() throws {
        var (state, _, _, _) = makeState()

        var badRange = ReviewAuditPreferences(minimumClipSeconds: 2, maximumClipSeconds: 300)
        XCTAssertThrowsError(try state.saveAuditPreferences(badRange))

        badRange = ReviewAuditPreferences(minimumClipSeconds: 100, maximumClipSeconds: 90)
        XCTAssertThrowsError(try state.saveAuditPreferences(badRange))

        let custom = ReviewAuditPreferences(
            minimumClipSeconds: 5,
            maximumClipSeconds: 450,
            disabledKinds: [.neverPlayed, .missingCue]
        )
        try state.saveAuditPreferences(custom)
        let normalized = ReviewAuditPreferences(
            minimumClipSeconds: 5,
            maximumClipSeconds: 450,
            disabledKinds: [.missingCue, .neverPlayed]
        )
        XCTAssertEqual(state.effectiveAuditPreferences, normalized)

        let encoded = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(ReviewReplayState.self, from: encoded)
        XCTAssertEqual(decoded.effectiveAuditPreferences, normalized)

        let report = decoded.auditReport()
        let kinds = Set(report.findings.map(\.kind))
        XCTAssertFalse(kinds.contains(.neverPlayed))
        XCTAssertFalse(kinds.contains(.missingCue))
        XCTAssertFalse(kinds.contains(.tooLong))
    }

    func testRemediationsUpdateImpactTagsAndCreateDeduplicatedPlaylist() throws {
        var (state, playlistID, shortID, longID) = makeState()
        let shortLoc = ReviewAnnotationLocation(playlistID: playlistID, clipID: shortID)
        let longLoc = ReviewAnnotationLocation(playlistID: playlistID, clipID: longID)

        let ratedCount = try state.applyAuditDefaultImpact(3, to: [shortLoc, longLoc])
        XCTAssertEqual(ratedCount, 1)
        XCTAssertEqual(state.playlists[0].clips[1].impact, 3)
        XCTAssertEqual(state.playlists[0].clips[2].impact, 4)

        let taggedCount = try state.applyAuditTriageTag("Needs-Review", to: [shortLoc, longLoc])
        XCTAssertEqual(taggedCount, 2)
        XCTAssertEqual(state.playlists[0].clips[1].clipTags, ["needs-review"])
        XCTAssertEqual(state.playlists[0].clips[2].clipTags, ["needs-review"])

        let report = state.auditReport()
        let createdID = try state.createAuditCleanupPlaylist(
            title: "Fix Queue",
            from: report.findings,
            at: Date(timeIntervalSince1970: 1_800_000_100)
        )
        let created = try XCTUnwrap(state.playlists.first(where: { $0.id == createdID }))
        XCTAssertEqual(created.title, "Fix Queue")
        XCTAssertEqual(created.clips.count, 2)
    }

    func testEmptyLibraryHealthScoreIsHundred() {
        let state = ReviewReplayState()
        let report = state.auditReport()
        XCTAssertEqual(report.totalClips, 0)
        XCTAssertEqual(report.healthScore, 100)
        XCTAssertTrue(report.findings.isEmpty)
    }
}
