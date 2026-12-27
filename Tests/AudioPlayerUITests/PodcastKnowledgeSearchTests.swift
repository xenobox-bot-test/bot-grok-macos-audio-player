import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastKnowledgeSearchTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)

    private var model: PodcastKnowledgeSearchModel { player.chapterPlaylists.knowledgeSearch }
    private var storeURL: URL { directory.appendingPathComponent("chapters-knowledge-search.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("knowledge-search-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        first = AudioTrack(url: directory.appendingPathComponent("first.mp3"), title: "Morning Science", artist: "Science Show", duration: 300, kind: .podcast)
        second = AudioTrack(url: directory.appendingPathComponent("second.mp3"), title: "Evening History", artist: "History Show", duration: 300, kind: .podcast)
        for track in [first!, second!] {
            try Data([1, 2, 3]).write(to: track.url)
        }
        let transcript = """
        1
        00:00:20,000 --> 00:00:25,000
        The telescope revealed distant galaxies.

        2
        00:00:40,000 --> 00:00:45,000
        A sponsor message about coffee.
        """
        try Data(transcript.utf8).write(to: directory.appendingPathComponent("first.srt"))
        engine = StubAudioEngine()
        player = PlayerViewModel(
            library: [first, second],
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: engine),
            chapters: [
                Chapter(trackID: first.id, title: "Astronomy", startTime: 0),
                Chapter(trackID: second.id, title: "Ancient Cities", startTime: 30)
            ]
        )
        player.chapterPlaylists.automaticMonitoring = false
        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(
            fileURL: directory.appendingPathComponent("chapters.json")
        ))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        model.cancelSearch()
        player.chapterPlaylists.stop()
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func save<T: StudyPersistedState>(_ value: T, section: LibraryBackupSection) throws {
        let root = directory.appendingPathComponent("chapters.json")
        try StudyFileStore<T>(fileURL: section.url(playlistURL: root)).save(value)
        player.chapterPlaylists.reloadAfterLibraryBackup([section])
    }

    @discardableResult
    private func search(_ text: String) -> [KnowledgeResult] {
        model.query.text = text
        XCTAssertTrue(model.searchNow())
        return model.results
    }

    func testIndexesEpisodesChaptersNotesLoopsClipsAndTranscripts() throws {
        var notebook = ChapterNotebookState()
        notebook.notes = [
            ChapterNotebookNote(trackID: first.id, episodeTitle: first.title, position: 12, text: "Astronomy note", tags: ["space"], createdAt: clock),
            ChapterNotebookNote(trackID: first.id, episodeTitle: first.title, position: 50, kind: .question, text: "How old is astronomy?", createdAt: clock),
            ChapterNotebookNote(trackID: second.id, episodeTitle: second.title, position: 60, kind: .highlight, text: "Astronomy in ancient cities", createdAt: clock)
        ]
        try save(notebook, section: .notebook)
        var loops = LoopPracticeState()
        var loop = LoopPracticeSegment(trackID: first.id, episodeTitle: first.title, title: "Repeated phrase", start: 70, end: 80)
        loop.note = "Astronomy pronunciation"
        loops.segments = [loop]
        try save(loops, section: .loops)
        var clips = AudioSnippetState()
        var clip = AudioSnippet(trackID: first.id, sourceURL: first.url, episodeTitle: first.title, title: "Astronomy clip", start: 10, end: 30)
        clip.cardText = "Share this"
        clips.clips = [clip]
        try StudyFileStore<AudioSnippetState>(fileURL: directory.appendingPathComponent("chapters-snippets.json")).save(clips)
        player.chapterPlaylists.snippets.reload()

        model.rebuildIndex()
        let found = search("astronomy")
        XCTAssertEqual(Set(found.map { $0.document.kind }), Set([.chapter, .note, .question, .highlight, .loop, .clip]))
        XCTAssertEqual(found.first?.document.kind, .chapter)

        let transcript = search("telescope")
        XCTAssertEqual(transcript.count, 1)
        XCTAssertEqual(transcript.first?.document.kind, .transcript)
        XCTAssertEqual(transcript.first?.document.position, 20)
        XCTAssertEqual(search("Morning Science").first?.document.kind, .episode)
    }

    func testFuzzyPhrasesExclusionsAndFilters() throws {
        var notebook = ChapterNotebookState()
        var resolved = ChapterNotebookNote(trackID: first.id, episodeTitle: first.title, kind: .question, text: "Resolved café question", tags: ["food"], createdAt: clock)
        resolved.resolved = true
        notebook.notes = [
            ChapterNotebookNote(trackID: first.id, episodeTitle: first.title, position: 5, kind: .question, text: "Where is the café near the telescope?", tags: ["food", "travel"], createdAt: clock),
            resolved
        ]
        try save(notebook, section: .notebook)
        model.rebuildIndex()

        XCTAssertEqual(search("\"telescope revealed\"").count, 1)
        XCTAssertTrue(search("\"revealed telescope\"").isEmpty)
        XCTAssertEqual(search("telescope -cafe").map { $0.document.kind }, [.transcript])
        XCTAssertEqual(search("#travel").count, 1)
        XCTAssertEqual(search("cafe").count, 2)

        XCTAssertFalse(search("telescupe").isEmpty)
        model.query.fuzzy = false
        XCTAssertTrue(search("telescupe").isEmpty)
        model.query.fuzzy = true

        model.query.trackID = second.id
        XCTAssertTrue(search("telescope").isEmpty)
        model.query.trackID = nil
        model.query.show = "Science Show"
        model.query.unresolvedOnly = true
        XCTAssertEqual(search("").count, 1)

        model.query = KnowledgeQuery(text: "galaxies ancient")
        XCTAssertTrue(model.searchNow())
        XCTAssertTrue(model.results.isEmpty)
        model.query.matchAny = true
        XCTAssertTrue(model.searchNow())
        XCTAssertEqual(model.results.count, 2)
    }

    func testArchivedContentIsExcludedUnlessRequested() throws {
        var archive = ChapterArchiveState()
        let preserved = ChapterNotebookNote(trackID: second.id, episodeTitle: second.title, text: "Preserved archive note", createdAt: clock)
        archive.archived = [ChapterArchivedEpisode(
            id: second.id, title: second.title, show: "History Show", url: second.url,
            archivedAt: clock, reasons: [], chapters: [], notes: [preserved], bookmarks: [], playlistEntries: []
        )]
        try save(archive, section: .archive)
        model.rebuildIndex()
        XCTAssertTrue(search("Ancient Cities").isEmpty)
        model.query.includeArchived = true
        XCTAssertEqual(search("Ancient Cities").count, 1)
        let preservedResults = search("Preserved archive")
        XCTAssertEqual(preservedResults.count, 1)
        XCTAssertNil(preservedResults.first?.document.noteID)
    }

    func testSavedSearchesHistoryAndQuotesPersist() throws {
        model.rebuildIndex()
        model.query.text = "telescope"
        XCTAssertTrue(model.searchNow(record: true))
        let id = try XCTUnwrap(model.saveCurrentSearch(name: "Space"))
        XCTAssertNil(model.saveCurrentSearch(name: "space"))
        let document = try XCTUnwrap(model.results.first?.document)
        model.toggleQuote(document)
        let quote = try XCTUnwrap(model.state.quotes.first)
        model.setQuoteComment(quote.id, comment: "Use in presentation")

        model.clearQuery()
        model.query.text = "coffee"
        model.searchNow(record: true)
        model.useSavedSearch(id)
        XCTAssertEqual(model.query.text, "telescope")

        let reopened = PodcastKnowledgeSearchModel()
        reopened.attach(StudyFileStore<KnowledgeSearchState>(fileURL: storeURL))
        XCTAssertEqual(reopened.state.savedSearches.first?.name, "Space")
        XCTAssertEqual(reopened.state.quotes.first?.comment, "Use in presentation")
        XCTAssertEqual(reopened.state.recent.first?.query.text, "telescope")

        model.renameSavedSearch(id, to: "Galaxies")
        model.togglePin(id)
        XCTAssertEqual(model.state.savedSearches.first?.name, "Galaxies")
        XCTAssertEqual(model.state.savedSearches.first?.pinned, false)
        model.setRememberHistory(false)
        XCTAssertTrue(model.state.recent.isEmpty)
        model.searchNow(record: true)
        XCTAssertTrue(model.state.recent.isEmpty)
        XCTAssertEqual(model.state.lastQuery, KnowledgeQuery())
        model.deleteSavedSearch(id)
        XCTAssertTrue(model.state.savedSearches.isEmpty)
    }

    func testRecentHistoryKeepsOnlyThirtyUniqueSearches() {
        model.rebuildIndex()
        for index in 0..<35 {
            model.query.text = "search \(index)"
            XCTAssertTrue(model.searchNow(record: true))
        }
        XCTAssertEqual(model.state.recent.count, 30)
        XCTAssertEqual(model.state.recent.first?.query.text, "search 34")
        model.query.text = "search 20"
        model.searchNow(record: true)
        XCTAssertEqual(model.state.recent.count, 30)
        XCTAssertEqual(model.state.recent.first?.query.text, "search 20")
        XCTAssertEqual(model.state.recent.filter { $0.query.text == "search 20" }.count, 1)
    }

    func testPlaybackAndNotebookNavigationHandleMissingContent() throws {
        let note = ChapterNotebookNote(trackID: first.id, episodeTitle: first.title, position: 30, text: "Open this note", createdAt: clock)
        var notebook = ChapterNotebookState()
        notebook.notes = [note]
        try save(notebook, section: .notebook)
        model.rebuildIndex()

        let transcript = try XCTUnwrap(search("telescope").first?.document)
        XCTAssertTrue(model.play(transcript))
        XCTAssertEqual(player.currentTrack?.id, first.id)
        XCTAssertEqual(engine.currentTime, 20, accuracy: 0.01)

        let foundNote = try XCTUnwrap(search("Open this note").first?.document)
        XCTAssertTrue(model.openNote(foundNote))
        XCTAssertEqual(player.chapterPlaylists.notebook.draft?.editingID, note.id)
        XCTAssertFalse(model.createNote(from: transcript))
        XCTAssertTrue(player.chapterPlaylists.notebook.discardDraft())
        XCTAssertTrue(model.createNote(from: transcript))
        XCTAssertEqual(player.chapterPlaylists.notebook.draft?.kind, .highlight)

        try FileManager.default.removeItem(at: first.url)
        XCTAssertFalse(model.play(transcript))
        XCTAssertNotNil(model.errorText)

        try save(ChapterNotebookState(), section: .notebook)
        XCTAssertFalse(model.openNote(foundNote))
    }

    func testExportFormatsAndSelectedResults() throws {
        model.rebuildIndex()
        model.query.text = "telescope"
        model.query.matchAny = false
        XCTAssertTrue(model.searchNow())
        let markdown = directory.appendingPathComponent("results.md")
        XCTAssertTrue(model.export(to: markdown, format: .markdown))
        let text = try String(contentsOf: markdown, encoding: .utf8)
        XCTAssertTrue(text.contains("Morning Science"))
        XCTAssertTrue(text.contains("distant galaxies"))

        model.query = KnowledgeQuery()
        XCTAssertTrue(model.searchNow())
        let selected = try XCTUnwrap(model.results.first { $0.document.kind == .chapter })
        model.selectedForExport = [selected.id]
        let json = directory.appendingPathComponent("results.json")
        XCTAssertTrue(model.export(to: json, format: .json))
        let decoded = try JSONDecoder().decode([KnowledgeResult].self, from: Data(contentsOf: json))
        XCTAssertEqual(decoded.map { $0.id }, [selected.id])

        var document = selected.document
        document.text = "=SUM(1,2) \"quoted\""
        let csv = try KnowledgeExportFormat.csv.encode(
            [KnowledgeResult(document: document, score: 1, excerpt: "", matchedTerms: [])],
            query: KnowledgeQuery()
        )
        let csvText = String(decoding: csv, as: UTF8.self)
        XCTAssertTrue(csvText.contains("\"'=SUM(1,2) \"\"quoted\"\"\""))

        XCTAssertFalse(model.export(to: first.url, format: .json))
        XCTAssertFalse(model.export(to: directory.appendingPathComponent("missing/results.md"), format: .markdown))
    }

    func testStorageFailureAndRecovery() throws {
        model.rebuildIndex()
        model.query.text = "telescope"
        XCTAssertTrue(model.saveCurrentSearch(name: "Initial") != nil)
        let before = model.state
        try FileManager.default.removeItem(at: storeURL)
        try FileManager.default.createDirectory(at: storeURL, withIntermediateDirectories: true)
        XCTAssertNil(model.saveCurrentSearch(name: "Cannot Save"))
        XCTAssertEqual(model.state, before)

        try FileManager.default.removeItem(at: storeURL)
        try Data("broken".utf8).write(to: storeURL)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertTrue(model.searchNow())
        XCTAssertNil(model.saveCurrentSearch(name: "Blocked"))
        model.recoverUnreadableSearches()
        XCTAssertFalse(model.loadFailed)
        XCTAssertTrue(model.state.savedSearches.isEmpty)
    }

    func testDebouncedSearchUsesLatestQuery() async throws {
        model.rebuildIndex()
        model.query.text = "telescope"
        model.scheduleSearch()
        model.query.text = "coffee"
        model.scheduleSearch()
        for _ in 0..<50 {
            if !model.isSearching { break }
            try await Task.sleep(nanoseconds: 20_000_000)
        }
        XCTAssertFalse(model.isSearching)
        XCTAssertEqual(model.results.count, 1)
        XCTAssertTrue(model.results.first?.document.text.contains("coffee") == true)
    }

    func testSavedQuoteRemainsSelectableAfterSearchChanges() throws {
        model.rebuildIndex()
        let document = try XCTUnwrap(search("Morning").first?.document)
        model.toggleQuote(document)
        XCTAssertTrue(model.isSavedQuote(document))
        XCTAssertTrue(search("unfindablezebra").isEmpty)
        model.showingQuotes = true
        model.selectedID = document.id
        let selected = try XCTUnwrap(model.selectedResult)
        XCTAssertEqual(selected.document, document)
        XCTAssertEqual(selected.excerpt, document.text)
        XCTAssertTrue(selected.matchedTerms.isEmpty)

        let quote = try XCTUnwrap(model.state.quotes.first)
        model.setQuoteComment(quote.id, comment: "Listen again")
        model.selectedForExport = [document.id]
        let exported = model.exportResults()
        XCTAssertEqual(exported.count, 1)
        XCTAssertTrue(exported[0].document.text.contains("Comment: Listen again"))
    }
}
