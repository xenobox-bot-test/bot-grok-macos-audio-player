import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class SmartChapterPlaylistTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var episode: AudioTrack!
    private var other: AudioTrack!
    private var music: AudioTrack!
    private var intro: Chapter!
    private var interview: Chapter!
    private var science: Chapter!
    private var model: SmartChapterPlaylistModel!

    private var url: URL { directory.appendingPathComponent("smart.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("smart-chapters-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        episode = AudioTrack(url: directory.appendingPathComponent("one.mp3"), title: "Morning Show", artist: "Alex", album: "Daily Talk", duration: 300, kind: .podcast)
        other = AudioTrack(url: directory.appendingPathComponent("two.mp3"), title: "Space News", artist: "Sam", album: "Science Weekly", duration: 300, kind: .podcast)
        music = AudioTrack(url: directory.appendingPathComponent("music.mp3"), title: "Song", duration: 300, kind: .music)
        for track in [episode!, other!, music!] {
            try Data([1, 2, 3]).write(to: track.url)
        }
        intro = Chapter(trackID: episode.id, title: "Sponsor Introduction", startTime: 0)
        interview = Chapter(trackID: episode.id, title: "Interview with Café Owner", startTime: 60)
        science = Chapter(trackID: other.id, title: "Mars Interview", startTime: 0)
        engine = StubAudioEngine()
        player = PlayerViewModel(
            library: [episode, other, music],
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: engine),
            chapters: [intro, interview, science, Chapter(trackID: music.id, title: "Music Chapter", startTime: 0)]
        )
        player.chapterPlaylists.automaticMonitoring = false
        model = SmartChapterPlaylistModel(now: { Date(timeIntervalSince1970: 1_800_000_000) })
        model.attach(StudyFileStore<SmartChapterPlaylistState>(fileURL: url))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func key(_ chapter: Chapter) -> SmartChapterKey {
        SmartChapterKey(trackID: chapter.trackID, chapterID: chapter.id)
    }

    private var titles: [String] {
        model.state.selected?.items.map { $0.title } ?? []
    }

    private func setNotes(_ notes: [ChapterNotebookNote]) throws {
        var state = ChapterNotebookState()
        state.notes = notes
        let store = StudyFileStore<ChapterNotebookState>(fileURL: directory.appendingPathComponent("notes.json"))
        try store.save(state)
        player.chapterPlaylists.notebook.attach(store)
    }

    private func setListening(_ chapter: Chapter, from start: Double, to end: Double) throws {
        let record = ChapterListeningRecord(
            id: "record",
            day: "2027-01-15",
            trackID: chapter.trackID,
            chapterID: chapter.id,
            episodeTitle: "Episode",
            chapterTitle: chapter.title,
            chapterStart: start,
            chapterEnd: end,
            playlistID: nil,
            playlistName: nil,
            audioSeconds: end - start,
            listeningSeconds: end - start,
            intervals: [ChapterListeningInterval(start: start, end: end)]
        )
        var state = ChapterInsightsState()
        state.records = [record]
        let store = StudyFileStore<ChapterInsightsState>(fileURL: directory.appendingPathComponent("listening.json"))
        try store.save(state)
        player.chapterPlaylists.insights.attach(store)
    }

    func testAllAndAnyConditionsCollectAndSortChapters() throws {
        var playlist = SmartChapterPlaylist(name: "Interviews")
        playlist.conditions = [
            SmartChapterCondition(kind: .titleContains, text: "interview"),
            SmartChapterCondition(kind: .shorterThan, minutes: 4)
        ]
        playlist.sort = .longest
        XCTAssertNotNil(model.save(playlist))
        XCTAssertEqual(titles, ["Interview with Café Owner"])

        playlist = try XCTUnwrap(model.state.selected)
        playlist.matchAll = false
        playlist.conditions = [
            SmartChapterCondition(kind: .titleContains, text: "cafe, sponsor"),
            SmartChapterCondition(kind: .showContains, text: "Science Weekly")
        ]
        playlist.sort = .shortest
        XCTAssertNotNil(model.save(playlist))
        XCTAssertEqual(titles, ["Sponsor Introduction", "Interview with Café Owner", "Mars Interview"])

        playlist = try XCTUnwrap(model.state.selected)
        playlist.conditions = [SmartChapterCondition(kind: .episodeContains, text: "Morning")]
        playlist.matchAll = true
        playlist.conditions.append(SmartChapterCondition(kind: .titleExcludes, text: "sponsor"))
        XCTAssertNotNil(model.save(playlist))
        XCTAssertEqual(titles, ["Interview with Café Owner"])
    }

    func testListeningAndNotebookChangesRefreshAutomatically() throws {
        var playlist = SmartChapterPlaylist(name: "Unheard")
        playlist.conditions = [SmartChapterCondition(kind: .unheard)]
        XCTAssertNotNil(model.save(playlist))
        XCTAssertEqual(titles.count, 3)

        try setListening(intro, from: 0, to: 60)
        model.automaticRefresh()
        XCTAssertEqual(titles, ["Interview with Café Owner", "Mars Interview"])
        XCTAssertEqual(model.state.selected?.lastRemoved, 1)

        try setNotes([
            ChapterNotebookNote(trackID: other.id, episodeTitle: other.title, chapterID: science.id, position: 10, kind: .question, text: "Why Mars?", tags: ["space"]),
            ChapterNotebookNote(trackID: episode.id, episodeTitle: episode.title, position: 70, kind: .note, text: "Coffee", tags: ["food"]),
            ChapterNotebookNote(trackID: episode.id, episodeTitle: episode.title, kind: .note, text: "Whole episode", tags: ["space"])
        ])
        var questions = SmartChapterPlaylist(name: "Questions")
        questions.conditions = [
            SmartChapterCondition(kind: .openQuestions),
            SmartChapterCondition(kind: .hasTag, text: "SPACE")
        ]
        XCTAssertNotNil(model.save(questions))
        XCTAssertEqual(titles, ["Mars Interview"])

        questions = try XCTUnwrap(model.state.selected)
        questions.conditions = [SmartChapterCondition(kind: .hasNotes)]
        XCTAssertNotNil(model.save(questions))
        XCTAssertEqual(titles, ["Interview with Café Owner", "Mars Interview"])

        try setNotes([])
        model.automaticRefresh()
        XCTAssertTrue(titles.isEmpty)
    }

    func testManualRefreshKeepsPreviousResultsUntilRequested() throws {
        var playlist = SmartChapterPlaylist(name: "Manual")
        playlist.conditions = [SmartChapterCondition(kind: .unheard)]
        playlist.automaticRefresh = false
        XCTAssertNotNil(model.save(playlist))
        try setListening(intro, from: 0, to: 20)
        model.automaticRefresh()
        XCTAssertEqual(titles.count, 3)
        XCTAssertTrue(model.refresh())
        XCTAssertEqual(titles.count, 2)

        playlist = try XCTUnwrap(model.state.selected)
        playlist.conditions = [SmartChapterCondition(kind: .inProgress)]
        XCTAssertNotNil(model.save(playlist))
        XCTAssertEqual(titles, ["Sponsor Introduction"])
    }

    func testPinsExclusionsAndLimits() throws {
        var playlist = SmartChapterPlaylist(name: "Limited")
        playlist.conditions = [SmartChapterCondition(kind: .titleContains, text: "Sponsor")]
        XCTAssertNotNil(model.save(playlist))
        XCTAssertTrue(model.setOverride(.pin, for: key(science)))
        XCTAssertTrue(model.setOverride(.pin, for: key(interview)))
        XCTAssertEqual(titles, ["Mars Interview", "Interview with Café Owner", "Sponsor Introduction"])
        XCTAssertTrue(model.movePin(key(interview), by: -1))
        XCTAssertEqual(titles.first, "Interview with Café Owner")

        XCTAssertTrue(model.setOverride(.exclude, for: key(intro)))
        XCTAssertEqual(titles.count, 2)
        XCTAssertTrue(model.setOverride(.automatic, for: key(intro)))
        XCTAssertEqual(titles.count, 3)

        playlist = try XCTUnwrap(model.state.selected)
        playlist.conditions = []
        playlist.pinned = []
        playlist.maximumPerEpisode = 1
        playlist.sort = .shortest
        XCTAssertNotNil(model.save(playlist))
        XCTAssertEqual(titles, ["Sponsor Introduction", "Mars Interview"])

        playlist = try XCTUnwrap(model.state.selected)
        playlist.maximumMinutes = 2
        XCTAssertNotNil(model.save(playlist))
        XCTAssertEqual(titles, ["Sponsor Introduction"])
        XCTAssertFalse(model.setOverride(.pin, for: key(science)))
        XCTAssertNotNil(model.errorText)
        XCTAssertEqual(model.state.selected?.pinned, [])
    }

    func testPersistenceSnapshotsAndPlayback() throws {
        var playlist = SmartChapterPlaylist(name: "Daily")
        playlist.includeMusic = true
        XCTAssertNotNil(model.save(playlist))
        XCTAssertEqual(titles.count, 4)
        XCTAssertTrue(model.setOverride(.pin, for: key(interview)))

        let snapshot = try XCTUnwrap(model.saveSnapshot(name: "Daily Copy"))
        XCTAssertNil(model.saveSnapshot(name: "daily copy"))
        XCTAssertTrue(model.setOverride(.exclude, for: key(intro)))
        XCTAssertEqual(player.chapterPlaylists.saved.playlists.first(where: { $0.id == snapshot })?.entries.count, 4)

        let restored = SmartChapterPlaylistModel()
        restored.attach(StudyFileStore<SmartChapterPlaylistState>(fileURL: url))
        XCTAssertEqual(restored.state, model.state)

        XCTAssertTrue(model.play(from: key(science)))
        let playbackID = try XCTUnwrap(model.state.selected?.playbackPlaylistID)
        XCTAssertEqual(player.chapterPlaylists.activeEntry?.chapterID, science.id)
        XCTAssertTrue(model.play())
        XCTAssertEqual(model.state.selected?.playbackPlaylistID, playbackID)
        XCTAssertEqual(player.chapterPlaylists.saved.playlists.count, 2)
        XCTAssertEqual(player.chapterPlaylists.activeEntry?.chapterID, interview.id)
    }

    func testMissingFilesAreSkippedAndFailedPlaybackRollsBack() throws {
        var playlist = SmartChapterPlaylist(name: "Files")
        playlist.conditions = [SmartChapterCondition(kind: .titleContains, text: "interview")]
        XCTAssertNotNil(model.save(playlist))
        try FileManager.default.removeItem(at: episode.url)
        let snapshot = try XCTUnwrap(model.saveSnapshot(name: "Available"))
        XCTAssertEqual(player.chapterPlaylists.saved.playlists.first(where: { $0.id == snapshot })?.entries.map { $0.chapterID }, [science.id])
        XCTAssertFalse(model.play(from: key(interview)))

        engine.missingURLs.insert(other.url)
        XCTAssertFalse(model.play())
        XCTAssertNil(model.state.selected?.playbackPlaylistID)
        XCTAssertEqual(player.chapterPlaylists.saved.playlists.map { $0.id }, [snapshot])

        try FileManager.default.removeItem(at: other.url)
        XCTAssertNil(model.saveSnapshot(name: "Nothing"))
        XCTAssertNotNil(model.errorText)
    }

    func testValidationDuplicationAndDeleteUndo() throws {
        var invalid = SmartChapterPlaylist(name: "Invalid")
        invalid.conditions = [SmartChapterCondition(kind: .titleContains, text: " ")]
        XCTAssertNil(model.save(invalid))
        invalid.conditions = [SmartChapterCondition(kind: .longerThan, minutes: .nan)]
        XCTAssertNil(model.save(invalid))
        XCTAssertTrue(model.state.playlists.isEmpty)

        let original = try XCTUnwrap(model.save(SmartChapterPlaylist(name: "Original")))
        XCTAssertNil(model.save(SmartChapterPlaylist(name: "original")))
        XCTAssertNotNil(model.duplicateSelected())
        XCTAssertEqual(model.state.selected?.name, "Original Copy")
        XCTAssertTrue(model.deleteSelected())
        XCTAssertEqual(model.state.selected?.id, original)
        XCTAssertTrue(model.undoDelete())
        XCTAssertEqual(model.state.playlists.count, 2)
    }

    func testSaveFailureAndCorruptStorageRecovery() throws {
        let id = try XCTUnwrap(model.save(SmartChapterPlaylist(name: "Saved")))
        let before = model.state
        let backup = directory.appendingPathComponent("backup.json")
        try FileManager.default.moveItem(at: url, to: backup)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        XCTAssertFalse(model.setOverride(.exclude, for: key(intro)))
        XCTAssertEqual(model.state, before)
        XCTAssertNotNil(model.errorText)

        try FileManager.default.removeItem(at: url)
        try FileManager.default.moveItem(at: backup, to: url)
        XCTAssertTrue(model.setOverride(.exclude, for: key(intro)))
        XCTAssertEqual(model.state.selected?.id, id)

        try Data("broken".utf8).write(to: url)
        let store = StudyFileStore<SmartChapterPlaylistState>(fileURL: url)
        model.attach(store)
        XCTAssertTrue(model.loadFailed)
        XCTAssertNil(model.save(SmartChapterPlaylist(name: "Blocked")))
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertEqual(try String(contentsOf: store.backupURL, encoding: .utf8), "broken")
    }

    func testUnreadableNotebookPreservesPreviousSmartPlaylist() throws {
        var playlist = SmartChapterPlaylist(name: "Notes")
        playlist.conditions = [SmartChapterCondition(kind: .hasNotes)]
        try setNotes([ChapterNotebookNote(trackID: other.id, episodeTitle: other.title, chapterID: science.id, position: 0, text: "Remember")])
        XCTAssertNotNil(model.save(playlist))
        XCTAssertEqual(titles, ["Mars Interview"])

        let broken = directory.appendingPathComponent("broken-notes.json")
        try Data("broken".utf8).write(to: broken)
        player.chapterPlaylists.notebook.attach(StudyFileStore<ChapterNotebookState>(fileURL: broken))
        model.automaticRefresh()
        XCTAssertEqual(titles, ["Mars Interview"])
        XCTAssertNotNil(model.errorText)
        XCTAssertFalse(model.refresh())
    }
}
