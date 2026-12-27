import Foundation
import XCTest
@testable import AudioPlayerCore

final class ReviewSmartCollectionsBackupTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("smart-collections-backup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func fixture() -> ReviewReplayState {
        var clip = ReviewReplayClip(
            title: "Recall",
            source: PodcastGlossarySource(trackID: UUID(), episodeTitle: "Episode", show: "Daily Podcast", timestamp: 10),
            notes: "Practice recall",
            start: 10,
            end: 40
        )
        clip.tags = ["science", "study"]
        let playlist = ReviewReplayPlaylist(title: "Morning", clips: [clip], createdAt: now)
        var state = ReviewReplayState()
        state.playlists = [playlist]
        state.selectedID = playlist.id
        return state
    }

    private func collection(_ name: String, text: String = "", tags: [String] = []) -> ReviewSmartCollection {
        var query = ReviewNotesQuery()
        query.text = text
        query.tags = tags
        return ReviewSmartCollection(name: name, query: query)
    }

    private func backup(_ collections: [ReviewSmartCollection]) -> ReviewSmartCollectionsBackup {
        ReviewSmartCollectionsBackup(collections: collections, exportedAt: now)
    }

    func testRoundTripPreservesEveryFilterAndVersion() throws {
        var state = fixture()
        var query = ReviewNotesQuery()
        query.text = "practice"
        query.playlistID = state.playlists[0].id
        query.trackID = state.playlists[0].clips[0].source.trackID
        query.content = .withNotes
        query.status = .all
        query.sort = .title
        query.tags = ["science"]
        query.removedTags = ["old"]
        query.tagMatch = .any
        state.smartCollections = [
            ReviewSmartCollection(name: "Daily", query: query),
            collection("Everything")
        ]
        let exported = try state.smartCollectionsBackup(at: now.addingTimeInterval(0.75))
        let url = directory.appendingPathComponent("backup.json")
        try exported.write(to: url, protectedURLs: [])
        let restored = try ReviewSmartCollectionsBackup.read(from: url)
        XCTAssertEqual(restored, exported)
        XCTAssertEqual(restored.collections, state.savedSmartCollections)
        XCTAssertEqual(restored.exportedAt, now)

        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        XCTAssertEqual(object["format"] as? String, "review-smart-collections")
        XCTAssertEqual(object["version"] as? Int, 1)
        XCTAssertNotNil(object["exportedAt"] as? String)

        var destination = fixture()
        let preview = try destination.previewSmartCollectionsImport(restored)
        XCTAssertTrue(try destination.applySmartCollectionsImport(preview, mode: .keepExisting))
        XCTAssertEqual(destination.savedSmartCollections, state.savedSmartCollections)
    }

    func testPreviewClassifiesNewConflictsDuplicatesAndMissingTags() throws {
        var state = fixture()
        let same = collection("Same", tags: ["science"])
        let conflict = collection("Conflict", text: "old")
        let local = collection("Local")
        state.smartCollections = [same, conflict, local]

        var removed = collection("Removed")
        removed.query.removedTags = ["deleted"]
        var scoped = collection("Scoped")
        scoped.query.playlistID = UUID()
        scoped.query.trackID = UUID()

        let incoming = [
            collection("SAME", tags: ["science"]),
            collection("conflict", text: "new", tags: ["study", "missing"]),
            removed,
            scoped
        ]
        let before = state
        let preview = try state.previewSmartCollectionsImport(backup(incoming))
        XCTAssertEqual(preview.added.count, 2)
        XCTAssertEqual(preview.conflicts.count, 2)
        XCTAssertEqual(preview.unchanged.count, 0)
        XCTAssertEqual(preview.withMissingTags.count, 2)

        let exact = try state.previewSmartCollectionsImport(backup([
            collection("Same", tags: ["science"]),
            collection("Conflict", text: "new", tags: ["study", "missing"]),
            removed,
            scoped
        ]))
        XCTAssertEqual(exact.added.map { $0.incoming.name }, ["Removed", "Scoped"])
        XCTAssertEqual(exact.conflicts.map { $0.incoming.name }, ["Conflict"])
        XCTAssertEqual(exact.unchanged.map { $0.incoming.name }, ["Same"])
        XCTAssertEqual(exact.withMissingTags.map { $0.missingTags }, [["missing"], ["deleted"]])
        XCTAssertEqual(exact.removedByReplacement, [local])
        XCTAssertTrue(exact.entries[3].missingPlaylist)
        XCTAssertTrue(exact.entries[3].missingEpisode)
        XCTAssertEqual(state, before)
    }

    func testMergeKeepingExistingAddsOnlyNewCollections() throws {
        var state = fixture()
        let existing = collection("Daily", text: "old")
        state.smartCollections = [existing]
        let added = collection("New", text: "practice")
        let preview = try state.previewSmartCollectionsImport(backup([
            collection("DAILY", text: "changed"), added
        ]))
        XCTAssertTrue(try state.applySmartCollectionsImport(preview, mode: .keepExisting))
        XCTAssertEqual(state.savedSmartCollections, [existing, added])
    }

    func testOverwriteMatchingKeepsIdentityOrderAndOtherCollections() throws {
        var state = fixture()
        let first = collection("First", text: "old")
        let second = collection("Second")
        state.smartCollections = [first, second]
        let originalPlaylists = state.playlists
        let added = collection("Third", tags: ["science"])
        let preview = try state.previewSmartCollectionsImport(backup([
            added, collection("FIRST", text: "new")
        ]))
        XCTAssertTrue(try state.applySmartCollectionsImport(preview, mode: .overwriteMatching))
        XCTAssertEqual(state.savedSmartCollections.map { $0.id }, [first.id, second.id, added.id])
        XCTAssertEqual(state.savedSmartCollections.map { $0.name }, ["FIRST", "Second", "Third"])
        XCTAssertEqual(state.savedSmartCollections[0].query.text, "new")
        XCTAssertEqual(state.savedSmartCollections[1], second)
        XCTAssertEqual(state.playlists, originalPlaylists)
    }

    func testReplaceAllUsesBackupOrderAndCanClearCollections() throws {
        var state = fixture()
        let first = collection("First")
        let second = collection("Second")
        let third = collection("Third")
        state.smartCollections = [first, second, third]
        let added = collection("Added")
        let preview = try state.previewSmartCollectionsImport(backup([
            collection("Second", text: "updated"), first, added
        ]))
        XCTAssertEqual(preview.removedByReplacement, [third])
        XCTAssertTrue(try state.applySmartCollectionsImport(preview, mode: .replaceAll))
        XCTAssertEqual(state.savedSmartCollections.map { $0.id }, [second.id, first.id, added.id])
        XCTAssertEqual(state.savedSmartCollections[0].query.text, "updated")

        let reordered = try state.previewSmartCollectionsImport(backup(Array(state.savedSmartCollections.reversed())))
        XCTAssertFalse(reordered.changesCollections(for: .keepExisting))
        XCTAssertTrue(reordered.changesCollections(for: .replaceAll))
        XCTAssertTrue(try state.applySmartCollectionsImport(reordered, mode: .replaceAll))
        XCTAssertEqual(state.savedSmartCollections.map { $0.id }, [added.id, first.id, second.id])

        let empty = try state.previewSmartCollectionsImport(backup([]))
        XCTAssertFalse(try state.applySmartCollectionsImport(empty, mode: .keepExisting))
        XCTAssertTrue(try state.applySmartCollectionsImport(empty, mode: .replaceAll))
        XCTAssertNil(state.smartCollections)
        XCTAssertNoThrow(try state.validate())
    }

    func testIdentifierCollisionsNeverOverwriteDifferentCollections() throws {
        for mode in ReviewSmartCollectionImportMode.allCases {
            var state = fixture()
            let existing = collection("Existing")
            state.smartCollections = [existing]
            let collision = ReviewSmartCollection(id: existing.id, name: "Different", query: ReviewNotesQuery())
            let preview = try state.previewSmartCollectionsImport(backup([collision]))
            XCTAssertTrue(try state.applySmartCollectionsImport(preview, mode: mode))
            let imported = try XCTUnwrap(state.savedSmartCollections.first { $0.name == "Different" })
            if mode == .replaceAll {
                XCTAssertEqual(state.savedSmartCollections, [collision])
                XCTAssertNil(state.savedSmartCollections.first { $0.name == existing.name })
            } else {
                XCTAssertNotEqual(imported.id, existing.id)
                XCTAssertEqual(state.savedSmartCollections.first { $0.id == existing.id }, existing)
            }
            XCTAssertEqual(Set(state.savedSmartCollections.map { $0.id }).count, state.savedSmartCollections.count)
            XCTAssertNoThrow(try state.validate())
        }
    }

    func testMissingTagsRemainRestrictedUntilLibraryContainsThem() throws {
        var state = fixture()
        let preview = try state.previewSmartCollectionsImport(backup([
            collection("Future", tags: ["future"])
        ]))
        try state.applySmartCollectionsImport(preview, mode: .keepExisting)
        let id = try XCTUnwrap(state.savedSmartCollections.first).id
        XCTAssertTrue(state.smartCollectionEntries(id, at: now).isEmpty)
        state.playlists[0].clips[0].tags = ["science", "future"]
        XCTAssertEqual(state.smartCollectionEntries(id, at: now).count, 1)
    }

    func testInvalidBackupsAreRejected() throws {
        let valid = backup([collection("Daily")])
        let data = try valid.encoded()
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])

        func encoded(_ changes: [String: Any]) throws -> Data {
            var changed = object
            for (key, value) in changes { changed[key] = value }
            return try JSONSerialization.data(withJSONObject: changed)
        }

        XCTAssertThrowsError(try ReviewSmartCollectionsBackup.decode(Data("not json".utf8)))
        XCTAssertThrowsError(try ReviewSmartCollectionsBackup.decode(Data()))
        XCTAssertThrowsError(try ReviewSmartCollectionsBackup.decode(encoded(["format": "review-notes-library"])))
        XCTAssertThrowsError(try ReviewSmartCollectionsBackup.decode(encoded(["version": 2]))) { error in
            XCTAssertEqual(error.localizedDescription, "Smart collections backup version 2 is not supported")
        }
        XCTAssertThrowsError(try ReviewSmartCollectionsBackup.decode(encoded(["version": 0])))
        XCTAssertThrowsError(try ReviewSmartCollectionsBackup.decode(encoded(["collections": "broken"])))
        XCTAssertThrowsError(try ReviewSmartCollectionsBackup.decode(encoded(["exportedAt": "yesterday"])))
        XCTAssertThrowsError(try ReviewSmartCollectionsBackup.decode(Data(count: ReviewSmartCollectionsBackup.maximumBytes + 1)))

        let invalid: [[ReviewSmartCollection]] = [
            [collection("Café"), collection("CAFE")],
            [collection(" ")],
            [valid.collections[0], ReviewSmartCollection(id: valid.collections[0].id, name: "Other", query: ReviewNotesQuery())],
            [collection("Bad tag", tags: ["bad,tag"])],
            [collection("Long", text: String(repeating: "a", count: 2_001))],
            (0...100).map { collection("Collection \($0)") }
        ]
        for items in invalid {
            let raw = try JSONEncoder.backupTestEncoder().encode(backup(items))
            XCTAssertThrowsError(try ReviewSmartCollectionsBackup.decode(raw))
        }

        var conflicting = collection("Conflicting", tags: ["science"])
        conflicting.query.untaggedOnly = true
        XCTAssertThrowsError(try backup([conflicting]).validated())
    }

    func testImportNormalizesNamesAndTags() throws {
        let raw = try JSONEncoder.backupTestEncoder().encode(backup([
            collection("  Daily   Review ", tags: ["#SCIENCE", "science"])
        ]))
        let decoded = try ReviewSmartCollectionsBackup.decode(Data([0xEF, 0xBB, 0xBF]) + raw)
        XCTAssertEqual(decoded.collections[0].name, "Daily Review")
        XCTAssertEqual(decoded.collections[0].query.tags, ["science"])
    }

    func testCapacityAllowsReplacementButRejectsOversizedMerge() throws {
        var state = fixture()
        state.smartCollections = (0..<100).map { collection("Collection \($0)") }
        let before = state
        let preview = try state.previewSmartCollectionsImport(backup([collection("New")]))
        XCTAssertTrue(preview.exceedsLimit(for: .keepExisting))
        XCTAssertTrue(preview.exceedsLimit(for: .overwriteMatching))
        XCTAssertFalse(preview.exceedsLimit(for: .replaceAll))
        XCTAssertThrowsError(try state.applySmartCollectionsImport(preview, mode: .keepExisting))
        XCTAssertThrowsError(try state.applySmartCollectionsImport(preview, mode: .overwriteMatching))
        XCTAssertEqual(state, before)
        XCTAssertTrue(try state.applySmartCollectionsImport(preview, mode: .replaceAll))
        XCTAssertEqual(state.savedSmartCollections.map { $0.name }, ["New"])
    }

    func testStalePreviewCannotChangeLibrary() throws {
        var state = fixture()
        let preview = try state.previewSmartCollectionsImport(backup([collection("New", tags: ["science"])]))
        try state.saveSmartCollection(name: "Later", query: ReviewNotesQuery())
        var before = state
        XCTAssertThrowsError(try state.applySmartCollectionsImport(preview, mode: .replaceAll))
        XCTAssertEqual(state, before)

        let refreshed = try state.previewSmartCollectionsImport(preview.backup)
        state.playlists[0].clips[0].tags = []
        before = state
        XCTAssertThrowsError(try state.applySmartCollectionsImport(refreshed, mode: .keepExisting))
        XCTAssertEqual(state, before)
    }

    func testExportReplacesExistingBackupAndProtectsStorage() throws {
        let url = directory.appendingPathComponent("backup.json")
        try Data("old content".utf8).write(to: url)
        let value = backup([collection("Daily")])
        try value.write(to: url, protectedURLs: [])
        XCTAssertEqual(try ReviewSmartCollectionsBackup.read(from: url), value)

        let protected = directory.appendingPathComponent("storage.json")
        let original = Data("saved storage".utf8)
        try original.write(to: protected)
        XCTAssertThrowsError(try value.write(to: protected, protectedURLs: [protected]))

        let symlink = directory.appendingPathComponent("link.json")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: protected)
        XCTAssertThrowsError(try value.write(to: symlink, protectedURLs: [protected]))
        XCTAssertThrowsError(try value.write(to: symlink, protectedURLs: []))

        let hardlink = directory.appendingPathComponent("hard.json")
        try FileManager.default.linkItem(at: protected, to: hardlink)
        XCTAssertThrowsError(try value.write(to: hardlink, protectedURLs: [protected]))
        XCTAssertEqual(try Data(contentsOf: protected), original)

        let folder = directory.appendingPathComponent("folder.json")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        XCTAssertThrowsError(try value.write(to: folder, protectedURLs: []))
        XCTAssertThrowsError(try ReviewSmartCollectionsBackup.read(from: folder))

        let missingParent = directory.appendingPathComponent("missing").appendingPathComponent("backup.json")
        XCTAssertThrowsError(try value.write(to: missingParent, protectedURLs: []))
        XCTAssertFalse(FileManager.default.fileExists(atPath: missingParent.path))

        let invalid = backup([collection("")])
        XCTAssertThrowsError(try invalid.write(to: url, protectedURLs: []))
        XCTAssertEqual(try ReviewSmartCollectionsBackup.read(from: url), value)

        let wrongExtension = directory.appendingPathComponent("backup.txt")
        XCTAssertThrowsError(try value.write(to: wrongExtension, protectedURLs: []))
        XCTAssertThrowsError(try ReviewSmartCollectionsBackup.read(from: wrongExtension))
        let remote = try XCTUnwrap(URL(string: "https://example.com/backup.json"))
        XCTAssertThrowsError(try value.write(to: remote, protectedURLs: []))
        XCTAssertThrowsError(try ReviewSmartCollectionsBackup.read(from: remote))
    }
}

private extension JSONEncoder {
    static func backupTestEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}
