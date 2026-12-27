import AppKit
import Foundation
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ReviewSmartCollectionsRemappingModelTests: XCTestCase {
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

    private var backupURL: URL { directory.appendingPathComponent("collections-backup.json") }

    private func collection(_ name: String, text: String = "", tags: [String] = []) -> ReviewSmartCollection {
        var query = ReviewNotesQuery()
        query.text = text
        query.tags = tags
        return ReviewSmartCollection(name: name, query: query)
    }

    private func writeBackup(_ collections: [ReviewSmartCollection]) throws {
        let backup = ReviewSmartCollectionsBackup(collections: collections, exportedAt: replay.now)
        try backup.write(to: backupURL, protectedURLs: [])
    }

    private func prepareTags() throws {
        XCTAssertTrue(library.addTags("space", to: try entry("Stars").id))
        XCTAssertTrue(library.addTags("study", to: try entry("Recall", playlist: morning).id))
    }

    private func render() {
        let host = NSHostingView(rootView: ReviewSmartCollectionsBackupView(replay: replay, library: library, onClose: {}))
        host.frame = NSRect(x: 0, y: 0, width: 700, height: 600)
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.fittingSize.width, 0)
    }

    func testInteractiveRepairsPersistAsOneUndoableImportInEveryMode() throws {
        try prepareTags()
        for mode in ReviewSmartCollectionImportMode.allCases {
            XCTAssertTrue(replay.changeNotesLibrary("Prepare collections") { state in
                state.smartCollections = nil
                try state.saveSmartCollection(name: "Daily", query: ReviewNotesQuery())
            })
            var daily = collection("Daily", tags: ["astronomy"])
            daily.query.playlistID = UUID()
            daily.query.trackID = UUID()
            var imported = collection("Imported", tags: ["astronomy", "discard"])
            imported.query.playlistID = evening
            imported.query.trackID = second.id
            try writeBackup([daily, imported])
            let source = try Data(contentsOf: backupURL)
            XCTAssertTrue(library.loadSmartCollectionsImport(from: backupURL))
            library.smartCollectionsImportMode = mode
            let before = replay.saved
            let history = replay.undoStack.count

            XCTAssertEqual(library.smartCollectionImportTagIssues.map(\.tag), ["astronomy", "discard"])
            XCTAssertEqual(library.smartCollectionImportScopeIssues.map(\.id), [daily.id, imported.id])
            XCTAssertEqual(library.smartCollectionsImportPreview?.withMismatchedScopes.map(\.id), [imported.id])
            let warning = try XCTUnwrap(library.smartCollectionsImportPreview?.entries.last.flatMap {
                library.smartCollectionImportWarning($0)
            })
            XCTAssertTrue(warning.contains("Science Weekly"))
            XCTAssertTrue(warning.contains("Evening Review"))
            XCTAssertTrue(warning.contains("Morning Review"))
            render()

            XCTAssertTrue(library.repairSmartCollectionImportTag("astronomy", with: .map("space")))
            XCTAssertTrue(library.repairSmartCollectionImportTag("discard", with: .drop))
            XCTAssertTrue(library.repairSmartCollectionImportScope(
                daily.id, with: ReviewSmartCollectionScope(playlistID: morning, trackID: second.id)
            ))
            XCTAssertTrue(library.repairSmartCollectionImportScope(
                imported.id, with: ReviewSmartCollectionScope(playlistID: morning, trackID: second.id)
            ))
            let preview = try XCTUnwrap(library.smartCollectionsImportPreview)
            XCTAssertTrue(preview.withWarnings.isEmpty)
            XCTAssertEqual(preview.remapping.count, 4)
            XCTAssertEqual(library.smartCollectionsImportMode, mode)
            XCTAssertEqual(replay.saved, before)
            XCTAssertEqual(replay.undoStack.count, history)
            XCTAssertEqual(try Data(contentsOf: backupURL), source)
            render()

            XCTAssertTrue(library.canApplySmartCollectionsImport(mode))
            XCTAssertTrue(library.applySmartCollectionsImport())
            XCTAssertNil(library.smartCollectionsImportPreview)
            XCTAssertTrue(library.smartCollectionImportTagIssues.isEmpty)
            XCTAssertEqual(replay.undoStack.count, history + 1)

            let savedDaily = try XCTUnwrap(library.smartCollections.first { $0.name == "Daily" })
            let savedImported = try XCTUnwrap(library.smartCollections.first { $0.name == "Imported" })
            if mode == .keepExisting {
                XCTAssertEqual(savedDaily.query, ReviewNotesQuery())
            } else {
                XCTAssertEqual(savedDaily.query.tags, ["space"])
                XCTAssertEqual(savedDaily.query.playlistID, morning)
                XCTAssertEqual(savedDaily.query.trackID, second.id)
            }
            XCTAssertEqual(savedImported.query.tags, ["space"])
            XCTAssertEqual(savedImported.query.playlistID, morning)
            XCTAssertEqual(library.smartCollectionEntries(savedImported.id).map { $0.clip.title }, ["Stars"])

            let after = replay.saved
            XCTAssertEqual(try store().load(), after)
            XCTAssertEqual(after.playlists, before.playlists)
            XCTAssertEqual(try Data(contentsOf: backupURL), source)
            XCTAssertTrue(library.undoSmartCollectionsImport())
            XCTAssertEqual(replay.saved, before)
            XCTAssertEqual(try store().load(), before)
            XCTAssertTrue(library.redoSmartCollectionsImport())
            XCTAssertEqual(replay.saved, after)
            XCTAssertEqual(try store().load(), after)
        }
        let restored = library.smartCollections
        replay.reload()
        XCTAssertEqual(library.smartCollections, restored)
    }

    func testResetCancelAndReloadDiscardPendingRepairs() throws {
        try prepareTags()
        var item = collection("Imported", tags: ["unknown"])
        item.query.playlistID = UUID()
        try writeBackup([item])
        XCTAssertFalse(library.repairSmartCollectionImportTag("unknown", with: .drop))
        XCTAssertFalse(library.resetSmartCollectionImportRepairs())

        XCTAssertTrue(library.loadSmartCollectionsImport(from: backupURL))
        let initial = try XCTUnwrap(library.smartCollectionsImportPreview)
        XCTAssertTrue(library.repairSmartCollectionImportTag("unknown", with: .map("study")))
        let repaired = library.smartCollectionsImportPreview
        XCTAssertFalse(library.repairSmartCollectionImportTag("unknown", with: .map("absent")))
        XCTAssertNotNil(library.smartCollectionsBackupError)
        XCTAssertEqual(library.smartCollectionsImportPreview, repaired)

        XCTAssertTrue(library.resetSmartCollectionImportRepairs())
        XCTAssertEqual(library.smartCollectionsImportPreview, initial)
        XCTAssertNil(library.smartCollectionsBackupError)

        XCTAssertTrue(library.repairSmartCollectionImportScope(
            item.id, with: ReviewSmartCollectionScope(playlistID: nil, trackID: nil)
        ))
        XCTAssertTrue(library.loadSmartCollectionsImport(from: backupURL))
        XCTAssertEqual(library.smartCollectionsImportPreview, initial)

        XCTAssertTrue(library.repairSmartCollectionImportTag("unknown", with: .drop))
        library.cancelSmartCollectionsImport()
        XCTAssertNil(library.smartCollectionsImportPreview)
        XCTAssertTrue(library.smartCollections.isEmpty)
        XCTAssertTrue(library.loadSmartCollectionsImport(from: backupURL))
        XCTAssertEqual(library.smartCollectionsImportPreview, initial)
    }

    func testStaleLibraryPreservesOrDiscardsRepairsWhenRefreshed() throws {
        try prepareTags()
        var item = collection("Imported", tags: ["unknown", "other"])
        item.query.playlistID = UUID()
        try writeBackup([item])
        XCTAssertTrue(library.loadSmartCollectionsImport(from: backupURL))
        XCTAssertTrue(library.repairSmartCollectionImportTag("unknown", with: .map("space")))
        XCTAssertTrue(library.repairSmartCollectionImportTag("other", with: .map("study")))
        XCTAssertTrue(library.repairSmartCollectionImportScope(
            item.id, with: ReviewSmartCollectionScope(playlistID: morning, trackID: first.id)
        ))

        XCTAssertTrue(library.deleteTag("space"))
        XCTAssertTrue(library.smartCollectionsImportIsStale)
        XCTAssertFalse(library.canApplySmartCollectionsImport(.keepExisting))
        XCTAssertFalse(library.repairSmartCollectionImportTag("other", with: .drop))
        render()

        XCTAssertTrue(library.refreshSmartCollectionsImport())
        XCTAssertFalse(library.smartCollectionsImportIsStale)
        XCTAssertNotNil(library.smartCollectionsBackupError)
        var preview = try XCTUnwrap(library.smartCollectionsImportPreview)
        XCTAssertEqual(preview.remapping.tags, ["other": .map("study")])
        XCTAssertEqual(preview.remapping.scopes[item.id], ReviewSmartCollectionScope(playlistID: morning, trackID: first.id))
        XCTAssertEqual(preview.entries[0].missingTags, ["unknown"])

        XCTAssertTrue(library.repairSmartCollectionImportTag("unknown", with: .drop))
        XCTAssertNil(library.smartCollectionsBackupError)
        XCTAssertTrue(library.deleteTag("study"))
        XCTAssertFalse(library.applySmartCollectionsImport())
        XCTAssertTrue(library.smartCollections.isEmpty)
        preview = try XCTUnwrap(library.smartCollectionsImportPreview)
        XCTAssertEqual(preview.remapping.tags, ["unknown": .drop])
        XCTAssertFalse(library.smartCollectionsImportIsStale)
        XCTAssertTrue(library.applySmartCollectionsImport())
        XCTAssertEqual(library.smartCollections.first?.query.tags, ["other"])
    }

    func testFailedSaveKeepsRepairsForRetryAndProtectsSourceBackup() throws {
        try prepareTags()
        _ = try XCTUnwrap(library.saveSmartCollection(name: "Saved"))
        try writeBackup([collection("Imported", tags: ["unknown"])])
        XCTAssertTrue(library.loadSmartCollectionsImport(from: backupURL))
        XCTAssertTrue(library.repairSmartCollectionImportTag("unknown", with: .map("space")))
        XCTAssertFalse(library.exportSmartCollections(to: backupURL))

        let before = replay.saved
        let history = replay.undoStack.count
        let storage = store().fileURL
        let moved = directory.appendingPathComponent("moved.json")
        try FileManager.default.moveItem(at: storage, to: moved)
        try FileManager.default.createDirectory(at: storage, withIntermediateDirectories: false)

        XCTAssertFalse(library.applySmartCollectionsImport())
        XCTAssertEqual(replay.saved, before)
        XCTAssertEqual(replay.undoStack.count, history)
        XCTAssertEqual(library.smartCollectionsImportPreview?.remapping.tags, ["unknown": .map("space")])

        try FileManager.default.removeItem(at: storage)
        try FileManager.default.moveItem(at: moved, to: storage)
        XCTAssertTrue(library.applySmartCollectionsImport())
        XCTAssertEqual(library.smartCollections.last?.query.tags, ["space"])
        XCTAssertEqual(try store().load(), replay.saved)
    }

    func testUndoAndRedoWhileAnotherImportIsPendingRetainRepairs() throws {
        try prepareTags()
        try writeBackup([collection("First", tags: ["unknown"])])
        XCTAssertTrue(library.loadSmartCollectionsImport(from: backupURL))
        XCTAssertTrue(library.repairSmartCollectionImportTag("unknown", with: .map("space")))
        XCTAssertTrue(library.applySmartCollectionsImport())

        try writeBackup([collection("Second", tags: ["other"])])
        XCTAssertTrue(library.loadSmartCollectionsImport(from: backupURL))
        XCTAssertTrue(library.repairSmartCollectionImportTag("other", with: .map("study")))
        XCTAssertTrue(library.undoSmartCollectionsImport())
        XCTAssertEqual(library.smartCollections.map(\.name), [])
        XCTAssertEqual(library.smartCollectionsImportPreview?.entries.first?.incoming.query.tags, ["study"])
        XCTAssertTrue(library.redoSmartCollectionsImport())
        XCTAssertEqual(library.smartCollections.map(\.name), ["First"])
        XCTAssertEqual(library.smartCollectionsImportPreview?.entries.first?.incoming.query.tags, ["study"])
        XCTAssertTrue(library.applySmartCollectionsImport())
        XCTAssertEqual(library.smartCollections.map(\.name), ["First", "Second"])
    }
}
