import Foundation
import XCTest
@testable import AudioPlayerCore

final class ReviewNoteTemplatesTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeClip(
        _ title: String,
        trackID: UUID,
        episode: String = "Episode 1",
        show: String = "Tech Talk",
        notes: String = "",
        tags: [String]? = nil
    ) -> ReviewReplayClip {
        var clip = ReviewReplayClip(
            title: title,
            source: PodcastGlossarySource(trackID: trackID, episodeTitle: episode, show: show, timestamp: 75),
            notes: notes,
            start: 75,
            end: 120
        )
        clip.tags = tags
        return clip
    }

    func testTemplateCRUDValidationPresetsAndCodablePersistence() throws {
        var state = ReviewReplayState()
        let added = try state.installBuiltInNoteTemplates(at: now)
        XCTAssertEqual(added, 3)
        XCTAssertEqual(try state.installBuiltInNoteTemplates(at: now), 0)

        let custom = ReviewNoteTemplate(
            name: "Book Reference",
            notesBody: "Mentioned in {{episode}} at {{timestamp}}",
            cueBody: "Book from {{title}}",
            defaultTags: ["book", "reading"],
            target: .notesAndCue,
            createdAt: now
        )
        try state.saveNoteTemplate(custom)
        XCTAssertEqual(state.savedNoteTemplates.count, 4)

        let duplicateName = ReviewNoteTemplate(name: "book reference", notesBody: "Other", target: .notesOnly, createdAt: now)
        XCTAssertThrowsError(try state.saveNoteTemplate(duplicateName))

        let emptyNotes = ReviewNoteTemplate(name: "Bad", notesBody: "   ", target: .notesOnly, createdAt: now)
        XCTAssertThrowsError(try state.saveNoteTemplate(emptyNotes))

        try state.moveNoteTemplate(custom.id, offset: -1)
        XCTAssertEqual(state.savedNoteTemplates[2].id, custom.id)

        let encoded = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(ReviewReplayState.self, from: encoded)
        XCTAssertEqual(decoded.savedNoteTemplates, state.savedNoteTemplates)
        XCTAssertNoThrow(try decoded.validate())

        try state.deleteNoteTemplate(custom.id)
        XCTAssertEqual(state.savedNoteTemplates.count, 3)
        XCTAssertThrowsError(try state.deleteNoteTemplate(UUID()))
    }

    func testPreviewAndApplyExpandsPlaceholdersAndRespectsModes() throws {
        let trackID = UUID()
        var state = ReviewReplayState()
        let emptyClip = makeClip("Spaced Practice", trackID: trackID, notes: "")
        let notedClip = makeClip("Active Recall", trackID: trackID, notes: "Existing note", tags: ["study"])
        let playlist = ReviewReplayPlaylist(title: "Study", clips: [emptyClip, notedClip], createdAt: now)
        state.playlists = [playlist]
        state.selectedID = playlist.id

        let template = ReviewNoteTemplate(
            name: "Summary",
            notesBody: "From {{show}} / {{episode}} ({{timestamp}})",
            cueBody: "Explain {{title}}",
            defaultTags: ["summary", "study"],
            target: .notesAndCue,
            createdAt: now
        )
        try state.saveNoteTemplate(template)

        let entries = state.notesLibraryEntries()
        let fillPreview = try state.previewNoteTemplate(template.id, entries: entries, mode: .fillEmptyOnly, includeDefaultTags: true)
        XCTAssertEqual(fillPreview.changedCount, 2)
        XCTAssertEqual(fillPreview.items[0].notesAfter, "From Tech Talk / Episode 1 (1:15)")
        XCTAssertEqual(fillPreview.items[1].notesAfter, "Existing note")
        XCTAssertEqual(fillPreview.items[1].addedTags, ["summary"])

        let result = try state.applyNoteTemplate(template.id, entries: entries, mode: .append, includeDefaultTags: true, at: now)
        XCTAssertEqual(result.updatedClips, 2)
        XCTAssertEqual(result.updatedCues, 1)
        XCTAssertEqual(result.taggedClips, 2)
        XCTAssertNoThrow(try state.validate())

        let refreshed = state.notesLibraryEntries()
        XCTAssertEqual(refreshed[0].clip.notes, "From Tech Talk / Episode 1 (1:15)")
        XCTAssertEqual(refreshed[1].clip.notes, "Existing note\n\nFrom Tech Talk / Episode 1 (1:15)")
        XCTAssertEqual(refreshed[0].cue, "Explain Spaced Practice")
        XCTAssertEqual(refreshed[1].clip.clipTags, ["study", "summary"])

        XCTAssertThrowsError(try state.applyNoteTemplate(template.id, entries: refreshed, mode: .append, includeDefaultTags: true, at: now))
    }

    func testSharedCuesMatchPreviewAndRepeatedEntriesAreAppliedOnce() throws {
        let trackID = UUID()
        let first = makeClip("First", trackID: trackID)
        let second = makeClip("Second", trackID: trackID)
        let independent = makeClip("Independent", trackID: UUID())
        var state = ReviewReplayState()
        let p1 = ReviewReplayPlaylist(title: "One", clips: [first, independent], createdAt: now)
        let p2 = ReviewReplayPlaylist(title: "Two", clips: [second], createdAt: now)
        state.playlists = [p1, p2]
        state.selectedID = p1.id
        let template = ReviewNoteTemplate(
            name: "Cues",
            notesBody: "",
            cueBody: "Recall {{title}}",
            target: .cueOnly,
            createdAt: now
        )
        try state.saveNoteTemplate(template)
        let entries = state.notesLibraryEntries()
        let ordered = [entries[2], entries[0], entries[1], entries[2]]
        let preview = try state.previewNoteTemplate(template.id, entries: ordered, mode: .replace, includeDefaultTags: false)
        XCTAssertEqual(preview.items.map(\.cueAfter), ["Recall Second", "Recall Second", "Recall Independent"])

        let result = try state.applyNoteTemplate(template.id, entries: ordered, mode: .replace, includeDefaultTags: false, at: now)
        XCTAssertEqual(result.updatedCues, 2)
        let applied = Dictionary(uniqueKeysWithValues: state.notesLibraryEntries().map { ($0.location, $0.cue) })
        XCTAssertEqual(applied.count, preview.items.count)
        for item in preview.items {
            XCTAssertEqual(applied[item.id], item.cueAfter)
        }
        let restored = try JSONDecoder().decode(ReviewReplayState.self, from: JSONEncoder().encode(state))
        XCTAssertEqual(restored, state)
        XCTAssertThrowsError(try state.applyNoteTemplate(template.id, entries: ordered, mode: .fillEmptyOnly, includeDefaultTags: false, at: now))
    }
}
