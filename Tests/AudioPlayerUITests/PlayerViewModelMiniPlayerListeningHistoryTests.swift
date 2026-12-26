import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelMiniPlayerListeningHistoryTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var resumeStore: InMemoryResumePositionStore!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var third: AudioTrack!
    private var model: PlayerViewModel!
    private var clock = Date(timeIntervalSince1970: 2_000_000)

    override func setUp() async throws {
        engine = StubAudioEngine()
        resumeStore = InMemoryResumePositionStore()
        first = AudioTrack(url: URL(fileURLWithPath: "/lib/one.m4a"), title: "Episode 1", artist: "Host", album: "Daily Show", duration: 300, kind: .podcast)
        second = AudioTrack(url: URL(fileURLWithPath: "/lib/two.m4a"), title: "Episode 2", artist: "Host", album: "Daily Show", duration: 300, kind: .podcast)
        third = AudioTrack(url: URL(fileURLWithPath: "/lib/three.m4a"), title: "Morning Run", artist: "Coach", album: "Fitness", duration: 300, kind: .podcast)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [first, second, third]),
            engine: engine,
            resumeStore: resumeStore
        )
        model = PlayerViewModel(library: [first, second, third], controller: controller)
        model.currentDate = { [unowned self] in self.clock }
    }

    private func listen(_ track: AudioTrack, until time: TimeInterval, advanceMinutes: Double = 0) {
        clock = clock.addingTimeInterval(advanceMinutes * 60)
        XCTAssertTrue(model.playFromLibrary(trackID: track.id))
        XCTAssertTrue(model.seek(to: time))
    }

    private func row(_ track: AudioTrack) -> MiniPlayerHistoryRow? {
        model.miniPlayerHistoryRows.first { $0.trackID == track.id }
    }

    func testHistoryStartsEmptyWithHistoryBadge() {
        XCTAssertTrue(model.miniPlayerHistoryRows.isEmpty)
        XCTAssertEqual(model.miniPlayerHistoryBadgeText, "History")
        XCTAssertEqual(model.miniPlayerHistorySummaryText, "Nothing played yet")
        XCTAssertFalse(model.miniPlayerHistoryCanClear)
        XCTAssertNil(model.miniPlayerHistoryStatusText)
    }

    func testPlayedEpisodesAppearNewestFirstWithShowTitleAndProgress() {
        listen(first, until: 120)
        listen(second, until: 60, advanceMinutes: 5)
        XCTAssertEqual(model.miniPlayerHistoryRows.map(\.trackID), [second.id, first.id])
        guard let firstRow = row(first) else { return XCTFail("missing first") }
        XCTAssertEqual(model.miniPlayerHistoryTitle(firstRow), "Daily Show — Episode 1")
        XCTAssertEqual(model.miniPlayerHistoryProgressText(firstRow), "2:00 of 5:00, 3:00 left")
        XCTAssertEqual(model.miniPlayerHistoryResumeTitle(firstRow), "Resume 2:00")
        XCTAssertEqual(model.miniPlayerHistoryRecencyText(firstRow), "1 play, 5 min ago")
        XCTAssertEqual(firstRow.progress, .inProgress(position: 120))
    }

    func testCurrentEpisodeShowsItsLivePositionAndPlayingAction() {
        listen(first, until: 90)
        guard let current = row(first) else { return XCTFail("missing") }
        XCTAssertTrue(current.isCurrent)
        XCTAssertEqual(model.miniPlayerHistoryResumeTitle(current), "Playing")
        XCTAssertTrue(model.seek(to: 150))
        XCTAssertEqual(row(first)?.progress, .inProgress(position: 150))
    }

    func testUnfinishedFilterHidesEpisodesMarkedPlayed() {
        listen(first, until: 120)
        listen(second, until: 60, advanceMinutes: 1)
        XCTAssertTrue(model.markPlayed(trackID: first.id))
        XCTAssertEqual(row(first)?.progress, .completed)
        XCTAssertEqual(model.miniPlayerHistoryUnfinishedCount, 1)
        XCTAssertTrue(model.selectMiniPlayerHistoryFilter(.unfinished))
        XCTAssertEqual(model.miniPlayerHistoryVisibleRows.map(\.trackID), [second.id])
        XCTAssertEqual(model.miniPlayerHistoryFilterTitle(.all), "All Recent (2)")
        XCTAssertEqual(model.miniPlayerHistoryFilterTitle(.unfinished), "Unfinished (1)")
        XCTAssertFalse(model.selectMiniPlayerHistoryFilter(.unfinished))
    }

    func testSearchNarrowsHistoryByShowName() {
        listen(first, until: 30)
        listen(third, until: 30, advanceMinutes: 1)
        model.miniPlayerHistoryQuery = "fitness"
        XCTAssertEqual(model.miniPlayerHistoryVisibleRows.map(\.trackID), [third.id])
        model.miniPlayerHistoryQuery = "nothing here"
        XCTAssertEqual(model.miniPlayerHistorySummaryText, "No history matches “nothing here”")
    }

    func testBadgeCountsUnfinishedEpisodes() {
        listen(first, until: 120)
        listen(second, until: 60, advanceMinutes: 1)
        XCTAssertEqual(model.miniPlayerHistoryBadgeText, "2")
        XCTAssertTrue(model.miniPlayerHistoryIsHighlighted)
        XCTAssertTrue(model.markPlayed(trackID: first.id))
        XCTAssertTrue(model.markPlayed(trackID: second.id))
        XCTAssertEqual(model.miniPlayerHistoryBadgeText, "2")
        XCTAssertFalse(model.miniPlayerHistoryIsHighlighted)
    }

    func testResumingAnEarlierEpisodeContinuesFromItsSavedPosition() {
        listen(first, until: 120)
        listen(second, until: 30, advanceMinutes: 1)
        XCTAssertEqual(resumeStore.position(for: first.id) ?? -1, 120, accuracy: 0.001)
        XCTAssertTrue(model.resumeMiniPlayerHistoryTrack(first.id))
        XCTAssertEqual(model.currentTrack?.id, first.id)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.currentTime, 120, accuracy: 0.001)
        XCTAssertEqual(model.miniPlayerHistoryStatusText, "Resumed Daily Show — Episode 1 at 2:00")
    }

    func testStartingOverPlaysTheEpisodeFromTheBeginningAndDropsItsSavedPosition() {
        listen(first, until: 120)
        listen(second, until: 30, advanceMinutes: 1)
        guard let firstRow = row(first) else { return XCTFail("missing") }
        XCTAssertTrue(model.canStartOverMiniPlayerHistoryRow(firstRow))
        XCTAssertTrue(model.startOverMiniPlayerHistoryTrack(first.id))
        XCTAssertEqual(model.currentTrack?.id, first.id)
        XCTAssertEqual(model.currentTime, 0, accuracy: 0.001)
        XCTAssertTrue(model.isPlaying)
        XCTAssertNil(resumeStore.position(for: first.id))
        XCTAssertEqual(model.miniPlayerHistoryStatusText, "Started Daily Show — Episode 1 over from 0:00")
    }

    func testResumingTheCurrentEpisodeReportsThatItIsAlreadyPlaying() {
        listen(first, until: 45)
        XCTAssertTrue(model.resumeMiniPlayerHistoryTrack(first.id))
        XCTAssertEqual(model.currentTime, 45, accuracy: 0.001)
        XCTAssertEqual(model.miniPlayerHistoryStatusText, "Daily Show — Episode 1 is already playing")
        XCTAssertFalse(model.resumeMiniPlayerHistoryTrack(UUID()))
    }

    func testRemovingOneEntryUpdatesTheListAndStatus() {
        listen(first, until: 120)
        listen(second, until: 60, advanceMinutes: 1)
        XCTAssertTrue(model.removeMiniPlayerHistoryTrack(first.id))
        XCTAssertEqual(model.miniPlayerHistoryRows.map(\.trackID), [second.id])
        XCTAssertFalse(model.isInListeningHistory(first.id))
        XCTAssertEqual(model.miniPlayerHistoryStatusText, "Removed Daily Show — Episode 1 from history")
        XCTAssertFalse(model.removeMiniPlayerHistoryTrack(first.id))
    }

    func testClearingHistoryEmptiesTheListAndReportsTheCount() {
        listen(first, until: 120)
        listen(second, until: 60, advanceMinutes: 1)
        XCTAssertEqual(model.clearMiniPlayerHistory(), 2)
        XCTAssertTrue(model.miniPlayerHistoryRows.isEmpty)
        XCTAssertEqual(model.miniPlayerHistoryStatusText, "Cleared 2 entries from history")
        XCTAssertEqual(model.clearMiniPlayerHistory(), 0)
    }

    func testStatusClearsWhenSwitchingTracksOrWhenHistoryChangesElsewhere() {
        listen(first, until: 120)
        listen(second, until: 60, advanceMinutes: 1)
        XCTAssertTrue(model.removeMiniPlayerHistoryTrack(first.id))
        XCTAssertNotNil(model.miniPlayerHistoryStatusText)
        listen(third, until: 10, advanceMinutes: 1)
        XCTAssertNil(model.miniPlayerHistoryStatusText)
        XCTAssertTrue(model.removeMiniPlayerHistoryTrack(second.id))
        XCTAssertNotNil(model.miniPlayerHistoryStatusText)
        XCTAssertTrue(model.removeFromListeningHistory(trackID: third.id))
        XCTAssertNil(model.miniPlayerHistoryStatusText)
    }

    func testDismissingTheStatusHidesIt() {
        listen(first, until: 120)
        XCTAssertEqual(model.clearMiniPlayerHistory(), 1)
        XCTAssertNotNil(model.miniPlayerHistoryStatusText)
        model.dismissMiniPlayerHistoryStatus()
        XCTAssertNil(model.miniPlayerHistoryStatusText)
    }

    func testStoppedCurrentEpisodeShowsItsSavedPositionInsteadOfZero() {
        listen(first, until: 120)
        XCTAssertTrue(model.stop())
        XCTAssertEqual(model.currentTime, 0, accuracy: 0.001)
        XCTAssertEqual(resumeStore.position(for: first.id) ?? -1, 120, accuracy: 0.001)
        guard let current = row(first) else { return XCTFail("missing") }
        XCTAssertTrue(current.isCurrent)
        XCTAssertEqual(current.progress, .inProgress(position: 120))
        XCTAssertEqual(model.miniPlayerHistoryProgressText(current), "2:00 of 5:00, 3:00 left")
        XCTAssertEqual(model.miniPlayerHistoryResumeTitle(current), "Resume 2:00")
        XCTAssertTrue(model.canStartOverMiniPlayerHistoryRow(current))
        XCTAssertEqual(model.miniPlayerHistoryUnfinishedCount, 1)
    }

    func testResumingTheStoppedCurrentEpisodeReturnsToItsSavedPosition() {
        listen(first, until: 120)
        XCTAssertTrue(model.stop())
        XCTAssertTrue(model.resumeMiniPlayerHistoryTrack(first.id))
        XCTAssertEqual(model.currentTrack?.id, first.id)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.currentTime, 120, accuracy: 0.001)
        XCTAssertEqual(model.miniPlayerHistoryStatusText, "Resumed Daily Show — Episode 1 at 2:00")
        XCTAssertEqual(row(first).map(model.miniPlayerHistoryResumeTitle), "Playing")
    }

    func testResumingTheStoppedCurrentEpisodeKeepsTheSavedPositionWithResumeRewind() {
        listen(first, until: 120)
        XCTAssertTrue(model.setResumeRewind(seconds: 15))
        XCTAssertTrue(model.stop())
        XCTAssertTrue(model.resumeMiniPlayerHistoryTrack(first.id))
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.currentTime, 120, accuracy: 0.001)
    }

    func testResumingThePausedCurrentEpisodeContinuesFromWhereItPaused() {
        listen(first, until: 75)
        XCTAssertTrue(model.togglePlayPause())
        XCTAssertFalse(model.isPlaying)
        guard let current = row(first) else { return XCTFail("missing") }
        XCTAssertEqual(model.miniPlayerHistoryResumeTitle(current), "Resume 1:15")
        XCTAssertTrue(model.resumeMiniPlayerHistoryTrack(first.id))
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.currentTime, 75, accuracy: 0.001)
        XCTAssertEqual(model.miniPlayerHistoryStatusText, "Resumed Daily Show — Episode 1 at 1:15")
    }

    func testStartingOverTheStoppedCurrentEpisodePlaysFromTheBeginning() {
        listen(first, until: 120)
        XCTAssertTrue(model.stop())
        XCTAssertTrue(model.startOverMiniPlayerHistoryTrack(first.id))
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.currentTime, 0, accuracy: 0.001)
        XCTAssertNil(resumeStore.position(for: first.id))
        XCTAssertEqual(model.miniPlayerHistoryStatusText, "Started Daily Show — Episode 1 over from 0:00")
    }

    func testFinishedCurrentEpisodeOffersPlayAgainFromTheStart() {
        listen(first, until: 120)
        XCTAssertTrue(model.markPlayed(trackID: first.id))
        XCTAssertTrue(model.stop())
        guard let current = row(first) else { return XCTFail("missing") }
        XCTAssertEqual(current.progress, .completed)
        XCTAssertEqual(model.miniPlayerHistoryResumeTitle(current), "Play Again")
        XCTAssertTrue(model.resumeMiniPlayerHistoryTrack(first.id))
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.currentTime, 0, accuracy: 0.001)
        XCTAssertEqual(model.miniPlayerHistoryStatusText, "Playing Daily Show — Episode 1 from the start")
    }
}
