import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ChapterNotebookTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var episode: AudioTrack!
    private var other: AudioTrack!
    private var intro: Chapter!
    private var main: Chapter!

    private var notebook: ChapterNotebookModel { player.chapterPlaylists.notebook }
    private var playlistURL: URL { directory.appendingPathComponent("playlists.json") }
    private var notebookURL: URL { directory.appendingPathComponent("playlists-notebook.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("chapter-notebook-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        episode = AudioTrack(url: directory.appendingPathComponent("sleep.mp3"), title: "Sleep Science", duration: 300, kind: .podcast)
        other = AudioTrack(url: directory.appendingPathComponent("short.mp3"), title: "Short Episode", duration: 60, kind: .podcast)
        intro = Chapter(trackID: episode.id, title: "Introduction", startTime: 0)
        main = Chapter(trackID: episode.id, title: "Dreams", startTime: 100)
        engine = StubAudioEngine()
        player = makePlayer(engine: engine)
        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(fileURL: playlistURL))
        notebook.connect(player: player)
    }

    override func tearDown() async throws {
        player.chapterPlaylists.stop()
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func makePlayer(engine: StubAudioEngine) -> PlayerViewModel {
        let value = PlayerViewModel(
            library: [episode, other],
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: engine),
            chapters: [intro, main]
        )
        value.chapterPlaylists.automaticMonitoring = false
        return value
    }

    @discardableResult
    private func add(
        _ text: String,
        start: String = "1:50",
        end: String = "",
        kind: ChapterNotebookKind = .highlight,
        tags: String = "",
        track: AudioTrack? = nil,
        whole: Bool = false
    ) throws -> UUID {
        let target = track ?? episode!
        XCTAssertTrue(notebook.beginDraft(trackID: target.id, wholeEpisode: whole))
        notebook.changeDraft {
            $0.text = text
            $0.startText = start
            $0.endText = end
            $0.kind = kind
            $0.tagsText = tags
        }
        return try XCTUnwrap(notebook.saveDraft(), notebook.errorText ?? "")
    }

    func testCaptureCurrentTimeCreatesChapterHighlight() throws {
        XCTAssertTrue(player.playFromLibrary(trackID: episode.id))
        XCTAssertTrue(player.seek(to: 120))
        XCTAssertTrue(notebook.beginDraft())
        XCTAssertEqual(notebook.draft?.startText, "2:00")
        XCTAssertTrue(player.seek(to: 135))
        XCTAssertTrue(notebook.captureCurrentTime(asEnd: true))
        notebook.changeDraft {
            $0.text = "  Dreams and memory  "
            $0.tagsText = "#Research, research, Sleep"
        }
        let id = try XCTUnwrap(notebook.saveDraft())
        let note = try XCTUnwrap(notebook.state.notes.first { $0.id == id })
        XCTAssertEqual(note.text, "Dreams and memory")
        XCTAssertEqual(note.position, 120)
        XCTAssertEqual(note.endPosition, 135)
        XCTAssertEqual(note.chapterID, main.id)
        XCTAssertEqual(note.chapterTitle, "Dreams")
        XCTAssertEqual(note.tags, ["Research", "Sleep"])
        XCTAssertNil(notebook.draft)
    }

    func testDraftAndFiltersSurviveRestartAndEditingMovesChapter() throws {
        let id = try add("First thought", start: "0:10")
        XCTAssertTrue(notebook.edit(id))
        notebook.changeDraft {
            $0.startText = "2:30.5"
            $0.text = "Changed thought"
        }
        notebook.updateFilter {
            $0.trackID = episode.id
            $0.chapterID = intro.id
            $0.sort = .newest
        }

        let restarted = makePlayer(engine: StubAudioEngine())
        restarted.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(fileURL: playlistURL))
        let restored = restarted.chapterPlaylists.notebook
        restored.connect(player: restarted)
        XCTAssertEqual(restored.draft?.text, "Changed thought")
        XCTAssertEqual(restored.state.filter.chapterID, intro.id)
        XCTAssertEqual(restored.state.filter.sort, .newest)
        XCTAssertEqual(restored.state.notes.first?.text, "First thought")

        XCTAssertEqual(restored.saveDraft(), id)
        XCTAssertEqual(restored.state.notes.count, 1)
        XCTAssertEqual(restored.state.notes.first?.chapterID, main.id)
        XCTAssertEqual(restored.state.notes.first?.position, 150.5)
        XCTAssertTrue(restored.filteredNotes.isEmpty)
    }

    func testInvalidDraftIsKeptAndDoesNotCreateNote() throws {
        XCTAssertTrue(notebook.beginDraft(trackID: episode.id))
        XCTAssertNil(notebook.saveDraft())
        XCTAssertEqual(notebook.errorText, "Write some text before saving the note")

        notebook.changeDraft {
            $0.text = "Check timing"
            $0.startText = "abc"
        }
        XCTAssertNil(notebook.saveDraft())
        notebook.changeDraft {
            $0.startText = "2:00"
            $0.endText = "1:00"
        }
        XCTAssertNil(notebook.saveDraft())
        XCTAssertEqual(notebook.errorText, "The end time must be after the start time")

        notebook.changeDraft {
            $0.startText = "5:00"
            $0.endText = ""
        }
        XCTAssertNil(notebook.saveDraft())
        notebook.changeDraft {
            $0.startText = "1:00"
            $0.tagsText = String(repeating: "a", count: 41)
        }
        XCTAssertNil(notebook.saveDraft())
        XCTAssertTrue(notebook.state.notes.isEmpty)
        XCTAssertEqual(notebook.draft?.text, "Check timing")
        XCTAssertFalse(notebook.beginDraft(trackID: other.id))
        XCTAssertTrue(notebook.discardDraft())
        XCTAssertNil(notebook.draft)
    }

    func testSearchCombinesTextTagsChaptersAndQuestionStatus() throws {
        let whole = try add("Café overview", kind: .note, tags: "summary", whole: true)
        let question = try add("Why do we dream?", start: "2:00", kind: .question, tags: "research")
        let highlight = try add("Dream cycles", start: "3:00", tags: "research")
        let unrelated = try add("Another episode", start: "0:05", track: other)

        notebook.updateFilter { $0.query = "cafe" }
        XCTAssertEqual(notebook.filteredNotes.map { $0.id }, [whole])

        notebook.updateFilter {
            $0.query = "#research dreams"
        }
        XCTAssertEqual(notebook.filteredNotes.map { $0.id }, [question, highlight])

        XCTAssertTrue(notebook.toggleResolved(question))
        notebook.updateFilter {
            $0.query = ""
            $0.openQuestionsOnly = true
        }
        XCTAssertTrue(notebook.filteredNotes.isEmpty)
        XCTAssertFalse(notebook.toggleResolved(highlight))

        XCTAssertTrue(notebook.clearFilter())
        notebook.updateFilter {
            $0.trackID = episode.id
            $0.chapterID = main.id
        }
        XCTAssertEqual(notebook.filteredNotes.map { $0.id }, [question, highlight])
        notebook.updateFilter { $0.trackID = other.id }
        XCTAssertNil(notebook.state.filter.chapterID)
        XCTAssertEqual(notebook.filteredNotes.map { $0.id }, [unrelated])

        XCTAssertTrue(notebook.clearFilter())
        XCTAssertTrue(notebook.togglePinned(unrelated))
        XCTAssertEqual(notebook.filteredNotes.first?.id, unrelated)
    }

    func testExportsOnlyFilteredNotesInBothFormats() throws {
        try add("Remember *this*", start: "2:00", end: "2:10", tags: "important")
        try add("Episode summary", kind: .note, whole: true)
        try add("Hidden note", start: "0:01", track: other)
        notebook.updateFilter { $0.trackID = episode.id }

        let markdown = try XCTUnwrap(notebook.exportText())
        XCTAssertTrue(markdown.contains("# Chapter Notebook"))
        XCTAssertTrue(markdown.contains("## Sleep Science"))
        XCTAssertTrue(markdown.contains("### Dreams"))
        XCTAssertTrue(markdown.contains("> Remember \\*this\\*"))
        XCTAssertFalse(markdown.contains("Hidden note"))

        XCTAssertTrue(notebook.setExportFormat(.plainText))
        let output = directory.appendingPathComponent("notes.txt")
        XCTAssertTrue(notebook.export(to: output))
        let text = try String(contentsOf: output, encoding: .utf8)
        XCTAssertTrue(text.contains("2:00–2:10 | Highlight | #important"))
        XCTAssertTrue(text.contains("Remember *this*"))
        XCTAssertFalse(text.contains("## "))

        XCTAssertFalse(notebook.export(to: notebookURL))
        let blocked = directory.appendingPathComponent("blocked")
        try Data("file".utf8).write(to: blocked)
        XCTAssertFalse(notebook.export(to: blocked.appendingPathComponent("notes.txt")))
        XCTAssertNotNil(notebook.errorText)

        notebook.updateFilter { $0.query = "nothing matches" }
        XCTAssertNil(notebook.exportText())
        XCTAssertEqual(notebook.errorText, "There are no notes to export")
    }

    func testPlaybackStartsAtSavedNoteAndHandlesPlaybackFailure() throws {
        let id = try add("Listen again", start: "2:15")
        XCTAssertTrue(notebook.play(id))
        XCTAssertEqual(player.currentTrack?.id, episode.id)
        XCTAssertEqual(player.currentTime, 135)
        XCTAssertTrue(player.isPlaying)

        let missing = try add("Short note", start: "0:10", track: other)
        engine.missingURLs = [other.url]
        XCTAssertFalse(notebook.play(missing))
        XCTAssertNotNil(notebook.errorText)
    }

    func testRemovedEpisodeKeepsNotesAndAllowsRelinking() throws {
        let early = try add("Early note", start: "0:20")
        let late = try add("Late note", start: "3:00")
        XCTAssertTrue(player.removeFromLibrary(trackID: episode.id))
        XCTAssertEqual(notebook.state.notes.count, 2)
        let note = try XCTUnwrap(notebook.state.notes.first { $0.id == early })
        XCTAssertFalse(notebook.isAvailable(note))
        XCTAssertFalse(notebook.play(early))

        XCTAssertFalse(notebook.relink(late, to: other.id))
        XCTAssertTrue(notebook.relink(early, to: other.id))
        let moved = try XCTUnwrap(notebook.state.notes.first { $0.id == early })
        XCTAssertEqual(moved.trackID, other.id)
        XCTAssertEqual(moved.episodeTitle, "Short Episode")
        XCTAssertNil(moved.chapterID)
    }

    func testDeleteAndUndoPreserveNoteAndProtectActiveDraft() throws {
        let id = try add("Delete me")
        XCTAssertTrue(notebook.edit(id))
        XCTAssertFalse(notebook.delete(id))
        XCTAssertTrue(notebook.discardDraft())
        XCTAssertTrue(notebook.delete(id))
        XCTAssertTrue(notebook.state.notes.isEmpty)
        XCTAssertTrue(notebook.undoDelete())
        XCTAssertEqual(notebook.state.notes.map { $0.id }, [id])
        XCTAssertFalse(notebook.undoDelete())
        let disk = try XCTUnwrap(StudyFileStore<ChapterNotebookState>(fileURL: notebookURL).load())
        XCTAssertEqual(disk.notes.map { $0.id }, [id])
    }

    func testSaveFailureKeepsDraftForRetry() throws {
        let id = try add("Original")
        XCTAssertTrue(notebook.edit(id))
        try FileManager.default.removeItem(at: notebookURL)
        try FileManager.default.createDirectory(at: notebookURL, withIntermediateDirectories: false)

        XCTAssertFalse(notebook.changeDraft { $0.text = "Unsaved change" })
        XCTAssertTrue(notebook.draftUnsaved)
        XCTAssertNil(notebook.saveDraft())
        XCTAssertEqual(notebook.state.notes.first?.text, "Original")
        XCTAssertEqual(notebook.draft?.text, "Unsaved change")

        try FileManager.default.removeItem(at: notebookURL)
        XCTAssertEqual(notebook.saveDraft(), id)
        XCTAssertFalse(notebook.draftUnsaved)
        let disk = try XCTUnwrap(StudyFileStore<ChapterNotebookState>(fileURL: notebookURL).load())
        XCTAssertEqual(disk.notes.first?.text, "Unsaved change")
        XCTAssertNil(disk.draft)
    }

    func testCorruptNotebookRequiresRecoveryAndKeepsBackup() throws {
        try Data("not json".utf8).write(to: notebookURL)
        let store = StudyFileStore<ChapterNotebookState>(fileURL: notebookURL)
        notebook.attach(store)
        XCTAssertTrue(notebook.loadFailed)
        XCTAssertFalse(notebook.beginDraft(trackID: episode.id))
        XCTAssertEqual(try String(contentsOf: notebookURL, encoding: .utf8), "not json")

        XCTAssertTrue(notebook.recoverUnreadableNotebook())
        XCTAssertEqual(try String(contentsOf: store.backupURL, encoding: .utf8), "not json")
        try add("New note")
        XCTAssertEqual(notebook.state.notes.count, 1)
    }

    func testChapterDraftUsesChapterBoundaries() throws {
        let candidate = try XCTUnwrap(notebook.availableChapters(for: episode.id).first { $0.chapter.id == main.id })
        XCTAssertTrue(notebook.beginChapterDraft(candidate))
        XCTAssertEqual(notebook.draft?.startText, "1:40")
        XCTAssertEqual(notebook.draft?.endText, "5:00")
        XCTAssertFalse(notebook.captureCurrentTime())
        notebook.changeDraft { $0.text = "Chapter summary" }
        XCTAssertNotNil(notebook.saveDraft())
        XCTAssertEqual(notebook.state.notes.first?.timeLabel, "1:40–5:00")
    }
}
