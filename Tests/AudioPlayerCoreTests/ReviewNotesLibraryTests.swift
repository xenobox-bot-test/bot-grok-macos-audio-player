import Foundation
import XCTest
@testable import AudioPlayerCore

final class ReviewNotesLibraryTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func clip(
        _ title: String,
        episode: String = "Learning Habits",
        notes: String = "",
        start: Double = 10,
        track: UUID = UUID()
    ) -> ReviewReplayClip {
        ReviewReplayClip(
            title: title,
            source: PodcastGlossarySource(trackID: track, episodeTitle: episode, show: "Daily Podcast", timestamp: start),
            notes: notes,
            start: start,
            end: start + 30
        )
    }

    private func state(_ playlists: [ReviewReplayPlaylist]) -> ReviewReplayState {
        var value = ReviewReplayState()
        value.playlists = playlists
        value.selectedID = playlists.first?.id
        return value
    }

    private func setCue(_ cue: String, for clip: ReviewReplayClip, in value: inout ReviewReplayState, at date: Date? = nil) {
        var data = value.memoryCues ?? ReviewMemoryCueState()
        let key = ReviewRecallKey(clip)
        data.cues.removeAll { $0.key == key }
        data.cues.append(ReviewMemoryCue(key: key, text: cue, updatedAt: date ?? now))
        value.memoryCues = data
    }

    private func clearAnnotations(_ value: inout ReviewReplayState) {
        for p in value.playlists.indices {
            for c in value.playlists[p].clips.indices {
                value.playlists[p].clips[c].notes = ""
            }
        }
        value.memoryCues = nil
    }

    func testSearchCombinesWordsAcrossFieldsAndSupportsExactPhrases() {
        let a = clip("Morning Routine", notes: "Practice active recall at the café")
        let b = clip("Sleep", episode: "Science Weekly", notes: "Recall active sleep")
        var value = state([
            ReviewReplayPlaylist(title: "Morning Review", clips: [a]),
            ReviewReplayPlaylist(title: "Evening Review", clips: [b])
        ])
        setCue("Breakfast table", for: a, in: &value)
        var query = ReviewNotesQuery()

        query.text = "CAFE breakfast"
        XCTAssertEqual(value.searchNotesLibrary(query, at: now).map(\.clip.id), [a.id])
        query.text = "\"active recall\""
        XCTAssertEqual(value.searchNotesLibrary(query, at: now).map(\.clip.id), [a.id])
        query.text = "\"recall active\""
        XCTAssertEqual(value.searchNotesLibrary(query, at: now).map(\.clip.id), [b.id])
        query.text = "evening science"
        XCTAssertEqual(value.searchNotesLibrary(query, at: now).map(\.clip.id), [b.id])
        query.text = "   "
        XCTAssertEqual(value.searchNotesLibrary(query, at: now).count, 2)
        query.text = "nonexistent"
        XCTAssertTrue(value.searchNotesLibrary(query, at: now).isEmpty)
    }

    func testFiltersByPlaylistEpisodeContentAndReviewStatus() throws {
        let a = clip("Alpha", notes: "First")
        let b = clip("Beta", episode: "Science Weekly")
        let c = clip("Gamma", notes: "   ")
        let first = ReviewReplayPlaylist(title: "First", clips: [a, b])
        let second = ReviewReplayPlaylist(title: "Second", clips: [a, c])
        var value = state([first, second])
        setCue("Remember alpha", for: a, in: &value)
        setCue("Remember gamma", for: c, in: &value)
        try value.recordInsightRating(ReviewRecallKey(a), rating: .good, at: now)
        try value.recordInsightRating(ReviewRecallKey(b), rating: .again, at: now)
        try value.updateRecall(ReviewRecallKey(c)) { $0.withSuspended(true) }

        func titles(_ query: ReviewNotesQuery) -> [String] {
            value.searchNotesLibrary(query, at: now).map(\.clip.title)
        }
        var query = ReviewNotesQuery()
        query.playlistID = second.id
        XCTAssertEqual(titles(query), ["Alpha", "Gamma"])
        query.trackID = a.source.trackID
        XCTAssertEqual(titles(query), ["Alpha"])

        let expected: [(ReviewNotesContentFilter, [String])] = [
            (.all, ["Alpha", "Beta", "Alpha", "Gamma"]),
            (.annotated, ["Alpha", "Alpha", "Gamma"]),
            (.withNotes, ["Alpha", "Alpha"]),
            (.withCue, ["Alpha", "Alpha", "Gamma"]),
            (.missingNotes, ["Beta", "Gamma"]),
            (.missingCue, ["Beta"])
        ]
        for (filter, result) in expected {
            query = ReviewNotesQuery()
            query.content = filter
            XCTAssertEqual(titles(query), result, filter.rawValue)
        }
        query = ReviewNotesQuery()
        query.status = .difficult
        XCTAssertEqual(titles(query), ["Beta"])
        query.status = .suspended
        XCTAssertEqual(titles(query), ["Gamma"])
        query.status = .due
        XCTAssertFalse(titles(query).contains("Alpha"))
        XCTAssertFalse(titles(query).contains("Gamma"))
        XCTAssertEqual(value.notesLibraryEpisodes().count, 3)
    }

    func testSortingIsStableAndPlacesClipsWithoutCuesLast() {
        let z = clip("Zulu", episode: "B Episode", start: 50)
        let a = clip("Alpha", episode: "A Episode", start: 80)
        let m = clip("Middle", episode: "B Episode", start: 10)
        var value = state([ReviewReplayPlaylist(title: "Review", clips: [z, a, m])])
        setCue("Z cue", for: z, in: &value, at: now)
        setCue("M cue", for: m, in: &value, at: now.addingTimeInterval(60))
        var query = ReviewNotesQuery()

        XCTAssertEqual(value.searchNotesLibrary(query, at: now).map(\.clip.title), ["Zulu", "Alpha", "Middle"])
        query.sort = .title
        XCTAssertEqual(value.searchNotesLibrary(query, at: now).map(\.clip.title), ["Alpha", "Middle", "Zulu"])
        query.sort = .episode
        XCTAssertEqual(value.searchNotesLibrary(query, at: now).map(\.clip.title), ["Alpha", "Middle", "Zulu"])
        query.sort = .recentCue
        XCTAssertEqual(value.searchNotesLibrary(query, at: now).map(\.clip.title), ["Middle", "Zulu", "Alpha"])
    }

    func testJSONAndMarkdownRoundTripsPreserveDistinctCopiesAndMultilineNotes() throws {
        let a = clip("Alpha\nSecond line", notes: "First paragraph\n\n### Memory Cue\n<!-- /review-note -->\n> quoted\n한국어 메모")
        var copy = a
        copy.notes = "Different notes in another playlist"
        let b = clip("Beta", episode: "Science Weekly")
        var original = state([
            ReviewReplayPlaylist(title: "Morning", clips: [a, b]),
            ReviewReplayPlaylist(title: "Evening", clips: [copy])
        ])
        setCue("Think of breakfast", for: a, in: &original)

        for format in ReviewNotesFormat.allCases {
            let data = try ReviewNotesArchive(entries: original.notesLibraryEntries()).data(format: format)
            let decoded = try ReviewNotesArchive.decode(data, format: format)
            XCTAssertEqual(decoded.entries, ReviewNotesArchive(entries: original.notesLibraryEntries()).entries)

            var restored = original
            clearAnnotations(&restored)
            restored.playlists[0].clips[0].position = 20
            restored.playlists[0].clips[0].status = .inProgress
            try restored.recordInsightRating(ReviewRecallKey(a), rating: .good, at: now)
            let before = restored

            let preview = try restored.previewNotesImport(decoded, policy: .keepExisting)
            XCTAssertEqual(preview.changes.count, 2)
            XCTAssertEqual(preview.unchanged, 1)
            XCTAssertEqual(restored, before)
            let result = try restored.applyNotesImport(preview, at: now)
            XCTAssertEqual(result.changedClips, 2)
            XCTAssertEqual(restored.playlists[0].clips[0].notes, a.notes)
            XCTAssertEqual(restored.playlists[1].clips[0].notes, copy.notes)
            XCTAssertEqual(restored.memoryCue(for: ReviewRecallKey(a))?.text, "Think of breakfast")
            XCTAssertEqual(restored.playlists[0].clips[0].position, 20)
            XCTAssertEqual(restored.playlists[0].clips[0].status, .inProgress)
            XCTAssertEqual(restored.recallRecords, before.recallRecords)
            try restored.validate()

            let repeated = try restored.previewNotesImport(decoded, policy: .replace)
            XCTAssertTrue(repeated.changes.isEmpty)
        }
    }

    func testImportPoliciesResolveConflictsWithoutErasingForEmptyFields() throws {
        let a = clip("Alpha", notes: "Imported notes")
        let b = clip("Beta")
        var source = state([ReviewReplayPlaylist(title: "Review", clips: [a, b])])
        setCue("Imported cue", for: a, in: &source)
        let archive = ReviewNotesArchive(entries: source.notesLibraryEntries())

        var target = source
        target.playlists[0].clips[0].notes = "Current notes"
        target.playlists[0].clips[1].notes = "Keep beta"
        setCue("Current cue", for: a, in: &target)
        setCue("Keep beta cue", for: b, in: &target)

        let keep = try target.previewNotesImport(archive, policy: .keepExisting)
        XCTAssertTrue(keep.changes.isEmpty)

        var replaced = target
        try replaced.applyNotesImport(replaced.previewNotesImport(archive, policy: .replace), at: now)
        XCTAssertEqual(replaced.playlists[0].clips[0].notes, "Imported notes")
        XCTAssertEqual(replaced.memoryCue(for: ReviewRecallKey(a))?.text, "Imported cue")
        XCTAssertEqual(replaced.playlists[0].clips[1].notes, "Keep beta")
        XCTAssertEqual(replaced.memoryCue(for: ReviewRecallKey(b))?.text, "Keep beta cue")

        var appended = target
        try appended.applyNotesImport(appended.previewNotesImport(archive, policy: .append), at: now)
        XCTAssertEqual(appended.playlists[0].clips[0].notes, "Current notes\n\nImported notes")
        XCTAssertEqual(appended.memoryCue(for: ReviewRecallKey(a))?.text, "Current cue")
        XCTAssertTrue(try appended.previewNotesImport(archive, policy: .append).changes.isEmpty)

        try replaced.undoAnnotation(ReviewRecallKey(a))
        XCTAssertEqual(replaced.playlists[0].clips[0].notes, "Current notes")
        XCTAssertEqual(replaced.memoryCue(for: ReviewRecallKey(a))?.text, "Current cue")
    }

    func testImportMatchesReaddedEpisodesAndReportsMissingAndAmbiguousClips() throws {
        let a = clip("Alpha", notes: "Imported")
        let missing = clip("Missing", episode: "Unknown Episode", notes: "Lost")
        let source = state([ReviewReplayPlaylist(title: "Source", clips: [a, missing])])
        let archive = ReviewNotesArchive(entries: source.notesLibraryEntries())

        let readded = clip("Alpha locally", notes: "")
        var target = state([ReviewReplayPlaylist(title: "Target", clips: [readded])])
        let preview = try target.previewNotesImport(archive, policy: .keepExisting)
        XCTAssertEqual(preview.unmatched, ["Missing"])
        XCTAssertEqual(preview.changes.count, 1)
        XCTAssertTrue(try XCTUnwrap(preview.changes.first).matchedByEpisode)
        try target.applyNotesImport(preview, at: now)
        XCTAssertEqual(target.playlists[0].clips[0].notes, "Imported")

        let duplicateEpisode = clip("Another alpha")
        let ambiguous = state([ReviewReplayPlaylist(title: "Ambiguous", clips: [readded, duplicateEpisode])])
        let ambiguousPreview = try ambiguous.previewNotesImport(archive, policy: .replace)
        XCTAssertEqual(ambiguousPreview.ambiguous, ["Alpha"])
        XCTAssertTrue(ambiguousPreview.changes.isEmpty)
    }

    func testImportRejectsStalePreviewButAllowsPlaybackProgress() throws {
        let a = clip("Alpha", notes: "Imported")
        let source = state([ReviewReplayPlaylist(title: "Review", clips: [a])])
        let archive = ReviewNotesArchive(entries: source.notesLibraryEntries())
        var target = source
        clearAnnotations(&target)
        let preview = try target.previewNotesImport(archive, policy: .replace)

        var changed = target
        changed.playlists[0].clips[0].notes = "Edited later"
        let before = changed
        XCTAssertThrowsError(try changed.applyNotesImport(preview, at: now))
        XCTAssertEqual(changed, before)

        target.playlists[0].clips[0].position = 15
        target.playlists[0].clips[0].status = .inProgress
        try target.applyNotesImport(preview, at: now)
        XCTAssertEqual(target.playlists[0].clips[0].position, 15)
        XCTAssertEqual(target.playlists[0].clips[0].notes, "Imported")
    }

    func testInvalidImportsAndOversizedCombinedNotesLeaveStateUnchanged() throws {
        let a = clip("Alpha", notes: "Imported")
        let source = state([ReviewReplayPlaylist(title: "Review", clips: [a])])
        var archive = ReviewNotesArchive(entries: source.notesLibraryEntries())

        XCTAssertThrowsError(try ReviewNotesArchive.decode(Data("not json".utf8), format: .json))
        XCTAssertThrowsError(try ReviewNotesArchive.decode(Data("# Other document".utf8), format: .markdown))
        let markdown = String(decoding: try archive.data(format: .markdown), as: UTF8.self)
        let truncated = markdown.replacingOccurrences(of: "<!-- /review-note -->", with: "")
        XCTAssertThrowsError(try ReviewNotesArchive.decode(Data(truncated.utf8), format: .markdown))

        archive.version = 2
        XCTAssertThrowsError(try archive.validated())
        archive.version = 1
        archive.entries.append(archive.entries[0])
        XCTAssertThrowsError(try archive.validated())
        archive.entries.removeLast()
        archive.entries[0].cue = String(repeating: "x", count: 161)
        XCTAssertThrowsError(try archive.validated())
        archive.entries[0].cue = ""

        var target = source
        target.playlists[0].clips[0].notes = String(repeating: "a", count: 10_000)
        let before = target
        XCTAssertThrowsError(try target.previewNotesImport(archive, policy: .append))
        XCTAssertEqual(target, before)
    }

    func testConflictingImportedCuesAreRejected() {
        let a = clip("Alpha", notes: "One")
        var source = state([
            ReviewReplayPlaylist(title: "First", clips: [a]),
            ReviewReplayPlaylist(title: "Second", clips: [a])
        ])
        setCue("Cue", for: a, in: &source)
        var archive = ReviewNotesArchive(entries: source.notesLibraryEntries())
        archive.entries[1].cue = "Different cue"
        XCTAssertThrowsError(try source.previewNotesImport(archive, policy: .replace))
    }

    func testEditedMarkdownImportsVisibleChanges() throws {
        let a = clip("Alpha", notes: "Original")
        var value = state([ReviewReplayPlaylist(title: "Review", clips: [a])])
        setCue("Old cue", for: a, in: &value)
        let data = try ReviewNotesArchive(entries: value.notesLibraryEntries()).data(format: .markdown)
        let edited = String(decoding: data, as: UTF8.self)
            .replacingOccurrences(of: "> Original", with: "> Edited in another app")
            .replacingOccurrences(of: "> Old cue", with: "> New cue")
            .replacingOccurrences(of: "\n", with: "\r\n")
        let archive = try ReviewNotesArchive.decode(Data(edited.utf8), format: .markdown)
        try value.applyNotesImport(value.previewNotesImport(archive, policy: .replace), at: now)
        XCTAssertEqual(value.playlists[0].clips[0].notes, "Edited in another app")
        XCTAssertEqual(value.memoryCue(for: ReviewRecallKey(a))?.text, "New cue")
    }

    func testCreatingPlaylistDeduplicatesCopiesAndPreservesAnnotations() throws {
        var a = clip("Alpha", notes: "Notes")
        a.position = 20
        a.status = .inProgress
        a.speed = 1.5
        let b = clip("Beta", notes: "Other")
        var value = state([
            ReviewReplayPlaylist(title: "First", clips: [a, b]),
            ReviewReplayPlaylist(title: "Second", clips: [a])
        ])
        setCue("Cue", for: a, in: &value)
        let before = value
        let locations = Set(value.notesLibraryEntries().map(\.id))
        let id = try value.createNotesPlaylist(title: "  Collected  ", locations: locations, at: now)
        let created = try XCTUnwrap(value.playlists.first(where: { $0.id == id }))
        XCTAssertEqual(created.title, "Collected")
        XCTAssertEqual(created.clips.map(\.title), ["Alpha", "Beta"])
        XCTAssertEqual(created.clips[0].notes, "Notes")
        XCTAssertEqual(created.clips[0].speed, 1.5)
        XCTAssertEqual(created.clips[0].status, .pending)
        XCTAssertNotEqual(created.clips[0].id, a.id)
        XCTAssertEqual(value.selectedID, before.selectedID)
        XCTAssertEqual(value.memoryCues, before.memoryCues)
        XCTAssertEqual(Array(value.playlists.prefix(2)), before.playlists)

        let saved = value
        XCTAssertThrowsError(try value.createNotesPlaylist(title: "", locations: locations, at: now))
        XCTAssertThrowsError(try value.createNotesPlaylist(title: "Empty", locations: [], at: now))
        XCTAssertEqual(value, saved)
    }

    func testCombiningImportedBackupDoesNotDuplicateNotesWithDifferentLineEndings() throws {
        for separator in ["\r\n", "\r"] {
            let imported = "First line\nSecond line"
            let originals = [
                "First line" + separator + "Second line",
                "First line" + separator + "Second line" + separator + separator + "Later note",
                "Earlier note" + separator + separator + "First line" + separator + "Second line",
                "Earlier note" + separator + separator + "First line" + separator + "Second line" + separator + separator + "Later note"
            ]
            for original in originals {
                let a = clip("Alpha", notes: original)
                let value = state([ReviewReplayPlaylist(title: "Review", clips: [a])])
                var source = value
                source.playlists[0].clips[0].notes = imported
                for format in ReviewNotesFormat.allCases {
                    let data = try ReviewNotesArchive(entries: source.notesLibraryEntries()).data(format: format)
                    let archive = try ReviewNotesArchive.decode(data, format: format)
                    var target = value
                    let preview = try target.previewNotesImport(archive, policy: .append)
                    XCTAssertTrue(preview.changes.isEmpty)
                    XCTAssertEqual(preview.unchanged, 1)
                    try target.applyNotesImport(preview, at: now)
                    XCTAssertEqual(target, value)
                }
            }
        }
    }

    func testCombiningOwnBackupAtCharacterLimitKeepsNotesAndAllowsNewContent() throws {
        let original = String(repeating: "a", count: 9_996) + "\r\nEnd"
        let a = clip("Alpha", notes: original)
        var value = state([ReviewReplayPlaylist(title: "Review", clips: [a])])
        try value.validate()
        let backup = try ReviewNotesArchive.decode(
            ReviewNotesArchive(entries: value.notesLibraryEntries()).data(format: .json),
            format: .json
        )
        XCTAssertTrue(try value.previewNotesImport(backup, policy: .append).changes.isEmpty)

        var changed = backup
        changed.entries[0].notes = "New"
        value.playlists[0].clips[0].notes = "First\r\nSecond"
        let before = value
        let preview = try value.previewNotesImport(changed, policy: .append)
        XCTAssertEqual(preview.changes.first?.beforeNotes, "First\r\nSecond")
        try value.applyNotesImport(preview, at: now)
        XCTAssertEqual(value.playlists[0].clips[0].notes, "First\nSecond\n\nNew")
        try value.undoAnnotation(ReviewRecallKey(a))
        XCTAssertEqual(value.playlists[0].clips[0].notes, before.playlists[0].clips[0].notes)
    }
}
