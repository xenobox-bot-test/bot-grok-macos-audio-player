import Foundation
import XCTest
@testable import AudioPlayerCore

final class ReviewDuplicateClipsTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeClip(
        _ title: String,
        trackID: UUID,
        episode: String = "Deep Focus",
        show: String = "Podcast Daily",
        start: TimeInterval,
        end: TimeInterval,
        notes: String = "",
        tags: [String]? = nil,
        impact: Int? = nil
    ) -> ReviewReplayClip {
        var clip = ReviewReplayClip(
            title: title,
            source: PodcastGlossarySource(trackID: trackID, episodeTitle: episode, show: show, timestamp: start),
            notes: notes,
            start: start,
            end: end
        )
        clip.tags = tags
        clip.impact = impact
        return clip
    }

    func testScanClassifiesExactOverlappingAndNearbyAndRespectsScope() throws {
        let trackA = UUID()
        let trackB = UUID()
        var state = ReviewReplayState()
        let firstPlaylist = ReviewReplayPlaylist(title: "Morning", clips: [
            makeClip("Exact A", trackID: trackA, start: 10, end: 40, notes: "Primary note", tags: ["study"], impact: 4),
            makeClip("Overlap A", trackID: trackA, start: 30, end: 60, notes: "Second note", tags: ["focus"], impact: 5),
            makeClip("Nearby B1", trackID: trackB, episode: "Science", start: 100, end: 120),
            makeClip("Nearby B2", trackID: trackB, episode: "Science", start: 124, end: 140)
        ], createdAt: now)
        let secondPlaylist = ReviewReplayPlaylist(title: "Evening", clips: [
            makeClip("Exact Copy", trackID: trackA, start: 10, end: 40, notes: "", tags: ["memory"])
        ], createdAt: now)
        state.playlists = [firstPlaylist, secondPlaylist]
        state.selectedID = firstPlaylist.id

        let defaultClusters = try state.scanDuplicateClips()
        XCTAssertEqual(defaultClusters.count, 1)
        XCTAssertEqual(defaultClusters[0].kind, .overlapping)
        XCTAssertEqual(defaultClusters[0].clipCount, 3)
        XCTAssertTrue(defaultClusters[0].spansMultiplePlaylists)
        XCTAssertEqual(defaultClusters[0].combinedStart, 10)
        XCTAssertEqual(defaultClusters[0].combinedEnd, 60)

        let nearbyClusters = try state.scanDuplicateClips(
            options: ReviewDuplicateScanOptions(gapTolerance: 5, scope: .all, includeExact: true, includeOverlapping: true, includeNearby: true)
        )
        XCTAssertEqual(nearbyClusters.count, 2)
        XCTAssertTrue(nearbyClusters.contains { $0.trackID == trackB && $0.kind == .nearby })

        let samePlaylistOnly = try state.scanDuplicateClips(
            options: ReviewDuplicateScanOptions(gapTolerance: 5, scope: .samePlaylist, includeExact: true, includeOverlapping: true, includeNearby: true)
        )
        XCTAssertEqual(samePlaylistOnly.map(\.trackID), [trackA, trackB])
        XCTAssertEqual(samePlaylistOnly.first?.entries.map { $0.clip.title }, ["Exact A", "Overlap A"])
        XCTAssertTrue(samePlaylistOnly.allSatisfy { !$0.spansMultiplePlaylists })
        let crossPlaylistOnly = try state.scanDuplicateClips(options: ReviewDuplicateScanOptions(scope: .crossPlaylist))
        XCTAssertEqual(crossPlaylistOnly.count, 1)
        XCTAssertEqual(crossPlaylistOnly.first?.clipCount, 3)

        XCTAssertThrowsError(try state.scanDuplicateClips(
            options: ReviewDuplicateScanOptions(gapTolerance: -1)
        ))
        XCTAssertThrowsError(try state.scanDuplicateClips(
            options: ReviewDuplicateScanOptions(includeExact: false, includeOverlapping: false, includeNearby: false)
        ))
    }

    func testMergeCombinesNotesTagsCueImpactAndFixesCurrentClipID() throws {
        let trackID = UUID()
        var state = ReviewReplayState()
        let primary = makeClip("Primary", trackID: trackID, start: 20, end: 50, notes: "First insight", tags: ["study"], impact: 3)
        let duplicate = makeClip("Duplicate", trackID: trackID, start: 10, end: 40, notes: "Second insight", tags: ["study", "recall"], impact: 5)
        let p1 = ReviewReplayPlaylist(title: "First", clips: [primary], createdAt: now)
        let p2 = ReviewReplayPlaylist(title: "Second", clips: [duplicate], createdAt: now)
        state.playlists = [p1, p2]
        state.selectedID = p1.id

        var cueState = ReviewMemoryCueState()
        cueState.cues = [ReviewMemoryCue(key: ReviewRecallKey(duplicate), text: "Adopted cue", updatedAt: now)]
        state.memoryCues = cueState

        let clusters = try state.scanDuplicateClips()
        let cluster = try XCTUnwrap(clusters.first)
        let primaryLoc = try XCTUnwrap(cluster.entries.first { $0.clip.id == primary.id }?.location)
        let mergeOptions = ReviewDuplicateMergeOptions(primaryLocation: primaryLoc)

        let preview = try state.previewDuplicateMerge(cluster: cluster, options: mergeOptions)
        XCTAssertEqual(preview.mergedStart, 10)
        XCTAssertEqual(preview.mergedEnd, 50)
        XCTAssertEqual(preview.mergedTags, ["study", "recall"])
        XCTAssertEqual(preview.mergedCue, "Adopted cue")
        XCTAssertEqual(preview.mergedImpact, 5)
        XCTAssertEqual(preview.removedLocations.count, 1)

        let result = try state.applyDuplicateMerge(cluster: cluster, options: mergeOptions, at: now)
        XCTAssertEqual(result.removedCount, 1)
        XCTAssertEqual(result.affectedPlaylistCount, 2)
        XCTAssertNoThrow(try state.validate())

        let updatedPrimary = try XCTUnwrap(state.playlists[0].clips.first)
        XCTAssertEqual(updatedPrimary.start, 10)
        XCTAssertEqual(updatedPrimary.end, 50)
        XCTAssertEqual(updatedPrimary.notes, "First insight\n\nSecond insight")
        XCTAssertEqual(updatedPrimary.clipTags, ["study", "recall"])
        XCTAssertEqual(updatedPrimary.impact, 5)
        XCTAssertEqual(state.memoryCue(for: ReviewRecallKey(updatedPrimary))?.text, "Adopted cue")
        XCTAssertTrue(state.playlists[1].clips.isEmpty)
        XCTAssertNil(state.playlists[1].currentClipID)
    }

    func testKeepPrimaryOnlyRemovesDuplicatesWithoutChangingPrimary() throws {
        let trackID = UUID()
        var state = ReviewReplayState()
        let first = makeClip("Original", trackID: trackID, start: 10, end: 30, notes: "Keep this")
        let copy = makeClip("Copy", trackID: trackID, start: 10, end: 30, notes: "Discard this")
        let playlist = ReviewReplayPlaylist(title: "Main", clips: [first, copy], createdAt: now)
        state.playlists = [playlist]
        state.selectedID = playlist.id

        let cluster = try XCTUnwrap(try state.scanDuplicateClips().first)
        let primaryLoc = try XCTUnwrap(cluster.entries.first { $0.clip.id == first.id }?.location)

        let result = try state.keepPrimaryOnly(cluster: cluster, primaryLocation: primaryLoc)
        XCTAssertEqual(result.removedCount, 1)
        XCTAssertEqual(state.playlists[0].clips.count, 1)
        XCTAssertEqual(state.playlists[0].clips[0].notes, "Keep this")
        XCTAssertNoThrow(try state.validate())
    }

    func testExpandedMergeTransfersRecallAndDoesNotInheritOrphanedCue() throws {
        let trackID = UUID()
        let primary = makeClip("Primary", trackID: trackID, start: 20, end: 50)
        let duplicate = makeClip("Duplicate", trackID: trackID, start: 10, end: 40)
        let combined = makeClip("Combined", trackID: trackID, start: 10, end: 50)
        var state = ReviewReplayState()
        let playlist = ReviewReplayPlaylist(title: "Main", clips: [primary, duplicate], createdAt: now)
        state.playlists = [playlist]
        state.selectedID = playlist.id
        let schedule = try ReviewRecallSchedule().rated(.good, at: now)
        let stale = try ReviewRecallSchedule().rated(.again, at: now)
        state.recallRecords = [
            ReviewRecallRecord(key: ReviewRecallKey(duplicate), schedule: schedule),
            ReviewRecallRecord(key: ReviewRecallKey(combined), schedule: stale)
        ]
        var cues = ReviewMemoryCueState()
        cues.cues = [ReviewMemoryCue(key: ReviewRecallKey(combined), text: "Old cue", updatedAt: now)]
        state.memoryCues = cues

        let cluster = try XCTUnwrap(state.scanDuplicateClips().first)
        let location = ReviewAnnotationLocation(playlistID: playlist.id, clipID: primary.id)
        try state.applyDuplicateMerge(cluster: cluster, options: ReviewDuplicateMergeOptions(primaryLocation: location), at: now)

        let merged = try XCTUnwrap(state.playlists[0].clips.first)
        XCTAssertEqual(ReviewRecallKey(merged), ReviewRecallKey(combined))
        XCTAssertEqual(state.recallSchedule(for: merged), schedule)
        XCTAssertNil(state.memoryCue(for: ReviewRecallKey(merged)))
        let restored = try JSONDecoder().decode(ReviewReplayState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(restored, state)
        XCTAssertNoThrow(try restored.validate())
    }

    func testExpandedMergePreservesAnnotationsOfAnotherClipAtDestination() throws {
        let trackID = UUID()
        let primary = makeClip("Primary", trackID: trackID, start: 20, end: 50)
        let duplicate = makeClip("Duplicate", trackID: trackID, start: 10, end: 40)
        let other = makeClip("Other", trackID: trackID, start: 10, end: 50)
        var state = ReviewReplayState()
        let first = ReviewReplayPlaylist(title: "Main", clips: [primary, duplicate], createdAt: now)
        let second = ReviewReplayPlaylist(title: "Other", clips: [other], createdAt: now)
        state.playlists = [first, second]
        state.selectedID = first.id
        let primarySchedule = try ReviewRecallSchedule().rated(.good, at: now)
        let otherSchedule = try ReviewRecallSchedule().rated(.easy, at: now)
        state.recallRecords = [
            ReviewRecallRecord(key: ReviewRecallKey(primary), schedule: primarySchedule),
            ReviewRecallRecord(key: ReviewRecallKey(other), schedule: otherSchedule)
        ]
        var cues = ReviewMemoryCueState()
        cues.cues = [
            ReviewMemoryCue(key: ReviewRecallKey(primary), text: "Primary cue", updatedAt: now),
            ReviewMemoryCue(key: ReviewRecallKey(other), text: "Other cue", updatedAt: now)
        ]
        state.memoryCues = cues

        let cluster = try XCTUnwrap(state.scanDuplicateClips(options: ReviewDuplicateScanOptions(scope: .samePlaylist)).first)
        let location = ReviewAnnotationLocation(playlistID: first.id, clipID: primary.id)
        try state.applyDuplicateMerge(cluster: cluster, options: ReviewDuplicateMergeOptions(primaryLocation: location), at: now)

        XCTAssertEqual(state.recallSchedule(for: other), otherSchedule)
        XCTAssertEqual(state.recallSchedule(for: state.playlists[0].clips[0]), otherSchedule)
        XCTAssertEqual(state.memoryCue(for: ReviewRecallKey(other))?.text, "Other cue")
        XCTAssertEqual(state.playlists[1].clips, [other])
    }

    func testStaleDuplicateGroupsAreRejectedWithoutLosingEdits() throws {
        let trackID = UUID()
        var state = ReviewReplayState()
        let clips = [
            makeClip("First", trackID: trackID, start: 10, end: 40),
            makeClip("Second", trackID: trackID, start: 10, end: 40),
            makeClip("Third", trackID: trackID, start: 10, end: 40)
        ]
        let playlist = ReviewReplayPlaylist(title: "Main", clips: clips, createdAt: now)
        state.playlists = [playlist]
        state.selectedID = playlist.id
        let cluster = try XCTUnwrap(state.scanDuplicateClips().first)
        let location = ReviewAnnotationLocation(playlistID: playlist.id, clipID: clips[0].id)
        let options = ReviewDuplicateMergeOptions(primaryLocation: location)

        var edited = state
        edited.playlists[0].clips[1].notes = "New notes written after scanning"
        let editedBefore = edited
        XCTAssertThrowsError(try edited.previewDuplicateMerge(cluster: cluster, options: options))
        XCTAssertThrowsError(try edited.applyDuplicateMerge(cluster: cluster, options: options, at: now))
        XCTAssertThrowsError(try edited.keepPrimaryOnly(cluster: cluster, primaryLocation: location))
        XCTAssertEqual(edited, editedBefore)

        var deleted = state
        deleted.playlists[0].clips.remove(at: 2)
        let deletedBefore = deleted
        XCTAssertThrowsError(try deleted.applyDuplicateMerge(cluster: cluster, options: options, at: now))
        XCTAssertThrowsError(try deleted.keepPrimaryOnly(cluster: cluster, primaryLocation: location))
        XCTAssertEqual(deleted, deletedBefore)

        var cueChanged = state
        var cues = ReviewMemoryCueState()
        cues.cues = [ReviewMemoryCue(key: ReviewRecallKey(clips[0]), text: "Changed cue", updatedAt: now)]
        cueChanged.memoryCues = cues
        XCTAssertThrowsError(try cueChanged.applyDuplicateMerge(cluster: cluster, options: options, at: now))

        var progressed = state
        progressed.playlists[0].clips[0].position = 25
        progressed.playlists[0].clips[0].playCount = 1
        XCTAssertNoThrow(try progressed.applyDuplicateMerge(cluster: cluster, options: options, at: now))
        XCTAssertEqual(progressed.playlists[0].clips[0].position, 25)
    }
}
