import XCTest
@testable import AudioPlayerCore

final class ListeningSessionMixTests: XCTestCase {
    func testRoundRobinDiversityAndPerShowCapAreRespected() {
        let a1 = SessionMixTrackInput(trackID: UUID(), title: "A1", showKey: "a", showName: "Show A", duration: 600)
        let a2 = SessionMixTrackInput(trackID: UUID(), title: "A2", showKey: "a", showName: "Show A", duration: 600)
        let b1 = SessionMixTrackInput(trackID: UUID(), title: "B1", showKey: "b", showName: "Show B", duration: 600)
        let c1 = SessionMixTrackInput(trackID: UUID(), title: "C1", showKey: "c", showName: "Show C", duration: 600)
        let played = SessionMixTrackInput(trackID: UUID(), title: "Played", showKey: "d", showName: "Show D", duration: 600, status: .played)
        let hidden = SessionMixTrackInput(trackID: UUID(), title: "Hidden", showKey: "e", showName: "Show E", duration: 600, isHidden: true)

        let template = SessionMixTemplate(
            name: "Commute",
            targetMinutes: 30,
            maxEpisodesPerShow: 1,
            pace: .quickWins,
            inProgressFirst: false,
            boostPriorityShows: false,
            usePlaybackSpeed: false,
            allowOverageMinutes: 0
        )

        let plan = ListeningSessionMixGenerator.generate(
            inputs: [a1, a2, b1, c1, played, hidden],
            template: template
        )

        XCTAssertEqual(plan.items.count, 3)
        XCTAssertEqual(plan.uniqueShowCount, 3)
        XCTAssertEqual(plan.totalEffectiveDuration, 1800)
        XCTAssertFalse(plan.trackIDs.contains(a2.trackID))
        XCTAssertFalse(plan.trackIDs.contains(played.trackID))
        XCTAssertFalse(plan.trackIDs.contains(hidden.trackID))
    }

    func testPlaybackSpeedAwareDurationAllowsFasterShowsToFit() {
        let fastEp = SessionMixTrackInput(
            trackID: UUID(),
            title: "Fast 40m at 2x",
            showKey: "fast",
            showName: "Fast Show",
            duration: 2400,
            playbackRate: 2.0
        )
        let templateSpeed = SessionMixTemplate(
            name: "Quick",
            targetMinutes: 20,
            maxEpisodesPerShow: 1,
            pace: .quickWins,
            usePlaybackSpeed: true,
            allowOverageMinutes: 0
        )
        let planSpeed = ListeningSessionMixGenerator.generate(inputs: [fastEp], template: templateSpeed)
        XCTAssertEqual(planSpeed.trackIDs, [fastEp.trackID])
        XCTAssertEqual(planSpeed.totalEffectiveDuration, 1200, accuracy: 0.1)

        var templateRaw = templateSpeed
        templateRaw.usePlaybackSpeed = false
        let planRaw = ListeningSessionMixGenerator.generate(inputs: [fastEp], template: templateRaw)
        XCTAssertTrue(planRaw.items.isEmpty)
    }

    func testInProgressPriorityLockAndExcludeOverridesWork() {
        let inProg = SessionMixTrackInput(trackID: UUID(), title: "Resume Me", showKey: "s1", showName: "Show 1", duration: 600, status: .inProgress)
        let highPrio = SessionMixTrackInput(trackID: UUID(), title: "Must Listen", showKey: "s2", showName: "Show 2", duration: 600, priorityTier: .high)
        let locked = SessionMixTrackInput(trackID: UUID(), title: "Pinned Pick", showKey: "s3", showName: "Show 3", duration: 600, priorityTier: .low)
        let excluded = SessionMixTrackInput(trackID: UUID(), title: "Skip Me", showKey: "s4", showName: "Show 4", duration: 600, priorityTier: .high)

        let template = SessionMixTemplate(
            name: "Mix",
            targetMinutes: 30,
            maxEpisodesPerShow: 1,
            pace: .balanced,
            inProgressFirst: true,
            boostPriorityShows: true,
            allowOverageMinutes: 0
        )
        let plan = ListeningSessionMixGenerator.generate(
            inputs: [excluded, highPrio, inProg, locked],
            template: template,
            lockedTrackIDs: [locked.trackID],
            excludedTrackIDs: [excluded.trackID]
        )

        XCTAssertEqual(plan.trackIDs, [locked.trackID, inProg.trackID, highPrio.trackID])
        XCTAssertTrue(plan.items[0].isLocked)
        let markdown = ListeningSessionMixGenerator.exportMarkdown(plan: plan, template: template)
        XCTAssertTrue(markdown.contains("# Session Mix: Mix"))
        XCTAssertTrue(markdown.contains("[Locked]"))
    }

    func testTemplatePersistenceAndSnapshotBackwardCompatibility() throws {
        let emptyDecoded = try JSONDecoder().decode(SessionMixPreferences.self, from: Data("{}".utf8))
        XCTAssertEqual(emptyDecoded.templates.count, SessionMixTemplate.builtInDefaults.count)

        let custom = SessionMixTemplate(name: "Gym 45", targetMinutes: 45, maxEpisodesPerShow: 2, pace: .deepDives)
        let updated = ListeningSessionMixGenerator.upsertTemplate(custom, in: .standard)
        XCTAssertEqual(updated.activeTemplate.id, custom.id)
        let afterDelete = ListeningSessionMixGenerator.deleteTemplate(id: custom.id, in: updated)
        XCTAssertFalse(afterDelete.templates.contains { $0.id == custom.id })

        let track = AudioTrack(url: URL(fileURLWithPath: "/tmp/sm.mp3"), title: "SM", album: "Show", duration: 600, kind: .podcast)
        let snapshot = LibrarySnapshot(tracks: [track])
        let data = try JSONEncoder().encode(snapshot)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        json.removeValue(forKey: "sessionMixPreferences")
        let stripped = try JSONSerialization.data(withJSONObject: json)
        let decoded = try JSONDecoder().decode(LibrarySnapshot.self, from: stripped)
        XCTAssertEqual(decoded.sessionMixPreferences, .standard)
    }
}
