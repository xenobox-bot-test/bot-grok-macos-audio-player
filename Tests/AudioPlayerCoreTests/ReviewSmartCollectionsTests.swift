import Foundation
import XCTest
@testable import AudioPlayerCore

final class ReviewSmartCollectionsTests: XCTestCase {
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
        let first = ReviewReplayPlaylist(title: "Morning", clips: [
            clip("Zebra", notes: "Practice daily", tags: ["science", "study"]),
            clip("Alpha", notes: "Practice weekly", tags: ["science"]),
            clip("Middle", tags: ["history"])
        ], createdAt: now)
        let second = ReviewReplayPlaylist(title: "Evening", clips: [
            clip("Beta", notes: "Practice again", tags: ["space"]),
            clip("Gamma")
        ], createdAt: now)
        value.playlists = [first, second]
        value.selectedID = first.id
        return value
    }

    func testSavedCollectionRestoresEveryFilterAndSortsMatches() throws {
        var value = fixture()
        var query = ReviewNotesQuery()
        query.text = "practice"
        query.playlistID = value.playlists[0].id
        query.content = .withNotes
        query.sort = .title
        query.tags = ["#SCIENCE", "study", "science"]
        query.tagMatch = .any

        let id = try value.saveSmartCollection(name: "  Daily   Practice ", query: query)
        let saved = try XCTUnwrap(value.smartCollection(id))
        XCTAssertEqual(saved.name, "Daily Practice")
        XCTAssertEqual(saved.query.tags, ["science", "study"])
        XCTAssertEqual(saved.query.playlistID, query.playlistID)
        XCTAssertEqual(value.smartCollectionEntries(id, at: now).map(\.clip.title), ["Alpha", "Zebra"])

        query.trackID = value.playlists[0].clips[0].source.trackID
        query.status = .suspended
        try value.updateSmartCollection(id, query: query)
        XCTAssertEqual(value.smartCollection(id)?.query.status, .suspended)
        XCTAssertEqual(value.smartCollection(id)?.query.trackID, query.trackID)
        XCTAssertTrue(value.smartCollectionEntries(id, at: now).isEmpty)
        XCTAssertNoThrow(try value.validate())
    }

    func testCollectionsFollowLibraryChangesAndTagMatching() throws {
        var value = fixture()
        var all = ReviewNotesQuery()
        all.tags = ["science", "study"]
        all.tagMatch = .all
        var any = all
        any.tagMatch = .any
        any.tags = ["science", "space"]
        any.sort = .title
        var untagged = ReviewNotesQuery()
        untagged.untaggedOnly = true

        let allID = try value.saveSmartCollection(name: "All", query: all)
        let anyID = try value.saveSmartCollection(name: "Any", query: any)
        let untaggedID = try value.saveSmartCollection(name: "Untagged", query: untagged)
        XCTAssertEqual(value.smartCollectionSummaries(at: now).map(\.count), [1, 3, 1])

        let gamma = value.notesLibraryEntries()[4].id
        try value.editClipTags(.add(["space"]), at: [gamma])
        XCTAssertEqual(value.smartCollectionSummaries(at: now).map(\.count), [1, 4, 0])
        XCTAssertEqual(value.smartCollectionEntries(anyID, at: now).map(\.clip.title), ["Alpha", "Beta", "Gamma", "Zebra"])

        value.playlists[0].clips.append(clip("New", tags: ["science", "study"]))
        XCTAssertEqual(value.smartCollectionEntries(allID, at: now).map(\.clip.title), ["Zebra", "New"])
        XCTAssertTrue(value.smartCollectionEntries(untaggedID, at: now).isEmpty)
    }

    func testInvalidNamesDuplicatesAndConflictingFiltersLeaveStateUnchanged() throws {
        var value = fixture()
        let first = try value.saveSmartCollection(name: "Café", query: ReviewNotesQuery())
        let second = try value.saveSmartCollection(name: "Other", query: ReviewNotesQuery())
        let before = value

        for name in ["", " \n ", String(repeating: "a", count: 81), "bad\u{0007}name", " CAFE ", "other"] {
            XCTAssertThrowsError(try value.saveSmartCollection(name: name, query: ReviewNotesQuery()), name)
        }
        XCTAssertThrowsError(try value.renameSmartCollection(second, to: "café"))
        var conflicting = ReviewNotesQuery()
        conflicting.untaggedOnly = true
        conflicting.tags = ["science"]
        XCTAssertThrowsError(try value.updateSmartCollection(first, query: conflicting))
        var invalid = ReviewNotesQuery()
        invalid.tags = ["bad,tag"]
        XCTAssertThrowsError(try value.saveSmartCollection(name: "Invalid", query: invalid))
        invalid = ReviewNotesQuery()
        invalid.text = String(repeating: "a", count: 2_001)
        XCTAssertThrowsError(try value.updateSmartCollection(first, query: invalid))
        XCTAssertEqual(value, before)

        try value.renameSmartCollection(first, to: "CAFÉ")
        XCTAssertEqual(value.smartCollection(first)?.name, "CAFÉ")
    }

    func testCollectionLimit() throws {
        var value = fixture()
        for index in 0..<ReviewSmartCollection.maximumCollections {
            try value.saveSmartCollection(name: "Collection \(index)", query: ReviewNotesQuery())
        }
        let before = value
        XCTAssertThrowsError(try value.saveSmartCollection(name: "Overflow", query: ReviewNotesQuery()))
        XCTAssertEqual(value, before)
        try value.deleteSmartCollection(value.savedSmartCollections[0].id)
        XCTAssertNoThrow(try value.saveSmartCollection(name: "Replacement", query: ReviewNotesQuery()))
    }

    func testRenameUpdateDeleteAndReorder() throws {
        var value = fixture()
        let a = try value.saveSmartCollection(name: "A", query: ReviewNotesQuery())
        let b = try value.saveSmartCollection(name: "B", query: ReviewNotesQuery())
        let c = try value.saveSmartCollection(name: "C", query: ReviewNotesQuery())
        let d = try value.saveSmartCollection(name: "D", query: ReviewNotesQuery())

        try value.moveSmartCollection(d, to: 0)
        XCTAssertEqual(value.savedSmartCollections.map(\.id), [d, a, b, c])
        try value.reorderSmartCollections(from: IndexSet([0, 2]), to: 4)
        XCTAssertEqual(value.savedSmartCollections.map(\.id), [a, c, d, b])
        try value.reorderSmartCollections(from: IndexSet(integer: 3), to: 0)
        XCTAssertEqual(value.savedSmartCollections.map(\.id), [b, a, c, d])

        var query = ReviewNotesQuery()
        query.text = "Beta"
        try value.updateSmartCollection(a, query: query)
        try value.renameSmartCollection(a, to: "Renamed")
        XCTAssertEqual(value.smartCollection(a)?.query, query)
        XCTAssertEqual(value.smartCollection(a)?.name, "Renamed")

        let before = value
        let missing = UUID()
        XCTAssertThrowsError(try value.moveSmartCollection(a, to: 4))
        XCTAssertThrowsError(try value.moveSmartCollection(a, to: -1))
        XCTAssertThrowsError(try value.reorderSmartCollections(from: IndexSet(integer: 9), to: 0))
        XCTAssertThrowsError(try value.deleteSmartCollection(missing))
        XCTAssertThrowsError(try value.renameSmartCollection(missing, to: "Missing"))
        XCTAssertThrowsError(try value.updateSmartCollection(missing, query: query))
        XCTAssertEqual(value, before)

        for id in [a, b, c, d] { try value.deleteSmartCollection(id) }
        XCTAssertNil(value.smartCollections)
        XCTAssertEqual(value.playlists.count, 2)
    }

    func testRenamingAndMergingTagsUpdatesSavedCollections() throws {
        var value = fixture()
        var query = ReviewNotesQuery()
        query.tags = ["science", "space"]
        query.tagMatch = .any
        let id = try value.saveSmartCollection(name: "Science", query: query)
        var other = ReviewNotesQuery()
        other.tags = ["history"]
        let otherID = try value.saveSmartCollection(name: "History", query: other)

        try value.renameClipTag("science", to: "Research")
        XCTAssertEqual(value.smartCollection(id)?.query.tags, ["research", "space"])
        XCTAssertEqual(value.smartCollectionEntries(id, at: now).count, 3)

        try value.renameClipTag("research", to: "space")
        XCTAssertEqual(value.smartCollection(id)?.query.tags, ["space"])
        XCTAssertEqual(value.smartCollectionEntries(id, at: now).count, 3)
        XCTAssertEqual(value.smartCollection(otherID)?.query.tags, ["history"])

        let before = value
        XCTAssertThrowsError(try value.renameClipTag("missing", to: "new"))
        XCTAssertEqual(value, before)
    }

    func testRemovedTagsDoNotBroadenSavedCollections() throws {
        var value = fixture()
        var all = ReviewNotesQuery()
        all.tags = ["science", "study"]
        var any = all
        any.tagMatch = .any
        var single = ReviewNotesQuery()
        single.tags = ["study"]
        let allID = try value.saveSmartCollection(name: "All", query: all)
        let anyID = try value.saveSmartCollection(name: "Any", query: any)
        let singleID = try value.saveSmartCollection(name: "Single", query: single)

        let zebra = value.notesLibraryEntries()[0].id
        try value.editClipTags(.remove(["science"]), at: [zebra])
        XCTAssertEqual(value.smartCollection(allID)?.query.tags, ["science", "study"])

        try value.deleteClipTag("study")
        XCTAssertEqual(value.smartCollection(allID)?.query.tags, ["science"])
        XCTAssertEqual(value.smartCollection(allID)?.query.removedTags, ["study"])
        XCTAssertTrue(value.smartCollectionEntries(allID, at: now).isEmpty)
        XCTAssertEqual(value.smartCollectionEntries(anyID, at: now).map(\.clip.title), ["Alpha"])
        XCTAssertTrue(value.smartCollectionEntries(singleID, at: now).isEmpty)

        let alpha = value.notesLibraryEntries()[1].id
        try value.editClipTags(.replace([]), at: [alpha])
        XCTAssertEqual(value.smartCollection(anyID)?.query.tags, [])
        XCTAssertEqual(value.smartCollection(anyID)?.query.removedTags, ["study", "science"])
        XCTAssertTrue(value.smartCollectionEntries(anyID, at: now).isEmpty)

        let decoded = try JSONDecoder().decode(ReviewReplayState.self, from: JSONEncoder().encode(value))
        XCTAssertEqual(decoded, value)
        XCTAssertNoThrow(try decoded.validate())
    }

    func testPersistenceRoundTripAndLegacyDecoding() throws {
        var value = fixture()
        let legacy = try JSONEncoder().encode(value)
        let legacyObject = try XCTUnwrap(JSONSerialization.jsonObject(with: legacy) as? [String: Any])
        XCTAssertNil(legacyObject["smartCollections"])
        let restoredLegacy = try JSONDecoder().decode(ReviewReplayState.self, from: legacy)
        XCTAssertTrue(restoredLegacy.savedSmartCollections.isEmpty)
        XCTAssertEqual(restoredLegacy, value)

        var query = ReviewNotesQuery()
        query.text = "\"practice daily\""
        query.playlistID = value.playlists[0].id
        query.trackID = value.playlists[0].clips[0].source.trackID
        query.content = .annotated
        query.status = .difficult
        query.sort = .recentCue
        query.tags = ["science", "study"]
        query.tagMatch = .any
        try value.saveSmartCollection(name: "Saved", query: query)
        let data = try JSONEncoder().encode(value)
        XCTAssertEqual(try JSONDecoder().decode(ReviewReplayState.self, from: data), value)

        let partial = try JSONDecoder().decode(ReviewNotesQuery.self, from: Data(#"{"text":"practice"}"#.utf8))
        var expected = ReviewNotesQuery()
        expected.text = "practice"
        XCTAssertEqual(partial, expected)
        XCTAssertThrowsError(try JSONDecoder().decode(ReviewNotesQuery.self, from: Data(#"{"sort":"Unknown"}"#.utf8)))

        var nullObject = legacyObject
        nullObject["smartCollections"] = NSNull()
        let nullData = try JSONSerialization.data(withJSONObject: nullObject)
        XCTAssertTrue(try JSONDecoder().decode(ReviewReplayState.self, from: nullData).savedSmartCollections.isEmpty)
    }

    func testValidationRejectsDuplicateSavedCollections() throws {
        var value = fixture()
        let id = try value.saveSmartCollection(name: "Saved", query: ReviewNotesQuery())
        let saved = try XCTUnwrap(value.smartCollection(id))
        value.smartCollections = [saved, saved]
        XCTAssertThrowsError(try value.validate())
        value.smartCollections = [saved, ReviewSmartCollection(name: "saved", query: ReviewNotesQuery())]
        XCTAssertThrowsError(try value.validate())
        value.smartCollections = [ReviewSmartCollection(name: " Untrimmed ", query: ReviewNotesQuery())]
        XCTAssertThrowsError(try value.validate())
    }

    func testPlaylistUsesCurrentCollectionMatchesAndSavedOrder() throws {
        var value = fixture()
        var query = ReviewNotesQuery()
        query.text = "practice"
        query.sort = .title
        let id = try value.saveSmartCollection(name: "Morning", query: query)
        value.playlists[1].clips.append(clip("Delta", notes: "Practice more"))

        let first = try value.createSmartCollectionPlaylist(id, at: now)
        let created = try XCTUnwrap(value.playlists.first { $0.id == first })
        XCTAssertEqual(created.title, "Morning (2)")
        XCTAssertEqual(created.clips.map(\.title), ["Alpha", "Beta", "Delta", "Zebra"])
        let second = try value.createSmartCollectionPlaylist(id, at: now)
        XCTAssertEqual(value.playlists.first { $0.id == second }?.title, "Morning (3)")
        let custom = try value.createSmartCollectionPlaylist(id, title: "Custom", at: now)
        XCTAssertEqual(value.playlists.first { $0.id == custom }?.title, "Custom")

        query.text = "nothing matches this"
        try value.updateSmartCollection(id, query: query)
        let before = value
        XCTAssertThrowsError(try value.createSmartCollectionPlaylist(id, at: now))
        XCTAssertThrowsError(try value.createSmartCollectionPlaylist(UUID(), at: now))
        XCTAssertEqual(value, before)
    }

    func testImportRemovingLastTagUpdatesCollections() throws {
        var value = fixture()
        var query = ReviewNotesQuery()
        query.tags = ["history"]
        let id = try value.saveSmartCollection(name: "History", query: query)
        let middle = try XCTUnwrap(value.notesLibraryEntries().first { $0.clip.title == "Middle" })
        var archive = ReviewNotesArchive(entries: [middle])
        archive.entries[0].tags = []
        let preview = try value.previewNotesImport(archive, policy: .replace)
        _ = try value.applyNotesImport(preview, at: now)
        XCTAssertEqual(value.smartCollection(id)?.query.tags, [])
        XCTAssertEqual(value.smartCollection(id)?.query.removedTags, ["history"])
    }
}
