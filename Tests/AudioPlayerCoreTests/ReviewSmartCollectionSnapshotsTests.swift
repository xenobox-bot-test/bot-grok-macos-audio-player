import Foundation
import XCTest
@testable import AudioPlayerCore

final class ReviewSmartCollectionSnapshotsTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func clip(_ title: String, notes: String = "", tags: [String]? = nil) -> ReviewReplayClip {
        var value = ReviewReplayClip(
            title: title,
            source: PodcastGlossarySource(trackID: UUID(), episodeTitle: title + " Episode", show: "Daily Podcast", timestamp: 10),
            notes: notes,
            start: 10,
            end: 40
        )
        value.tags = tags
        return value
    }

    private func fixture() -> ReviewReplayState {
        var value = ReviewReplayState()
        let playlist = ReviewReplayPlaylist(title: "Morning", clips: [
            clip("Alpha", notes: "First note", tags: ["study"]),
            clip("Beta", notes: "Second note", tags: ["study"]),
            clip("Gamma", notes: "Third note", tags: ["other"])
        ], createdAt: now)
        value.playlists = [playlist]
        value.selectedID = playlist.id
        return value
    }

    func testSnapshotTracksAddedRemovedAndUnchangedClips() throws {
        var state = fixture()
        var query = ReviewNotesQuery()
        query.tags = ["study"]
        let collectionID = try state.saveSmartCollection(name: "Study Clips", query: query)

        XCTAssertNil(state.smartCollectionDiff(collectionID, at: now))
        let snapshot = try state.markSmartCollectionChecked(collectionID, at: now)
        XCTAssertEqual(snapshot.clipIDs.count, 2)

        let initialDiff = try XCTUnwrap(state.smartCollectionDiff(collectionID, at: now))
        XCTAssertFalse(initialDiff.hasChanges)
        XCTAssertEqual(initialDiff.addedCount, 0)
        XCTAssertEqual(initialDiff.removedCount, 0)
        XCTAssertEqual(initialDiff.unchangedCount, 2)

        let gammaLocation = state.notesLibraryEntries()[2].id
        let alphaLocation = state.notesLibraryEntries()[0].id
        try state.editClipTags(.add(["study"]), at: [gammaLocation])
        try state.editClipTags(.remove(["study"]), at: [alphaLocation])

        let changedDiff = try XCTUnwrap(state.smartCollectionDiff(collectionID, at: now.addingTimeInterval(300)))
        XCTAssertTrue(changedDiff.hasChanges)
        XCTAssertEqual(changedDiff.added.map(\.clip.title), ["Gamma"])
        XCTAssertEqual(changedDiff.removedCount, 1)
        XCTAssertEqual(changedDiff.unchangedCount, 1)

        let newPlaylistID = try state.createPlaylistFromNewSmartCollectionClips(collectionID, at: now.addingTimeInterval(300))
        let newPlaylist = try XCTUnwrap(state.playlists.first { $0.id == newPlaylistID })
        XCTAssertEqual(newPlaylist.title, "Study Clips (New)")
        XCTAssertEqual(newPlaylist.clips.map(\.title), ["Gamma"])

        try state.markSmartCollectionChecked(collectionID, at: now.addingTimeInterval(600))
        let afterRecheck = try XCTUnwrap(state.smartCollectionDiff(collectionID, at: now.addingTimeInterval(600)))
        XCTAssertFalse(afterRecheck.hasChanges)
        XCTAssertNoThrow(try state.validate())
    }

    func testDeleteCollectionCleansUpSnapshotAndValidationCatchesOrphans() throws {
        var state = fixture()
        let collectionID = try state.saveSmartCollection(name: "All", query: ReviewNotesQuery())
        try state.markSmartCollectionChecked(collectionID, at: now)
        XCTAssertNotNil(state.smartCollectionSnapshot(collectionID))

        try state.deleteSmartCollection(collectionID)
        XCTAssertNil(state.smartCollectionSnapshots)
        XCTAssertNoThrow(try state.validate())

        state.smartCollectionSnapshots = [
            ReviewSmartCollectionSnapshot(collectionID: UUID(), checkedAt: now, clipIDs: [])
        ]
        XCTAssertThrowsError(try state.validate())
    }

    func testErrorsWhenBaselineMissingOrNoNewClipsExist() throws {
        var state = fixture()
        let collectionID = try state.saveSmartCollection(name: "All", query: ReviewNotesQuery())

        XCTAssertThrowsError(try state.clearSmartCollectionSnapshot(collectionID))
        XCTAssertThrowsError(try state.createPlaylistFromNewSmartCollectionClips(collectionID, at: now))
        XCTAssertThrowsError(try state.markSmartCollectionChecked(collectionID, at: Date(timeIntervalSince1970: .nan)))

        try state.markSmartCollectionChecked(collectionID, at: now)
        XCTAssertThrowsError(try state.createPlaylistFromNewSmartCollectionClips(collectionID, at: now))

        try state.clearSmartCollectionSnapshot(collectionID)
        XCTAssertNil(state.smartCollectionSnapshot(collectionID))
    }
}
