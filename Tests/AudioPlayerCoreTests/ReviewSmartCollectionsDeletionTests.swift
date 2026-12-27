import Foundation
import XCTest
@testable import AudioPlayerCore

final class ReviewSmartCollectionsDeletionTests: XCTestCase {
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
        let evening = ReviewReplayPlaylist(
            title: "Evening",
            clips: [clip("Learning", track: first.source.trackID, tags: ["science"])],
            createdAt: now
        )
        var state = ReviewReplayState()
        state.playlists = [morning, evening]
        state.selectedID = morning.id
        return state
    }

    @discardableResult
    private func save(
        _ name: String,
        in state: inout ReviewReplayState,
        _ configure: (inout ReviewNotesQuery) -> Void
    ) throws -> UUID {
        var query = ReviewNotesQuery()
        configure(&query)
        return try state.saveSmartCollection(name: name, query: query)
    }

    func testTagPreviewDetectsOnlyCollectionsUsingTagWithoutChangingLibrary() throws {
        var state = fixture()
        let tagged = try save("Tagged", in: &state) { $0.tags = ["space", "science"]; $0.tagMatch = .any }
        try save("Other", in: &state) { $0.tags = ["study"] }
        try save("Previously removed", in: &state) { $0.removedTags = ["space"] }
        let before = state

        let preview = try state.previewDeletion(.tag(" #SPACE "), at: now)
        XCTAssertEqual(preview.target, .tag("space"))
        XCTAssertEqual(preview.title, "#space")
        XCTAssertEqual(preview.affectedClipCount, 1)
        XCTAssertEqual(preview.entries.map(\.id), [tagged])
        XCTAssertEqual(preview.entries[0].beforeCount, 3)
        XCTAssertEqual(preview.entries[0].afterCount, 2)
        XCTAssertEqual(preview.entries[0].issues, [.removedTag("space")])
        XCTAssertEqual(preview.replacementTags, ["science", "study"])
        XCTAssertEqual(state.smartCollectionsAffected(by: .tag("space")).map(\.id), [tagged])
        XCTAssertEqual(state, before)
    }

    func testTagMigrationSupportsSharedAndIndividualChoicesAndDeduplicates() throws {
        var state = fixture()
        let first = try save("First", in: &state) {
            $0.tags = ["space", "science"]
            $0.sort = .title
        }
        let second = try save("Second", in: &state) { $0.tags = ["space"] }
        let third = try save("Third", in: &state) { $0.tags = ["space"]; $0.removedTags = ["older"] }
        let unrelated = try save("Unrelated", in: &state) { $0.tags = ["study"] }
        let unrelatedBefore = state.smartCollection(unrelated)

        var preview = try state.previewDeletion(.tag("space"), at: now)
        preview = try state.choosingDeletionAction(
            .replaceTag("#Science"), for: .tag("space"), in: preview, at: now
        )
        XCTAssertEqual(preview.commonAction(for: .tag("space")), .replaceTag("science"))
        preview = try state.choosingDeletionAction(
            .drop, for: .tag("space"), collectionID: second, in: preview, at: now
        )
        preview = try state.choosingDeletionAction(
            .keep, for: .tag("space"), collectionID: third, in: preview, at: now
        )
        XCTAssertNil(preview.commonAction(for: .tag("space")))
        XCTAssertEqual(preview.entries.map(\.afterCount), [2, 3, 0])

        XCTAssertEqual(try state.applyDeletion(preview), 3)
        XCTAssertEqual(state.smartCollection(first)?.query.tags, ["science"])
        XCTAssertEqual(state.smartCollection(first)?.query.sort, .title)
        XCTAssertEqual(state.smartCollection(second)?.query.tags, [])
        XCTAssertEqual(state.smartCollection(second)?.query.removedTags, [])
        XCTAssertEqual(state.smartCollection(third)?.query.removedTags, ["older", "space"])
        XCTAssertEqual(state.smartCollection(unrelated), unrelatedBefore)
        XCTAssertFalse(state.reviewTagSummaries().contains { $0.name == "space" })
        state.reconcileSmartCollectionTags(previous: state)
        XCTAssertNoThrow(try state.validate())
        let decoded = try JSONDecoder().decode(ReviewReplayState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(decoded, state)
    }

    func testPlaylistPreviewIncludesDirectAndIndirectImpacts() throws {
        var state = fixture()
        let morning = state.playlists[0].id
        let evening = state.playlists[1].id
        let learning = state.playlists[0].clips[0].source.trackID
        let astronomy = state.playlists[0].clips[1].source.trackID
        let direct = try save("Direct", in: &state) { $0.playlistID = morning }
        let episode = try save("Episode", in: &state) { $0.trackID = astronomy }
        let tag = try save("Tag", in: &state) { $0.tags = ["space", "study"]; $0.tagMatch = .any }
        try save("Shared", in: &state) {
            $0.playlistID = evening
            $0.trackID = learning
            $0.tags = ["science"]
        }

        let preview = try state.previewDeletion(.playlist(morning), at: now)
        XCTAssertEqual(preview.entries.map(\.id), [direct, episode, tag])
        XCTAssertEqual(preview.affectedClipCount, 2)
        XCTAssertEqual(preview.replacementPlaylists.map(\.id), [evening])
        XCTAssertEqual(preview.replacementTags, ["science"])
        XCTAssertEqual(preview.entries[0].filters.map(\.filter), [.playlist])
        XCTAssertEqual(preview.entries[1].filters.map(\.filter), [.episode])
        XCTAssertEqual(preview.entries[2].filters.map(\.filter), [.tag("space"), .tag("study")])
        XCTAssertEqual(preview.entries[0].issues, [.missingPlaylist])
        XCTAssertEqual(preview.entries[1].issues, [.missingEpisode])
    }

    func testPlaylistMigrationMovesWidensAndClearsEpisodeFilters() throws {
        var state = fixture()
        let morning = state.playlists[0].id
        let evening = state.playlists[1].id
        let astronomy = state.playlists[0].clips[1].source.trackID
        let moved = try save("Moved", in: &state) {
            $0.playlistID = morning
            $0.trackID = astronomy
        }
        let widened = try save("Widened", in: &state) { $0.playlistID = morning }
        let kept = try save("Kept", in: &state) { $0.playlistID = morning }
        let tagged = try save("Tagged", in: &state) {
            $0.tags = ["space", "study"]
            $0.tagMatch = .any
        }

        var preview = try state.previewDeletion(.playlist(morning), at: now)
        preview = try state.choosingDeletionAction(
            .replacePlaylist(evening), for: .playlist, collectionID: moved, in: preview, at: now
        )
        XCTAssertEqual(preview.entries.first { $0.id == moved }?.issues, [.missingEpisode])
        preview = try state.choosingDeletionAction(
            .drop, for: .episode, collectionID: moved, in: preview, at: now
        )
        preview = try state.choosingDeletionAction(
            .drop, for: .playlist, collectionID: widened, in: preview, at: now
        )
        preview = try state.choosingDeletionAction(
            .replaceTag("science"), for: .tag("space"), collectionID: tagged, in: preview, at: now
        )
        preview = try state.choosingDeletionAction(
            .replaceTag("science"), for: .tag("study"), collectionID: tagged, in: preview, at: now
        )
        XCTAssertEqual(preview.entries.first { $0.id == moved }?.issues, [])

        try state.applyDeletion(preview)
        XCTAssertEqual(state.playlists.map(\.id), [evening])
        XCTAssertEqual(state.selectedID, evening)
        XCTAssertEqual(state.smartCollection(moved)?.query.playlistID, evening)
        XCTAssertNil(state.smartCollection(moved)?.query.trackID)
        XCTAssertNil(state.smartCollection(widened)?.query.playlistID)
        XCTAssertEqual(state.smartCollection(kept)?.query.playlistID, morning)
        XCTAssertEqual(state.smartCollection(tagged)?.query.tags, ["science"])
        XCTAssertEqual(state.smartCollection(tagged)?.query.removedTags, [])
        XCTAssertEqual(state.smartCollectionEntries(moved, at: now).count, 1)
    }

    func testInvalidChoicesLeaveLibraryUnchanged() throws {
        var state = fixture()
        let morning = state.playlists[0].id
        let id = try save("Combined", in: &state) {
            $0.playlistID = morning
            $0.tags = ["space"]
        }
        let other = try save("Other", in: &state) { $0.tags = ["science"] }
        let before = state
        let tagPreview = try state.previewDeletion(.tag("space"), at: now)
        let playlistPreview = try state.previewDeletion(.playlist(morning), at: now)

        XCTAssertThrowsError(try state.previewDeletion(.tag("unknown"), at: now))
        XCTAssertThrowsError(try state.previewDeletion(.playlist(UUID()), at: now))
        for action in [ReviewDeletionAction.replaceTag("space"), .replaceTag("unknown"), .replacePlaylist(morning)] {
            XCTAssertThrowsError(try state.choosingDeletionAction(
                action, for: .tag("space"), in: tagPreview, at: now
            ))
        }
        XCTAssertThrowsError(try state.choosingDeletionAction(
            .replacePlaylist(morning), for: .playlist, in: playlistPreview, at: now
        ))
        XCTAssertThrowsError(try state.choosingDeletionAction(
            .replacePlaylist(UUID()), for: .playlist, in: playlistPreview, at: now
        ))
        XCTAssertThrowsError(try state.choosingDeletionAction(
            .replaceTag("study"), for: .tag("space"), in: playlistPreview, at: now
        ))
        XCTAssertThrowsError(try state.choosingDeletionAction(
            .drop, for: .tag("space"), collectionID: other, in: tagPreview, at: now
        ))
        XCTAssertNotNil(state.smartCollection(id))
        XCTAssertEqual(state, before)
    }

    func testStalePreviewIsRejectedAndRefreshKeepsOnlyValidChoices() throws {
        var state = fixture()
        let morning = state.playlists[0].id
        let evening = state.playlists[1].id
        let first = try save("First", in: &state) { $0.playlistID = morning }
        let second = try save("Second", in: &state) { $0.playlistID = morning }

        var preview = try state.previewDeletion(.playlist(morning), at: now)
        preview = try state.choosingDeletionAction(
            .replacePlaylist(evening), for: .playlist, collectionID: first, in: preview, at: now
        )
        preview = try state.choosingDeletionAction(
            .drop, for: .playlist, collectionID: second, in: preview, at: now
        )
        state.playlists[0].clips[0].position = 20
        XCTAssertFalse(state.deletionPreviewIsStale(preview))

        state.playlists.remove(at: 1)
        let third = try save("Third", in: &state) { $0.playlistID = morning }
        let before = state
        XCTAssertTrue(state.deletionPreviewIsStale(preview))
        XCTAssertThrowsError(try state.applyDeletion(preview))
        XCTAssertThrowsError(try state.choosingDeletionAction(.keep, for: .playlist, in: preview, at: now))
        XCTAssertEqual(state, before)

        let refreshed = try state.refreshedDeletionPreview(preview, at: now)
        XCTAssertEqual(refreshed.id, preview.id)
        XCTAssertEqual(refreshed.entries.map(\.id), [first, second, third])
        XCTAssertEqual(refreshed.entries.map { $0.action(for: .playlist) }, [.keep, .drop, .keep])
        try state.applyDeletion(refreshed)
        XCTAssertTrue(state.playlists.isEmpty)
        XCTAssertNil(state.selectedID)
        XCTAssertThrowsError(try state.applyDeletion(refreshed))
    }

    func testDeletingUnselectedPlaylistPreservesSelectionAndUnaffectedDeletionWorks() throws {
        var state = fixture()
        let morning = state.playlists[0].id
        let evening = state.playlists[1].id
        let preview = try state.previewDeletion(.playlist(evening), at: now)
        XCTAssertTrue(preview.entries.isEmpty)
        XCTAssertEqual(try state.applyDeletion(preview), 0)
        XCTAssertEqual(state.selectedID, morning)
        XCTAssertEqual(state.playlists.map(\.id), [morning])

        let tagPreview = try state.previewDeletion(.tag("study"), at: now)
        XCTAssertTrue(tagPreview.entries.isEmpty)
        XCTAssertEqual(try state.applyDeletion(tagPreview), 0)
        XCTAssertEqual(state.playlists[0].clips[0].clipTags, ["science"])
    }

    func testEpisodeMismatchIsShownWhenReplacementPlaylistLacksEpisode() throws {
        var state = fixture()
        let morning = state.playlists[0].id
        let evening = state.playlists[1].id
        let astronomy = state.playlists[0].clips[1].source.trackID
        state.playlists[1].clips.append(clip("Astronomy", track: astronomy, tags: ["science"]))
        let third = ReviewReplayPlaylist(title: "Weekend", clips: [], createdAt: now)
        state.playlists.append(third)
        try save("Astronomy", in: &state) {
            $0.playlistID = morning
            $0.trackID = astronomy
        }
        var preview = try state.previewDeletion(.playlist(morning), at: now)
        preview = try state.choosingDeletionAction(.replacePlaylist(third.id), for: .playlist, in: preview, at: now)
        XCTAssertEqual(preview.entries[0].issues, [.episodeOutsidePlaylist])
        preview = try state.choosingDeletionAction(.replacePlaylist(evening), for: .playlist, in: preview, at: now)
        XCTAssertEqual(preview.entries[0].issues, [])
        XCTAssertEqual(preview.entries[0].afterCount, 1)
        XCTAssertEqual(
            state.deletionQueryDescription(preview.entries[0].updated.query, preview: preview),
            "Evening | Astronomy"
        )
    }
}
