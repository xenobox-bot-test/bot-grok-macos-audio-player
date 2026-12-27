import AppKit
import Foundation
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ReviewDeletionModelTests: XCTestCase {
    private var directory: URL!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var library: ReviewNotesLibraryModel!
    private var morning: UUID!
    private var evening: UUID!

    private var replay: ReviewReplayModel { player.reviewReplay }

    private func store() -> StudyFileStore<ReviewReplayState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("replay.json"))
    }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("review-smart-collections-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        first = AudioTrack(url: directory.appendingPathComponent("first.mp3"), title: "Learning Habits", duration: 1_200, kind: .podcast)
        second = AudioTrack(url: directory.appendingPathComponent("second.mp3"), title: "Science Weekly", duration: 900, kind: .podcast)
        player = PlayerViewModel(
            library: [first, second],
            controller: PlaybackController(playlist: Playlist(tracks: [first, second], currentTrackID: first.id), engine: StubAudioEngine())
        )
        player.currentDate = { Date(timeIntervalSince1970: 1_800_000_000) }
        engine = StubAudioEngine()
        replay.configureEngine(engine, automaticTimer: false)
        replay.attach(store())
        replay.open(player: player)

        XCTAssertTrue(replay.createPlaylist(title: "Morning Review"))
        morning = try XCTUnwrap(replay.playlist).id
        XCTAssertTrue(replay.addClip(trackID: first.id, title: "Recall", start: "0:10", end: "0:30", notes: "Practice recall"))
        XCTAssertTrue(replay.addClip(trackID: second.id, title: "Stars", start: "1:00", end: "1:30", notes: "Look at the sky"))
        XCTAssertTrue(replay.createPlaylist(title: "Evening Review"))
        evening = try XCTUnwrap(replay.playlist).id
        XCTAssertTrue(replay.addClip(trackID: first.id, title: "Recall", start: "0:10", end: "0:30", notes: "Evening copy"))
        library = ReviewNotesLibraryModel(replay: replay)
    }

    override func tearDown() async throws {
        replay.pause()
        library = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func entry(_ title: String, playlist: UUID? = nil) throws -> ReviewNotesLibraryEntry {
        try XCTUnwrap(replay.saved.notesLibraryEntries().first {
            $0.clip.title == title && (playlist == nil || $0.location.playlistID == playlist)
        })
    }

    private func prepare() throws -> (first: UUID, second: UUID, scoped: UUID, unrelated: UUID) {
        XCTAssertTrue(library.addTags("space", to: try entry("Stars").id))
        XCTAssertTrue(library.addTags("study", to: try entry("Recall", playlist: evening).id))
        let morningID = morning!
        var ids: [UUID] = []
        XCTAssertTrue(replay.changeNotesLibrary("Prepare saved collections") { state in
            var first = ReviewNotesQuery()
            first.tags = ["space"]
            ids.append(try state.saveSmartCollection(name: "First", query: first))
            var second = ReviewNotesQuery()
            second.tags = ["space", "study"]
            second.tagMatch = .any
            ids.append(try state.saveSmartCollection(name: "Second", query: second))
            var scoped = ReviewNotesQuery()
            scoped.playlistID = morningID
            ids.append(try state.saveSmartCollection(name: "Scoped", query: scoped))
            var unrelated = ReviewNotesQuery()
            unrelated.tags = ["study"]
            ids.append(try state.saveSmartCollection(name: "Unrelated", query: unrelated))
        })
        XCTAssertEqual(ids.count, 4)
        return (ids[0], ids[1], ids[2], ids[3])
    }

    func testTagDeletionAndMigrationPersistAsSingleUndoableChange() throws {
        let ids = try prepare()
        XCTAssertTrue(library.openSmartCollection(ids.first))
        let before = replay.saved
        let depth = replay.undoStack.count
        let deletion = try XCTUnwrap(library.makeTagDeletionPreview("space"))
        XCTAssertEqual(deletion.preview.entries.map(\.id), [ids.first, ids.second])
        XCTAssertTrue(deletion.choose(.replaceTag("study"), for: .tag("space")))
        XCTAssertTrue(deletion.choose(.drop, for: .tag("space"), collectionID: ids.second))
        XCTAssertEqual(replay.saved, before)
        XCTAssertEqual(try store().load(), before)

        XCTAssertTrue(deletion.apply())
        let after = replay.saved
        XCTAssertEqual(replay.undoStack.count, depth + 1)
        XCTAssertEqual(try store().load(), after)
        XCTAssertEqual(after.smartCollection(ids.first)?.query.tags, ["study"])
        XCTAssertEqual(after.smartCollection(ids.second)?.query.tags, ["study"])
        XCTAssertEqual(after.smartCollection(ids.unrelated), before.smartCollection(ids.unrelated))
        XCTAssertEqual(library.query.tags, ["study"])
        XCTAssertFalse(library.activeSmartCollectionHasChanges)
        XCTAssertFalse(deletion.apply())

        XCTAssertTrue(deletion.canUndo)
        XCTAssertTrue(deletion.undo())
        XCTAssertEqual(replay.saved, before)
        XCTAssertEqual(try store().load(), before)
        XCTAssertEqual(library.query.tags, ["space"])
        XCTAssertTrue(deletion.canRedo)
        XCTAssertTrue(deletion.redo())
        XCTAssertEqual(replay.saved, after)
        XCTAssertEqual(try store().load(), after)
        XCTAssertEqual(library.query.tags, ["study"])
    }

    func testPlaylistDeletionMigratesCollectionsAndRestoresWithUndo() throws {
        let ids = try prepare()
        let before = replay.saved
        let depth = replay.undoStack.count
        let deletion = try replay.makeDeletionPreview(.playlist(morning))
        XCTAssertEqual(deletion.preview.entries.map(\.id), [ids.first, ids.second, ids.scoped])
        XCTAssertTrue(deletion.choose(.replacePlaylist(evening), for: .playlist))
        XCTAssertTrue(deletion.choose(.drop, for: .tag("space")))
        XCTAssertTrue(deletion.apply())

        let after = replay.saved
        XCTAssertEqual(after.playlists.map(\.id), [evening!])
        XCTAssertEqual(after.selectedID, before.selectedID)
        XCTAssertNil(after.smartCollection(ids.first)?.query.tags.first)
        XCTAssertEqual(after.smartCollection(ids.second)?.query.tags, ["study"])
        XCTAssertEqual(after.smartCollection(ids.scoped)?.query.playlistID, evening)
        XCTAssertEqual(replay.undoStack.count, depth + 1)
        XCTAssertEqual(try store().load(), after)

        XCTAssertTrue(deletion.undo())
        XCTAssertEqual(replay.saved, before)
        XCTAssertEqual(try store().load(), before)
        XCTAssertTrue(replay.redo())
        XCTAssertEqual(replay.saved, after)
    }

    func testKeepingFiltersMatchesExistingDeletionBehavior() throws {
        let ids = try prepare()
        let deletion = try XCTUnwrap(library.makeTagDeletionPreview("space"))
        XCTAssertTrue(deletion.apply())
        XCTAssertEqual(replay.saved.smartCollection(ids.first)?.query.removedTags, ["space"])
        XCTAssertEqual(replay.saved.smartCollection(ids.first)?.query.tags, [])

        let playlist = try replay.makeDeletionPreview(.playlist(morning))
        XCTAssertTrue(playlist.apply())
        XCTAssertEqual(replay.saved.smartCollection(ids.scoped)?.query.playlistID, morning)
        XCTAssertTrue(replay.saved.savedSmartCollectionIssues(
            try XCTUnwrap(replay.saved.smartCollection(ids.scoped))
        ).contains(.missingPlaylist))
    }

    func testPersistenceFailureKeepsPreviewAndAllowsRetry() throws {
        let ids = try prepare()
        let deletion = try replay.makeDeletionPreview(.playlist(morning))
        XCTAssertTrue(deletion.choose(.drop, for: .playlist))
        let before = replay.saved
        let depth = replay.undoStack.count
        let storage = store().fileURL
        let moved = directory.appendingPathComponent("moved.json")
        try FileManager.default.moveItem(at: storage, to: moved)
        try FileManager.default.createDirectory(at: storage, withIntermediateDirectories: false)

        XCTAssertFalse(deletion.apply())
        XCTAssertFalse(deletion.isApplied)
        XCTAssertNotNil(deletion.errorText)
        XCTAssertEqual(replay.saved, before)
        XCTAssertEqual(replay.undoStack.count, depth)

        try FileManager.default.removeItem(at: storage)
        try FileManager.default.moveItem(at: moved, to: storage)
        XCTAssertTrue(deletion.apply())
        XCTAssertNil(replay.saved.smartCollection(ids.scoped)?.query.playlistID)
        XCTAssertEqual(try store().load(), replay.saved)
    }

    func testStalePreviewRefreshesBeforeApplyingAndLaterChangesBlockDedicatedUndo() throws {
        let ids = try prepare()
        let deletion = try XCTUnwrap(library.makeTagDeletionPreview("space"))
        XCTAssertTrue(deletion.choose(.drop, for: .tag("space")))
        XCTAssertTrue(library.renameSmartCollection(ids.first, to: "Renamed"))
        XCTAssertTrue(deletion.isStale)
        XCTAssertFalse(deletion.canApply)
        let before = replay.saved
        XCTAssertFalse(deletion.apply())
        XCTAssertEqual(replay.saved, before)
        XCTAssertFalse(deletion.isStale)
        XCTAssertNotNil(deletion.errorText)
        XCTAssertEqual(deletion.preview.entries.first?.original.name, "Renamed")
        XCTAssertEqual(deletion.preview.entries.first?.action(for: .tag("space")), .drop)

        XCTAssertTrue(deletion.apply())
        XCTAssertTrue(library.renameSmartCollection(ids.first, to: "Later"))
        XCTAssertFalse(deletion.canUndo)
        let later = replay.saved
        XCTAssertFalse(deletion.undo())
        XCTAssertEqual(replay.saved, later)
    }

    func testPendingEditsBlockDeletionAndResetRestoresDefaultChoices() throws {
        _ = try prepare()
        let deletion = try XCTUnwrap(library.makeTagDeletionPreview("space"))
        XCTAssertTrue(deletion.choose(.replaceTag("study"), for: .tag("space")))
        XCTAssertFalse(deletion.choose(.replaceTag("space"), for: .tag("space")))
        XCTAssertNotNil(deletion.errorText)
        XCTAssertTrue(deletion.reset())
        XCTAssertNil(deletion.errorText)
        XCTAssertEqual(deletion.preview.commonAction(for: .tag("space")), .keep)

        replay.draft = replay.saved.playlists[0].clips[0]
        let before = replay.saved
        XCTAssertFalse(deletion.canApply)
        XCTAssertFalse(deletion.apply())
        XCTAssertNil(library.makeTagDeletionPreview("space"))
        XCTAssertThrowsError(try replay.makeDeletionPreview(.playlist(morning)))
        XCTAssertEqual(replay.saved, before)
        replay.draft = nil

        XCTAssertTrue(library.edit(try entry("Stars")))
        XCTAssertFalse(deletion.apply())
        XCTAssertEqual(replay.saved, before)
        replay.annotationDraft = nil
        XCTAssertTrue(deletion.canApply)
    }

    func testManualFilterAndDescriptionsFollowTagDeletion() throws {
        let ids = try prepare()
        library.query.tags = ["space"]
        let deletion = try XCTUnwrap(library.makeTagDeletionPreview("space"))
        let entry = try XCTUnwrap(deletion.preview.entries.first { $0.id == ids.second })
        XCTAssertEqual(deletion.description(of: entry.original.query), "All playlists | #space or #study")
        XCTAssertTrue(deletion.choose(.replaceTag("study"), for: .tag("space")))
        XCTAssertTrue(deletion.apply())
        XCTAssertEqual(library.query.tags, [])
        XCTAssertTrue(library.statusText?.contains("Deleted #space") == true)
        XCTAssertEqual(
            deletion.issueDescription(.missingPlaylist),
            "This collection will refer to a deleted playlist"
        )
    }
}
