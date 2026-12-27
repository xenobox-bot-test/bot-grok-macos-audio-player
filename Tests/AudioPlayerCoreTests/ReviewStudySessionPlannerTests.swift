import Foundation
import XCTest
@testable import AudioPlayerCore

final class ReviewStudySessionPlannerTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeClip(
        _ title: String,
        trackID: UUID,
        episode: String,
        start: TimeInterval,
        end: TimeInterval,
        notes: String = "Note",
        impact: Int? = nil,
        status: ReviewReplayStatus = .pending
    ) -> ReviewReplayClip {
        var clip = ReviewReplayClip(
            title: title,
            source: PodcastGlossarySource(trackID: trackID, episodeTitle: episode, show: "Show", timestamp: start),
            notes: notes,
            start: start,
            end: end
        )
        clip.impact = impact
        clip.status = status
        return clip
    }

    func testPlannerHonorsBudgetSpeedRepetitionsEpisodeCapAndStrategies() throws {
        let trackA = UUID()
        let trackB = UUID()
        var state = ReviewReplayState()
        let c1 = makeClip("Long High", trackID: trackA, episode: "Episode A", start: 0, end: 120, impact: 5)
        let c2 = makeClip("Short Low", trackID: trackA, episode: "Episode A", start: 130, end: 170, impact: 2)
        let c3 = makeClip("Medium Due", trackID: trackB, episode: "Episode B", start: 0, end: 90, notes: "", impact: 4)
        let c4 = makeClip("Completed", trackID: trackB, episode: "Episode B", start: 100, end: 130, impact: 5, status: .completed)
        let playlist = ReviewReplayPlaylist(title: "Master", clips: [c1, c2, c3, c4], createdAt: now)
        state.playlists = [playlist]
        state.selectedID = playlist.id

        let dueSchedule = try ReviewRecallSchedule().dueNow(at: now.addingTimeInterval(-60))
        state.recallRecords = [ReviewRecallRecord(key: ReviewRecallKey(c3), schedule: dueSchedule)]
        var cues = ReviewMemoryCueState()
        cues.cues = [c1, c2].map { ReviewMemoryCue(key: ReviewRecallKey($0), text: "Remember this", updatedAt: now) }
        state.memoryCues = cues

        let duePlan = try state.planStudySession(
            preferences: ReviewStudySessionPreferences(budgetMinutes: 2, strategy: .dueFirst, playbackSpeed: 1.5, skipCompleted: true),
            at: now
        )
        XCTAssertEqual(duePlan.excludedCompleted, 1)
        XCTAssertEqual(duePlan.selected.first?.clip.title, "Medium Due")
        XCTAssertEqual(duePlan.dueCount, 1)
        XCTAssertEqual(duePlan.missingAnnotationCount, 1)
        XCTAssertLessThanOrEqual(duePlan.listeningDuration, 120.001)

        let balanced = try state.planStudySession(
            preferences: ReviewStudySessionPreferences(budgetMinutes: 10, strategy: .balancedEpisodes, maxClipsPerEpisode: 1, skipCompleted: true),
            at: now
        )
        XCTAssertEqual(balanced.selected.count, 2)
        XCTAssertEqual(balanced.uniqueEpisodeCount, 2)
        XCTAssertEqual(balanced.excludedByEpisodeCap, 1)

        let shortest = try state.planStudySession(
            preferences: ReviewStudySessionPreferences(budgetMinutes: 10, strategy: .shortestFirst, skipCompleted: true),
            at: now
        )
        XCTAssertEqual(shortest.selected.map(\.clip.title), ["Short Low", "Medium Due", "Long High"])
    }

    func testCreateStudySessionPlaylistPersistsPreferencesAndValidatesErrors() throws {
        let trackA = UUID()
        var state = ReviewReplayState()
        let clip = makeClip("Key Point", trackID: trackA, episode: "Episode A", start: 0, end: 120, impact: 5)
        let playlist = ReviewReplayPlaylist(title: "Library", clips: [clip], createdAt: now)
        state.playlists = [playlist]
        state.selectedID = playlist.id

        let prefs = ReviewStudySessionPreferences(budgetMinutes: 5, strategy: .highestImpact, playbackSpeed: 1.25, repetitions: 2)
        let plan = try state.planStudySession(preferences: prefs, at: now)
        let createdID = try state.createStudySessionPlaylist(title: "Commute Drill", plan: plan, preferences: prefs, at: now)

        let created = try XCTUnwrap(state.playlists.first { $0.id == createdID })
        XCTAssertEqual(created.title, "Commute Drill")
        XCTAssertEqual(created.speed, 1.25)
        XCTAssertEqual(created.repetitions, 2)
        XCTAssertEqual(state.selectedID, createdID)
        XCTAssertEqual(state.studySessionPreferences, prefs)
        XCTAssertNoThrow(try state.validate())

        let encoded = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(ReviewReplayState.self, from: encoded)
        XCTAssertEqual(decoded.studySessionPreferences, prefs)

        XCTAssertThrowsError(try ReviewStudySessionPreferences(budgetMinutes: 0).validate())
        XCTAssertThrowsError(try ReviewStudySessionPreferences(playbackSpeed: 3.0).validate())
        XCTAssertThrowsError(try ReviewStudySessionPreferences(repetitions: 6).validate())

        let emptyPlan = try state.planStudySession(
            preferences: ReviewStudySessionPreferences(budgetMinutes: 1, playbackSpeed: 1.0),
            at: now
        )
        XCTAssertTrue(emptyPlan.selected.isEmpty)
        XCTAssertThrowsError(try state.createStudySessionPlaylist(title: "Empty", plan: emptyPlan, preferences: prefs, at: now))
    }

    func testSkippingCompletedClipsKeepsPendingDuplicateAndUsesPlannedSpeed() throws {
        let track = UUID()
        var completed = makeClip("Completed", trackID: track, episode: "Episode", start: 0, end: 60, status: .completed)
        completed.speed = 0.5
        var pending = makeClip("Pending", trackID: track, episode: "Episode", start: 0, end: 60)
        pending.speed = 0.5
        let finished = makeClip("Finished", trackID: track, episode: "Episode", start: 100, end: 130, status: .completed)
        var finishedCopy = makeClip("Finished Copy", trackID: track, episode: "Episode", start: 100, end: 130, status: .completed)
        finishedCopy.notes = "Another note"
        let first = ReviewReplayPlaylist(title: "First", clips: [completed, finished], createdAt: now)
        let second = ReviewReplayPlaylist(title: "Second", clips: [pending, finishedCopy], createdAt: now)
        var state = ReviewReplayState()
        state.playlists = [first, second]
        state.selectedID = first.id

        let prefs = ReviewStudySessionPreferences(budgetMinutes: 1, playbackSpeed: 2, repetitions: 2, skipCompleted: true)
        let plan = try state.planStudySession(preferences: prefs, at: now)
        XCTAssertEqual(plan.selected.map { $0.clip.id }, [pending.id])
        XCTAssertEqual(plan.excludedCompleted, 1)
        XCTAssertEqual(plan.listeningDuration, 60, accuracy: 0.001)

        state.playlists[1].clips[0].notes = "Updated note"
        let id = try state.createStudySessionPlaylist(title: "Session", plan: plan, preferences: prefs, at: now)
        let created = try XCTUnwrap(state.playlists.first { $0.id == id })
        XCTAssertNil(created.clips[0].speed)
        XCTAssertEqual(created.effectiveSpeed(for: created.clips[0], defaultSpeed: 1), 2)
        XCTAssertEqual(created.remainingListeningTime(defaultSpeed: 1), 60, accuracy: 0.001)
        XCTAssertEqual(created.clips[0].notes, "Updated note")
        XCTAssertEqual(state.playlists[1].clips[0].speed, 0.5)

        let defaultPrefs = ReviewStudySessionPreferences(budgetMinutes: 5, skipCompleted: true)
        var original = state
        original.playlists = [first, second]
        let defaultPlan = try original.planStudySession(preferences: defaultPrefs, defaultSpeed: 1.5, at: now)
        _ = try original.createStudySessionPlaylist(title: "Default", plan: defaultPlan, preferences: defaultPrefs, at: now)
        XCTAssertEqual(original.playlists[0].effectiveSpeed(for: original.playlists[0].clips[0], defaultSpeed: 1.5), 1.5)
    }

    func testCreatingStudySessionRejectsChangedOrDeletedClipsAndExceededBudget() throws {
        let clip = makeClip("Clip", trackID: UUID(), episode: "Episode", start: 0, end: 60)
        let playlist = ReviewReplayPlaylist(title: "Library", clips: [clip], createdAt: now)
        var state = ReviewReplayState()
        state.playlists = [playlist]
        state.selectedID = playlist.id
        let prefs = ReviewStudySessionPreferences(budgetMinutes: 1, playbackSpeed: 1)
        let plan = try state.planStudySession(preferences: prefs, at: now)

        var repeated = prefs
        repeated.repetitions = 2
        XCTAssertThrowsError(try state.createStudySessionPlaylist(title: nil, plan: plan, preferences: repeated, at: now))

        var changed = state
        changed.playlists[0].clips[0].end = 90
        let changedBefore = changed
        XCTAssertThrowsError(try changed.createStudySessionPlaylist(title: nil, plan: plan, preferences: prefs, at: now))
        XCTAssertEqual(changed, changedBefore)

        var deleted = state
        deleted.playlists[0].clips = []
        deleted.playlists[0].currentClipID = nil
        let deletedBefore = deleted
        XCTAssertThrowsError(try deleted.createStudySessionPlaylist(title: nil, plan: plan, preferences: prefs, at: now))
        XCTAssertEqual(deleted, deletedBefore)
    }
}
