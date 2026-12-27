import AppKit
import Foundation
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ReviewSavedSmartCollectionsRepairModelTests: XCTestCase {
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

    private func prepare() throws -> (daily: UUID, eveningScope: UUID, healthy: UUID) {
        XCTAssertTrue(library.addTags("space", to: try entry("Stars").id))
        XCTAssertTrue(library.addTags("study", to: try entry("Recall", playlist: morning).id))
        XCTAssertTrue(library.addTags("old", to: try entry("Recall", playlist: evening).id))
        var daily: UUID!
        var scoped: UUID!
        var healthy: UUID!
        let morningID = morning!
        let eveningID = evening!
        let secondID = second.id
        XCTAssertTrue(replay.changeNotesLibrary("Prepare saved collections") { state in
            var query = ReviewNotesQuery()
            query.tags = ["old"]
            daily = try state.saveSmartCollection(name: "Daily", query: query)
            var scope = ReviewNotesQuery()
            scope.playlistID = eveningID
            scope.trackID = secondID
            scoped = try state.saveSmartCollection(name: "Evening", query: scope)
            var valid = ReviewNotesQuery()
            valid.playlistID = morningID
            healthy = try state.saveSmartCollection(name: "Healthy", query: valid)
        })
        XCTAssertTrue(library.deleteTag("old"))
        return (daily, scoped, healthy)
    }

    private func render() {
        let host = NSHostingView(rootView: ReviewSavedSmartCollectionsRepairView(replay: replay, library: library, onClose: {}))
        host.frame = NSRect(x: 0, y: 0, width: 700, height: 600)
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.fittingSize.width, 0)
        let list = NSHostingView(rootView: ReviewSmartCollectionsView(replay: replay, library: library))
        list.frame = NSRect(x: 0, y: 0, width: 800, height: 200)
        list.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(list.fittingSize.width, 0)
    }

    func testSavedRepairsPersistTogetherAndUndoRedoSynchronizeActiveCollection() throws {
        let ids = try prepare()
        XCTAssertEqual(library.savedSmartCollectionsHealth.affected.map(\.id), [ids.daily, ids.eveningScope])
        XCTAssertTrue(library.openSmartCollection(ids.daily))
        let before = replay.saved
        let history = replay.undoStack.count

        XCTAssertTrue(library.beginSavedSmartCollectionsRepair())
        XCTAssertFalse(library.canApplySavedSmartCollectionsRepair)
        render()
        XCTAssertTrue(library.repairSavedSmartCollectionTag("old", with: .map("space")))
        XCTAssertTrue(library.repairSavedSmartCollectionScope(
            ids.eveningScope, with: ReviewSmartCollectionScope(playlistID: morning, trackID: second.id)
        ))
        let preview = try XCTUnwrap(library.savedSmartCollectionsRepairPreview)
        XCTAssertEqual(preview.entries.map(\.originalCount), [0, 0])
        XCTAssertEqual(preview.entries.map(\.repairedCount), [1, 1])
        XCTAssertEqual(preview.remainingIssueCount, 0)
        XCTAssertEqual(replay.saved, before)
        XCTAssertEqual(try store().load(), before)
        render()

        XCTAssertTrue(library.canApplySavedSmartCollectionsRepair)
        XCTAssertTrue(library.applySavedSmartCollectionsRepair())
        XCTAssertEqual(replay.undoStack.count, history + 1)
        XCTAssertTrue(library.savedSmartCollectionsHealth.affected.isEmpty)
        XCTAssertEqual(library.query.tags, ["space"])
        XCTAssertEqual(library.activeSmartCollectionID, ids.daily)
        XCTAssertEqual(replay.saved.smartCollection(ids.healthy), before.smartCollection(ids.healthy))
        XCTAssertEqual(replay.saved.playlists, before.playlists)
        let after = replay.saved
        XCTAssertEqual(try store().load(), after)
        XCTAssertNotNil(library.savedSmartCollectionsRepairStatus)
        render()

        XCTAssertTrue(library.canUndoSavedSmartCollectionsRepair)
        XCTAssertTrue(library.undoSavedSmartCollectionsRepair())
        XCTAssertEqual(replay.saved, before)
        XCTAssertEqual(try store().load(), before)
        XCTAssertEqual(library.query, before.smartCollection(ids.daily)?.query)
        XCTAssertEqual(library.savedSmartCollectionsHealth.affected.count, 2)

        XCTAssertTrue(library.canRedoSavedSmartCollectionsRepair)
        XCTAssertTrue(library.redoSavedSmartCollectionsRepair())
        XCTAssertEqual(replay.saved, after)
        XCTAssertEqual(try store().load(), after)
        XCTAssertEqual(library.query.tags, ["space"])

        library.closeSavedSmartCollectionsRepair()
        replay.reload()
        XCTAssertEqual(library.smartCollections, after.savedSmartCollections)
    }

    func testFocusedRepairResetAndCancelLeaveOtherCollectionsUnchanged() throws {
        let ids = try prepare()
        XCTAssertFalse(library.repairSavedSmartCollectionTag("old", with: .drop))
        XCTAssertFalse(library.applySavedSmartCollectionsRepair())
        XCTAssertTrue(library.beginSavedSmartCollectionsRepair(focusID: ids.eveningScope))
        let initial = try XCTUnwrap(library.savedSmartCollectionsRepairPreview)
        XCTAssertEqual(initial.entries.map(\.id), [ids.eveningScope])
        let before = replay.saved

        XCTAssertFalse(library.repairSavedSmartCollectionTag("old", with: .drop))
        XCTAssertTrue(library.repairSavedSmartCollectionScope(
            ids.eveningScope, with: ReviewSmartCollectionScope(playlistID: nil, trackID: nil)
        ))
        XCTAssertEqual(library.savedSmartCollectionsRepairPreview?.entries.first?.repairedCount, 3)
        XCTAssertTrue(library.resetSavedSmartCollectionsRepair())
        XCTAssertEqual(library.savedSmartCollectionsRepairPreview, initial)

        XCTAssertTrue(library.repairSavedSmartCollectionScope(
            ids.eveningScope, with: ReviewSmartCollectionScope(playlistID: evening, trackID: nil)
        ))
        library.closeSavedSmartCollectionsRepair()
        XCTAssertNil(library.savedSmartCollectionsRepairPreview)
        XCTAssertEqual(replay.saved, before)

        XCTAssertTrue(library.beginSavedSmartCollectionsRepair(focusID: ids.eveningScope))
        XCTAssertTrue(library.repairSavedSmartCollectionScope(
            ids.eveningScope, with: ReviewSmartCollectionScope(playlistID: evening, trackID: nil)
        ))
        XCTAssertTrue(library.applySavedSmartCollectionsRepair())
        XCTAssertEqual(replay.saved.smartCollection(ids.daily), before.smartCollection(ids.daily))
        XCTAssertEqual(library.savedSmartCollectionsHealth.affected.map(\.id), [ids.daily])
        XCTAssertEqual(library.smartCollectionEntries(ids.eveningScope).count, 1)
    }

    func testStalePreviewRequiresReviewAndDiscardsUnavailableDestinations() throws {
        let ids = try prepare()
        XCTAssertTrue(library.beginSavedSmartCollectionsRepair())
        XCTAssertTrue(library.repairSavedSmartCollectionTag("old", with: .map("space")))
        XCTAssertTrue(library.repairSavedSmartCollectionScope(
            ids.eveningScope, with: ReviewSmartCollectionScope(playlistID: nil, trackID: nil)
        ))
        XCTAssertTrue(library.deleteTag("space"))

        XCTAssertTrue(library.savedSmartCollectionsRepairIsStale)
        XCTAssertFalse(library.canApplySavedSmartCollectionsRepair)
        XCTAssertFalse(library.repairSavedSmartCollectionTag("old", with: .drop))
        let pending = try XCTUnwrap(library.savedSmartCollectionsRepairPreview?.entries.first { $0.id == ids.eveningScope })
        let counts = library.savedSmartCollectionsRepairCounts(pending)
        XCTAssertEqual(counts.before, 0)
        XCTAssertEqual(counts.after, 3)
        render()

        let before = replay.saved
        XCTAssertFalse(library.applySavedSmartCollectionsRepair())
        XCTAssertEqual(replay.saved, before)
        XCTAssertFalse(library.savedSmartCollectionsRepairIsStale)
        XCTAssertTrue(library.savedSmartCollectionsRepairError?.contains("One repair was reset") == true)
        XCTAssertEqual(library.savedSmartCollectionsRepairPreview?.tagRepair("old", collectionID: ids.daily), .keep)

        XCTAssertTrue(library.repairSavedSmartCollectionTag("old", with: .map("study")))
        XCTAssertNil(library.savedSmartCollectionsRepairError)
        XCTAssertTrue(library.applySavedSmartCollectionsRepair())
        XCTAssertEqual(replay.saved.smartCollection(ids.daily)?.query.tags, ["study"])
        XCTAssertTrue(library.savedSmartCollectionsHealth.affected.isEmpty)
    }

    func testFailedSaveRetainsPreviewAndCanBeRetried() throws {
        let ids = try prepare()
        XCTAssertTrue(library.beginSavedSmartCollectionsRepair())
        XCTAssertTrue(library.repairSavedSmartCollectionTag("old", with: .drop))
        let preview = library.savedSmartCollectionsRepairPreview
        let before = replay.saved
        let history = replay.undoStack.count
        let storage = store().fileURL
        let moved = directory.appendingPathComponent("moved.json")
        try FileManager.default.moveItem(at: storage, to: moved)
        try FileManager.default.createDirectory(at: storage, withIntermediateDirectories: false)

        XCTAssertFalse(library.applySavedSmartCollectionsRepair())
        XCTAssertEqual(replay.saved, before)
        XCTAssertEqual(replay.undoStack.count, history)
        XCTAssertEqual(library.savedSmartCollectionsRepairPreview, preview)
        XCTAssertNotNil(library.savedSmartCollectionsRepairError)
        XCTAssertFalse(library.canUndoSavedSmartCollectionsRepair)

        try FileManager.default.removeItem(at: storage)
        try FileManager.default.moveItem(at: moved, to: storage)
        XCTAssertTrue(library.applySavedSmartCollectionsRepair())
        XCTAssertEqual(replay.saved.smartCollection(ids.daily)?.query.tags, [])
        XCTAssertEqual(replay.saved.smartCollection(ids.daily)?.query.removedTags, [])
        XCTAssertEqual(library.smartCollectionEntries(ids.daily).count, 3)
        XCTAssertEqual(try store().load(), replay.saved)
    }

    func testRepairUndoDoesNotUndoLaterChangesAndActiveUnsavedFiltersArePreserved() throws {
        let ids = try prepare()
        XCTAssertTrue(library.openSmartCollection(ids.daily))
        library.query.text = "Evening copy"
        XCTAssertTrue(library.beginSavedSmartCollectionsRepair(focusID: ids.daily))
        XCTAssertTrue(library.repairSavedSmartCollectionTag("old", with: .map("study")))
        XCTAssertTrue(library.applySavedSmartCollectionsRepair())
        XCTAssertEqual(library.query.text, "Evening copy")
        XCTAssertTrue(library.activeSmartCollectionHasChanges)

        XCTAssertTrue(library.renameSmartCollection(ids.healthy, to: "Renamed"))
        XCTAssertFalse(library.canUndoSavedSmartCollectionsRepair)
        let before = replay.saved
        XCTAssertFalse(library.undoSavedSmartCollectionsRepair())
        XCTAssertEqual(replay.saved, before)
        XCTAssertTrue(library.savedSmartCollectionsRepairIsStale)
        XCTAssertTrue(library.refreshSavedSmartCollectionsRepair())
        XCTAssertFalse(library.savedSmartCollectionsRepairIsStale)
    }

    func testPendingClipEditsBlockApplyingAndIssueDescriptionsExplainProblems() throws {
        let ids = try prepare()
        XCTAssertTrue(library.beginSavedSmartCollectionsRepair())
        XCTAssertTrue(library.repairSavedSmartCollectionTag("old", with: .map("space")))
        let scoped = try XCTUnwrap(replay.saved.smartCollection(ids.eveningScope))
        let description = library.savedSmartCollectionIssueDescription(.episodeOutsidePlaylist, collection: scoped)
        XCTAssertTrue(description.contains("Science Weekly"))
        XCTAssertTrue(description.contains("Evening Review"))

        replay.draft = replay.saved.playlists[0].clips[0]
        XCTAssertFalse(library.canApplySavedSmartCollectionsRepair)
        let before = replay.saved
        XCTAssertFalse(library.applySavedSmartCollectionsRepair())
        XCTAssertEqual(replay.saved, before)
        replay.draft = nil
        XCTAssertTrue(library.canApplySavedSmartCollectionsRepair)
        XCTAssertTrue(library.applySavedSmartCollectionsRepair())
    }
}
