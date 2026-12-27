import AppKit
import Foundation
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ReviewSmartCollectionsModelTests: XCTestCase {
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

    func testSaveOpenAndLiveCountsRestoreAllFilters() throws {
        let recall = try entry("Recall", playlist: morning)
        let stars = try entry("Stars")
        XCTAssertTrue(library.addTags("study", to: recall.id))
        XCTAssertTrue(library.addTags("study", to: stars.id))

        var query = ReviewNotesQuery()
        query.text = "a"
        query.playlistID = morning
        query.content = .withNotes
        query.sort = .title
        query.tags = ["study"]
        library.query = query
        let undoCount = replay.undoStack.count
        let id = try XCTUnwrap(library.saveSmartCollection(name: "Morning Study"))
        XCTAssertEqual(replay.undoStack.count, undoCount + 1)
        XCTAssertEqual(library.activeSmartCollectionID, id)
        XCTAssertFalse(library.activeSmartCollectionHasChanges)
        XCTAssertEqual(try store().load()?.smartCollection(id)?.query, query)

        library.resetFilters()
        XCTAssertNil(library.activeSmartCollectionID)
        library.selectAllResults()
        XCTAssertTrue(library.openSmartCollection(id))
        XCTAssertEqual(library.query, query)
        XCTAssertTrue(library.selection.isEmpty)
        XCTAssertEqual(library.results.map(\.clip.title), ["Recall", "Stars"])
        XCTAssertEqual(library.smartCollectionSummaries.map(\.count), [2])

        XCTAssertTrue(library.replaceTags("", for: stars.id))
        XCTAssertEqual(library.smartCollectionSummaries.map(\.count), [1])
        XCTAssertTrue(library.addTags("study", to: stars.id))
        XCTAssertEqual(library.smartCollectionSummaries.map(\.count), [2])

        library.query.sort = .episode
        XCTAssertTrue(library.activeSmartCollectionHasChanges)
        XCTAssertTrue(library.updateSmartCollection(id))
        XCTAssertFalse(library.activeSmartCollectionHasChanges)
        XCTAssertEqual(replay.saved.smartCollection(id)?.query.sort, .episode)

        let summary = library.smartCollectionSummary(try XCTUnwrap(replay.saved.smartCollection(id)))
        XCTAssertTrue(summary.contains("Morning Review"))
        XCTAssertTrue(summary.contains("#study"))
        XCTAssertTrue(summary.contains("Episode and Time"))
    }

    func testManageCollectionsPersistsWithUndoAndRedo() throws {
        let a = try XCTUnwrap(library.saveSmartCollection(name: "A"))
        library.query.text = "sky"
        let b = try XCTUnwrap(library.saveSmartCollection(name: "B"))
        library.query.text = "recall"
        let c = try XCTUnwrap(library.saveSmartCollection(name: "C"))

        XCTAssertTrue(library.renameSmartCollection(a, to: "First"))
        XCTAssertTrue(library.moveSmartCollection(c, by: -1))
        XCTAssertEqual(library.smartCollections.map(\.id), [a, c, b])
        XCTAssertTrue(library.reorderSmartCollections(from: IndexSet(integer: 0), to: 3))
        XCTAssertEqual(library.smartCollections.map(\.id), [c, b, a])

        let beforeDelete = replay.saved
        XCTAssertTrue(library.deleteSmartCollection(c))
        XCTAssertNil(library.activeSmartCollectionID)
        XCTAssertEqual(library.smartCollections.map(\.id), [b, a])
        XCTAssertTrue(library.undoChange())
        XCTAssertEqual(replay.saved, beforeDelete)
        XCTAssertTrue(library.redoChange())
        XCTAssertEqual(library.smartCollections.map(\.id), [b, a])

        replay.reload()
        XCTAssertEqual(library.smartCollections.map(\.name), ["B", "First"])
        XCTAssertEqual(try store().load(), replay.saved)
        XCTAssertFalse(library.openSmartCollection(c))
        XCTAssertNotNil(library.errorText)
    }

    func testInvalidAndUnchangedOperationsDoNotCreateHistory() throws {
        let a = try XCTUnwrap(library.saveSmartCollection(name: "A"))
        let count = replay.undoStack.count
        let before = replay.saved
        XCTAssertNil(library.saveSmartCollection(name: "a"))
        XCTAssertNotNil(library.errorText)
        XCTAssertFalse(library.renameSmartCollection(a, to: " "))
        XCTAssertFalse(library.moveSmartCollection(a, by: -1))
        XCTAssertFalse(library.moveSmartCollection(a, by: 1))
        XCTAssertTrue(library.updateSmartCollection(a))
        XCTAssertNil(library.errorText)
        XCTAssertEqual(replay.saved, before)
        XCTAssertEqual(replay.undoStack.count, count)
    }

    func testTagRenameMergeAndRemovalSynchronizeOpenCollectionAndHistory() throws {
        let recall = try entry("Recall", playlist: morning)
        let stars = try entry("Stars")
        XCTAssertTrue(library.addTags("science, space", to: recall.id))
        XCTAssertTrue(library.addTags("space", to: stars.id))
        library.toggleTagFilter("science")
        library.toggleTagFilter("space")
        library.query.tagMatch = .any
        let id = try XCTUnwrap(library.saveSmartCollection(name: "Topics"))

        XCTAssertTrue(library.renameTag("science", to: "research"))
        XCTAssertEqual(replay.saved.smartCollection(id)?.query.tags, ["research", "space"])
        XCTAssertEqual(library.query.tags, ["research", "space"])
        XCTAssertTrue(library.renameTag("research", to: "space"))
        XCTAssertEqual(replay.saved.smartCollection(id)?.query.tags, ["space"])
        XCTAssertEqual(library.query.tags, ["space"])

        XCTAssertTrue(library.deleteTag("space"))
        XCTAssertEqual(replay.saved.smartCollection(id)?.query.removedTags, ["space"])
        XCTAssertEqual(library.query.removedTags, ["space"])
        XCTAssertTrue(library.results.isEmpty)
        XCTAssertEqual(library.smartCollectionSummaries.first?.count, 0)
        XCTAssertFalse(library.activeSmartCollectionHasChanges)

        XCTAssertTrue(library.undoChange())
        XCTAssertEqual(replay.saved.smartCollection(id)?.query.tags, ["space"])
        XCTAssertEqual(library.query.tags, ["space"])
        XCTAssertTrue(library.query.removedTags.isEmpty)
        XCTAssertEqual(library.results.count, 2)
        XCTAssertTrue(library.redoChange())
        XCTAssertEqual(library.query.removedTags, ["space"])

        library.discardRemovedTagFilters()
        XCTAssertEqual(library.results.count, 3)
        XCTAssertTrue(library.activeSmartCollectionHasChanges)
        XCTAssertTrue(library.updateSmartCollection(id))
        XCTAssertEqual(library.smartCollectionSummaries.first?.count, 3)
    }

    func testDeletingClipsAndPlaylistsKeepsCollectionScope() throws {
        let stars = try entry("Stars")
        XCTAssertTrue(library.addTags("space", to: stars.id))
        library.toggleTagFilter("space")
        let tagged = try XCTUnwrap(library.saveSmartCollection(name: "Space"))

        library.resetFilters()
        library.query.playlistID = evening
        let scoped = try XCTUnwrap(library.saveSmartCollection(name: "Evening"))
        XCTAssertEqual(library.smartCollectionSummaries.map(\.count), [1, 1])

        XCTAssertTrue(replay.select(morning))
        XCTAssertTrue(replay.removeClip(stars.clip.id))
        XCTAssertEqual(replay.saved.smartCollection(tagged)?.query.removedTags, ["space"])
        XCTAssertEqual(library.smartCollectionSummaries.map(\.count), [0, 1])

        XCTAssertTrue(replay.select(evening))
        XCTAssertTrue(replay.deletePlaylist())
        XCTAssertEqual(replay.saved.smartCollection(scoped)?.query.playlistID, evening)
        XCTAssertEqual(library.smartCollectionSummaries.map(\.count), [0, 0])
        XCTAssertTrue(library.smartCollectionSummary(try XCTUnwrap(replay.saved.smartCollection(scoped))).contains("Deleted playlist"))

        XCTAssertTrue(library.undoChange())
        XCTAssertEqual(library.smartCollectionSummaries.map(\.count), [0, 1])
        XCTAssertTrue(library.undoChange())
        XCTAssertEqual(library.smartCollectionSummaries.map(\.count), [1, 1])
    }

    func testCreateAndPlayFromCollectionIgnoresCurrentFiltersAndSelection() throws {
        library.query.text = "a"
        library.query.sort = .title
        library.query.playlistID = morning
        let id = try XCTUnwrap(library.saveSmartCollection(name: "Sorted"))

        library.resetFilters()
        library.query.text = "Evening copy"
        library.selectAllResults()
        let current = library.query

        let created = try XCTUnwrap(library.createPlaylist(fromSmartCollection: id))
        XCTAssertEqual(replay.saved.playlists.first { $0.id == created }?.clips.map(\.title), ["Recall", "Stars"])
        XCTAssertEqual(replay.saved.selectedID, evening)
        XCTAssertFalse(replay.isPlaying)
        XCTAssertEqual(library.query, current)

        let playing = try XCTUnwrap(library.createPlaylist(fromSmartCollection: id, play: true))
        XCTAssertEqual(replay.saved.selectedID, playing)
        XCTAssertEqual(replay.playlist?.title, "Sorted (2)")
        XCTAssertTrue(replay.isPlaying)
        XCTAssertEqual(replay.currentClip?.title, "Recall")
        engine.currentTime = 30
        replay.tick()
        XCTAssertTrue(replay.isPlaying)
        XCTAssertEqual(replay.currentClip?.title, "Stars")

        XCTAssertTrue(library.undoChange())
        XCTAssertFalse(replay.saved.playlists.contains { $0.id == playing })
        XCTAssertNotNil(replay.saved.smartCollection(id))
    }

    func testEmptyAndUnavailableCollectionsDoNotStartPlayback() throws {
        library.query.text = "no such clip"
        let empty = try XCTUnwrap(library.saveSmartCollection(name: "Empty"))
        library.resetFilters()
        let all = try XCTUnwrap(library.saveSmartCollection(name: "Everything"))
        let count = replay.saved.playlists.count

        XCTAssertNil(library.createPlaylist(fromSmartCollection: empty))
        XCTAssertNil(library.createPlaylist(fromSmartCollection: empty, play: true))
        XCTAssertNotNil(library.errorText)

        let emptyPlayer = PlayerViewModel(
            library: [],
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: StubAudioEngine())
        )
        replay.open(player: emptyPlayer)
        XCTAssertNil(library.createPlaylist(fromSmartCollection: all, play: true))
        XCTAssertEqual(replay.saved.playlists.count, count)
        XCTAssertNotNil(library.createPlaylist(fromSmartCollection: all, title: "Offline"))
        XCTAssertEqual(replay.saved.playlists.count, count + 1)
    }

    func testEditingAndPersistenceFailuresBlockCollectionChanges() throws {
        let id = try XCTUnwrap(library.saveSmartCollection(name: "Saved"))
        let stars = try entry("Stars")
        XCTAssertTrue(library.edit(stars))
        let before = replay.saved
        XCTAssertNil(library.saveSmartCollection(name: "Blocked"))
        XCTAssertFalse(library.renameSmartCollection(id, to: "Blocked"))
        XCTAssertFalse(library.updateSmartCollection(id))
        XCTAssertFalse(library.deleteSmartCollection(id))
        XCTAssertNil(library.createPlaylist(fromSmartCollection: id, play: true))
        XCTAssertEqual(replay.saved, before)
        XCTAssertTrue(library.openSmartCollection(id))
        replay.cancelAnnotation()

        let count = replay.undoStack.count
        let storage = store().fileURL
        let moved = directory.appendingPathComponent("moved.json")
        try FileManager.default.moveItem(at: storage, to: moved)
        try FileManager.default.createDirectory(at: storage, withIntermediateDirectories: false)

        XCTAssertFalse(library.deleteSmartCollection(id))
        XCTAssertNil(library.saveSmartCollection(name: "Unsaved"))
        XCTAssertEqual(replay.saved, before)
        XCTAssertEqual(replay.undoStack.count, count)
        XCTAssertEqual(library.activeSmartCollectionID, id)

        try FileManager.default.removeItem(at: storage)
        try FileManager.default.moveItem(at: moved, to: storage)
        XCTAssertTrue(library.deleteSmartCollection(id))
    }

    func testLegacyLibraryCanSaveCollectionsAndRenderViews() throws {
        let data = try JSONEncoder().encode(replay.saved)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object.removeValue(forKey: "smartCollections")
        let legacy = try JSONDecoder().decode(
            ReviewReplayState.self,
            from: JSONSerialization.data(withJSONObject: object)
        )
        try store().save(legacy)
        replay.reload()
        XCTAssertTrue(library.smartCollections.isEmpty)

        let emptyHost = NSHostingView(rootView: ReviewSmartCollectionsView(replay: replay, library: library))
        emptyHost.frame = NSRect(x: 0, y: 0, width: 800, height: 200)
        emptyHost.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(emptyHost.fittingSize.width, 0)

        let id = try XCTUnwrap(library.saveSmartCollection(name: "First Collection"))
        library.query.text = "sky"
        XCTAssertTrue(library.activeSmartCollectionHasChanges)

        let host = NSHostingView(rootView: ReviewNotesLibraryView(replay: replay, onClose: {}))
        host.frame = NSRect(x: 0, y: 0, width: 800, height: 650)
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.fittingSize.width, 0)

        let collections = NSHostingView(rootView: ReviewSmartCollectionsView(replay: replay, library: library))
        collections.frame = NSRect(x: 0, y: 0, width: 800, height: 200)
        collections.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(collections.fittingSize.height, 0)
        XCTAssertEqual(try store().load()?.savedSmartCollections.map(\.id), [id])
    }
}
