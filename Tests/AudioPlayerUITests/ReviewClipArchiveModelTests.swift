import Foundation
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ReviewClipArchiveModelTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var library: ReviewNotesLibraryModel!
    private var model: ReviewClipArchiveModel!

    private var replay: ReviewReplayModel { player.reviewReplay }

    private func store() -> StudyFileStore<ReviewReplayState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("replay.json"))
    }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("review-archive-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let first = AudioTrack(url: directory.appendingPathComponent("first.mp3"), title: "Learning Habits", duration: 1_200, kind: .podcast)
        player = PlayerViewModel(
            library: [first],
            controller: PlaybackController(playlist: Playlist(tracks: [first], currentTrackID: first.id), engine: StubAudioEngine())
        )
        player.currentDate = { Date(timeIntervalSince1970: 1_800_000_000) }
        replay.configureEngine(StubAudioEngine(), automaticTimer: false)
        replay.attach(store())
        replay.open(player: player)
        XCTAssertTrue(replay.createPlaylist(title: "Morning Review"))
        XCTAssertTrue(replay.addClip(trackID: first.id, title: "Recall", start: "0:10", end: "1:10", notes: "Practice recall"))
        XCTAssertTrue(replay.addClip(trackID: first.id, title: "Second", start: "2:00", end: "3:00", notes: ""))
        library = ReviewNotesLibraryModel(replay: replay)
        model = ReviewClipArchiveModel(replay: replay, library: library)
    }

    override func tearDown() async throws {
        replay.pause()
        model = nil
        library = nil
        try? FileManager.default.removeItem(at: directory)
    }

    func testArchiveRestorePersistenceAndUndo() throws {
        let entries = replay.saved.notesLibraryEntries()
        library.selection = Set(entries.map(\.id))
        model = ReviewClipArchiveModel(replay: replay, library: library)
        XCTAssertEqual(model.activeSelection.count, 2)
        model.folder = "Completed"
        model.reason = "Listen next month"
        XCTAssertTrue(model.archiveSelected())
        XCTAssertTrue(replay.saved.playlists[0].clips.isEmpty)
        XCTAssertTrue(library.selection.isEmpty)
        XCTAssertEqual(try store().load(), replay.saved)

        model.archiveSelection = Set(model.archive.clips.map(\.id))
        model.destinationMode = .new
        model.newPlaylistTitle = "Restored"
        XCTAssertTrue(model.restoreSelected())
        XCTAssertEqual(replay.saved.playlists.last?.clips.map(\.title), ["Recall", "Second"])
        XCTAssertTrue(model.archive.clips.isEmpty)
        model.undo()
        XCTAssertEqual(model.archive.clips.count, 2)
        model.redo()
        XCTAssertTrue(model.archive.clips.isEmpty)
        let view = ReviewClipArchiveView(replay: replay, library: library, onClose: {})
        _ = view.body
    }

    func testFolderEditingPreferencesAndDeletion() throws {
        model.activeSelection = Set(replay.saved.notesLibraryEntries().map(\.id))
        XCTAssertTrue(model.archiveSelected())
        let first = try XCTUnwrap(model.archive.clips.first)
        XCTAssertTrue(model.update(first.id, folder: "Study", reason: "Important"))
        model.archiveSelection = Set(model.archive.clips.map(\.id))
        model.folder = "Study"
        XCTAssertTrue(model.moveSelectedToFolder())
        model.folderFilter = "Study"
        model.renameFolderText = "Review Later"
        XCTAssertTrue(model.renameFolder())
        XCTAssertEqual(model.folderFilter, "Review Later")
        model.defaultFolder = "Review Later"
        model.resetProgress = true
        XCTAssertTrue(model.savePreferences())
        let reopened = ReviewClipArchiveModel(replay: replay, library: library)
        XCTAssertEqual(reopened.folder, "Review Later")
        XCTAssertTrue(reopened.resetProgress)
        XCTAssertTrue(model.deleteSelected())
        XCTAssertTrue(model.archive.clips.isEmpty)
        XCTAssertNil(model.folderFilter)
        model.undo()
        XCTAssertEqual(model.archive.clips.count, 2)
    }

    func testErrorsLeaveArchiveAndPlaylistsUnchanged() throws {
        XCTAssertFalse(model.archiveSelected())
        XCTAssertNotNil(model.errorText)
        model.activeSelection = Set(replay.saved.notesLibraryEntries().map(\.id))
        XCTAssertTrue(model.archiveSelected())
        model.archiveSelection = Set(model.archive.clips.map(\.id))
        model.destinationMode = .new
        model.newPlaylistTitle = " "
        let before = replay.saved
        XCTAssertFalse(model.restoreSelected())
        XCTAssertEqual(replay.saved, before)

        let file = directory.appendingPathComponent("replay.json")
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        model.destinationMode = .original
        XCTAssertFalse(model.restoreSelected())
        XCTAssertEqual(replay.saved, before)
        XCTAssertEqual(model.archiveSelection.count, 2)
        XCTAssertNotNil(model.errorText)
    }
}
