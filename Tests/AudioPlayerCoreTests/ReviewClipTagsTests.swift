import Foundation
import XCTest
@testable import AudioPlayerCore

final class ReviewClipTagsTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func clip(_ title: String, start: Double = 10, tags: [String]? = nil) -> ReviewReplayClip {
        var value = ReviewReplayClip(
            title: title,
            source: PodcastGlossarySource(trackID: UUID(), episodeTitle: title + " Episode", show: "Daily Podcast", timestamp: start),
            notes: "Notes for " + title,
            start: start,
            end: start + 30
        )
        value.tags = tags
        return value
    }

    private func state(_ clips: [ReviewReplayClip]) -> ReviewReplayState {
        var value = ReviewReplayState()
        let playlist = ReviewReplayPlaylist(title: "Review", clips: clips, createdAt: now)
        value.playlists = [playlist]
        value.selectedID = playlist.id
        return value
    }

    private func locations(_ value: ReviewReplayState) -> [ReviewAnnotationLocation] {
        value.notesLibraryEntries().map(\.id)
    }

    private func tags(_ value: ReviewReplayState) -> [[String]] {
        value.notesLibraryEntries().map { $0.clip.clipTags }
    }

    func testNormalizationAndParsing() throws {
        XCTAssertEqual(try ReviewClipTags.normalize("  ##  Deep \t WORK  "), "deep work")
        XCTAssertEqual(try ReviewClipTags.normalize("C#"), "c#")
        XCTAssertEqual(try ReviewClipTags.parse("#Science, science， 한국어\nDeep   Work、"), ["science", "한국어", "deep work"])
        XCTAssertEqual(try ReviewClipTags.normalize("Cafe\u{301}"), "café")
        XCTAssertEqual(try ReviewClipTags.normalized(["A", "a", "#A", "B"]), ["a", "b"])
    }

    func testInvalidTagsAreRejected() {
        for input in ["", "   ", "###", String(repeating: "a", count: 41), "one,two", "bad\u{0007}tag"] {
            XCTAssertThrowsError(try ReviewClipTags.normalize(input), input)
        }
        XCTAssertThrowsError(try ReviewClipTags.parse(" , \n "))
        XCTAssertThrowsError(try ReviewClipTags.normalized((0..<21).map { "tag\($0)" }))
        XCTAssertNoThrow(try ReviewClipTags.normalize(String(repeating: "a", count: 40)))
    }

    func testBatchAddRemoveAndReplaceOnlyChosenCopies() throws {
        let shared = clip("Shared")
        var value = state([shared, clip("Other")])
        let second = ReviewReplayPlaylist(title: "Second", clips: [shared], createdAt: now)
        value.playlists.append(second)
        let ids = locations(value)

        XCTAssertEqual(try value.editClipTags(.add(["#Science", "Review"]), at: [ids[0], ids[1]]), 2)
        XCTAssertEqual(tags(value), [["science", "review"], ["science", "review"], []])
        XCTAssertEqual(try value.editClipTags(.add(["SCIENCE"]), at: [ids[0]]), 0)
        XCTAssertEqual(try value.editClipTags(.remove(["#REVIEW"]), at: [ids[0], ids[2]]), 1)
        XCTAssertEqual(tags(value), [["science"], ["science", "review"], []])
        XCTAssertEqual(try value.editClipTags(.replace(["Later"]), at: [ids[1]]), 1)
        XCTAssertEqual(try value.editClipTags(.replace([]), at: [ids[0]]), 1)
        XCTAssertNil(value.playlists[0].clips[0].tags)
        XCTAssertEqual(tags(value), [[], ["later"], []])
    }

    func testFailedBatchLeavesEveryClipUnchanged() {
        let full = (0..<20).map { "tag\($0)" }
        var value = state([clip("Free"), clip("Full", tags: full)])
        let original = value
        let ids = locations(value)
        XCTAssertThrowsError(try value.editClipTags(.add(["extra"]), at: Set(ids)))
        XCTAssertEqual(value, original)

        let missing = ReviewAnnotationLocation(playlistID: UUID(), clipID: UUID())
        XCTAssertThrowsError(try value.editClipTags(.add(["extra"]), at: [ids[0], missing]))
        XCTAssertEqual(value, original)
        XCTAssertThrowsError(try value.editClipTags(.add(["extra"]), at: []))
        XCTAssertThrowsError(try value.editClipTags(.add([]), at: [ids[0]]))
        XCTAssertEqual(value, original)
    }

    func testRenameMergesAndDeleteRemovesAcrossLibrary() throws {
        var value = state([
            clip("A", tags: ["science", "space"]),
            clip("B", tags: ["science"]),
            clip("C", tags: ["space"])
        ])
        XCTAssertEqual(value.reviewTagSummaries(), [
            ReviewTagSummary(name: "science", count: 2),
            ReviewTagSummary(name: "space", count: 2)
        ])
        XCTAssertEqual(try value.renameClipTag("#Science", to: "SPACE"), 2)
        XCTAssertEqual(tags(value), [["space"], ["space"], ["space"]])
        XCTAssertEqual(try value.renameClipTag("space", to: "space"), 0)
        XCTAssertThrowsError(try value.renameClipTag("missing", to: "new"))
        XCTAssertEqual(try value.deleteClipTag("space"), 3)
        XCTAssertEqual(tags(value), [[], [], []])
        XCTAssertTrue(value.reviewTagSummaries().isEmpty)
        XCTAssertThrowsError(try value.deleteClipTag("space"))
    }

    func testNormalizeExistingTags() throws {
        var value = state([
            clip("A", tags: ["#Science", "SCIENCE", " Deep  Work "]),
            clip("B", tags: []),
            clip("C", tags: ["clean"])
        ])
        XCTAssertTrue(value.hasUnnormalizedClipTags)
        XCTAssertEqual(try value.normalizeAllClipTags(), 2)
        XCTAssertEqual(value.playlists[0].clips[0].tags, ["science", "deep work"])
        XCTAssertNil(value.playlists[0].clips[1].tags)
        XCTAssertFalse(value.hasUnnormalizedClipTags)
        XCTAssertEqual(try value.normalizeAllClipTags(), 0)
    }

    func testTagFiltersCombineWithSearchAndPlaylist() {
        var value = state([
            clip("A", tags: ["science", "review"]),
            clip("B", tags: ["science"]),
            clip("C", tags: ["history"]),
            clip("D")
        ])
        var query = ReviewNotesQuery()
        query.tags = ["science", "#REVIEW"]
        XCTAssertTrue(query.isFiltered)
        XCTAssertEqual(value.searchNotesLibrary(query, at: now).map(\.clip.title), ["A"])
        query.tagMatch = .any
        query.tags = ["science", "history"]
        XCTAssertEqual(value.searchNotesLibrary(query, at: now).map(\.clip.title), ["A", "B", "C"])
        query.text = "history"
        XCTAssertEqual(value.searchNotesLibrary(query, at: now).map(\.clip.title), ["C"])
        query.playlistID = UUID()
        XCTAssertTrue(value.searchNotesLibrary(query, at: now).isEmpty)

        query = ReviewNotesQuery()
        query.untaggedOnly = true
        XCTAssertTrue(query.isFiltered)
        XCTAssertEqual(value.searchNotesLibrary(query, at: now).map(\.clip.title), ["D"])
        query = ReviewNotesQuery()
        query.text = "review"
        value.playlists[0].title = "Morning"
        XCTAssertEqual(value.searchNotesLibrary(query, at: now).map(\.clip.title), ["A"])
    }

    func testPersistenceSupportsLegacyAndTaggedClips() throws {
        let legacy = state([clip("Legacy")])
        let legacyData = try JSONEncoder().encode(legacy)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: legacyData) as? [String: Any])
        let playlists = try XCTUnwrap(object["playlists"] as? [[String: Any]])
        let clips = try XCTUnwrap(playlists[0]["clips"] as? [[String: Any]])
        XCTAssertNil(clips[0]["tags"])
        let decoded = try JSONDecoder().decode(ReviewReplayState.self, from: legacyData)
        XCTAssertEqual(decoded, legacy)
        XCTAssertEqual(decoded.playlists[0].clips[0].clipTags, [])

        let tagged = state([clip("Tagged", tags: ["science", "한국어"])])
        let restored = try JSONDecoder().decode(ReviewReplayState.self, from: JSONEncoder().encode(tagged))
        XCTAssertEqual(restored, tagged)
        XCTAssertNoThrow(try restored.validate())

        let invalid = state([clip("Invalid", tags: [""])])
        XCTAssertThrowsError(try invalid.validate())
    }

    func testTaggedPlaylistMergesDuplicateCopiesAndPreservesOrder() throws {
        let a = clip("Alpha", tags: ["science"])
        var copy = a
        copy.tags = ["science", "review"]
        let b = clip("Beta", tags: ["science"])
        let c = clip("Gamma", tags: ["history"])
        var value = state([a, b, c])
        value.playlists.append(ReviewReplayPlaylist(title: "Copies", clips: [copy], createdAt: now))

        let id = try value.createTaggedPlaylist(tag: "#SCIENCE", at: now)
        let created = try XCTUnwrap(value.playlists.first { $0.id == id })
        XCTAssertEqual(created.title, "science")
        XCTAssertEqual(created.clips.map(\.title), ["Alpha", "Beta"])
        XCTAssertEqual(created.clips.map(\.clipTags), [["science", "review"], ["science"]])
        XCTAssertNotEqual(created.clips[0].id, a.id)

        let ids = locations(value)
        let reversed = try value.createNotesPlaylist(
            title: "Reversed",
            locations: [ids[0], ids[1]],
            at: now,
            ordered: [ids[1], ids[0]]
        )
        XCTAssertEqual(value.playlists.first { $0.id == reversed }?.clips.map(\.title), ["Beta", "Alpha"])

        let before = value
        XCTAssertThrowsError(try value.createTaggedPlaylist(tag: "missing", at: now))
        XCTAssertEqual(value, before)
    }

    func testPlaylistRejectsTooManyMergedTagsWithoutSaving() {
        let a = clip("Alpha", tags: (0..<11).map { "a\($0)" })
        var b = a
        b.tags = (0..<10).map { "b\($0)" }
        var value = state([a])
        value.playlists.append(ReviewReplayPlaylist(title: "Copy", clips: [b], createdAt: now))
        let before = value
        XCTAssertThrowsError(try value.createNotesPlaylist(title: "Merged", locations: Set(locations(value)), at: now))
        XCTAssertEqual(value, before)
    }

    func testJSONAndMarkdownRoundTripTags() throws {
        let original = state([
            clip("Tagged", tags: ["science", "deep work", "한국어"]),
            clip("Untagged")
        ])
        for format in ReviewNotesFormat.allCases {
            let data = try ReviewNotesArchive(entries: original.notesLibraryEntries()).data(format: format)
            let decoded = try ReviewNotesArchive.decode(data, format: format)
            XCTAssertEqual(decoded.entries.map(\.tags), [["science", "deep work", "한국어"], nil])
            if format == .markdown {
                XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("**Tags:** science, deep work, 한국어"))
            }
            var target = original
            for p in target.playlists.indices {
                for c in target.playlists[p].clips.indices {
                    target.playlists[p].clips[c].tags = nil
                }
            }
            let preview = try target.previewNotesImport(decoded, policy: .keepExisting)
            XCTAssertEqual(preview.changes.count, 1)
            XCTAssertEqual(preview.changes.first?.beforeTags, [])
            XCTAssertEqual(preview.changes.first?.afterTags, ["science", "deep work", "한국어"])
            XCTAssertEqual(try target.applyNotesImport(preview, at: now).changedClips, 1)
            XCTAssertEqual(target, original)
        }
    }

    func testImportPoliciesForTags() throws {
        let source = state([
            clip("Existing", tags: ["imported"]),
            clip("Empty", tags: ["imported"]),
            clip("Cleared", tags: [])
        ])
        var target = source
        target.playlists[0].clips[0].tags = ["current"]
        target.playlists[0].clips[1].tags = nil
        target.playlists[0].clips[2].tags = ["current"]
        let archive = ReviewNotesArchive(entries: source.notesLibraryEntries())

        let expected: [(ReviewNotesImportPolicy, [[String]])] = [
            (.keepExisting, [["current"], ["imported"], ["current"]]),
            (.append, [["current", "imported"], ["imported"], ["current"]]),
            (.replace, [["imported"], ["imported"], []])
        ]
        for (policy, result) in expected {
            var value = target
            let preview = try value.previewNotesImport(archive, policy: policy)
            try value.applyNotesImport(preview, at: now)
            XCTAssertEqual(tags(value), result, policy.rawValue)
            XCTAssertEqual(value.playlists[0].clips.map(\.notes), target.playlists[0].clips.map(\.notes))
        }
    }

    func testLegacyArchivesWithoutTagsPreserveCurrentTags() throws {
        let original = state([clip("Legacy")])
        var target = original
        target.playlists[0].clips[0].tags = ["keep"]
        for format in ReviewNotesFormat.allCases {
            let data = try ReviewNotesArchive(entries: original.notesLibraryEntries()).data(format: format)
            let archive = try ReviewNotesArchive.decode(data, format: format)
            XCTAssertNil(archive.entries[0].tags)
            for policy in ReviewNotesImportPolicy.allCases {
                var value = target
                let preview = try value.previewNotesImport(archive, policy: policy)
                XCTAssertTrue(preview.changes.isEmpty)
                try value.applyNotesImport(preview, at: now)
                XCTAssertEqual(value, target)
            }
        }
    }

    func testImportNormalizesTagsAndRejectsInvalidOrConflictingTags() throws {
        let a = clip("Alpha")
        var value = state([a])
        value.playlists.append(ReviewReplayPlaylist(title: "Copy", clips: [a], createdAt: now))
        var archive = ReviewNotesArchive(entries: value.notesLibraryEntries())
        archive.entries = [archive.entries[0]]
        archive.entries[0].location = ReviewAnnotationLocation(playlistID: UUID(), clipID: UUID())
        archive.entries[0].tags = [" #Science ", "SCIENCE"]
        let preview = try value.previewNotesImport(archive, policy: .append)
        XCTAssertEqual(preview.changes.map(\.afterTags), [["science"], ["science"]])

        archive.entries[0].tags = [""]
        XCTAssertThrowsError(try archive.validated())

        var conflict = ReviewNotesArchive(entries: [value.notesLibraryEntries()[0]])
        var other = conflict.entries[0]
        conflict.entries[0].location = ReviewAnnotationLocation(playlistID: UUID(), clipID: UUID())
        other.location = ReviewAnnotationLocation(playlistID: UUID(), clipID: UUID())
        conflict.entries[0].tags = ["one"]
        other.tags = ["two"]
        conflict.entries.append(other)
        XCTAssertThrowsError(try value.previewNotesImport(conflict, policy: .append))
    }

    func testImportDetectsTagChangesAfterPreviewAndLimitErrors() throws {
        let source = state([clip("Alpha", tags: ["imported"])])
        var target = state([])
        target = source
        target.playlists[0].clips[0].tags = nil
        let archive = ReviewNotesArchive(entries: source.notesLibraryEntries())
        let preview = try target.previewNotesImport(archive, policy: .append)
        try target.editClipTags(.add(["changed"]), at: Set(locations(target)))
        let before = target
        XCTAssertThrowsError(try target.applyNotesImport(preview, at: now))
        XCTAssertEqual(target, before)

        target.playlists[0].clips[0].tags = (0..<20).map { "tag\($0)" }
        XCTAssertThrowsError(try target.previewNotesImport(archive, policy: .append))
        XCTAssertNoThrow(try target.previewNotesImport(archive, policy: .replace))
    }
}
