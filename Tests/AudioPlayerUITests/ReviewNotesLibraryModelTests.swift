import AppKit
import Foundation
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ReviewNotesLibraryModelTests: XCTestCase {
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
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("review-notes-library-\(UUID().uuidString)", isDirectory: true)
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

    private func file(_ name: String) -> URL {
        directory.appendingPathComponent(name)
    }

    func testEditingExactCopyPersistsAndSearchFindsCue() throws {
        let target = try entry("Recall", playlist: morning)
        XCTAssertTrue(library.edit(target))
        XCTAssertEqual(replay.annotationDraft?.location, target.location)
        replay.annotationDraft?.notes = "Updated morning notes"
        replay.annotationDraft?.cue = "Breakfast"
        XCTAssertTrue(replay.saveAnnotation())

        library.query.text = "breakfast"
        XCTAssertEqual(library.results.count, 2)
        XCTAssertEqual(try entry("Recall", playlist: morning).clip.notes, "Updated morning notes")
        XCTAssertEqual(try entry("Recall", playlist: evening).clip.notes, "Evening copy")
        replay.reload()
        XCTAssertEqual(try entry("Recall", playlist: morning).cue, "Breakfast")

        library.query.sort = .title
        library.query.playlistID = morning
        library.resetFilters()
        XCTAssertFalse(library.query.isFiltered)
        XCTAssertEqual(library.query.sort, .title)
        XCTAssertEqual(library.results.count, 3)
    }

    func testExportUsesVisibleSelectionAndSupportsBothFormats() throws {
        let stars = try entry("Stars")
        let recall = try entry("Recall", playlist: morning)
        library.toggleSelection(stars.id)
        library.toggleSelection(recall.id)
        library.query.playlistID = morning
        library.query.text = "sky"

        XCTAssertTrue(library.export(to: file("selected.json"), format: .json))
        let selected = try ReviewNotesArchive.decode(Data(contentsOf: file("selected.json")), format: .json)
        XCTAssertEqual(selected.entries.map(\.title), ["Stars"])

        library.resetFilters()
        library.selectAllResults()
        XCTAssertEqual(library.selection.count, 3)
        library.clearSelection()
        XCTAssertTrue(library.export(to: file("all.md"), format: .markdown))
        let all = try ReviewNotesArchive.decode(Data(contentsOf: file("all.md")), format: .markdown)
        XCTAssertEqual(all.entries.count, 3)

        XCTAssertFalse(library.export(to: file("wrong.txt"), format: .json))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file("wrong.txt").path))
        library.query.text = "nothing matches"
        XCTAssertFalse(library.export(to: file("empty.json"), format: .json))
        XCTAssertFalse(FileManager.default.fileExists(atPath: file("empty.json").path))
    }

    func testExportDoesNotOverwriteSavedReviewData() throws {
        let protected = file("protected.json")
        replay.attach(StudyFileStore(fileURL: protected))
        XCTAssertTrue(replay.createPlaylist(title: "Protected"))
        XCTAssertTrue(replay.addClip(trackID: first.id, title: "Saved", start: "0:10", end: "0:20", notes: "Saved notes"))
        let before = try Data(contentsOf: protected)
        XCTAssertFalse(library.export(to: protected, format: .json))
        XCTAssertEqual(try Data(contentsOf: protected), before)
        XCTAssertNotNil(library.errorText)
    }

    func testImportPreviewPolicyChangeApplyPersistenceAndUndo() throws {
        let target = try entry("Recall", playlist: morning)
        XCTAssertTrue(library.edit(target))
        replay.annotationDraft?.notes = "Backup notes"
        replay.annotationDraft?.cue = "Backup cue"
        XCTAssertTrue(replay.saveAnnotation())
        XCTAssertTrue(library.export(to: file("backup.md"), format: .markdown))

        XCTAssertTrue(library.edit(try entry("Recall", playlist: morning)))
        replay.annotationDraft?.notes = "Current notes"
        replay.annotationDraft?.cue = "Current cue"
        XCTAssertTrue(replay.saveAnnotation())
        let before = replay.saved

        XCTAssertTrue(library.loadImport(from: file("backup.md")))
        XCTAssertTrue(try XCTUnwrap(library.importPreview).changes.isEmpty)
        XCTAssertEqual(replay.saved, before)

        library.importPolicy = .append
        XCTAssertEqual(library.importPreview?.changes.first(where: { $0.location == target.location })?.afterNotes, "Current notes\n\nBackup notes")
        library.importPolicy = .replace
        XCTAssertEqual(library.importPreview?.changes.first(where: { $0.location == target.location })?.afterNotes, "Backup notes")
        XCTAssertEqual(replay.saved, before)

        XCTAssertTrue(library.applyImport())
        XCTAssertNil(library.importPreview)
        XCTAssertEqual(try entry("Recall", playlist: morning).clip.notes, "Backup notes")
        XCTAssertEqual(try entry("Recall", playlist: morning).cue, "Backup cue")
        XCTAssertEqual(try store().load(), replay.saved)

        XCTAssertTrue(replay.undo())
        XCTAssertEqual(replay.saved, before)
        XCTAssertEqual(try store().load(), before)
    }

    func testStaleImportRequiresRefreshAndCancelDoesNotChangeData() throws {
        XCTAssertTrue(library.export(to: file("backup.json"), format: .json))
        library.importPolicy = .replace
        XCTAssertTrue(library.loadImport(from: file("backup.json")))

        XCTAssertTrue(library.edit(try entry("Stars")))
        replay.annotationDraft?.notes = "Changed after preview"
        XCTAssertTrue(replay.saveAnnotation())
        let changed = replay.saved
        XCTAssertFalse(library.applyImport())
        XCTAssertEqual(replay.saved, changed)

        XCTAssertTrue(library.refreshImportPreview())
        XCTAssertEqual(library.importPreview?.changes.count, 1)
        library.cancelImport()
        XCTAssertNil(library.importPreview)
        XCTAssertEqual(replay.saved, changed)
    }

    func testStalePreviewIsDetectedEvenWhenInitiallyNoChangesExist() throws {
        XCTAssertTrue(library.export(to: file("backup.json"), format: .json))
        library.importPolicy = .replace
        let stars = try entry("Stars")
        XCTAssertTrue(library.edit(stars))
        replay.annotationDraft?.notes = "Temporary"
        XCTAssertTrue(replay.saveAnnotation())
        XCTAssertTrue(library.loadImport(from: file("backup.json")))

        XCTAssertTrue(library.edit(try entry("Stars")))
        replay.annotationDraft?.notes = "Another edit"
        XCTAssertTrue(replay.saveAnnotation())
        XCTAssertFalse(library.applyImport())
        XCTAssertTrue(library.errorText?.contains("Refresh") == true)
        XCTAssertTrue(library.refreshImportPreview())
        XCTAssertTrue(library.applyImport())
        XCTAssertEqual(try entry("Stars").clip.notes, "Look at the sky")
    }

    func testInvalidFileAndActiveEditsBlockTransfers() throws {
        try Data("invalid".utf8).write(to: file("invalid.json"))
        XCTAssertFalse(library.loadImport(from: file("invalid.json")))
        XCTAssertNil(library.importPreview)
        try Data("text".utf8).write(to: file("notes.txt"))
        XCTAssertFalse(library.loadImport(from: file("notes.txt")))
        XCTAssertFalse(library.loadImport(from: file("missing.md")))

        XCTAssertTrue(library.edit(try entry("Stars")))
        replay.annotationDraft?.notes = ""
        XCTAssertTrue(replay.saveAnnotation())

        library.importPolicy = .replace
        let backup = file("restore.json")
        var entries = replay.saved.notesLibraryEntries()
        XCTAssertEqual(entries.count, 3)
        let archive = ReviewNotesArchive(entries: entries)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: archive.data(format: .json)) as? [String: Any])
        var encoded = try XCTUnwrap(object["entries"] as? [[String: Any]])
        encoded[0]["notes"] = "Restored note"
        object["entries"] = encoded
        try JSONSerialization.data(withJSONObject: object).write(to: backup)
        XCTAssertTrue(library.loadImport(from: backup))

        entries = replay.saved.notesLibraryEntries()
        XCTAssertTrue(library.edit(try XCTUnwrap(entries.first)))
        let before = replay.saved
        XCTAssertFalse(library.applyImport())
        XCTAssertFalse(library.export(to: file("blocked.json"), format: .json))
        XCTAssertNil(library.createPlaylist(title: "Blocked"))
        XCTAssertEqual(replay.saved, before)
        replay.cancelAnnotation()
        XCTAssertTrue(library.applyImport())
    }

    func testPersistenceFailureKeepsImportPreviewAndOriginalData() throws {
        XCTAssertTrue(library.export(to: file("backup.json"), format: .json))
        XCTAssertTrue(library.edit(try entry("Stars")))
        replay.annotationDraft?.notes = ""
        XCTAssertTrue(replay.saveAnnotation())
        XCTAssertTrue(library.loadImport(from: file("backup.json")))
        let before = replay.saved

        let storage = store().fileURL
        let moved = file("moved.json")
        try FileManager.default.moveItem(at: storage, to: moved)
        try FileManager.default.createDirectory(at: storage, withIntermediateDirectories: false)

        XCTAssertFalse(library.applyImport())
        XCTAssertEqual(replay.saved, before)
        XCTAssertNotNil(library.importPreview)

        try FileManager.default.removeItem(at: storage)
        try FileManager.default.moveItem(at: moved, to: storage)
        XCTAssertTrue(library.applyImport())
        XCTAssertEqual(try entry("Stars").clip.notes, "Look at the sky")
    }

    func testPlaybackUsesChosenPlaylistCopyAndCanPause() throws {
        let target = try entry("Recall", playlist: morning)
        XCTAssertEqual(replay.saved.selectedID, evening)
        XCTAssertTrue(library.togglePlayback(target))
        XCTAssertTrue(replay.isPlaying)
        XCTAssertEqual(replay.saved.selectedID, morning)
        XCTAssertEqual(replay.currentClip?.id, target.clip.id)
        XCTAssertEqual(engine.currentTime, 10)
        XCTAssertTrue(library.togglePlayback(target))
        XCTAssertFalse(replay.isPlaying)

        let stars = try entry("Stars")
        XCTAssertTrue(replay.removeClip(stars.clip.id))
        XCTAssertFalse(library.togglePlayback(stars))
        XCTAssertFalse(library.edit(stars))
    }

    func testCreatePlaylistFromFilteredResultsAndRenderView() throws {
        library.query.trackID = first.id
        let id = try XCTUnwrap(library.createPlaylist(title: "Learning Collection"))
        let created = try XCTUnwrap(replay.saved.playlists.first(where: { $0.id == id }))
        XCTAssertEqual(created.clips.count, 1)
        XCTAssertEqual(created.clips.first?.title, "Recall")
        XCTAssertEqual(try store().load(), replay.saved)

        let host = NSHostingView(rootView: ReviewNotesLibraryView(replay: replay, onClose: {}))
        host.frame = NSRect(x: 0, y: 0, width: 800, height: 650)
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.fittingSize.width, 0)
    }

    func testCombiningBackupOfNewlyAddedClipWithWindowsLineEndings() throws {
        XCTAssertTrue(replay.addClip(
            trackID: first.id,
            title: "Pasted notes",
            start: "2:00",
            end: "2:30",
            notes: "First line\r\nSecond line"
        ))
        let target = try entry("Pasted notes")
        XCTAssertEqual(target.clip.notes, "First line\r\nSecond line")
        library.toggleSelection(target.id)
        XCTAssertTrue(library.export(to: file("pasted.md"), format: .markdown))
        let before = replay.saved
        library.importPolicy = .append
        XCTAssertTrue(library.loadImport(from: file("pasted.md")))
        let preview = try XCTUnwrap(library.importPreview)
        XCTAssertTrue(preview.changes.isEmpty)
        XCTAssertEqual(preview.unchanged, 1)
        XCTAssertEqual(replay.saved, before)
    }
}
