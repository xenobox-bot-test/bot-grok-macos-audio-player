import Foundation
import XCTest
@testable import AudioPlayerCore

final class ReviewSmartCollectionsRemappingTests: XCTestCase {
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

    private func preview(_ state: ReviewReplayState, _ collections: [ReviewSmartCollection]) throws -> ReviewSmartCollectionImportPreview {
        try state.previewSmartCollectionsImport(ReviewSmartCollectionsBackup(collections: collections, exportedAt: now))
    }

    func testTagIssuesGroupSharedTagsAndMappingUpdatesEveryAffectedCollection() throws {
        let state = fixture()
        let first = collection("First") { $0.tags = ["research", "science"]; $0.text = "Notes" }
        let second = collection("Second") { $0.tags = ["research", "old"]; $0.tagMatch = .any }
        let valid = collection("Valid") { $0.tags = ["space"] }
        let initial = try preview(state, [first, second, valid])

        let issues = state.smartCollectionImportTagIssues(initial)
        XCTAssertEqual(issues.map(\.tag), ["research", "old"])
        XCTAssertEqual(issues[0].collections.map(\.name), ["First", "Second"])
        XCTAssertEqual(initial.withMissingTags.count, 2)

        let mapped = try state.repairingSmartCollectionImportTag("#Research", with: .map(" SCIENCE "), in: initial)
        XCTAssertEqual(mapped.entries[0].incoming.query.tags, ["science"])
        XCTAssertEqual(mapped.entries[0].incoming.query.text, "Notes")
        XCTAssertEqual(mapped.entries[1].incoming.query.tags, ["science", "old"])
        XCTAssertEqual(mapped.entries[1].incoming.query.tagMatch, .any)
        XCTAssertEqual(mapped.entries[2].incoming, valid)
        XCTAssertEqual(mapped.withMissingTags.map { $0.incoming.name }, ["Second"])
        XCTAssertEqual(mapped.sourceBackup, initial.backup)
        XCTAssertEqual(state.smartCollectionImportMatchCount(mapped.entries[0].incoming, at: now), 2)

        let dropped = try state.repairingSmartCollectionImportTag("old", with: .drop, in: mapped)
        XCTAssertTrue(dropped.withWarnings.isEmpty)
        XCTAssertEqual(dropped.entries[1].incoming.query.tags, ["science"])
        XCTAssertEqual(state.smartCollectionImportTagIssues(dropped).map(\.tag), ["research", "old"])

        let restored = try state.repairingSmartCollectionImportTag("research", with: .keep, in: dropped)
        XCTAssertEqual(restored.entries[0].incoming, first)
        XCTAssertEqual(restored.withMissingTags.count, 2)
        let reset = try state.repairingSmartCollectionImportTag("old", with: .keep, in: restored)
        XCTAssertEqual(reset, initial)
        XCTAssertTrue(state.savedSmartCollections.isEmpty)
    }

    func testRemovedTagsCanBeMappedOrDroppedWithoutChangingValidFilters() throws {
        let state = fixture()
        let all = collection("All") {
            $0.tags = ["study"]
            $0.removedTags = ["deleted"]
        }
        let any = collection("Any") {
            $0.tags = ["space"]
            $0.removedTags = ["deleted"]
            $0.tagMatch = .any
        }
        let valid = collection("Valid") { $0.tags = ["science"] }
        let restoredTag = collection("Restored") { $0.removedTags = ["science"] }
        let initial = try preview(state, [all, any, valid, restoredTag])
        XCTAssertEqual(state.smartCollectionImportMatchCount(all, at: now), 0)

        let mapped = try state.repairingSmartCollectionImportTag("deleted", with: .map("science"), in: initial)
        XCTAssertEqual(mapped.entries[0].incoming.query.tags, ["study", "science"])
        XCTAssertTrue(mapped.entries[0].incoming.query.removedTags.isEmpty)
        XCTAssertEqual(state.smartCollectionImportMatchCount(mapped.entries[0].incoming, at: now), 1)
        XCTAssertEqual(state.smartCollectionImportMatchCount(mapped.entries[1].incoming, at: now), 3)

        let dropped = try state.repairingSmartCollectionImportTag("science", with: .drop, in: mapped)
        XCTAssertEqual(dropped.entries[2].incoming, valid)
        XCTAssertTrue(dropped.entries[3].incoming.query.removedTags.isEmpty)
        XCTAssertEqual(state.smartCollectionImportMatchCount(dropped.entries[3].incoming, at: now), 3)
        XCTAssertTrue(dropped.withWarnings.isEmpty)
    }

