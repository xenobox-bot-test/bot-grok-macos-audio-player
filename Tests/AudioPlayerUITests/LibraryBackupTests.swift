import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class LibraryBackupTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var episode: AudioTrack!
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)

    private var root: URL { directory.appendingPathComponent("chapter-playlists.json") }
    private var playlists: ChapterPlaylistModel { player.chapterPlaylists }
    private var model: LibraryBackupModel { playlists.libraryBackup }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("library-backup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        episode = AudioTrack(url: directory.appendingPathComponent("one.mp3"), title: "Language Lesson", artist: "Host", duration: 300, kind: .podcast)
        try Data([1, 2, 3]).write(to: episode.url)
        player = PlayerViewModel(
            library: [episode],
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: StubAudioEngine()),
            chapters: [Chapter(trackID: episode.id, title: "Greetings", startTime: 0)]
        )
        player.chapterPlaylists.automaticMonitoring = false
        player.chapterPlaylists.attach(StudyFileStore<ChapterPlaylistState>(fileURL: root))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        player.chapterPlaylists.stop()
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func save<T: StudyPersistedState>(_ value: T, _ section: LibraryBackupSection) throws {
        try StudyFileStore<T>(fileURL: section.url(playlistURL: root)).save(value)
        playlists.reloadAfterLibraryBackup([section])
    }

    private func note(_ text: String, id: UUID = UUID()) -> ChapterNotebookNote {
        ChapterNotebookNote(id: id, trackID: episode.id, episodeTitle: episode.title, position: 12, text: text, createdAt: clock)
    }

    func testBackupContainsAllSectionsAndRestoresLiveModels() throws {
        var list = ChapterPlaylistState()
        list.playlists = [ChapterPlaylist(name: "Morning")]
        try save(list, .playlists)
        var notebook = ChapterNotebookState()
        notebook.notes = [note("First thought")]
        try save(notebook, .notebook)
        var loops = LoopPracticeState()
        loops.segments = [LoopPracticeSegment(trackID: episode.id, episodeTitle: episode.title, title: "Phrase", start: 10, end: 20)]
        try save(loops, .loops)

        let id = try XCTUnwrap(model.createBackup(name: "Full"))
        let archive = try XCTUnwrap(model.listings.first { $0.id == id }?.archive)
        XCTAssertEqual(Set(archive.sections), Set(LibraryBackupSection.allCases))
        XCTAssertEqual(archive.version, LibraryBackup.currentVersion)
        XCTAssertEqual(archive.episodes.map { $0.id }, [episode.id])

        try save(ChapterPlaylistState(), .playlists)
        try save(ChapterNotebookState(), .notebook)
        try save(ChapterPlaylistState(), .playlists)
        try save(LoopPracticeState(), .loops)

        XCTAssertTrue(model.select(id))
        model.mode = .replace
        XCTAssertTrue(model.previewRestore())
        XCTAssertEqual(playlists.notebook.state.notes.count, 0)
        XCTAssertTrue(model.plan?.sections.first { $0.section == .notebook }?.differences.contains { $0.kind == .added } == true)
        XCTAssertTrue(model.restore())
        XCTAssertEqual(playlists.saved, list)
        XCTAssertEqual(playlists.notebook.state, notebook)
        XCTAssertEqual(playlists.loopPractice.state, loops)
        XCTAssertNil(try LibraryBackupTransaction.pendingJournal(playlistURL: root))

        XCTAssertTrue(model.prepareUndo())
        XCTAssertTrue(model.restore())
        XCTAssertTrue(playlists.saved.playlists.isEmpty)
        XCTAssertTrue(playlists.notebook.state.notes.isEmpty)
    }

    func testSelectiveMergeResolvesConflictsAndDuplicateNames() throws {
        let shared = UUID()
        var original = ChapterNotebookState()
        original.notes = [note("Backup text", id: shared), note("Only in backup")]
        try save(original, .notebook)
        var lists = ChapterPlaylistState()
        lists.playlists = [ChapterPlaylist(name: "Commute")]
        try save(lists, .playlists)
        let id = try XCTUnwrap(model.createBackup(name: "Merge"))

        var current = ChapterNotebookState()
        current.notes = [note("Current text", id: shared), note("Only current")]
        try save(current, .notebook)
        var currentLists = ChapterPlaylistState()
        currentLists.playlists = [ChapterPlaylist(name: "Commute")]
        try save(currentLists, .playlists)

        XCTAssertTrue(model.select(id))
        model.restoreSelection = [.notebook]
        model.mode = .mergeKeepCurrent
        XCTAssertTrue(model.previewRestore())
        XCTAssertTrue(model.restore())
        XCTAssertEqual(playlists.notebook.state.notes.first { $0.id == shared }?.text, "Current text")
        XCTAssertEqual(playlists.notebook.state.notes.count, 3)
        XCTAssertEqual(playlists.saved, currentLists)

        model.restoreSelection = [.notebook, .playlists]
        model.mode = .mergeUseBackup
        XCTAssertTrue(model.previewRestore())
        XCTAssertTrue(model.restore())
        XCTAssertEqual(playlists.notebook.state.notes.first { $0.id == shared }?.text, "Backup text")
        XCTAssertEqual(playlists.saved.playlists.map { $0.name }, ["Commute", "Commute (Restored)"])
    }

    func testExportImportAndTamperingDetection() throws {
        model.backupSelection = [.notebook, .insights]
        let id = try XCTUnwrap(model.createBackup(name: "Partial"))
        let exported = directory.appendingPathComponent("exported.json")
        XCTAssertTrue(model.exportBackup(id, to: exported))
        XCTAssertFalse(model.exportBackup(id, to: root))
        XCTAssertFalse(model.exportBackup(id, to: episode.url))

        let imported = try XCTUnwrap(model.importBackup(from: exported))
        XCTAssertNotEqual(imported, id)
        XCTAssertEqual(model.selectedArchive?.sections, [.notebook, .insights])

        var archive = try LibraryBackup.decode(Data(contentsOf: exported)).archive
        archive.entries[0].payload = Data("{}".utf8)
        XCTAssertThrowsError(try LibraryBackup.decode(LibraryBackup.encode(archive)))

        archive = try LibraryBackup.decode(Data(contentsOf: exported)).archive
        archive.name = "Changed without checksum"
        XCTAssertThrowsError(try LibraryBackup.decode(LibraryBackup.encode(archive)))

        archive = try LibraryBackup.decode(Data(contentsOf: exported)).archive
        archive.version = 99
        XCTAssertThrowsError(try LibraryBackup.decode(LibraryBackup.encode(archive)))
        XCTAssertThrowsError(try LibraryBackup.decode(Data("not json".utf8)))

        let count = model.listings.count
        try Data("broken".utf8).write(to: exported)
        XCTAssertNil(model.importBackup(from: exported))
        XCTAssertEqual(model.listings.count, count)
        XCTAssertNotNil(model.errorText)
    }

    func testLegacyBackupMigratesToCurrentVersion() throws {
        var notebook = ChapterNotebookState()
        notebook.notes = [note("Legacy note")]
        let content = try JSONDecoder().decode(LibraryBackupJSON.self, from: LibraryBackup.encode(notebook))
        let legacy = LibraryBackupJSON.object([
            "format": .string(LibraryBackup.format),
            "version": .number(1),
            "name": .string("Old Backup"),
            "createdAt": .number(clock.timeIntervalSinceReferenceDate),
            "sections": .object(["notebook": content])
        ])
        let url = directory.appendingPathComponent("legacy.json")
        try LibraryBackup.encode(legacy).write(to: url)
        XCTAssertNotNil(model.importBackup(from: url))
        XCTAssertTrue(model.migrated)
        XCTAssertEqual(model.selectedArchive?.version, 2)
        XCTAssertTrue(model.previewRestore())
        XCTAssertTrue(model.restore())
        XCTAssertEqual(playlists.notebook.state.notes, notebook.notes)
    }

    func testEpisodeMigrationMovesNotesLoopsAndArchive() throws {
        let oldID = UUID()
        let oldTrack = AudioTrack(id: oldID, url: directory.appendingPathComponent("old.mp3"), title: episode.title, artist: episode.artist, duration: episode.duration, kind: .podcast)
        var notebook = ChapterNotebookState()
        notebook.notes = [ChapterNotebookNote(trackID: oldID, episodeTitle: oldTrack.title, chapterID: oldID, position: 5, text: "Moved note", createdAt: clock)]
        try save(notebook, .notebook)
        var loops = LoopPracticeState()
        loops.segments = [LoopPracticeSegment(trackID: oldID, episodeTitle: oldTrack.title, title: "Loop", start: 1, end: 8)]
        try save(loops, .loops)
        var archived = ChapterArchiveState()
        archived.keptIDs = [oldID]
        try save(archived, .archive)

        let archive = try LibraryBackup.make(name: "Other Mac", playlistURL: root, sections: [.notebook, .loops, .archive], tracks: [oldTrack], date: clock)
        let url = directory.appendingPathComponent("other.json")
        try LibraryBackup.encode(archive).write(to: url)
        try save(ChapterNotebookState(), .notebook)
        try save(LoopPracticeState(), .loops)
        try save(ChapterArchiveState(), .archive)

        XCTAssertNotNil(model.importBackup(from: url))
        model.suggestEpisodeMapping()
        XCTAssertEqual(model.mapping, [oldID: episode.id])
        model.mode = .replace
        XCTAssertTrue(model.previewRestore())
        XCTAssertTrue(model.restore())
        XCTAssertEqual(playlists.notebook.state.notes.first?.trackID, episode.id)
        XCTAssertEqual(playlists.notebook.state.notes.first?.chapterID, episode.id)
        XCTAssertEqual(playlists.loopPractice.state.segments.first?.trackID, episode.id)
        XCTAssertEqual(playlists.archive.state.keptIDs, [episode.id])
    }

    func testFailedRestoreRollsBackEverySection() throws {
        var notebook = ChapterNotebookState()
        notebook.notes = [note("Saved")]
        try save(notebook, .notebook)
        var lists = ChapterPlaylistState()
        lists.playlists = [ChapterPlaylist(name: "Saved List")]
        try save(lists, .playlists)
        model.backupSelection = [.playlists, .notebook]
        let id = try XCTUnwrap(model.createBackup(name: "Rollback"))

        try save(ChapterNotebookState(), .notebook)
        try FileManager.default.removeItem(at: root)
        playlists.reloadAfterLibraryBackup([.playlists])
        let notebookURL = LibraryBackupSection.notebook.url(playlistURL: root)
        let before = try Data(contentsOf: notebookURL)

        XCTAssertTrue(model.select(id))
        model.mode = .replace
        XCTAssertTrue(model.previewRestore())
        model.beforeWrite = { section in
            if section == .notebook {
                throw ChapterPlaylistError.invalid("Simulated write failure")
            }
        }
        XCTAssertFalse(model.restore())
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
        XCTAssertEqual(try Data(contentsOf: notebookURL), before)
        XCTAssertTrue(playlists.saved.playlists.isEmpty)
        XCTAssertTrue(playlists.notebook.state.notes.isEmpty)
        XCTAssertNil(try LibraryBackupTransaction.pendingJournal(playlistURL: root))

        model.beforeWrite = nil
        XCTAssertTrue(model.previewRestore())
        XCTAssertTrue(model.restore())
        XCTAssertEqual(playlists.notebook.state, notebook)
    }

    func testStalePreviewAndUnreadableCurrentData() throws {
        var notebook = ChapterNotebookState()
        notebook.notes = [note("Backup")]
        try save(notebook, .notebook)
        model.backupSelection = [.notebook]
        let id = try XCTUnwrap(model.createBackup(name: "Repair"))
        XCTAssertTrue(model.select(id))
        model.mode = .replace
        XCTAssertTrue(model.previewRestore())

        var changed = notebook
        changed.notes.append(note("Later"))
        try save(changed, .notebook)
        XCTAssertFalse(model.restore())
        XCTAssertEqual(playlists.notebook.state, changed)

        let url = LibraryBackupSection.notebook.url(playlistURL: root)
        let corrupt = Data("corrupt".utf8)
        try corrupt.write(to: url)
        playlists.reloadAfterLibraryBackup([.notebook])
        XCTAssertNil(model.createBackup(name: "Cannot Back Up"))
        model.mode = .mergeKeepCurrent
        XCTAssertFalse(model.previewRestore())
        model.mode = .replace
        XCTAssertTrue(model.previewRestore())
        XCTAssertEqual(model.plan?.sections.first?.repairsUnreadableData, true)
        XCTAssertTrue(model.restore())
        XCTAssertFalse(playlists.notebook.loadFailed)
        XCTAssertEqual(playlists.notebook.state, notebook)
        let files = try FileManager.default.contentsOfDirectory(at: LibraryBackupTransaction.directory(for: root), includingPropertiesForKeys: nil)
        let preserved = try XCTUnwrap(files.first { $0.lastPathComponent.hasPrefix("unreadable-") })
        XCTAssertEqual(try Data(contentsOf: preserved), corrupt)
    }

    func testInterruptedRestoreIsRecoveredWhenLibraryOpens() throws {
        var notebook = ChapterNotebookState()
        notebook.notes = [note("Original")]
        try save(notebook, .notebook)
        let url = LibraryBackupSection.notebook.url(playlistURL: root)
        let original = try Data(contentsOf: url)
        let journal = LibraryBackupJournal(
            items: [.init(section: .notebook, original: original)],
            hiddenTracks: []
        )
        try FileManager.default.createDirectory(at: LibraryBackupTransaction.directory(for: root), withIntermediateDirectories: true)
        try LibraryBackup.encode(journal).write(to: LibraryBackupTransaction.journalURL(for: root))
        try StudyFileStore<ChapterNotebookState>(fileURL: url).save(ChapterNotebookState())

        playlists.attach(StudyFileStore<ChapterPlaylistState>(fileURL: root))
        XCTAssertEqual(playlists.notebook.state, notebook)
        XCTAssertFalse(model.needsRecovery)
        XCTAssertNil(try LibraryBackupTransaction.pendingJournal(playlistURL: root))
    }

    func testArchiveRestoreUpdatesLibraryVisibility() throws {
        var archive = ChapterArchiveState()
        archive.archived = [ChapterArchivedEpisode(
            id: episode.id, title: episode.title, show: "Host", url: episode.url,
            archivedAt: clock, reasons: [], chapters: [], notes: [], bookmarks: [], playlistEntries: []
        )]
        try save(archive, .archive)
        model.backupSelection = [.archive]
        let archivedID = try XCTUnwrap(model.createBackup(name: "Archived"))
        try save(ChapterArchiveState(), .archive)
        let visibleID = try XCTUnwrap(model.createBackup(name: "Visible"))

        XCTAssertTrue(model.select(archivedID))
        model.mode = .replace
        XCTAssertTrue(model.previewRestore())
        XCTAssertTrue(model.restore())
        XCTAssertTrue(player.hiddenTracks.contains { $0.trackID == episode.id })

        XCTAssertTrue(model.select(visibleID))
        model.mode = .replace
        XCTAssertTrue(model.previewRestore())
        XCTAssertTrue(model.restore())
        XCTAssertFalse(player.hiddenTracks.contains { $0.trackID == episode.id })
    }

    func testPreferencesAutomaticBackupsAndManagementPersist() throws {
        var preferences = model.preferences
        preferences.automaticBackupEnabled = true
        preferences.automaticIntervalDays = 1
        preferences.keepAutomaticBackups = 2
        preferences.excludedSections = [.insights]
        XCTAssertTrue(model.savePreferences(preferences))
        model.backupSelection = Set(LibraryBackupSection.allCases).subtracting(preferences.excludedSections)

        let manual = try XCTUnwrap(model.createBackup(name: "Manual"))
        model.runAutomaticBackupIfNeeded()
        model.runAutomaticBackupIfNeeded()
        XCTAssertEqual(model.listings.filter { $0.archive?.automatic == true }.count, 1)

        for _ in 0..<3 {
            let later = LibraryBackupModel(now: { [weak self] in self?.clock ?? Date() })
            clock = clock.addingTimeInterval(86_400)
            later.attach(playlistURL: root, playlists: playlists)
            later.connect(player: player)
        }
        model.refresh()
        XCTAssertEqual(model.listings.filter { $0.archive?.automatic == true }.count, 2)
        XCTAssertTrue(model.listings.contains { $0.id == manual })

        model.rename(manual, to: "Renamed")
        XCTAssertEqual(model.listings.first { $0.id == manual }?.archive?.name, "Renamed")
        model.delete(manual)
        XCTAssertFalse(model.listings.contains { $0.id == manual })

        playlists.attach(StudyFileStore<ChapterPlaylistState>(fileURL: root))
        XCTAssertEqual(model.preferences, preferences)
        XCTAssertFalse(model.backupSelection.contains(.insights))

        var invalid = preferences
        invalid.keepAutomaticBackups = 0
        XCTAssertFalse(model.savePreferences(invalid))
        XCTAssertEqual(model.preferences, preferences)
    }

    func testUnsavedNotebookDraftBlocksBackupAndRestore() throws {
        model.backupSelection = [.notebook]
        let id = try XCTUnwrap(model.createBackup(name: "Before Draft"))
        playlists.notebook.connect(player: player)
        let url = LibraryBackupSection.notebook.url(playlistURL: root)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        XCTAssertFalse(playlists.notebook.beginDraft(trackID: episode.id, wholeEpisode: true))
        XCTAssertTrue(playlists.notebook.draftUnsaved)
        XCTAssertNil(model.createBackup(name: "Blocked"))
        XCTAssertTrue(model.select(id))
        XCTAssertFalse(model.previewRestore())
        try FileManager.default.removeItem(at: url)
        XCTAssertTrue(playlists.notebook.discardDraft())
        XCTAssertTrue(model.previewRestore())
    }

    func testHiddenEpisodesSurviveRestartBeforePlayerConnects() throws {
        let journal = LibraryBackupJournal(
            items: [.init(section: .archive, original: nil)],
            hiddenTracks: [HiddenTrackRecord(trackID: episode.id, hiddenAt: clock)]
        )
        try FileManager.default.createDirectory(at: LibraryBackupTransaction.directory(for: root), withIntermediateDirectories: true)
        try LibraryBackup.encode(journal).write(to: LibraryBackupTransaction.journalURL(for: root))

        let firstLaunch = ChapterPlaylistModel()
        firstLaunch.attach(StudyFileStore<ChapterPlaylistState>(fileURL: root))
        XCTAssertNil(try LibraryBackupTransaction.pendingJournal(playlistURL: root))

        let secondLaunch = ChapterPlaylistModel()
        secondLaunch.attach(StudyFileStore<ChapterPlaylistState>(fileURL: root))
        XCTAssertTrue(player.hiddenTracks.isEmpty)
        secondLaunch.libraryBackup.connect(player: player)
        XCTAssertEqual(player.hiddenTracks.map { $0.trackID }, [episode.id])

        player.hiddenTracks = []
        let thirdLaunch = ChapterPlaylistModel()
        thirdLaunch.attach(StudyFileStore<ChapterPlaylistState>(fileURL: root))
        thirdLaunch.libraryBackup.connect(player: player)
        XCTAssertTrue(player.hiddenTracks.isEmpty)

        try LibraryBackup.encode(journal).write(to: LibraryBackupTransaction.journalURL(for: root))
        playlists.attach(StudyFileStore<ChapterPlaylistState>(fileURL: root))
        XCTAssertEqual(player.hiddenTracks.map { $0.trackID }, [episode.id])
        XCTAssertFalse(model.needsRecovery)
    }

    func testAutomaticBackupResumesAfterClockMovesBackward() throws {
        var preferences = model.preferences
        preferences.automaticBackupEnabled = true
        preferences.automaticIntervalDays = 1
        XCTAssertTrue(model.savePreferences(preferences))
        model.backupSelection = [.notebook]

        let future = try LibraryBackup.make(
            name: "Future Backup",
            playlistURL: root,
            sections: [.notebook],
            automatic: true,
            date: clock.addingTimeInterval(30 * 86_400)
        )
        let futureURL = LibraryBackupTransaction.directory(for: root).appendingPathComponent(future.id.uuidString + ".json")
        try FileManager.default.createDirectory(at: futureURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try LibraryBackup.encode(future).write(to: futureURL)
        model.refresh()

        model.runAutomaticBackupIfNeeded()
        XCTAssertEqual(model.listings.filter { $0.archive?.automatic == true }.count, 2)
        model.runAutomaticBackupIfNeeded()
        XCTAssertEqual(model.listings.filter { $0.archive?.automatic == true }.count, 2)
        XCTAssertTrue(model.listings.contains { $0.id == future.id })
    }

    func testLargeRecoveryJournalCanBeReadAndRolledBack() throws {
        let url = LibraryBackupSection.notebook.url(playlistURL: root)
        var notebook = ChapterNotebookState()
        notebook.notes = [note("Before interruption")]
        try save(notebook, .notebook)
        let original = try Data(contentsOf: url)
        let journal = LibraryBackupJournal(
            items: [.init(section: .notebook, original: original)],
            hiddenTracks: nil
        )
        var data = try LibraryBackup.encode(journal)
        data.append(Data(repeating: 0x20, count: LibraryBackup.maximumBytes + 1 - data.count))
        try FileManager.default.createDirectory(at: LibraryBackupTransaction.directory(for: root), withIntermediateDirectories: true)
        let journalURL = LibraryBackupTransaction.journalURL(for: root)
        try data.write(to: journalURL)
        try FileManager.default.removeItem(at: url)

        let pending = try XCTUnwrap(LibraryBackupTransaction.pendingJournal(playlistURL: root))
        XCTAssertEqual(pending, journal)
        XCTAssertThrowsError(try LibraryBackup.read(journalURL))
        model.recoverInterruptedRestore()
        XCTAssertEqual(try Data(contentsOf: url), original)
        XCTAssertEqual(playlists.notebook.state, notebook)
        XCTAssertFalse(FileManager.default.fileExists(atPath: journalURL.path))
    }
}
