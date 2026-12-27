import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ListeningRoutineTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var episode: AudioTrack!
    private var other: AudioTrack!
    private var chapters: [Chapter]!
    private var model: ListeningRoutineModel!

    private var url: URL { directory.appendingPathComponent("routines.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("listening-routines-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        episode = AudioTrack(url: directory.appendingPathComponent("one.mp3"), title: "Morning Show", artist: "Alex", album: "Daily Talk", duration: 300, kind: .podcast)
        other = AudioTrack(url: directory.appendingPathComponent("two.mp3"), title: "Space News", artist: "Sam", album: "Science Weekly", duration: 300, kind: .podcast)
        for track in [episode!, other!] {
            try Data([1, 2, 3]).write(to: track.url)
        }
        chapters = [
            Chapter(trackID: episode.id, title: "Sponsor", startTime: 0),
            Chapter(trackID: episode.id, title: "Interview", startTime: 60),
            Chapter(trackID: episode.id, title: "Questions", startTime: 180),
            Chapter(trackID: other.id, title: "Mars", startTime: 0),
            Chapter(trackID: other.id, title: "Moon", startTime: 120)
        ]
        engine = StubAudioEngine()
        player = PlayerViewModel(
            library: [episode, other],
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: engine),
            chapters: chapters
        )
        player.chapterPlaylists.automaticMonitoring = false
        model = ListeningRoutineModel(now: { Date(timeIntervalSince1970: 1_800_000_000) })
        model.attach(StudyFileStore<ListeningRoutineState>(fileURL: url))
        model.connect(player: player)
    }

    override func tearDown() async throws {
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func settings(minutes: Double = 3, rate: Float = 1) -> ListeningRoutineSettings {
        var value = ListeningRoutineSettings()
        value.minutes = minutes
        value.rate = rate
        value.priority = .library
        return value
    }

    private var titles: [String] {
        model.state.selected?.items.map { $0.title } ?? []
    }

    private func listen(_ chapter: Chapter, from start: Double, to end: Double) throws {
        var state = player.chapterPlaylists.insights.state
        state.records.append(ChapterListeningRecord(
            id: UUID().uuidString,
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
        ))
        let store = StudyFileStore<ChapterInsightsState>(fileURL: directory.appendingPathComponent("listening.json"))
        try store.save(state)
        player.chapterPlaylists.insights.attach(store)
    }

    func testSpeedAndBreaksDetermineSessionContents() throws {
        XCTAssertNotNil(model.create(name: "Normal", settings: settings(minutes: 3)))
        XCTAssertEqual(titles, ["Sponsor", "Interview"])
        XCTAssertEqual(try XCTUnwrap(model.state.selected).listeningDuration, 180, accuracy: 0.001)

        var fast = settings(minutes: 3, rate: 2)
        fast.breakSeconds = 30
        XCTAssertNotNil(model.create(name: "Fast", settings: fast))
        XCTAssertEqual(titles, ["Sponsor", "Interview"])
        XCTAssertEqual(try XCTUnwrap(model.state.selected).listeningDuration, 120, accuracy: 0.001)

        var trimmed = settings(minutes: 2)
        trimmed.allowTrimming = true
        XCTAssertNotNil(model.create(name: "Trimmed", settings: trimmed))
        let last = try XCTUnwrap(model.state.selected?.items.last)
        XCTAssertEqual(last.title, "Interview")
        XCTAssertEqual(last.start, 60)
        XCTAssertEqual(last.end, 120)
        XCTAssertTrue(last.isTrimmed)
    }

    func testUnfinishedChaptersResumeAndCompletedChaptersAreSkipped() throws {
        try listen(chapters[0], from: 0, to: 60)
        try listen(chapters[1], from: 60, to: 120)
        var value = settings(minutes: 2)
        value.priority = .unfinished
        XCTAssertNotNil(model.create(name: "Continue", settings: value))
        XCTAssertEqual(titles.first, "Interview")
        XCTAssertEqual(model.state.selected?.items.first?.start, 120)
        XCTAssertFalse(titles.contains("Sponsor"))

        value.includeCompleted = true
        value.resumePartial = false
        value.priority = .library
        XCTAssertTrue(model.update(name: "Continue", settings: value, notes: "", rebuild: true))
        XCTAssertEqual(titles, ["Sponsor"])
    }

    func testSmartPlaylistAndPendingSharedChapterPriorities() throws {
        var smart = SmartChapterPlaylist(name: "Space")
        smart.conditions = [SmartChapterCondition(kind: .showContains, text: "Science Weekly")]
        player.chapterPlaylists.smartChapters.connect(player: player)
        let smartID = try XCTUnwrap(player.chapterPlaylists.smartChapters.save(smart))

        var value = settings(minutes: 3)
        value.priority = .smart
        value.smartPlaylistID = smartID
        value.onlySmartPlaylist = true
        XCTAssertNotNil(model.create(name: "Space", settings: value))
        XCTAssertEqual(titles, ["Mars"])

        let entry = try XCTUnwrap(player.chapterPlaylists.candidates(for: episode.id, player: player)
            .first(where: { $0.chapter.id == chapters[2].id })?.makeEntry())
        var sharedPlaylist = ChapterPlaylist(name: "Shared")
        sharedPlaylist.entries = [entry]
        let shared = try SharedChapterPlaylist(playlist: sharedPlaylist, tracks: [episode.id: episode])
        let destination = try XCTUnwrap(player.chapterPlaylists.create(name: "Shared Destination"))
        let pending = PendingChapterPlaylistImport(
            playlistID: destination,
            playlistName: "Shared Destination",
            shared: shared,
            pendingChapters: [0],
            anchors: [],
            episodeLinks: [PendingEpisodeLink(episode: 0, trackID: episode.id, offset: 0)],
            skipDuplicates: true,
            restorePosition: false,
            initialCheckpoint: nil
        )
        var saved = player.chapterPlaylists.saved
        saved.pendingImports = [pending]
        XCTAssertTrue(player.chapterPlaylists.commit(saved))

        value = settings(minutes: 2)
        value.priority = .shared
        XCTAssertNotNil(model.create(name: "Shared", settings: value))
        XCTAssertEqual(titles, ["Questions"])
        XCTAssertEqual(model.state.selected?.items.first?.isShared, true)

        value.smartPlaylistID = UUID()
        XCTAssertNil(model.create(name: "Missing Smart Playlist", settings: value))
        XCTAssertNotNil(model.errorText)
    }

    func testPinsReplacementRemovalAndUndo() throws {
        XCTAssertNotNil(model.create(name: "Commute", settings: settings(minutes: 3)))
        let first = try XCTUnwrap(model.state.selected?.items.first)
        let second = try XCTUnwrap(model.state.selected?.items.last)
        XCTAssertTrue(model.togglePin(first.id))
        XCTAssertFalse(model.replace(first.id))
        XCTAssertTrue(model.replace(second.id))
        XCTAssertEqual(titles, ["Sponsor", "Questions"])
        XCTAssertTrue(model.rebuild())
        XCTAssertEqual(model.state.selected?.items.first?.id, first.id)
        XCTAssertFalse(titles.contains("Interview"))

        let replacement = try XCTUnwrap(model.state.selected?.items.last)
        XCTAssertTrue(model.remove(replacement.id))
        XCTAssertEqual(titles, ["Sponsor"])
        XCTAssertTrue(model.undo())
        XCTAssertEqual(titles, ["Sponsor", "Questions"])

        var short = settings(minutes: 1)
        short.priority = .library
        let pinned = try XCTUnwrap(model.state.selected?.items.last)
        XCTAssertTrue(model.togglePin(pinned.id))
        XCTAssertFalse(model.update(name: "Commute", settings: short, notes: "", rebuild: true))
        XCTAssertEqual(model.state.selected?.settings.minutes, 3)
    }

    func testFiltersGroupingAndManualAdditions() throws {
        var value = settings(minutes: 10)
        value.excludedWords = "sponsor, moon"
        value.maximumPerEpisode = 1
        XCTAssertNotNil(model.create(name: "Filtered", settings: value))
        XCTAssertEqual(titles, ["Interview", "Mars"])

        let questions = SmartChapterKey(trackID: episode.id, chapterID: chapters[2].id)
        XCTAssertFalse(model.add(questions))

        value.maximumPerEpisode = 0
        value.groupEpisodes = true
        value.priority = .shortest
        XCTAssertTrue(model.update(name: "Filtered", settings: value, notes: "Morning", rebuild: true))
        let routine = try XCTUnwrap(model.state.selected)
        XCTAssertEqual(routine.notes, "Morning")
        XCTAssertFalse(routine.items.contains(where: { $0.title == "Sponsor" || $0.title == "Moon" }))

        let first = try XCTUnwrap(routine.items.first)
        XCTAssertTrue(model.move(first.id, by: 1))
        XCTAssertEqual(model.state.selected?.items[1].id, first.id)
        XCTAssertTrue(model.remove(first.id))
        XCTAssertTrue(model.add(first.key))
        XCTAssertEqual(model.state.selected?.items.last?.pinned, true)
    }

    func testPlaybackResumeAndBreakSettings() throws {
        var value = settings(minutes: 3, rate: 1.5)
        value.breakSeconds = 10
        XCTAssertNotNil(model.create(name: "Workout", settings: value))
        XCTAssertTrue(model.play())
        let playlists = player.chapterPlaylists
        XCTAssertTrue(playlists.isActive)
        XCTAssertEqual(engine.rate, 1.5, accuracy: 0.001)
        XCTAssertEqual(playlists.activePlaylist?.timedBreakSeconds, 10)
        XCTAssertEqual(model.state.selected?.playCount, 1)

        engine.currentTime = 20
        playlists.stop()
        XCTAssertTrue(model.canResumeSelected)
        XCTAssertTrue(model.resume())
        XCTAssertEqual(engine.currentTime, 20, accuracy: 0.001)
        playlists.stop()

        let second = try XCTUnwrap(model.state.selected?.items.last)
        XCTAssertTrue(model.play(from: second.id))
        XCTAssertEqual(player.chapterPlaylists.activeEntry?.title, second.title)
    }

    func testUnavailableAndChangedChapters() throws {
        XCTAssertNotNil(model.create(name: "Focus", settings: settings(minutes: 3)))
        try FileManager.default.removeItem(at: episode.url)
        XCTAssertFalse(model.play())
        XCTAssertFalse(player.chapterPlaylists.isActive)
        XCTAssertEqual(model.state.selected?.playCount, 0)

        try Data([1, 2, 3]).write(to: episode.url)
        engine.missingURLs.insert(episode.url)
        engine.missingURLs.insert(other.url)
        let before = player.chapterPlaylists.saved
        XCTAssertFalse(model.play())
        XCTAssertEqual(player.chapterPlaylists.saved.playlists, before.playlists)
        XCTAssertEqual(model.state.selected?.playCount, 0)
        engine.missingURLs = []

        let editor = player.chapterPlaylists.timelineEditor
        editor.connect(player: player)
        XCTAssertTrue(editor.selectTrack(episode.id))
        XCTAssertTrue(editor.update(chapters[1].id, title: "Interview", time: 90))
        XCTAssertTrue(editor.apply())
        XCTAssertFalse(model.play())
        XCTAssertTrue(model.removeUnavailable())
        XCTAssertEqual(titles, ["Sponsor"])

        XCTAssertTrue(model.update(name: "Focus", settings: settings(minutes: 8), notes: "", rebuild: true))
        XCTAssertTrue(model.rebuild())
        try FileManager.default.removeItem(at: episode.url)
        XCTAssertTrue(model.play(skipUnavailable: true))
        XCTAssertEqual(player.currentTrack?.id, other.id)
    }

    func testPersistenceDuplicationDeletionAndRecovery() throws {
        var value = ListeningRoutineActivity.focus.defaultSettings
        value.weekdays = [1, 2, 3, 4, 5, 6, 7]
        XCTAssertNotNil(model.create(name: "Focus", settings: value))
        XCTAssertEqual(model.today.count, 1)
        XCTAssertNil(model.create(name: "focus", settings: value))

        let restored = ListeningRoutineModel()
        restored.attach(StudyFileStore<ListeningRoutineState>(fileURL: url))
        XCTAssertEqual(restored.state, model.state)

        let copy = try XCTUnwrap(model.duplicateSelected())
        XCTAssertEqual(model.state.selected?.id, copy)
        XCTAssertTrue(model.deleteSelected())
        XCTAssertTrue(model.undoDelete())
        XCTAssertEqual(model.state.selected?.id, copy)

        let before = model.state
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        XCTAssertFalse(model.rebuild())
        XCTAssertEqual(model.state, before)

        try FileManager.default.removeItem(at: url)
        try Data("broken".utf8).write(to: url)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.play())
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertNil(model.state.selected)
        XCTAssertEqual(try Data(contentsOf: url.appendingPathExtension("corrupt")), Data("broken".utf8))
    }

    func testInvalidSettingsAreRejected() {
        var value = settings()
        value.minutes = .nan
        XCTAssertNil(model.create(name: "Invalid", settings: value))
        value = settings()
        value.rate = 3
        XCTAssertNil(model.create(name: "Invalid", settings: value))
        value = settings()
        value.onlySmartPlaylist = true
        XCTAssertNil(model.create(name: "Invalid", settings: value))
        XCTAssertTrue(model.state.routines.isEmpty)
    }

    func testFailedRestartPreservesPlaylistOrderAndPreviousCheckpoint() throws {
        XCTAssertNotNil(model.create(name: "Ordered", settings: settings(minutes: 3)))
        XCTAssertTrue(model.play())
        let playlists = player.chapterPlaylists
        engine.currentTime = 15
        playlists.stop()

        var next = playlists.saved
        next.playlists.append(ChapterPlaylist(name: "Later Playlist"))
        XCTAssertTrue(playlists.commit(next))
        let before = playlists.saved
        let routineBefore = try XCTUnwrap(model.state.selected)

        engine.missingURLs.insert(episode.url)
        engine.missingURLs.insert(other.url)
        XCTAssertFalse(model.play())
        XCTAssertEqual(playlists.saved.playlists, before.playlists)
        XCTAssertEqual(playlists.saved.selectedID, before.selectedID)
        XCTAssertEqual(model.state.selected, routineBefore)
    }

    func testTrimmingAccountsForBreaksAndPinnedChapters() throws {
        let track = episode.id
        func candidate(_ title: String, _ start: Double, _ end: Double, _ order: Int) -> ListeningRoutineCandidate {
            ListeningRoutineCandidate(item: SmartChapterItem(
                key: SmartChapterKey(trackID: track, chapterID: UUID()),
                title: title, episodeTitle: "Episode", start: start, end: end, order: order
            ))
        }
        var value = settings(minutes: 1)
        value.allowTrimming = true
        value.breakSeconds = 10
        var pinned = ListeningRoutineItem(candidate: candidate("Pinned", 0, 15, 0), resume: false)
        pinned.pinned = true
        var routine = ListeningRoutine(name: "Trim", settings: value)
        routine.items = [pinned]
        let built = try ListeningRoutineBuilder.build(routine, candidates: [
            candidate("Long", 40, 140, 1)
        ])
        XCTAssertEqual(built.items.map { $0.title }, ["Pinned", "Long"])
        XCTAssertEqual(built.items.first, pinned)
        XCTAssertEqual(built.items.last?.start, 40)
        XCTAssertEqual(built.items.last?.end, 75)
        XCTAssertEqual(built.listeningDuration, 60, accuracy: 0.001)

        routine.settings.breakSeconds = 30
        let short = try ListeningRoutineBuilder.build(routine, candidates: [
            candidate("Long", 40, 140, 1)
        ])
        XCTAssertEqual(short.items, [pinned])
    }

    func testManualResumeAndNavigationCancelPreviousTimedBreak() async throws {
        var value = settings(minutes: 6)
        value.breakSeconds = 0.1
        XCTAssertNotNil(model.create(name: "Breaks", settings: value))
        XCTAssertTrue(model.play())
        let playlists = player.chapterPlaylists
        engine.currentTime = 60
        playlists.check()
        XCTAssertTrue(playlists.isWaiting)

        playlists.togglePause()
        XCTAssertFalse(playlists.isWaiting)
        XCTAssertTrue(player.isPlaying)
        playlists.togglePause()
        XCTAssertFalse(player.isPlaying)

        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertFalse(player.isPlaying)
        XCTAssertFalse(playlists.isWaiting)

        playlists.togglePause()
        engine.currentTime = 180
        playlists.check()
        XCTAssertTrue(playlists.isWaiting)
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertFalse(playlists.isWaiting)
        XCTAssertTrue(player.isPlaying)
    }
}