    func testMultipleTagMappingsAreAppliedTogetherAndCanBeChanged() throws {
        let state = fixture()
        let item = collection("Combined") { $0.tags = ["alpha", "beta"]; $0.tagMatch = .any }
        var current = try preview(state, [item])
        current = try state.repairingSmartCollectionImportTag("alpha", with: .map("space"), in: current)
        current = try state.repairingSmartCollectionImportTag("beta", with: .map("space"), in: current)
        XCTAssertEqual(current.entries[0].incoming.query.tags, ["space"])
        current = try state.repairingSmartCollectionImportTag("alpha", with: .map("study"), in: current)
        XCTAssertEqual(current.entries[0].incoming.query.tags, ["study", "space"])
        XCTAssertEqual(current.remapping.count, 2)
    }

    func testMissingPlaylistAndEpisodeScopesAreRepairedPerCollection() throws {
        var state = fixture()
        let morning = state.playlists[0].id
        let evening = state.playlists[1].id
        let learning = state.playlists[0].clips[0].source.trackID
        let missingPlaylist = UUID()
        let missingEpisode = UUID()
        let first = collection("First") {
            $0.playlistID = missingPlaylist
            $0.trackID = missingEpisode
            $0.sort = .title
        }
        let second = collection("Second") { $0.playlistID = missingPlaylist }
        let initial = try preview(state, [first, second])
        XCTAssertEqual(state.smartCollectionImportScopeIssues(initial).map(\.id), [first.id, second.id])
        XCTAssertTrue(initial.entries[0].missingPlaylist)
        XCTAssertTrue(initial.entries[0].missingEpisode)

        let partial = try state.repairingSmartCollectionImportScope(
            first.id,
            with: ReviewSmartCollectionScope(playlistID: morning, trackID: missingEpisode),
            in: initial
        )
        XCTAssertFalse(partial.entries[0].missingPlaylist)
        XCTAssertTrue(partial.entries[0].missingEpisode)
        XCTAssertFalse(partial.entries[0].episodeOutsidePlaylist)

        let repaired = try state.repairingSmartCollectionImportScope(
            first.id,
            with: ReviewSmartCollectionScope(playlistID: evening, trackID: learning),
            in: partial
        )
        XCTAssertFalse(repaired.entries[0].hasWarnings)
        XCTAssertTrue(repaired.entries[1].missingPlaylist)
        XCTAssertEqual(repaired.entries[0].incoming.query.sort, .title)
        XCTAssertEqual(state.smartCollectionImportMatchCount(repaired.entries[0].incoming, at: now), 1)

        let cleared = try state.repairingSmartCollectionImportScope(
            second.id,
            with: ReviewSmartCollectionScope(playlistID: nil, trackID: nil),
            in: repaired
        )
        XCTAssertTrue(cleared.withWarnings.isEmpty)
        XCTAssertEqual(state.smartCollectionImportMatchCount(cleared.entries[1].incoming, at: now), 3)

        let originalPlaylists = state.playlists
        XCTAssertTrue(try state.applySmartCollectionsImport(cleared, mode: .keepExisting))
        XCTAssertEqual(state.savedSmartCollections, cleared.entries.map(\.incoming))
        XCTAssertEqual(state.playlists, originalPlaylists)
        let data = try JSONEncoder().encode(state)
        XCTAssertEqual(try JSONDecoder().decode(ReviewReplayState.self, from: data), state)
    }

