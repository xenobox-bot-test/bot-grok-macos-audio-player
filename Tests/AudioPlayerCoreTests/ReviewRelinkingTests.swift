import Foundation
import XCTest
@testable import AudioPlayerCore

final class ReviewRelinkingTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func fixture() -> (ReviewReplayState, UUID, AudioTrack) {
        let old = UUID()
        let target = AudioTrack(url: URL(fileURLWithPath: "/tmp/replacement.mp3"), title: "Learning Habits", artist: "Show", duration: 150, kind: .podcast)
        let source = PodcastGlossarySource(trackID: old, episodeTitle: "Learning Habits", show: "Show", timestamp: 10)
        var first = ReviewReplayClip(title: "First", source: source, notes: "Notes", start: 10, end: 40)
        first.position = 20
        first.status = .inProgress
        let second = ReviewReplayClip(title: "Second", source: source, start: 120, end: 150)
        let third = ReviewReplayClip(title: "Third", source: source, start: 180, end: 200)
        let archived = ReviewReplayClip(title: "Archived", source: source, start: 60, end: 80)
        let playlist = ReviewReplayPlaylist(title: "Review", clips: [first, second, third, archived], createdAt: now)
        var state = ReviewReplayState()
        state.playlists = [playlist]
        state.selectedID = playlist.id
        var cues = ReviewMemoryCueState()
        cues.cues = [
            ReviewMemoryCue(key: ReviewRecallKey(first), text: "First cue", updatedAt: now),
            ReviewMemoryCue(key: ReviewRecallKey(archived), text: "Archived cue", updatedAt: now)
        ]
        state.memoryCues = cues
        state.recallRecords = [ReviewRecallRecord(key: ReviewRecallKey(first), schedule: ReviewRecallSchedule())]
        _ = try? state.archiveReviewClips(
            [ReviewAnnotationLocation(playlistID: playlist.id, clipID: archived.id)],
            folder: "", reason: "", at: now
        )
        var query = ReviewNotesQuery()
        query.trackID = old
        state.smartCollections = [ReviewSmartCollection(name: "Episode", query: query)]
        return (state, old, target)
    }

    func testSourcesCandidatesAndSuccessfulRelinkWithRevert() throws {
        var (state, old, target) = fixture()
        let other = AudioTrack(url: URL(fileURLWithPath: "/tmp/other.mp3"), title: "Cooking", duration: 300)
        let source = try XCTUnwrap(state.relinkSources(tracks: [other, target]).first)
        XCTAssertTrue(source.unavailable)
        XCTAssertEqual(source.activeCount, 3)
        XCTAssertEqual(source.archivedCount, 1)
        XCTAssertEqual(state.relinkCandidates(source: source, tracks: [other, target]).first?.id, target.id)
        XCTAssertEqual(state.relinkCandidates(source: source, tracks: [other, target], search: "cook").map(\.id), [other.id])

        let longTarget = AudioTrack(id: target.id, url: target.url, title: target.title, artist: "Show", duration: 300, kind: .podcast)
        let original = state.playlists[0].clips
        let preview = try state.previewRelink(sourceID: old, targetID: longTarget.id, offset: 5, policy: .stop, includeArchived: true, tracks: [longTarget])
        XCTAssertTrue(preview.canApply)
        let id = try state.applyRelink(preview, tracks: [longTarget], at: now)
        let clips = state.playlists[0].clips
        XCTAssertTrue(clips.allSatisfy { $0.source.trackID == longTarget.id })
        XCTAssertEqual(clips[0].start, 15)
        XCTAssertEqual(clips[0].position, 25)
        XCTAssertEqual(clips[0].status, .inProgress)
        XCTAssertEqual(state.memoryCues?.cues.first(where: { $0.key == ReviewRecallKey(clips[0]) })?.text, "First cue")
        XCTAssertTrue(state.recallRecords?.contains(where: { $0.key == ReviewRecallKey(clips[0]) }) == true)
        let archived = try XCTUnwrap(state.clipArchive?.clips.first)
        XCTAssertEqual(archived.clip.source.trackID, longTarget.id)
        XCTAssertEqual(archived.cue?.key, ReviewRecallKey(archived.clip))
        XCTAssertEqual(state.smartCollections?.first?.query.trackID, longTarget.id)

        state = try JSONDecoder().decode(ReviewReplayState.self, from: JSONEncoder().encode(state))
        state.playlists[0].clips[0].notes = "Edited after relinking"
        try state.revertRelink(id)
        XCTAssertEqual(state.playlists[0].clips.map(\.source), original.map(\.source))
        XCTAssertEqual(state.playlists[0].clips.map(\.start), original.map(\.start))
        XCTAssertEqual(state.playlists[0].clips[0].notes, "Edited after relinking")
        XCTAssertEqual(state.clipArchive?.clips.first?.clip.source.trackID, old)
        XCTAssertEqual(state.smartCollections?.first?.query.trackID, old)
        XCTAssertThrowsError(try state.revertRelink(id))
    }

    func testBoundaryPolicies() throws {
        var (state, old, target) = fixture()
        let stopped = try state.previewRelink(sourceID: old, targetID: target.id, offset: 10, policy: .stop, includeArchived: false, tracks: [target])
        XCTAssertFalse(stopped.canApply)
        XCTAssertEqual(stopped.issues.count, 2)
        let before = state
        XCTAssertThrowsError(try state.applyRelink(stopped, tracks: [target], at: now))
        XCTAssertEqual(state, before)

        let trimmed = try state.previewRelink(sourceID: old, targetID: target.id, offset: 10, policy: .trim, includeArchived: false, tracks: [target])
        XCTAssertTrue(trimmed.canApply)
        XCTAssertEqual(trimmed.changes.count, 2)
        XCTAssertEqual(trimmed.changes.last?.after.end, 150)
        XCTAssertEqual(trimmed.changes.last?.trimmed, true)
        XCTAssertEqual(trimmed.issues.count, 1)

        let skipped = try state.previewRelink(sourceID: old, targetID: target.id, offset: -20, policy: .skip, includeArchived: false, tracks: [target])
        XCTAssertEqual(skipped.issues.map(\.title), ["First", "Third"])
        try state.applyRelink(skipped, tracks: [target], at: now)
        XCTAssertEqual(state.playlists[0].clips[0].source.trackID, old)
        XCTAssertEqual(state.playlists[0].clips[1].source.trackID, target.id)
        XCTAssertEqual(state.clipArchive?.clips.first?.clip.source.trackID, old)
        XCTAssertEqual(state.smartCollections?.first?.query.trackID, old)
    }

    func testStaleInvalidAndConflictingRelinks() throws {
        var (state, old, target) = fixture()
        XCTAssertThrowsError(try state.previewRelink(sourceID: old, targetID: old, offset: 0, policy: .stop, includeArchived: true, tracks: [target]))
        XCTAssertThrowsError(try state.previewRelink(sourceID: old, targetID: target.id, offset: .infinity, policy: .stop, includeArchived: true, tracks: [target]))
        XCTAssertThrowsError(try state.previewRelink(sourceID: old, targetID: UUID(), offset: 0, policy: .stop, includeArchived: true, tracks: [target]))

        let preview = try state.previewRelink(sourceID: old, targetID: target.id, offset: 0, policy: .skip, includeArchived: true, tracks: [target])
        state.playlists[0].clips[0].position = 30
        XCTAssertNoThrow(try state.previewRelink(sourceID: old, targetID: target.id, offset: 0, policy: .skip, includeArchived: true, tracks: [target]))
        state.playlists[0].clips[0].title = "Changed"
        XCTAssertThrowsError(try state.applyRelink(preview, tracks: [target], at: now))

        let existing = ReviewReplayClip(
            title: "Existing",
            source: PodcastGlossarySource(trackID: target.id, episodeTitle: target.title, show: "Show", timestamp: 10),
            start: 10,
            end: 40
        )
        state.playlists[0].clips.append(existing)
        let conflict = try state.previewRelink(sourceID: old, targetID: target.id, offset: 0, policy: .stop, includeArchived: true, tracks: [target])
        XCTAssertTrue(conflict.issues.contains(where: { $0.title == "Changed" }))

        let allowed = try state.previewRelink(sourceID: old, targetID: target.id, offset: 0, policy: .skip, includeArchived: true, tracks: [target])
        let id = try state.applyRelink(allowed, tracks: [target], at: now)
        state.playlists[0].clips[1].end += 1
        let before = state
        XCTAssertThrowsError(try state.revertRelink(id))
        XCTAssertEqual(state, before)
    }

    func testPreferencesAndHistoryPersistence() throws {
        var (state, old, target) = fixture()
        state.saveRelinkPreferences(policy: .trim, includeArchived: false)
        let preview = try state.previewRelink(sourceID: old, targetID: target.id, offset: 0, policy: .trim, includeArchived: false, tracks: [target])
        try state.applyRelink(preview, tracks: [target], at: now)
        let decoded = try JSONDecoder().decode(ReviewReplayState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(decoded.relinking, state.relinking)
        state.clearRelinkHistory()
        XCTAssertTrue(state.relinking?.history.isEmpty == true)
        XCTAssertEqual(state.relinking?.defaultPolicy, .trim)
        let legacy = try JSONDecoder().decode(ReviewReplayState.self, from: JSONEncoder().encode(ReviewReplayState()))
        XCTAssertNil(legacy.relinking)
        XCTAssertNoThrow(try legacy.validate())
    }

    func testShiftingWithinEpisodeMovesEachClipsOwnAnnotationsAndRevertKeepsLaterEdits() throws {
        let track = AudioTrack(url: URL(fileURLWithPath: "/tmp/episode.mp3"), title: "Episode", artist: "Show", duration: 300, kind: .podcast)
        let source = PodcastGlossarySource(trackID: track.id, episodeTitle: track.title, show: "Show", timestamp: 10)
        let first = ReviewReplayClip(title: "First", source: source, start: 10, end: 40)
        let second = ReviewReplayClip(title: "Second", source: source, start: 40, end: 70)
        let third = ReviewReplayClip(title: "Third", source: source, start: 70, end: 100)
        let playlist = ReviewReplayPlaylist(title: "Review", clips: [first, second, third], createdAt: now)
        var state = ReviewReplayState()
        state.playlists = [playlist]
        state.selectedID = playlist.id
        var cues = ReviewMemoryCueState()
        cues.cues = [
            ReviewMemoryCue(key: ReviewRecallKey(first), text: "First cue", updatedAt: now),
            ReviewMemoryCue(key: ReviewRecallKey(third), text: "Third cue", updatedAt: now)
        ]
        state.memoryCues = cues
        let firstSchedule = try ReviewRecallSchedule().rated(.good, at: now)
        let thirdSchedule = try ReviewRecallSchedule().rated(.easy, at: now)
        state.recallRecords = [
            ReviewRecallRecord(key: ReviewRecallKey(first), schedule: firstSchedule),
            ReviewRecallRecord(key: ReviewRecallKey(third), schedule: thirdSchedule)
        ]

        let preview = try state.previewRelink(sourceID: track.id, targetID: track.id, offset: 30, policy: .stop, includeArchived: false, tracks: [track])
        let id = try state.applyRelink(preview, tracks: [track], at: now)
        var clips = state.playlists[0].clips
        XCTAssertEqual(clips.map(\.start), [40, 70, 100])
        XCTAssertEqual(state.memoryCue(for: ReviewRecallKey(clips[0]))?.text, "First cue")
        XCTAssertNil(state.memoryCue(for: ReviewRecallKey(clips[1])))
        XCTAssertEqual(state.memoryCue(for: ReviewRecallKey(clips[2]))?.text, "Third cue")
        XCTAssertEqual(state.recallSchedule(for: clips[0]), firstSchedule)
        XCTAssertNil(state.recallSchedule(for: clips[1]))
        XCTAssertEqual(state.recallSchedule(for: clips[2]), thirdSchedule)

        let firstKey = ReviewRecallKey(clips[0])
        let cueIndex = try XCTUnwrap(state.memoryCues?.cues.firstIndex(where: { $0.key == firstKey }))
        state.memoryCues?.cues[cueIndex].text = "Updated cue"
        let thirdKey = ReviewRecallKey(clips[2])
        state.recallRecords?.removeAll { $0.key == thirdKey }

        state = try JSONDecoder().decode(ReviewReplayState.self, from: JSONEncoder().encode(state))
        try state.revertRelink(id)
        clips = state.playlists[0].clips
        XCTAssertEqual(clips.map(\.start), [10, 40, 70])
        XCTAssertEqual(state.memoryCue(for: ReviewRecallKey(clips[0]))?.text, "Updated cue")
        XCTAssertNil(state.memoryCue(for: ReviewRecallKey(clips[1])))
        XCTAssertEqual(state.memoryCue(for: ReviewRecallKey(clips[2]))?.text, "Third cue")
        XCTAssertEqual(state.recallSchedule(for: clips[0]), firstSchedule)
        XCTAssertNil(state.recallSchedule(for: clips[2]))
        XCTAssertNoThrow(try state.validate())
    }

    func testRelinkingPreservesAnnotationsSharedWithStationaryClip() throws {
        var (state, old, target) = fixture()
        let existing = ReviewReplayClip(
            title: "Existing",
            source: PodcastGlossarySource(trackID: target.id, episodeTitle: target.title, show: "Show", timestamp: 10),
            start: 10,
            end: 40
        )
        state.playlists.append(ReviewReplayPlaylist(title: "Other Playlist", clips: [existing], createdAt: now))
        state.memoryCues?.cues.append(ReviewMemoryCue(key: ReviewRecallKey(existing), text: "Existing cue", updatedAt: now))
        let existingSchedule = try ReviewRecallSchedule().rated(.easy, at: now)
        state.recallRecords?.append(ReviewRecallRecord(key: ReviewRecallKey(existing), schedule: existingSchedule))

        let preview = try state.previewRelink(sourceID: old, targetID: target.id, offset: 0, policy: .skip, includeArchived: false, tracks: [target])
        try state.applyRelink(preview, tracks: [target], at: now)
        let moved = try XCTUnwrap(state.playlists[0].clips.first)
        XCTAssertEqual(ReviewRecallKey(moved), ReviewRecallKey(existing))
        XCTAssertEqual(state.memoryCue(for: ReviewRecallKey(moved))?.text, "Existing cue")
        XCTAssertEqual(state.recallSchedule(for: moved), existingSchedule)
        XCTAssertNoThrow(try state.validate())
    }
}
