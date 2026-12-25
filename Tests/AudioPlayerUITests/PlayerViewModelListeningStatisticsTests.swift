import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelListeningStatisticsTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var episode: AudioTrack!
    private var otherEpisode: AudioTrack!
    private var song: AudioTrack!
    private var store: InMemoryLibraryStore!
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    private var now = Date(timeIntervalSince1970: 0)

    override func setUp() async throws {
        engine = StubAudioEngine()
        episode = AudioTrack(url: URL(fileURLWithPath: "/lib/daily-1.m4a"), title: "Daily 1", album: "Daily Show", duration: 600, kind: .podcast)
        otherEpisode = AudioTrack(url: URL(fileURLWithPath: "/lib/daily-2.m4a"), title: "Daily 2", album: "Daily Show", duration: 600, kind: .podcast)
        song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.mp3"), title: "Song", artist: "Band", duration: 300, kind: .music)
        store = InMemoryLibraryStore()
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 12))!
    }

    private func makeModel(queue: [AudioTrack]? = nil) -> PlayerViewModel {
        let tracks = queue ?? [episode, otherEpisode, song]
        let controller = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: tracks.first?.id),
            engine: engine
        )
        controller.analyzesSilenceOnLoad = false
        let model = PlayerViewModel(library: [episode, otherEpisode, song], controller: controller, libraryStore: store)
        model.statisticsCalendar = calendar
        model.currentDate = { [unowned self] in self.now }
        return model
    }

    private func listen(_ model: PlayerViewModel, seconds: TimeInterval, step: TimeInterval = 0.25) {
        var remaining = seconds
        while remaining > 0.0001 {
            let chunk = min(step, remaining)
            model.refreshPlaybackProgress(elapsed: chunk)
            remaining -= chunk
        }
    }

    func testStatisticsStartEmptyWithPrompt() {
        let model = makeModel()
        XCTAssertFalse(model.hasListeningStatistics)
        XCTAssertEqual(model.listeningStatisticsEmptyText, "Play something to start tracking your listening")
        XCTAssertEqual(model.totalListenedText, "0 min")
        XCTAssertEqual(model.currentListeningStreakText, "0 days")
        XCTAssertFalse(model.canClearListeningStatistics)
        XCTAssertFalse(model.clearListeningStatistics())
        XCTAssertEqual(model.lastSevenDaysListening.count, 7)
    }

    func testPlayingAccumulatesListeningTimeForTodayAndShow() {
        let model = makeModel()
        XCTAssertTrue(model.playFromLibrary(trackID: episode.id))
        listen(model, seconds: 120)
        XCTAssertEqual(model.listenedTodaySeconds, 120, accuracy: 0.001)
        XCTAssertEqual(model.totalListenedSeconds, 120, accuracy: 0.001)
        XCTAssertEqual(model.listenedTodayText, "2 min")
        XCTAssertEqual(model.topListenedShows.map(\.showName), ["Daily Show"])
        XCTAssertEqual(model.currentListeningStreak, 1)
        XCTAssertNil(model.listeningStatisticsEmptyText)
    }

    func testPausedPlaybackDoesNotAccumulateTime() {
        let model = makeModel()
        model.playFromLibrary(trackID: episode.id)
        listen(model, seconds: 10)
        model.togglePlayPause()
        XCTAssertFalse(model.isPlaying)
        listen(model, seconds: 30)
        XCTAssertEqual(model.totalListenedSeconds, 10, accuracy: 0.001)
    }

    func testSynchronizePlaybackAlsoCountsListeningTime() {
        let model = makeModel()
        model.playFromLibrary(trackID: episode.id)
        for _ in 0..<4 {
            model.synchronizePlayback(elapsed: 15)
        }
        XCTAssertEqual(model.totalListenedSeconds, 60, accuracy: 0.001)
        XCTAssertEqual(model.totalListenedText, "1 min")
    }

    func testInvalidElapsedValuesAreIgnored() {
        let model = makeModel()
        model.playFromLibrary(trackID: episode.id)
        model.refreshPlaybackProgress(elapsed: -5)
        model.refreshPlaybackProgress(elapsed: .nan)
        model.refreshPlaybackProgress(elapsed: 0)
        XCTAssertEqual(model.totalListenedSeconds, 0)
    }

    func testListeningTimeIsSavedAfterTenSecondsAndWhenPaused() {
        let model = makeModel()
        model.playFromLibrary(trackID: episode.id)
        listen(model, seconds: 5)
        XCTAssertEqual(store.loadListeningStatistics(), .empty)
        listen(model, seconds: 6)
        XCTAssertEqual(model.totalListenedSeconds, 11, accuracy: 0.001)
        XCTAssertEqual(ListeningStatisticsLog.totalListenedSeconds(in: store.loadListeningStatistics()), 10, accuracy: 0.001)
        listen(model, seconds: 3)
        XCTAssertEqual(ListeningStatisticsLog.totalListenedSeconds(in: store.loadListeningStatistics()), 10, accuracy: 0.001)
        model.togglePlayPause()
        XCTAssertEqual(ListeningStatisticsLog.totalListenedSeconds(in: store.loadListeningStatistics()), 14, accuracy: 0.001)
    }

    func testFlushSavesPendingListeningTime() {
        let model = makeModel()
        model.playFromLibrary(trackID: episode.id)
        listen(model, seconds: 4)
        model.flushListeningStatistics()
        XCTAssertEqual(ListeningStatisticsLog.totalListenedSeconds(in: store.loadListeningStatistics()), 4, accuracy: 0.001)
    }

    func testStatisticsAreRestoredByNewViewModel() {
        let model = makeModel()
        model.playFromLibrary(trackID: episode.id)
        listen(model, seconds: 90)
        model.flushListeningStatistics()

        let restored = makeModel()
        XCTAssertEqual(restored.totalListenedSeconds, 90, accuracy: 0.001)
        XCTAssertEqual(restored.topListenedShows.first?.showName, "Daily Show")
    }

    func testFinishingTrackCountsCompletedEpisodeOnce() {
        let model = makeModel()
        model.playFromLibrary(trackID: episode.id)
        model.controller.trackDidFinish()
        model.refreshPlaybackProgress(elapsed: 0.25)
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(model.completedEpisodeCount, 1)
        XCTAssertEqual(model.completedEpisodeText, "1 episode")
        XCTAssertEqual(model.uniqueCompletedTrackCount, 1)
        XCTAssertEqual(store.loadListeningStatistics().completedTrackIDs, [episode.id])
    }

    func testListeningAcrossDaysBuildsStreakAndWeekChart() {
        let model = makeModel()
        model.playFromLibrary(trackID: episode.id)
        now = calendar.date(byAdding: .day, value: -2, to: now)!
        listen(model, seconds: 60)
        now = calendar.date(byAdding: .day, value: 1, to: now)!
        listen(model, seconds: 120)
        now = calendar.date(byAdding: .day, value: 1, to: now)!
        listen(model, seconds: 30)

        XCTAssertEqual(model.currentListeningStreak, 3)
        XCTAssertEqual(model.longestListeningStreak, 3)
        XCTAssertEqual(model.activeListeningDayCount, 3)
        XCTAssertEqual(model.listenedLastSevenDaysSeconds, 210, accuracy: 0.001)
        XCTAssertEqual(model.listenedTodaySeconds, 30, accuracy: 0.001)
        let week = model.lastSevenDaysListening
        XCTAssertEqual(week.suffix(3).map { Int($0.listenedSeconds.rounded()) }, [60, 120, 30])
        XCTAssertEqual(model.lastSevenDaysFraction(for: week[week.count - 2]), 1, accuracy: 0.001)
        XCTAssertEqual(model.lastSevenDaysFraction(for: week[week.count - 1]), 0.25, accuracy: 0.001)
        XCTAssertEqual(model.weekdayLabel(for: week[week.count - 1]), "Fri")
    }

    func testTracksWithoutShowAreCountedInTotalsOnly() {
        let unknown = AudioTrack(url: URL(fileURLWithPath: "/lib/unknown.mp3"), title: "Unknown", duration: 300)
        let model = makeModel(queue: [unknown])
        model.addToLibrary(unknown)
        XCTAssertTrue(model.playFromLibrary(trackID: unknown.id))
        listen(model, seconds: 20)
        XCTAssertEqual(model.totalListenedSeconds, 20, accuracy: 0.001)
        XCTAssertTrue(model.topListenedShows.isEmpty)
    }

    func testClearStatisticsRemovesEverythingAndPersists() {
        let model = makeModel()
        model.playFromLibrary(trackID: episode.id)
        listen(model, seconds: 45)
        model.controller.trackDidFinish()
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertTrue(model.canClearListeningStatistics)
        XCTAssertTrue(model.clearListeningStatistics())
        XCTAssertFalse(model.hasListeningStatistics)
        XCTAssertEqual(model.totalListenedSeconds, 0)
        XCTAssertEqual(model.completedEpisodeCount, 0)
        XCTAssertEqual(store.loadListeningStatistics(), .empty)
        XCTAssertFalse(model.clearListeningStatistics())
    }

    func testSummaryTextCombinesTotalFinishedAndStreak() {
        let model = makeModel()
        model.playFromLibrary(trackID: episode.id)
        listen(model, seconds: 3600 + 300)
        model.controller.trackDidFinish()
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(model.listeningStatisticsSummaryText, "1 hr 5 min listened, 1 episode finished, 1 day streak")
        XCTAssertEqual(model.showListeningDetailText(for: model.topListenedShows[0]), "1 hr 5 min, 1 episode finished")
    }

    func testQuittingWhileStillPlayingKeepsListeningTimeUnderTenSeconds() {
        let model = makeModel()
        model.playFromLibrary(trackID: episode.id)
        listen(model, seconds: 6)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(store.loadListeningStatistics(), .empty)

        model.flushListeningStatistics()

        let restored = makeModel()
        XCTAssertEqual(restored.totalListenedSeconds, 6, accuracy: 0.001)
        XCTAssertEqual(restored.topListenedShows.first?.showName, "Daily Show")
    }

    func testFlushAfterQuitSaveDoesNotDoubleCountContinuedListening() {
        let model = makeModel()
        model.playFromLibrary(trackID: episode.id)
        listen(model, seconds: 6)
        model.flushListeningStatistics()
        model.flushListeningStatistics()
        listen(model, seconds: 3)
        model.flushListeningStatistics()

        XCTAssertEqual(model.totalListenedSeconds, 9, accuracy: 0.001)
        XCTAssertEqual(ListeningStatisticsLog.totalListenedSeconds(in: store.loadListeningStatistics()), 9, accuracy: 0.001)
    }
}