    func testDetectsEpisodeOutsideExistingPlaylistAndRepairsIt() throws {
        let state = fixture()
        let morning = state.playlists[0].id
        let evening = state.playlists[1].id
        let astronomy = state.playlists[0].clips[1].source.trackID
        let mismatched = collection("Mismatch") {
            $0.playlistID = evening
            $0.trackID = astronomy
        }
        let valid = collection("Valid") {
            $0.playlistID = morning
            $0.trackID = astronomy
        }
        let episodeOnly = collection("Episode") { $0.trackID = astronomy }
        let initial = try preview(state, [mismatched, valid, episodeOnly])
        XCTAssertFalse(initial.entries[0].missingPlaylist)
        XCTAssertFalse(initial.entries[0].missingEpisode)
        XCTAssertTrue(initial.entries[0].episodeOutsidePlaylist)
        XCTAssertEqual(initial.withMismatchedScopes.map(\.id), [mismatched.id])
        XCTAssertEqual(state.smartCollectionImportScopeIssues(initial).map(\.id), [mismatched.id])
        XCTAssertEqual(state.smartCollectionImportMatchCount(mismatched, at: now), 0)

        for scope in [
            ReviewSmartCollectionScope(playlistID: morning, trackID: astronomy),
            ReviewSmartCollectionScope(playlistID: nil, trackID: astronomy),
            ReviewSmartCollectionScope(playlistID: evening, trackID: nil)
        ] {
            let repaired = try state.repairingSmartCollectionImportScope(mismatched.id, with: scope, in: initial)
            XCTAssertTrue(repaired.withMismatchedScopes.isEmpty)
            XCTAssertEqual(state.smartCollectionImportMatchCount(repaired.entries[0].incoming, at: now), 1)
            XCTAssertEqual(state.smartCollectionImportScopeIssues(repaired).map(\.id), [mismatched.id])
        }
        let restored = try state.repairingSmartCollectionImportScope(mismatched.id, with: nil, in: initial)
        XCTAssertEqual(restored, initial)
    }

    func testInvalidRepairsAndRepairsToValidFiltersAreRejected() throws {
        let state = fixture()
        let missing = collection("Missing") {
            $0.tags = ["unknown"]
            $0.playlistID = UUID()
        }
        let valid = collection("Valid") {
            $0.tags = ["science"]
            $0.playlistID = state.playlists[0].id
        }
        let initial = try preview(state, [missing, valid])
        XCTAssertThrowsError(try state.repairingSmartCollectionImportTag("unknown", with: .map("absent"), in: initial))
        XCTAssertThrowsError(try state.repairingSmartCollectionImportTag("unknown", with: .map(""), in: initial))
        XCTAssertThrowsError(try state.repairingSmartCollectionImportTag("science", with: .drop, in: initial))
        XCTAssertThrowsError(try state.repairingSmartCollectionImportTag("absent", with: .drop, in: initial))
        XCTAssertThrowsError(try state.repairingSmartCollectionImportScope(
            valid.id, with: ReviewSmartCollectionScope(playlistID: nil, trackID: nil), in: initial
        ))
        XCTAssertThrowsError(try state.repairingSmartCollectionImportScope(
            UUID(), with: nil, in: initial
        ))
        XCTAssertThrowsError(try state.repairingSmartCollectionImportScope(
            missing.id, with: ReviewSmartCollectionScope(playlistID: UUID(), trackID: nil), in: initial
        ))
        XCTAssertThrowsError(try state.repairingSmartCollectionImportScope(
            missing.id, with: ReviewSmartCollectionScope(playlistID: nil, trackID: UUID()), in: initial
        ))
    }

