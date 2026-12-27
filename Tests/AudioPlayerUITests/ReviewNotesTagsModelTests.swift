import AppKit
import Foundation
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ReviewNotesTagsModelTests: XCTestCase {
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
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("review-notes-tags-\(UUID().uuidString)", isDirectory: true)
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

    private func allTags() -> [[String]] {
        replay.saved.notesLibraryEntries().map { $0.clip.clipTags }
    }

    func testBatchTaggingRequiresSelectionAndPersistsAsOneUndoStep() throws {
        let before = replay.saved
        XCTAssertFalse(library.addTags("science"))
        XCTAssertNotNil(library.errorText)
        XCTAssertEqual(replay.saved, before)

        let recall = try entry("Recall", playlist: morning)
        let stars = try entry("Stars")
        library.toggleSelection(recall.id)
        library.toggleSelection(stars.id)
        let undoCount = replay.undoStack.count
        XCTAssertTrue(library.addTags("#Science, Deep Work, science"))
        XCTAssertEqual(allTags(), [[], ["science", "deep work"], ["science", "deep work"]])
        XCTAssertEqual(replay.undoStack.count, undoCount + 1)
        XCTAssertEqual(try store().load(), replay.saved)
        XCTAssertEqual(library.selectedTags, ["deep work", "science"])

        XCTAssertTrue(library.changeSelectedTags(.remove(["science"])))
        XCTAssertEqual(allTags(), [[], ["deep work"], ["deep work"]])
        XCTAssertTrue(library.replaceTags("Later, later", for: stars.id))
        XCTAssertEqual(try entry("Stars").clip.clipTags, ["later"])
        XCTAssertTrue(library.replaceTags("", for: stars.id))
        XCTAssertEqual(try entry("Stars").clip.clipTags, [])
    }

    func testRangeInversionAndTaggedSelection() throws {
        let ids = library.results.map(\.id)
        XCTAssertEqual(ids.count, 3)
        library.toggleSelection(ids[0])
        library.selectRange(to: ids[1])
        XCTAssertEqual(library.selection, Set(ids[0...1]))
        library.invertSelection()
        XCTAssertEqual(library.selection, [ids[2]])
        XCTAssertTrue(library.addTags("evening"))
        library.clearSelection()
        library.selectTaggedResults()
        XCTAssertEqual(library.selection, [ids[2]])
    }

    func testHiddenSelectionIsNotChangedByBatchActions() throws {
        let recall = try entry("Recall", playlist: morning)
        let stars = try entry("Stars")
        library.selectAllResults()
        library.query.text = "sky"
        XCTAssertTrue(library.addTags("space"))
        XCTAssertEqual(try entry("Stars").clip.clipTags, ["space"])
        XCTAssertEqual(try entry("Recall", playlist: morning).clip.clipTags, [])
        XCTAssertEqual(library.selection, [stars.id])
        XCTAssertFalse(library.selection.contains(recall.id))
    }

    func testFilterChipsRenameDeleteAndReset() throws {
        let recall = try entry("Recall", playlist: morning)
        let stars = try entry("Stars")
        XCTAssertTrue(library.addTags("science, review", to: recall.id))
        XCTAssertTrue(library.addTags("science", to: stars.id))

        library.toggleTagFilter("#SCIENCE")
        XCTAssertEqual(library.results.count, 2)
        library.toggleTagFilter("review")
        XCTAssertEqual(library.results.map(\.id), [recall.id])
        library.query.tagMatch = .any
        XCTAssertEqual(library.results.count, 2)

        XCTAssertTrue(library.renameTag("review", to: "science"))
        XCTAssertEqual(library.query.tags, ["science"])
        XCTAssertEqual(try entry("Recall", playlist: morning).clip.clipTags, ["science"])

        library.selectAllResults()
        XCTAssertTrue(library.deleteTag("science"))
        XCTAssertTrue(library.query.tags.isEmpty)
        XCTAssertTrue(library.tagSummaries.isEmpty)

        XCTAssertTrue(library.addTags("keep", to: stars.id))
        library.toggleUntaggedFilter()
        XCTAssertEqual(library.results.count, 2)
        library.toggleTagFilter("keep")
        XCTAssertFalse(library.query.untaggedOnly)
        XCTAssertEqual(library.results.map(\.id), [stars.id])
        library.resetFilters()
        XCTAssertFalse(library.query.isFiltered)
        XCTAssertEqual(library.results.count, 3)
    }

    func testUndoRedoPersistsAndNewChangeClearsRedo() throws {
        let stars = try entry("Stars")
        XCTAssertTrue(library.addTags("science", to: stars.id))
        let firstChange = replay.saved
        XCTAssertTrue(library.renameTag("science", to: "space"))
        let secondChange = replay.saved

        XCTAssertTrue(library.undoChange())
        XCTAssertEqual(replay.saved, firstChange)
        XCTAssertTrue(library.undoChange())
        XCTAssertEqual(try entry("Stars").clip.clipTags, [])
        XCTAssertTrue(library.redoChange())
        XCTAssertEqual(replay.saved, firstChange)
        XCTAssertTrue(library.redoChange())
        XCTAssertEqual(replay.saved, secondChange)
        XCTAssertEqual(try store().load(), secondChange)
        XCTAssertFalse(library.redoChange())

        XCTAssertTrue(library.undoChange())
        XCTAssertTrue(library.addTags("another", to: stars.id))
        XCTAssertTrue(replay.redoStack.isEmpty)
        XCTAssertFalse(library.redoChange())

        XCTAssertTrue(library.undoChange())
        replay.reload()
        XCTAssertTrue(replay.redoStack.isEmpty)
        XCTAssertEqual(try entry("Stars").clip.clipTags, ["science"])
    }

    func testNoOpAndInvalidEditsDoNotAddUndoHistory() throws {
        let stars = try entry("Stars")
        XCTAssertTrue(library.addTags("science", to: stars.id))
        let count = replay.undoStack.count
        XCTAssertTrue(library.addTags("#SCIENCE", to: stars.id))
        XCTAssertEqual(replay.undoStack.count, count)
        XCTAssertFalse(library.addTags(" , ", to: stars.id))
        XCTAssertFalse(library.renameTag("missing", to: "new"))
        XCTAssertEqual(replay.undoStack.count, count)
    }

    func testActiveAnnotationEditBlocksTagChangesAndHistory() throws {
        let stars = try entry("Stars")
        XCTAssertTrue(library.addTags("science", to: stars.id))
        XCTAssertTrue(library.edit(stars))
        let before = replay.saved
        XCTAssertFalse(library.addTags("blocked", to: stars.id))
        XCTAssertFalse(library.renameTag("science", to: "blocked"))
        XCTAssertNil(library.createPlaylist(fromTag: "science", play: true))
        XCTAssertFalse(library.undoChange())
        XCTAssertEqual(replay.saved, before)
        replay.cancelAnnotation()
        XCTAssertTrue(library.addTags("allowed", to: stars.id))
    }

    func testPersistenceFailureKeepsTagsAndHistory() throws {
        let stars = try entry("Stars")
        let before = replay.saved
        let count = replay.undoStack.count
        let storage = store().fileURL
        let moved = directory.appendingPathComponent("moved.json")
        try FileManager.default.moveItem(at: storage, to: moved)
        try FileManager.default.createDirectory(at: storage, withIntermediateDirectories: false)

        XCTAssertFalse(library.addTags("science", to: stars.id))
        XCTAssertEqual(replay.saved, before)
        XCTAssertEqual(replay.undoStack.count, count)
        XCTAssertNotNil(library.errorText)

        try FileManager.default.removeItem(at: storage)
        try FileManager.default.moveItem(at: moved, to: storage)
        XCTAssertTrue(library.addTags("science", to: stars.id))
    }

    func testCreateAndPlayPlaylistFromTagContinuesThroughClips() throws {
        let recall = try entry("Recall", playlist: morning)
        let stars = try entry("Stars")
        let copy = try entry("Recall", playlist: evening)
        XCTAssertTrue(library.changeTags(.add(["science"]), at: [recall.id, stars.id, copy.id]))

        let savedOnly = try XCTUnwrap(library.createPlaylist(fromTag: "science"))
        XCTAssertEqual(replay.saved.selectedID, evening)
        XCTAssertFalse(replay.isPlaying)
        XCTAssertEqual(replay.saved.playlists.first { $0.id == savedOnly }?.clips.map(\.title), ["Recall", "Stars"])

        let playing = try XCTUnwrap(library.createPlaylist(fromTag: "#Science", play: true))
        XCTAssertEqual(replay.saved.selectedID, playing)
        XCTAssertEqual(replay.playlist?.title, "science (2)")
        XCTAssertTrue(replay.isPlaying)
        XCTAssertEqual(replay.currentClip?.title, "Recall")
        XCTAssertNil(replay.recallPlaybackKey)

        engine.currentTime = 30
        replay.tick()
        XCTAssertTrue(replay.isPlaying)
        XCTAssertEqual(replay.currentClip?.title, "Stars")

        XCTAssertTrue(library.undoChange())
        XCTAssertFalse(replay.saved.playlists.contains { $0.id == playing })
        XCTAssertTrue(library.redoChange())
        XCTAssertTrue(replay.saved.playlists.contains { $0.id == playing })
    }

    func testSelectedTaggedPlaylistFollowsSortAndLeavesOutUntaggedClips() throws {
        let recall = try entry("Recall", playlist: morning)
        let stars = try entry("Stars")
        XCTAssertTrue(library.changeTags(.add(["study"]), at: [recall.id, stars.id]))

        XCTAssertNil(library.createPlaylistFromSelectedTaggedClips())
        library.query.sort = .title
        library.selectAllResults()
        let id = try XCTUnwrap(library.createPlaylistFromSelectedTaggedClips(title: "My Study", play: true))
        let created = try XCTUnwrap(replay.saved.playlists.first { $0.id == id })
        XCTAssertEqual(created.title, "My Study")
        XCTAssertEqual(created.clips.map(\.title), ["Recall", "Stars"])
        XCTAssertEqual(created.clips.map(\.clipTags), [["study"], ["study"]])
        XCTAssertTrue(library.selection.isEmpty)
        XCTAssertTrue(library.statusText?.contains("Left out 1 clip without tags") == true)
        XCTAssertTrue(replay.isPlaying)
    }

    func testUnavailableAudioAndUntaggedSelectionDoNotCreatePlaylists() throws {
        let stars = try entry("Stars")
        library.toggleSelection(stars.id)
        let count = replay.saved.playlists.count
        XCTAssertNil(library.createPlaylistFromSelectedTaggedClips(play: true))
        XCTAssertTrue(library.addTags("space", to: stars.id))

        let emptyPlayer = PlayerViewModel(
            library: [],
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: StubAudioEngine())
        )
        replay.open(player: emptyPlayer)
        XCTAssertNil(library.createPlaylist(fromTag: "space", play: true))
        XCTAssertEqual(replay.saved.playlists.count, count)
        XCTAssertNotNil(library.errorText)
        XCTAssertNotNil(library.createPlaylist(fromTag: "space"))
        XCTAssertEqual(replay.saved.playlists.count, count + 1)
    }

    func testDuplicatePlaylistPreservesTagsAndLegacyTagsCanBeNormalized() throws {
        XCTAssertTrue(replay.select(morning))
        let stars = try entry("Stars")
        XCTAssertTrue(replay.changeNotesLibrary("Loaded older tags") { state in
            let p = try XCTUnwrap(state.playlists.firstIndex { $0.id == self.morning })
            let c = try XCTUnwrap(state.playlists[p].clips.firstIndex { $0.id == stars.clip.id })
            state.playlists[p].clips[c].tags = ["#Space", "SPACE"]
        })
        XCTAssertTrue(replay.saved.hasUnnormalizedClipTags)
        XCTAssertTrue(library.normalizeTags())
        XCTAssertEqual(try entry("Stars", playlist: morning).clip.tags, ["space"])

        XCTAssertTrue(replay.duplicatePlaylist())
        XCTAssertEqual(replay.playlist?.clips.first { $0.title == "Stars" }?.clipTags, ["space"])
    }

    func testFileTransferAndRenderingWithTags() throws {
        let stars = try entry("Stars")
        XCTAssertTrue(library.addTags("space, review", to: stars.id))
        library.toggleTagFilter("space")
        let url = directory.appendingPathComponent("tags.md")
        XCTAssertTrue(library.export(to: url, format: .markdown))
        XCTAssertTrue(library.deleteTag("space"))
        XCTAssertTrue(library.deleteTag("review"))

        library.importPolicy = .append
        XCTAssertTrue(library.loadImport(from: url))
        XCTAssertEqual(library.importPreview?.changes.first?.afterTags, ["space", "review"])
        XCTAssertTrue(library.applyImport())
        XCTAssertEqual(try entry("Stars").clip.clipTags, ["space", "review"])
        XCTAssertTrue(library.undoChange())
        XCTAssertEqual(try entry("Stars").clip.clipTags, [])
        XCTAssertTrue(library.redoChange())
        XCTAssertEqual(try entry("Stars").clip.clipTags, ["space", "review"])

        library.toggleTagFilter("space")
        library.selectAllResults()
        let host = NSHostingView(rootView: ReviewNotesLibraryView(replay: replay, onClose: {}))
        host.frame = NSRect(x: 0, y: 0, width: 800, height: 650)
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.fittingSize.width, 0)

        let batch = NSHostingView(rootView: VStack {
            ReviewNotesTagFilterBar(replay: replay, library: library)
            ReviewNotesBatchTagBar(replay: replay, library: library)
            ReviewNotesClipTagsView(replay: replay, library: library, entry: try! entry("Stars"))
        })
        batch.frame = NSRect(x: 0, y: 0, width: 800, height: 300)
        batch.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(batch.fittingSize.height, 0)
    }
}
