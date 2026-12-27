import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ChapterInsightsTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var episode: AudioTrack!
    private var other: AudioTrack!
    private var first: Chapter!
    private var second: Chapter!
    private var insights: ChapterInsightsModel!
    private var clock = Date(timeIntervalSince1970: 1_800_000_000)
    private var calendar = Calendar(identifier: .gregorian)

    private var url: URL { directory.appendingPathComponent("insights.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("chapter-insights-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        episode = AudioTrack(url: directory.appendingPathComponent("one.mp3"), title: "One, Episode", duration: 100, kind: .podcast)
        other = AudioTrack(url: directory.appendingPathComponent("two.mp3"), title: "Two", duration: 100, kind: .podcast)
        first = Chapter(trackID: episode.id, title: "First", startTime: 0)
        second = Chapter(trackID: episode.id, title: "Second", startTime: 20)
        engine = StubAudioEngine()
        player = PlayerViewModel(
            library: [episode, other],
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: engine),
            chapters: [
                first, second,
                Chapter(trackID: other.id, title: "Other Chapter", startTime: 0)
            ]
        )
        player.chapterPlaylists.automaticMonitoring = false
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        calendar.firstWeekday = 2
        insights = makeInsights()
    }

    override func tearDown() async throws {
        player.chapterPlaylists.stop()
        insights = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeInsights() -> ChapterInsightsModel {
        let model = ChapterInsightsModel(
            now: { [weak self] in self?.clock ?? Date(timeIntervalSince1970: 0) },
            calendar: calendar
        )
        model.attach(StudyFileStore<ChapterInsightsState>(fileURL: url))
        model.connect(player: player)
        return model
    }

    private func listen(_ seconds: Int, rate: Float = 1) {
        player.controller.setRate(rate)
        insights.sample()
        for _ in 0..<seconds {
            clock = clock.addingTimeInterval(1)
            engine.currentTime += Double(rate)
            insights.sample()
        }
    }

    func testRecordingSplitsChaptersAndAccountsForPlaybackSpeed() throws {
        XCTAssertTrue(player.playFromLibrary(trackID: episode.id))
        XCTAssertTrue(player.seek(to: 10))
        listen(15, rate: 2)

        let summary = insights.summary
        XCTAssertEqual(summary.chapters.map { $0.title }, ["First", "Second"])
        XCTAssertEqual(summary.audioSeconds, 30, accuracy: 0.001)
        XCTAssertEqual(summary.listeningSeconds, 15, accuracy: 0.001)
        let firstChapter = try XCTUnwrap(summary.chapters.first)
        XCTAssertEqual(firstChapter.coverage, 0.5, accuracy: 0.001)
        XCTAssertFalse(firstChapter.completed)
        XCTAssertEqual(summary.chapters[1].coverage, 0.25, accuracy: 0.001)
    }

    func testSeekingPausingAndRepeatingDoNotInflateCompletion() throws {
        XCTAssertTrue(player.playFromLibrary(trackID: episode.id))
        listen(10)
        XCTAssertTrue(player.seek(to: 90))
        insights.sample()
        XCTAssertEqual(insights.summary.audioSeconds, 10, accuracy: 0.001)

        XCTAssertTrue(player.controller.pause())
        insights.sample()
        clock = clock.addingTimeInterval(5)
        insights.sample()
        XCTAssertEqual(insights.summary.audioSeconds, 10, accuracy: 0.001)

        XCTAssertTrue(player.seek(to: 0))
        XCTAssertTrue(player.controller.play())
        listen(10)
        var chapter = try XCTUnwrap(insights.summary.chapters.first)
        XCTAssertEqual(chapter.coverage, 0.5, accuracy: 0.001)
        XCTAssertEqual(insights.summary.audioSeconds, 20, accuracy: 0.001)

        listen(10)
        chapter = try XCTUnwrap(insights.summary.chapters.first)
        XCTAssertTrue(chapter.completed)
        XCTAssertEqual(insights.summary.completedChapters, 1)
    }

    func testChapterPlaylistListeningIsSeparatedFromRegularListening() throws {
        let candidates = player.chapterPlaylists.candidates(for: episode.id, player: player)
        let playlistID = try XCTUnwrap(player.chapterPlaylists.create(name: "Morning", candidates: candidates))
        XCTAssertTrue(player.chapterPlaylists.start(player: player, playlistID: playlistID))
        listen(20)
        player.chapterPlaylists.stop()

        XCTAssertTrue(player.playFromLibrary(trackID: other.id))
        insights.sample()
        listen(5)

        XCTAssertEqual(insights.summary.playlists.count, 1)
        XCTAssertEqual(insights.summary.playlists.first?.name, "Morning")
        XCTAssertEqual(insights.summary.playlists.first?.completedChapters, 1)

        XCTAssertTrue(insights.setSource(.playlists))
        XCTAssertEqual(insights.summary.listeningSeconds, 20, accuracy: 0.001)
        XCTAssertTrue(insights.setSource(.library))
        XCTAssertEqual(insights.summary.chapters.map { $0.title }, ["Other Chapter"])
        XCTAssertTrue(insights.summary.playlists.isEmpty)

        XCTAssertTrue(insights.setSource(.all))
        XCTAssertTrue(insights.setTrackFilter(episode.id))
        XCTAssertEqual(insights.summary.episodes.map { $0.id }, [episode.id])
    }

    func testPeriodsCustomRangesAndWeeklyGoals() throws {
        XCTAssertTrue(player.playFromLibrary(trackID: episode.id))
        listen(20)
        clock = calendar.date(byAdding: .day, value: -1, to: clock) ?? clock
        let earlier = clock
        XCTAssertTrue(player.seek(to: 20))
        insights.sample()
        listen(5)

        clock = earlier.addingTimeInterval(10 * 86_400)
        XCTAssertTrue(player.playFromLibrary(trackID: other.id))
        insights.sample()
        listen(4)

        XCTAssertTrue(insights.setPeriod(.today))
        XCTAssertEqual(insights.summary.listeningSeconds, 4, accuracy: 0.001)
        XCTAssertTrue(insights.setPeriod(.sevenDays))
        XCTAssertEqual(insights.summary.days.count, 7)
        XCTAssertEqual(insights.summary.listeningSeconds, 4, accuracy: 0.001)
        XCTAssertTrue(insights.setPeriod(.thirtyDays))
        XCTAssertEqual(insights.summary.listeningSeconds, 29, accuracy: 0.001)

        XCTAssertTrue(insights.setCustomRange(start: earlier, end: earlier))
        XCTAssertEqual(insights.summary.listeningSeconds, 5, accuracy: 0.001)
        XCTAssertFalse(insights.setCustomRange(start: clock, end: earlier))
        XCTAssertEqual(insights.state.customStart, calendar.startOfDay(for: earlier))

        XCTAssertTrue(insights.setPeriod(.allTime))
        XCTAssertEqual(insights.summary.listeningSeconds, 29, accuracy: 0.001)
        XCTAssertEqual(insights.summary.weeklyListeningSeconds, 4, accuracy: 0.001)
    }

    func testGoalsFiltersAndHistoryPersistAfterRestart() throws {
        XCTAssertTrue(player.playFromLibrary(trackID: episode.id))
        listen(3)
        XCTAssertTrue(insights.setGoals(minutes: "60", chapters: "4", thresholdPercent: 80))
        XCTAssertTrue(insights.setTrackFilter(episode.id))
        XCTAssertTrue(insights.setPeriod(.thirtyDays))

        XCTAssertFalse(insights.setGoals(minutes: "0", chapters: "4", thresholdPercent: 80))
        XCTAssertFalse(insights.setGoals(minutes: "30", chapters: "abc", thresholdPercent: 80))
        XCTAssertFalse(insights.setGoals(minutes: "30", chapters: "4", thresholdPercent: 20))

        let restored = makeInsights()
        XCTAssertEqual(restored.state.weeklyMinutesGoal, 60)
        XCTAssertEqual(restored.state.weeklyChaptersGoal, 4)
        XCTAssertEqual(restored.state.completionThreshold, 0.8, accuracy: 0.001)
        XCTAssertEqual(restored.state.trackFilter, episode.id)
        XCTAssertEqual(restored.state.period, .thirtyDays)
        XCTAssertEqual(restored.summary.listeningSeconds, 3, accuracy: 0.001)
    }

    func testPausingRecordingAndClearingHistoryKeepGoals() throws {
        XCTAssertTrue(insights.setGoals(minutes: "45", chapters: "3", thresholdPercent: 90))
        XCTAssertTrue(player.playFromLibrary(trackID: episode.id))
        listen(3)
        XCTAssertTrue(insights.setRecordingEnabled(false))
        listen(3)
        XCTAssertEqual(insights.summary.listeningSeconds, 3, accuracy: 0.001)

        XCTAssertTrue(insights.setRecordingEnabled(true))
        listen(2)
        XCTAssertEqual(insights.summary.listeningSeconds, 5, accuracy: 0.001)

        XCTAssertTrue(player.playFromLibrary(trackID: other.id))
        insights.sample()
        listen(2)
        XCTAssertTrue(insights.removeEpisodeHistory(other.id))
        XCTAssertEqual(insights.summary.episodes.map { $0.id }, [episode.id])

        XCTAssertTrue(insights.clearHistory())
        XCTAssertTrue(insights.state.records.isEmpty)
        XCTAssertEqual(insights.state.weeklyMinutesGoal, 45)
        XCTAssertTrue(makeInsights().state.records.isEmpty)
    }

    func testCreatePlaylistFromUnfinishedChaptersAndContinueListening() throws {
        XCTAssertTrue(player.playFromLibrary(trackID: episode.id))
        listen(25)

        let id = try XCTUnwrap(insights.createUnfinishedPlaylist())
        let playlist = try XCTUnwrap(player.chapterPlaylists.saved.playlists.first { $0.id == id })
        XCTAssertEqual(playlist.entries.map { $0.title }, ["Second"])

        let allID = try XCTUnwrap(insights.createUnfinishedPlaylist(includeUnheard: true))
        let all = try XCTUnwrap(player.chapterPlaylists.saved.playlists.first { $0.id == allID })
        XCTAssertEqual(all.entries.map { $0.title }, ["Second", "Other Chapter"])
        XCTAssertNotEqual(all.name, playlist.name)

        let chapter = try XCTUnwrap(insights.summary.chapters.first { $0.chapterID == second.id })
        XCTAssertTrue(insights.continueListening(chapter))
        XCTAssertEqual(player.currentTrack?.id, episode.id)
        XCTAssertEqual(player.currentTime, 25, accuracy: 0.001)

        XCTAssertTrue(player.stop())
        XCTAssertTrue(player.playFromLibrary(trackID: other.id))
        XCTAssertTrue(player.stop())
        XCTAssertTrue(player.removeFromLibrary(trackID: episode.id))
        XCTAssertNil(insights.createUnfinishedPlaylist())
        XCTAssertEqual(insights.errorText, "The unfinished chapters are no longer available in your library")
    }

    func testCSVExportEscapesValuesAndReportsFailures() throws {
        let output = directory.appendingPathComponent("export.csv")
        XCTAssertFalse(insights.exportCSV(to: output))
        XCTAssertTrue(player.playFromLibrary(trackID: episode.id))
        listen(20)
        XCTAssertTrue(insights.exportCSV(to: output))
        let text = try String(contentsOf: output, encoding: .utf8)
        XCTAssertTrue(text.contains("\"One, Episode\",\"First\",0.0,20.0,20.0,100,Yes"))

        XCTAssertTrue(insights.flush())
        XCTAssertFalse(insights.exportCSV(to: url))
        let blocked = directory.appendingPathComponent("blocked")
        try Data().write(to: blocked)
        XCTAssertFalse(insights.exportCSV(to: blocked.appendingPathComponent("file.csv")))
        XCTAssertNotNil(insights.errorText)
    }

    func testFailedSaveRetainsHistoryAndCorruptFileCanBeRecovered() throws {
        XCTAssertTrue(player.playFromLibrary(trackID: episode.id))
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        listen(2)
        XCTAssertFalse(insights.flush())
        XCTAssertTrue(insights.hasUnsavedChanges)
        XCTAssertEqual(insights.summary.listeningSeconds, 2, accuracy: 0.001)

        try FileManager.default.removeItem(at: url)
        XCTAssertTrue(insights.flush())
        XCTAssertFalse(insights.hasUnsavedChanges)

        try Data("broken".utf8).write(to: url)
        let store = StudyFileStore<ChapterInsightsState>(fileURL: url)
        insights.attach(store)
        XCTAssertTrue(insights.loadFailed)
        listen(2)
        XCTAssertTrue(insights.state.records.isEmpty)
        XCTAssertFalse(insights.setPeriod(.today))

        XCTAssertTrue(insights.recoverUnreadableHistory())
        XCTAssertEqual(try String(contentsOf: store.backupURL, encoding: .utf8), "broken")
        XCTAssertFalse(insights.loadFailed)
    }

    func testEpisodeWithoutChaptersIsRecordedAsWholeEpisode() throws {
        let plain = AudioTrack(url: directory.appendingPathComponent("plain.mp3"), title: "Plain", duration: 100, kind: .podcast)
        player.addToLibrary(plain)
        XCTAssertTrue(player.playFromLibrary(trackID: plain.id))
        listen(4)
        XCTAssertEqual(insights.summary.chapters.map { $0.title }, ["Entire Episode"])
        XCTAssertEqual(insights.summary.chapters.first?.coverage ?? 0, 0.04, accuracy: 0.001)
    }

    func testInterruptedRestoreRecoveryDoesNotWriteStaleListeningData() throws {
        let playlists = player.chapterPlaylists
        let root = directory.appendingPathComponent("chapter-playlists.json")
        playlists.attach(StudyFileStore<ChapterPlaylistState>(fileURL: root))
        let shared = playlists.insights
        shared.connect(player: player)
        playlists.libraryBackup.connect(player: player)

        var original = ChapterInsightsState()
        original.weeklyMinutesGoal = 90
        let insightsURL = LibraryBackupSection.insights.url(playlistURL: root)
        try StudyFileStore<ChapterInsightsState>(fileURL: insightsURL).save(original)
        playlists.reloadAfterLibraryBackup([.insights])
        XCTAssertTrue(shared.setGoals(minutes: "90", chapters: String(original.weeklyChaptersGoal), thresholdPercent: original.completionThreshold * 100))
        let originalData = try Data(contentsOf: insightsURL)
        original = shared.state

        XCTAssertTrue(player.playFromLibrary(trackID: episode.id))
        shared.sample()
        Thread.sleep(forTimeInterval: 0.05)
        engine.currentTime += 1
        shared.sample()
        XCTAssertTrue(shared.hasUnsavedChanges)

        let journal = LibraryBackupJournal(
            items: [.init(section: .insights, original: originalData)],
            hiddenTracks: nil
        )
        try FileManager.default.createDirectory(at: LibraryBackupTransaction.directory(for: root), withIntermediateDirectories: true)
        try LibraryBackup.encode(journal).write(to: LibraryBackupTransaction.journalURL(for: root))

        playlists.libraryBackup.recoverInterruptedRestore()
        XCTAssertEqual(try Data(contentsOf: insightsURL), originalData)
        XCTAssertEqual(shared.state, original)
        XCTAssertFalse(shared.hasUnsavedChanges)
        XCTAssertTrue(shared.flush())
        XCTAssertEqual(try Data(contentsOf: insightsURL), originalData)
    }
}
