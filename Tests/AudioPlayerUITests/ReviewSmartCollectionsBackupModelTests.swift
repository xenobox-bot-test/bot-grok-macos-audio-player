import AppKit
import Foundation
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ReviewSmartCollectionsBackupModelTests: XCTestCase {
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

    func testExportAndPreviewDoNotChangeSavedCollections() throws {
        let stars = try entry("Stars")
        XCTAssertTrue(library.addTags("space", to: stars.id))
        library.query.tags = ["space"]
        let id = try XCTUnwrap(library.saveSmartCollection(name: "Space"))
        let before = replay.saved
        let history = replay.undoStack.count

        XCTAssertTrue(library.exportSmartCollections(to: backupURL))
        let exported = try ReviewSmartCollectionsBackup.read(from: backupURL)
        XCTAssertEqual(exported.collections.map { $0.id }, [id])
        XCTAssertEqual(exported.exportedAt, replay.now)
        XCTAssertNotNil(library.smartCollectionsBackupStatus)

        try writeBackup([
            exported.collections[0],
            collection("Unknown", tags: ["unknown"])
        ])
        XCTAssertTrue(library.loadSmartCollectionsImport(from: backupURL))
        let preview = try XCTUnwrap(library.smartCollectionsImportPreview)
        XCTAssertEqual(preview.unchanged.count, 1)
        XCTAssertEqual(preview.added.count, 1)
        XCTAssertEqual(preview.withMissingTags.count, 1)
        XCTAssertEqual(library.smartCollectionsImportName, backupURL.lastPathComponent)
        XCTAssertEqual(library.smartCollectionsImportMode, .keepExisting)
        XCTAssertEqual(replay.saved, before)
        XCTAssertEqual(replay.undoStack.count, history)

        library.cancelSmartCollectionsImport()
        XCTAssertNil(library.smartCollectionsImportPreview)
        XCTAssertFalse(library.applySmartCollectionsImport())
        XCTAssertEqual(replay.saved, before)
    }

    func testEveryImportModePersistsAndSupportsUndoRedo() throws {
        for mode in ReviewSmartCollectionImportMode.allCases {
            XCTAssertTrue(replay.changeNotesLibrary("Prepare collections") { state in
                state.smartCollections = nil
                try state.saveSmartCollection(name: "Daily", query: ReviewNotesQuery())
                try state.saveSmartCollection(name: "Local", query: ReviewNotesQuery())
            })
            let daily = try XCTUnwrap(library.smartCollections.first)
            XCTAssertTrue(library.openSmartCollection(daily.id))
            let before = replay.saved
            let history = replay.undoStack.count
            try writeBackup([
                collection("Daily", text: "sky"),
                collection("Imported", text: "recall")
            ])
            XCTAssertTrue(library.loadSmartCollectionsImport(from: backupURL))
            library.smartCollectionsImportMode = mode
            XCTAssertTrue(library.canApplySmartCollectionsImport(mode))
            XCTAssertTrue(library.applySmartCollectionsImport())
            XCTAssertNil(library.smartCollectionsImportPreview)
            XCTAssertEqual(replay.undoStack.count, history + 1)

            let expected: [String]
            switch mode {
            case .keepExisting: expected = ["Daily", "Local", "Imported"]
            case .overwriteMatching: expected = ["Daily", "Local", "Imported"]
            case .replaceAll: expected = ["Daily", "Imported"]
            }
            XCTAssertEqual(library.smartCollections.map { $0.name }, expected)
            XCTAssertEqual(library.smartCollections.first?.id, daily.id)
            XCTAssertEqual(library.query.text, mode == .keepExisting ? "" : "sky")
            let after = replay.saved
            XCTAssertEqual(try store().load(), after)
            XCTAssertEqual(after.playlists, before.playlists)

            XCTAssertTrue(library.undoSmartCollectionsImport())
            XCTAssertEqual(replay.saved, before)
            XCTAssertEqual(try store().load(), before)
            XCTAssertEqual(library.query.text, "")

            XCTAssertTrue(library.redoSmartCollectionsImport())
            XCTAssertEqual(replay.saved, after)
            XCTAssertEqual(try store().load(), after)
        }
        let restored = replay.saved.savedSmartCollections
        replay.reload()
        XCTAssertEqual(library.smartCollections, restored)
    }

    func testExportRejectsProtectedStorageAndPreservesFiles() throws {
        _ = try XCTUnwrap(library.saveSmartCollection(name: "Saved"))
        let storage = store().fileURL
        let original = try Data(contentsOf: storage)
        XCTAssertFalse(library.exportSmartCollections(to: storage))
        XCTAssertNotNil(library.smartCollectionsBackupError)
        XCTAssertEqual(try Data(contentsOf: storage), original)

        let protected = replay.notesLibraryProtectedExportURLs()
        XCTAssertTrue(protected.contains(storage.standardizedFileURL.resolvingSymlinksInPath()))
        for url in protected where url.pathExtension == "json" {
            let previous = try? Data(contentsOf: url)
            XCTAssertFalse(library.exportSmartCollections(to: url))
            XCTAssertEqual(try? Data(contentsOf: url), previous)
        }

        let link = directory.appendingPathComponent("storage-link.json")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: storage)
        XCTAssertFalse(library.exportSmartCollections(to: link))
        XCTAssertEqual(try Data(contentsOf: storage), original)

        XCTAssertTrue(library.exportSmartCollections(to: backupURL))
        let previous = try Data(contentsOf: backupURL)
        let stars = try entry("Stars")
        XCTAssertTrue(library.edit(stars))
        XCTAssertFalse(library.exportSmartCollections(to: backupURL))
        XCTAssertEqual(try Data(contentsOf: backupURL), previous)
        replay.cancelAnnotation()

        let missing = directory.appendingPathComponent("absent").appendingPathComponent("backup.json")
        XCTAssertFalse(library.exportSmartCollections(to: missing))
        XCTAssertNotNil(library.smartCollectionsBackupError)
    }

    func testInvalidFileClearsPreviousPreviewAndDuplicateImportCreatesNoHistory() throws {
        _ = try XCTUnwrap(library.saveSmartCollection(name: "Saved"))
        XCTAssertTrue(library.exportSmartCollections(to: backupURL))
        XCTAssertTrue(library.loadSmartCollectionsImport(from: backupURL))
        let history = replay.undoStack.count
        XCTAssertFalse(library.canApplySmartCollectionsImport(.keepExisting))
        XCTAssertFalse(library.applySmartCollectionsImport())
        XCTAssertEqual(replay.undoStack.count, history)

        let invalid = directory.appendingPathComponent("invalid.json")
        try Data("{broken".utf8).write(to: invalid)
        XCTAssertFalse(library.loadSmartCollectionsImport(from: invalid))
        XCTAssertNil(library.smartCollectionsImportPreview)
        XCTAssertNotNil(library.smartCollectionsBackupError)
        XCTAssertEqual(library.smartCollectionsImportName, "")

        XCTAssertTrue(library.loadSmartCollectionsImport(from: backupURL))
        XCTAssertNil(library.smartCollectionsBackupError)
        library.resetSmartCollectionsBackup()
        XCTAssertNil(library.smartCollectionsImportPreview)
        XCTAssertNil(library.smartCollectionsBackupStatus)
    }

    func testStalePreviewRequiresRefreshAfterCollectionOrTagChanges() throws {
        let stars = try entry("Stars")
        XCTAssertTrue(library.addTags("space", to: stars.id))
        try writeBackup([collection("Space", tags: ["space"])])
        XCTAssertTrue(library.loadSmartCollectionsImport(from: backupURL))
        XCTAssertEqual(library.smartCollectionsImportPreview?.withMissingTags.count, 0)

        XCTAssertTrue(library.deleteTag("space"))
        XCTAssertTrue(library.smartCollectionsImportIsStale)
        XCTAssertFalse(library.canApplySmartCollectionsImport(.keepExisting))
        XCTAssertFalse(library.applySmartCollectionsImport())
        XCTAssertTrue(library.smartCollections.isEmpty)
        XCTAssertEqual(library.smartCollectionsImportPreview?.withMissingTags.count, 1)
        XCTAssertFalse(library.smartCollectionsImportIsStale)

        _ = try XCTUnwrap(library.saveSmartCollection(name: "Later"))
        XCTAssertTrue(library.smartCollectionsImportIsStale)
        XCTAssertTrue(library.refreshSmartCollectionsImport())
        XCTAssertTrue(library.applySmartCollectionsImport(mode: .keepExisting))
        XCTAssertEqual(library.smartCollections.map { $0.name }, ["Later", "Space"])
    }

    func testBlockedAndFailedImportsKeepPreviewForRetry() throws {
        let id = try XCTUnwrap(library.saveSmartCollection(name: "Saved"))
        try writeBackup([collection("Imported")])
        XCTAssertTrue(library.loadSmartCollectionsImport(from: backupURL))
        let before = replay.saved
        let stars = try entry("Stars")
        XCTAssertTrue(library.edit(stars))
        XCTAssertFalse(library.applySmartCollectionsImport(mode: .replaceAll))
        XCTAssertNotNil(library.smartCollectionsImportPreview)
        replay.cancelAnnotation()

        let history = replay.undoStack.count
        let storage = store().fileURL
        let moved = directory.appendingPathComponent("moved.json")
        try FileManager.default.moveItem(at: storage, to: moved)
        try FileManager.default.createDirectory(at: storage, withIntermediateDirectories: false)

        XCTAssertFalse(library.applySmartCollectionsImport(mode: .replaceAll))
        XCTAssertEqual(replay.saved, before)
        XCTAssertEqual(replay.undoStack.count, history)
        XCTAssertNotNil(library.smartCollectionsImportPreview)
        XCTAssertNotNil(library.smartCollectionsBackupError)
        XCTAssertEqual(library.activeSmartCollectionID, id)

        try FileManager.default.removeItem(at: storage)
        try FileManager.default.moveItem(at: moved, to: storage)
        XCTAssertTrue(library.applySmartCollectionsImport(mode: .replaceAll))
        XCTAssertNil(library.activeSmartCollectionID)
        XCTAssertEqual(library.smartCollections.map { $0.name }, ["Imported"])
        XCTAssertTrue(library.undoSmartCollectionsImport())
        XCTAssertEqual(library.smartCollections.map { $0.id }, [id])
    }

    func testEmptyLibraryCanExportAndRestoreBackupAndRenderViews() throws {
        XCTAssertTrue(library.exportSmartCollections(to: backupURL))
        XCTAssertTrue(try ReviewSmartCollectionsBackup.read(from: backupURL).collections.isEmpty)

        render(ReviewSmartCollectionsBackupView(replay: replay, library: library, onClose: {}))
        try writeBackup([
            collection("Restored", tags: ["missing"]),
            collection("Another")
        ])
        XCTAssertTrue(library.loadSmartCollectionsImport(from: backupURL))
        for mode in ReviewSmartCollectionImportMode.allCases {
            library.smartCollectionsImportMode = mode
            render(ReviewSmartCollectionsBackupView(replay: replay, library: library, onClose: {}))
        }
        XCTAssertTrue(library.applySmartCollectionsImport())
        XCTAssertEqual(library.smartCollections.map { $0.name }, ["Restored", "Another"])
        render(ReviewSmartCollectionsView(replay: replay, library: library))
        XCTAssertEqual(try store().load()?.savedSmartCollections, library.smartCollections)
    }

    func testExportPreservesBackupWhileItsImportIsPending() throws {
        _ = try XCTUnwrap(library.saveSmartCollection(name: "Current"))
        let source = directory.appendingPathComponent("Smart Collections Backup.json")
        let incoming = ReviewSmartCollectionsBackup(
            collections: [collection("Restored", text: "recall")],
            exportedAt: replay.now
        )
        try incoming.write(to: source, protectedURLs: [])
        let original = try Data(contentsOf: source)
        let hardlink = directory.appendingPathComponent("hardlink.json")
        try FileManager.default.linkItem(at: source, to: hardlink)
        let aliasDirectory = directory.appendingPathComponent("alias", isDirectory: true)
        try FileManager.default.createSymbolicLink(at: aliasDirectory, withDestinationURL: directory)

        XCTAssertEqual(library.suggestedSmartCollectionsExportName, "Smart Collections Backup.json")
        XCTAssertTrue(library.loadSmartCollectionsImport(from: source))
        let preview = try XCTUnwrap(library.smartCollectionsImportPreview)
        XCTAssertEqual(library.suggestedSmartCollectionsExportName, "Smart Collections Backup Before Import.json")

        let destinations = [
            source,
            hardlink,
            aliasDirectory.appendingPathComponent(source.lastPathComponent),
            directory.appendingPathComponent("alias/../Smart Collections Backup.json")
        ]
        for destination in destinations {
            XCTAssertFalse(library.exportSmartCollections(to: destination))
            XCTAssertEqual(
                library.smartCollectionsBackupError,
                "Choose another file to keep the backup you are previewing. Finish or cancel the import before replacing this file."
            )
            XCTAssertEqual(try Data(contentsOf: source), original)
            XCTAssertEqual(library.smartCollectionsImportPreview, preview)
        }

        let separate = directory.appendingPathComponent(library.suggestedSmartCollectionsExportName)
        XCTAssertTrue(library.exportSmartCollections(to: separate))
        XCTAssertNil(library.smartCollectionsBackupError)
        XCTAssertEqual(try ReviewSmartCollectionsBackup.read(from: separate).collections.map { $0.name }, ["Current"])
        XCTAssertEqual(try Data(contentsOf: source), original)

        XCTAssertTrue(library.refreshSmartCollectionsImport())
        XCTAssertFalse(library.exportSmartCollections(to: source))
        XCTAssertTrue(library.applySmartCollectionsImport())
        XCTAssertEqual(library.smartCollections.map { $0.name }, ["Current", "Restored"])
        XCTAssertNil(library.smartCollectionsImportSource)
        XCTAssertTrue(library.exportSmartCollections(to: source))
        XCTAssertEqual(
            try ReviewSmartCollectionsBackup.read(from: source).collections.map { $0.name },
            ["Current", "Restored"]
        )
    }

    func testCancelingOrReplacingPreviewReleasesPreviousImportBackup() throws {
        _ = try XCTUnwrap(library.saveSmartCollection(name: "Current"))
        try writeBackup([collection("First")])
        let firstBackup = backupURL
        let secondBackup = directory.appendingPathComponent("second.json")
        try ReviewSmartCollectionsBackup(collections: [collection("Second")], exportedAt: replay.now)
            .write(to: secondBackup, protectedURLs: [])

        XCTAssertTrue(library.loadSmartCollectionsImport(from: firstBackup))
        XCTAssertEqual(library.suggestedSmartCollectionsExportName, "Smart Collections Backup.json")
        XCTAssertTrue(library.loadSmartCollectionsImport(from: secondBackup))
        XCTAssertFalse(library.exportSmartCollections(to: secondBackup))
        XCTAssertTrue(library.exportSmartCollections(to: firstBackup))

        library.cancelSmartCollectionsImport()
        XCTAssertNil(library.smartCollectionsImportSource)
        XCTAssertTrue(library.exportSmartCollections(to: secondBackup))

        XCTAssertTrue(library.loadSmartCollectionsImport(from: secondBackup))
        let invalid = directory.appendingPathComponent("invalid.json")
        try Data("{broken".utf8).write(to: invalid)
        XCTAssertFalse(library.loadSmartCollectionsImport(from: invalid))
        XCTAssertNil(library.smartCollectionsImportSource)
        XCTAssertTrue(library.exportSmartCollections(to: secondBackup))

        XCTAssertTrue(library.loadSmartCollectionsImport(from: secondBackup))
        library.resetSmartCollectionsBackup()
        XCTAssertNil(library.smartCollectionsImportSource)
        XCTAssertTrue(library.exportSmartCollections(to: secondBackup))
    }

    private func render<Content: View>(_ content: Content) {
        let host = NSHostingView(rootView: content)
        host.frame = NSRect(x: 0, y: 0, width: 700, height: 600)
        host.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(host.fittingSize.width, 0)
        XCTAssertGreaterThan(host.fittingSize.height, 0)
    }
}