    func testLibraryChangesRejectStaleRepairsAndRefreshKeepsValidOnes() throws {
        var state = fixture()
        let evening = state.playlists[1].id
        let item = collection("Imported") {
            $0.tags = ["unknown", "other"]
            $0.playlistID = UUID()
        }
        var current = try preview(state, [item])
        current = try state.repairingSmartCollectionImportTag("unknown", with: .map("space"), in: current)
        current = try state.repairingSmartCollectionImportTag("other", with: .map("science"), in: current)
        current = try state.repairingSmartCollectionImportScope(
            item.id, with: ReviewSmartCollectionScope(playlistID: evening, trackID: nil), in: current
        )

        state.playlists[0].clips.remove(at: 1)
        state.playlists.remove(at: 1)
        let before = state
        XCTAssertThrowsError(try state.applySmartCollectionsImport(current, mode: .keepExisting))
        XCTAssertEqual(state, before)

        let refreshed = try state.refreshedSmartCollectionsImport(current)
        XCTAssertEqual(refreshed.discardedRepairs, 2)
        XCTAssertEqual(refreshed.preview.remapping.tags, ["other": .map("science")])
        XCTAssertTrue(refreshed.preview.remapping.scopes.isEmpty)
        XCTAssertEqual(refreshed.preview.entries[0].incoming.query.tags, ["unknown", "science"])
        XCTAssertTrue(refreshed.preview.entries[0].missingPlaylist)
        XCTAssertTrue(try state.applySmartCollectionsImport(refreshed.preview, mode: .keepExisting))
    }

    func testMovingEpisodeBetweenPlaylistsInvalidatesRepairedPreview() throws {
        var state = fixture()
        let morning = state.playlists[0].id
        let astronomy = state.playlists[0].clips[1]
        let item = collection("Imported") {
            $0.playlistID = UUID()
            $0.trackID = astronomy.source.trackID
        }
        let initial = try preview(state, [item])
        let repaired = try state.repairingSmartCollectionImportScope(
            item.id,
            with: ReviewSmartCollectionScope(playlistID: morning, trackID: astronomy.source.trackID),
            in: initial
        )
        state.playlists[0].clips.remove(at: 1)
        state.playlists[1].clips.append(astronomy)
        XCTAssertThrowsError(try state.applySmartCollectionsImport(repaired, mode: .replaceAll))
        let refreshed = try state.refreshedSmartCollectionsImport(repaired)
        XCTAssertEqual(refreshed.discardedRepairs, 0)
        XCTAssertEqual(refreshed.preview.withMismatchedScopes.count, 1)
    }

    func testRepairsRespectImportModesAndUpdateConflictClassification() throws {
        let base = fixture()
        let incoming = collection("Daily") { $0.tags = ["unknown"] }
        let existing = collection("Daily") { $0.tags = ["science"] }
        let local = collection("Local") { _ in }
        for mode in ReviewSmartCollectionImportMode.allCases {
            var state = base
            state.smartCollections = [existing, local]
            let initial = try preview(state, [incoming])
            XCTAssertEqual(initial.conflicts.count, 1)
            let repaired = try state.repairingSmartCollectionImportTag("unknown", with: .map("science"), in: initial)
            XCTAssertEqual(repaired.unchanged.count, 1)
            XCTAssertEqual(repaired.conflicts.count, 0)

            let changed = try state.repairingSmartCollectionImportTag("unknown", with: .map("space"), in: repaired)
            XCTAssertEqual(changed.conflicts.count, 1)
            let applied = try state.applySmartCollectionsImport(changed, mode: mode)
            switch mode {
            case .keepExisting:
                XCTAssertFalse(applied)
                XCTAssertEqual(state.savedSmartCollections, [existing, local])
            case .overwriteMatching:
                XCTAssertTrue(applied)
                XCTAssertEqual(state.savedSmartCollections.map(\.name), ["Daily", "Local"])
                XCTAssertEqual(state.savedSmartCollections[0].query.tags, ["space"])
                XCTAssertEqual(state.savedSmartCollections[0].id, existing.id)
            case .replaceAll:
                XCTAssertTrue(applied)
                XCTAssertEqual(state.savedSmartCollections.map(\.name), ["Daily"])
                XCTAssertEqual(state.savedSmartCollections[0].query.tags, ["space"])
            }
        }
    }
}
