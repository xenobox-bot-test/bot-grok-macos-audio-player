import Foundation
import XCTest
@testable import AudioPlayerCore

final class ReviewSavedSmartCollectionsRepairTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func clip(_ episode: String, track: UUID, tags: [String]) -> ReviewReplayClip {
        var clip = ReviewReplayClip(
            title: episode,
            source: PodcastGlossarySource(trackID: track, episodeTitle: episode, show: "Daily Podcast", timestamp: 10),
            notes: "Notes",
            start: 10,
            end: 40
        )
        clip.tags = tags
        return clip
    }

    private func fixture() -> ReviewReplayState {
        let first = clip("Learning", track: UUID(), tags: ["science", "study"])
        let second = clip("Astronomy", track: UUID(), tags: ["space"])
        let morning = ReviewReplayPlaylist(title: "Morning", clips: [first, second], createdAt: now)
        let evening = ReviewReplayPlaylist(title: "Evening", clips: [clip("Learning", track: first.source.trackID, tags: ["science"])], createdAt: now)
        var state = ReviewReplayState()
        state.playlists = [morning, evening]
        state.selectedID = morning.id
        return state
    }

    private func collection(_ name: String, _ configure: (inout ReviewNotesQuery) -> Void) -> ReviewSmartCollection {
        var query = ReviewNotesQuery()
        configure(&query)
        return ReviewSmartCollection(name: name, query: query)
    }

    func testEmptyAndHealthyLibrariesReportNoIssues() throws {
        var state = fixture()
        XCTAssertTrue(state.savedSmartCollectionsHealth.collections.isEmpty)
        let morning = state.playlists[0]
        try state.saveSmartCollection(name: "Healthy", query: collection("Healthy") {
            $0.tags = ["science"]
            $0.playlistID = morning.id
            $0.trackID = morning.clips[0].source.trackID
        }.query)
        try state.saveSmartCollection(name: "Untagged", query: collection("Untagged") {
            $0.untaggedOnly = true
        }.query)
        let report = state.savedSmartCollectionsHealth
        XCTAssertEqual(report.healthyCount, 2)
        XCTAssertEqual(report.issueCount, 0)
        XCTAssertTrue(report.affected.isEmpty)
        let preview = try state.previewSavedSmartCollectionsRepair(at: now)
        XCTAssertTrue(preview.entries.isEmpty)
        let before = state
        XCTAssertThrowsError(try state.applySavedSmartCollectionsRepair(preview))
        XCTAssertEqual(state, before)
    }

    func testDetectsDeletedTagsPlaylistsEpisodesAndMismatchedScopes() throws {
        var state = fixture()
        let morning = state.playlists[0].id
        let evening = state.playlists[1].id
        let astronomy = state.playlists[0].clips[1].source.trackID
        let tagged = try state.saveSmartCollection(name: "Tagged", query: collection("") { $0.tags = ["space"] }.query)
        let scoped = try state.saveSmartCollection(name: "Evening", query: collection("") {
            $0.playlistID = evening
            $0.trackID = astronomy
        }.query)
        let episodeOnly = try state.saveSmartCollection(name: "Episode", query: collection("") {
            $0.trackID = astronomy
        }.query)
        let removedPlaylist = try state.saveSmartCollection(name: "Playlist", query: collection("") {
            $0.playlistID = evening
        }.query)
        let healthy = try state.saveSmartCollection(name: "Healthy", query: collection("") {
            $0.playlistID = morning
        }.query)

        XCTAssertEqual(state.savedSmartCollectionsHealth.health(for: scoped)?.issues, [.episodeOutsidePlaylist])

        state.playlists[0].clips[1].tags = nil
        var report = state.savedSmartCollectionsHealth
        XCTAssertEqual(report.health(for: tagged)?.issues, [.missingTag("space")])

        state.playlists[0].clips[1].tags = ["space"]
        let restored = state
        state.playlists[0].clips.remove(at: 1)
        state.reconcileSmartCollectionTags(previous: restored)
        state.playlists.remove(at: 1)

        report = state.savedSmartCollectionsHealth
        XCTAssertEqual(report.health(for: tagged)?.issues, [.removedTag("space")])
        XCTAssertEqual(report.health(for: scoped)?.issues, [.missingPlaylist, .missingEpisode])
        XCTAssertEqual(report.health(for: episodeOnly)?.issues, [.missingEpisode])
        XCTAssertEqual(report.health(for: removedPlaylist)?.issues, [.missingPlaylist])
        XCTAssertEqual(report.health(for: healthy)?.isHealthy, true)
        XCTAssertEqual(report.healthyCount, 1)
        XCTAssertEqual(report.issueCount, 5)
    }

    func testSharedAndIndividualTagRepairsPreserveHealthyFiltersAndShowLiveCounts() throws {
        var state = fixture()
        let first = collection("First") {
            $0.tags = ["old", "study"]
            $0.text = "Notes"
            $0.sort = .title
        }
        let second = collection("Second") {
            $0.removedTags = ["old"]
            $0.tags = ["space"]
            $0.tagMatch = .any
        }
        let healthy = collection("Healthy") { $0.tags = ["science"] }
        state.smartCollections = [first, second, healthy]
        let before = state

        var preview = try state.previewSavedSmartCollectionsRepair(at: now)
        XCTAssertEqual(preview.entries.map(\.id), [first.id, second.id])
        XCTAssertEqual(preview.tagIssues.map(\.tag), ["old"])
        XCTAssertEqual(preview.tagIssues[0].collections.map(\.id), [first.id, second.id])
        XCTAssertEqual(preview.entries.map(\.originalCount), [0, 1])

        preview = try state.repairingSavedSmartCollectionTag("#OLD", with: .map(" SCIENCE "), in: preview, at: now)
        XCTAssertEqual(preview.entries[0].repaired.query.tags, ["science", "study"])
        XCTAssertEqual(preview.entries[1].repaired.query.tags, ["space", "science"])
        XCTAssertEqual(preview.entries.map(\.repairedCount), [1, 3])
        XCTAssertEqual(preview.remainingIssueCount, 0)

        preview = try state.repairingSavedSmartCollectionTag(
            "old", with: .drop, collectionID: second.id, in: preview, at: now
        )
        XCTAssertEqual(preview.entries[1].repaired.query.tags, ["space"])
        XCTAssertEqual(preview.entries[1].repairedCount, 1)
        XCTAssertEqual(state, before)

        XCTAssertEqual(try state.applySavedSmartCollectionsRepair(preview), 2)
        XCTAssertEqual(state.savedSmartCollections.map(\.id), [first.id, second.id, healthy.id])
        XCTAssertEqual(state.savedSmartCollections[0].query.text, "Notes")
        XCTAssertEqual(state.savedSmartCollections[0].query.sort, .title)
        XCTAssertEqual(state.savedSmartCollections[2], healthy)
        XCTAssertEqual(state.playlists, before.playlists)
        XCTAssertTrue(state.savedSmartCollectionsHealth.affected.isEmpty)
        let decoded = try JSONDecoder().decode(ReviewReplayState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(decoded, state)
    }

    func testScopeRepairsSupportPartialChangesClearingAndFocusedCollections() throws {
        var state = fixture()
        let morning = state.playlists[0].id
        let evening = state.playlists[1].id
        let learning = state.playlists[0].clips[0].source.trackID
        let missing = UUID()
        let first = collection("First") {
            $0.playlistID = missing
            $0.trackID = learning
        }
        let second = collection("Second") {
            $0.playlistID = missing
            $0.tags = ["space"]
        }
        state.smartCollections = [first, second]

        var focused = try state.previewSavedSmartCollectionsRepair(focusID: second.id, at: now)
        XCTAssertEqual(focused.entries.map(\.id), [second.id])
        XCTAssertThrowsError(try state.repairingSavedSmartCollectionScope(
            first.id, with: ReviewSmartCollectionScope(playlistID: morning, trackID: learning),
            in: focused, at: now
        ))
        focused = try state.repairingSavedSmartCollectionScope(
            second.id, with: ReviewSmartCollectionScope(playlistID: nil, trackID: nil),
            in: focused, at: now
        )
        XCTAssertEqual(focused.entries[0].originalCount, 0)
        XCTAssertEqual(focused.entries[0].repairedCount, 1)
        XCTAssertEqual(try state.applySavedSmartCollectionsRepair(focused), 1)
        XCTAssertEqual(state.smartCollection(first.id), first)

        var preview = try state.previewSavedSmartCollectionsRepair(at: now)
        preview = try state.repairingSavedSmartCollectionScope(
            first.id, with: ReviewSmartCollectionScope(playlistID: evening, trackID: state.playlists[0].clips[1].source.trackID),
            in: preview, at: now
        )
        XCTAssertEqual(preview.entries[0].remainingIssues, [.episodeOutsidePlaylist])
        XCTAssertEqual(preview.entries[0].repairedCount, 0)

        preview = try state.repairingSavedSmartCollectionScope(first.id, with: nil, in: preview, at: now)
        XCTAssertFalse(preview.hasRepairs)
        XCTAssertEqual(preview.entries[0].repaired, first)

        preview = try state.repairingSavedSmartCollectionScope(
            first.id, with: ReviewSmartCollectionScope(playlistID: evening, trackID: learning),
            in: preview, at: now
        )
        XCTAssertEqual(preview.entries[0].repairedCount, 1)
        XCTAssertEqual(try state.applySavedSmartCollectionsRepair(preview), 1)
        XCTAssertEqual(state.smartCollection(first.id)?.query.playlistID, evening)
    }

    func testInvalidRepairsAreRejectedWithoutChangingSavedCollections() throws {
        var state = fixture()
        let broken = collection("Broken") {
            $0.tags = ["old"]
            $0.playlistID = UUID()
        }
        let healthy = collection("Healthy") { $0.tags = ["science"] }
        state.smartCollections = [broken, healthy]
        let before = state
        let preview = try state.previewSavedSmartCollectionsRepair(at: now)

        XCTAssertThrowsError(try state.previewSavedSmartCollectionsRepair(focusID: UUID(), at: now))
        XCTAssertThrowsError(try state.repairingSavedSmartCollectionTag("science", with: .drop, in: preview, at: now))
        XCTAssertThrowsError(try state.repairingSavedSmartCollectionTag("old", with: .map("absent"), in: preview, at: now))
        XCTAssertThrowsError(try state.repairingSavedSmartCollectionTag(
            "old", with: .drop, collectionID: healthy.id, in: preview, at: now
        ))
        XCTAssertThrowsError(try state.repairingSavedSmartCollectionScope(
            healthy.id, with: ReviewSmartCollectionScope(playlistID: nil, trackID: nil), in: preview, at: now
        ))
        XCTAssertThrowsError(try state.repairingSavedSmartCollectionScope(
            broken.id, with: ReviewSmartCollectionScope(playlistID: UUID(), trackID: nil), in: preview, at: now
        ))
        XCTAssertThrowsError(try state.repairingSavedSmartCollectionScope(
            broken.id, with: ReviewSmartCollectionScope(playlistID: nil, trackID: UUID()), in: preview, at: now
        ))
        XCTAssertEqual(state, before)
    }

    func testStalePreviewCannotOverwriteChangesAndRefreshKeepsOnlyValidRepairs() throws {
        var state = fixture()
        let first = collection("First") {
            $0.tags = ["old", "other"]
            $0.playlistID = UUID()
        }
        let second = collection("Second") { $0.tags = ["old"] }
        state.smartCollections = [first, second]
        var preview = try state.previewSavedSmartCollectionsRepair(at: now)
        preview = try state.repairingSavedSmartCollectionTag("old", with: .map("space"), in: preview, at: now)
        preview = try state.repairingSavedSmartCollectionTag("other", with: .drop, in: preview, at: now)
        preview = try state.repairingSavedSmartCollectionScope(
            first.id,
            with: ReviewSmartCollectionScope(playlistID: state.playlists[0].id, trackID: nil),
            in: preview,
            at: now
        )

        state.playlists[0].clips[1].tags = nil
        var changedSecond = second.query
        changedSecond.text = "Changed"
        try state.updateSmartCollection(second.id, query: changedSecond)
        XCTAssertTrue(state.savedSmartCollectionsRepairIsStale(preview))
        let before = state
        XCTAssertThrowsError(try state.applySavedSmartCollectionsRepair(preview))
        XCTAssertThrowsError(try state.repairingSavedSmartCollectionTag("old", with: .drop, in: preview, at: now))
        XCTAssertEqual(state, before)

        let refreshed = state.refreshedSavedSmartCollectionsRepair(preview, at: now)
        XCTAssertEqual(refreshed.discardedRepairs, 2)
        XCTAssertFalse(state.savedSmartCollectionsRepairIsStale(refreshed.preview))
        XCTAssertEqual(refreshed.preview.tagRepair("other", collectionID: first.id), .drop)
        XCTAssertEqual(refreshed.preview.tagRepair("old", collectionID: first.id), .keep)
        XCTAssertEqual(refreshed.preview.scope(for: first.id)?.playlistID, state.playlists[0].id)

        XCTAssertEqual(try state.applySavedSmartCollectionsRepair(refreshed.preview), 1)
        XCTAssertEqual(state.smartCollection(first.id)?.query.tags, ["old"])
        XCTAssertEqual(state.smartCollection(second.id)?.query.text, "Changed")
        XCTAssertEqual(state.savedSmartCollectionsHealth.affected.count, 2)
    }

    func testRemovedTagThatReturnsToLibraryCanBeRestoredAndDeletedFocusIsDiscarded() throws {
        var state = fixture()
        let item = collection("Restored") { $0.removedTags = ["science"] }
        state.smartCollections = [item]
        XCTAssertEqual(state.savedSmartCollectionsHealth.health(for: item.id)?.issues, [.removedTag("science")])
        var preview = try state.previewSavedSmartCollectionsRepair(focusID: item.id, at: now)
        preview = try state.repairingSavedSmartCollectionTag("science", with: .map("science"), in: preview, at: now)
        XCTAssertEqual(preview.entries[0].repaired.query.tags, ["science"])
        XCTAssertEqual(preview.entries[0].repairedCount, 2)

        try state.deleteSmartCollection(item.id)
        let refreshed = state.refreshedSavedSmartCollectionsRepair(preview, at: now)
        XCTAssertEqual(refreshed.discardedRepairs, 1)
        XCTAssertNil(refreshed.preview.focusID)
        XCTAssertTrue(refreshed.preview.entries.isEmpty)
    }

    func testPlaybackProgressDoesNotInvalidateRepairPreview() throws {
        var state = fixture()
        state.smartCollections = [collection("Broken") { $0.tags = ["old"] }]
        var preview = try state.previewSavedSmartCollectionsRepair(at: now)
        preview = try state.repairingSavedSmartCollectionTag("old", with: .map("space"), in: preview, at: now)
        state.playlists[0].clips[0].position = 20
        XCTAssertFalse(state.savedSmartCollectionsRepairIsStale(preview))
        XCTAssertEqual(try state.applySavedSmartCollectionsRepair(preview), 1)
        XCTAssertEqual(state.playlists[0].clips[0].position, 20)
    }
}
