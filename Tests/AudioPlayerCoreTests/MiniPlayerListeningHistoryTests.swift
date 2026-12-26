import XCTest
@testable import AudioPlayerCore

final class MiniPlayerListeningHistoryTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    private func row(
        title: String = "Episode 12",
        show: String? = "Daily Show",
        duration: TimeInterval = 3000,
        progress: MiniPlayerHistoryProgress = .inProgress(position: 724),
        isCurrent: Bool = false,
        playCount: Int = 1
    ) -> MiniPlayerHistoryRow {
        MiniPlayerHistoryRow(
            trackID: UUID(),
            title: title,
            show: show,
            playCount: playCount,
            lastPlayedAt: now.addingTimeInterval(-7200),
            duration: duration,
            progress: progress,
            isCurrent: isCurrent
        )
    }

    func testShowNamePrefersAlbumThenArtist() {
        XCTAssertEqual(MiniPlayerListeningHistory.showName(album: "Daily Show", artist: "Host"), "Daily Show")
        XCTAssertEqual(MiniPlayerListeningHistory.showName(album: "  ", artist: "Host"), "Host")
        XCTAssertNil(MiniPlayerListeningHistory.showName(album: nil, artist: nil))
    }

    func testDisplayTitleJoinsShowAndEpisodeWithoutRepeating() {
        XCTAssertEqual(MiniPlayerListeningHistory.displayTitle(show: "Daily Show", title: "Episode 12"), "Daily Show — Episode 12")
        XCTAssertEqual(MiniPlayerListeningHistory.displayTitle(show: "Episode 12", title: "Episode 12"), "Episode 12")
        XCTAssertEqual(MiniPlayerListeningHistory.displayTitle(show: nil, title: "Episode 12"), "Episode 12")
    }

    func testPlayedStatusIsCompletedEvenWithASavedPosition() {
        XCTAssertEqual(MiniPlayerListeningHistory.progress(status: .played, savedPosition: 100, currentPosition: nil, duration: 3000), .completed)
    }

    func testSavedPositionMakesAnEpisodeInProgress() {
        XCTAssertEqual(MiniPlayerListeningHistory.progress(status: .inProgress, savedPosition: 724, currentPosition: nil, duration: 3000), .inProgress(position: 724))
    }

    func testCurrentPositionWinsOverTheSavedPosition() {
        XCTAssertEqual(MiniPlayerListeningHistory.progress(status: .inProgress, savedPosition: 100, currentPosition: 450, duration: 3000), .inProgress(position: 450))
    }

    func testStartedEpisodeWithoutAPositionIsInProgressAtZero() {
        XCTAssertEqual(MiniPlayerListeningHistory.progress(status: .inProgress, savedPosition: nil, currentPosition: 0, duration: 3000), .inProgress(position: 0))
        XCTAssertEqual(MiniPlayerListeningHistory.progress(status: .unplayed, savedPosition: nil, currentPosition: nil, duration: 3000), .notStarted)
    }

    func testProgressTextShowsPositionDurationAndTimeLeft() {
        XCTAssertEqual(MiniPlayerListeningHistory.progressText(row()), "12:04 of 50:00, 37:56 left")
        XCTAssertEqual(MiniPlayerListeningHistory.progressText(row(progress: .completed)), "Played")
        XCTAssertEqual(MiniPlayerListeningHistory.progressText(row(progress: .inProgress(position: 0))), "In Progress")
        XCTAssertEqual(MiniPlayerListeningHistory.progressText(row(progress: .notStarted)), "Not started, 50:00")
        XCTAssertEqual(MiniPlayerListeningHistory.progressText(row(duration: 0)), "Resume at 12:04")
    }

    func testRecencyTextIncludesPlayCountAndRelativeTime() {
        XCTAssertEqual(MiniPlayerListeningHistory.recencyText(row(playCount: 2), now: now), "2 plays, 2 hours ago")
    }

    func testUnfinishedFilterKeepsOnlyInProgressRows() {
        let rows = [row(), row(progress: .completed), row(progress: .notStarted), row(progress: .inProgress(position: 0))]
        XCTAssertEqual(MiniPlayerListeningHistory.visibleRows(rows, filter: .all, query: "").count, 4)
        XCTAssertEqual(MiniPlayerListeningHistory.visibleRows(rows, filter: .unfinished, query: "").count, 2)
        XCTAssertEqual(MiniPlayerListeningHistory.unfinishedCount(rows), 2)
    }

    func testSearchMatchesEpisodeOrShowIgnoringCase() {
        let rows = [row(title: "Episode 12", show: "Daily Show"), row(title: "Morning Run", show: "Fitness")]
        XCTAssertEqual(MiniPlayerListeningHistory.visibleRows(rows, filter: .all, query: "daily").map(\.title), ["Episode 12"])
        XCTAssertEqual(MiniPlayerListeningHistory.visibleRows(rows, filter: .all, query: "RUN").map(\.title), ["Morning Run"])
        XCTAssertTrue(MiniPlayerListeningHistory.visibleRows(rows, filter: .unfinished, query: "fitness").count == 1)
    }

    func testBadgePrefersUnfinishedCountThenTotal() {
        XCTAssertEqual(MiniPlayerListeningHistory.badgeText(total: 5, unfinished: 2), "2")
        XCTAssertEqual(MiniPlayerListeningHistory.badgeText(total: 5, unfinished: 0), "5")
        XCTAssertEqual(MiniPlayerListeningHistory.badgeText(total: 0, unfinished: 0), "History")
    }

    func testSummaryExplainsEmptyHistoryAndMissingMatches() {
        XCTAssertEqual(MiniPlayerListeningHistory.summaryText(total: 0, unfinished: 0, visible: 0, filter: .all, query: ""), "Nothing played yet")
        XCTAssertEqual(MiniPlayerListeningHistory.summaryText(total: 3, unfinished: 1, visible: 3, filter: .all, query: ""), "3 recent, 1 unfinished")
        XCTAssertEqual(MiniPlayerListeningHistory.summaryText(total: 3, unfinished: 1, visible: 0, filter: .all, query: "zzz"), "No history matches “zzz”")
        XCTAssertEqual(MiniPlayerListeningHistory.summaryText(total: 3, unfinished: 0, visible: 0, filter: .unfinished, query: ""), "No unfinished episodes in your history")
    }

    func testResumeActionTitleReflectsPositionCompletionAndCurrentTrack() {
        XCTAssertEqual(MiniPlayerListeningHistory.resumeActionTitle(row()), "Resume 12:04")
        XCTAssertEqual(MiniPlayerListeningHistory.resumeActionTitle(row(progress: .completed)), "Play Again")
        XCTAssertEqual(MiniPlayerListeningHistory.resumeActionTitle(row(progress: .notStarted)), "Play")
        XCTAssertEqual(MiniPlayerListeningHistory.resumeActionTitle(row(isCurrent: true)), "Playing")
    }

    func testSignatureChangesWithTrackSwitchAndHistoryEditsButNotLiveProgress() {
        let first = row()
        var moved = first
        moved.progress = .inProgress(position: 900)
        let base = MiniPlayerListeningHistory.signature(currentTrackID: nil, filter: .all, query: "", rows: [first])
        XCTAssertEqual(base, MiniPlayerListeningHistory.signature(currentTrackID: nil, filter: .all, query: "", rows: [moved]))
        XCTAssertNotEqual(base, MiniPlayerListeningHistory.signature(currentTrackID: UUID(), filter: .all, query: "", rows: [first]))
        XCTAssertNotEqual(base, MiniPlayerListeningHistory.signature(currentTrackID: nil, filter: .all, query: "", rows: []))
        XCTAssertNotEqual(base, MiniPlayerListeningHistory.signature(currentTrackID: nil, filter: .unfinished, query: "", rows: [first]))
    }

    func testCurrentEpisodeThatIsNotPlayingOffersResumeInsteadOfPlaying() {
        XCTAssertEqual(MiniPlayerListeningHistory.resumeActionTitle(row(isCurrent: true), isPlaying: false), "Resume 12:04")
        XCTAssertEqual(MiniPlayerListeningHistory.resumeActionTitle(row(progress: .completed, isCurrent: true), isPlaying: false), "Play Again")
        XCTAssertEqual(MiniPlayerListeningHistory.resumeActionTitle(row(progress: .notStarted, isCurrent: true), isPlaying: false), "Play")
        XCTAssertEqual(MiniPlayerListeningHistory.resumeActionTitle(row(isCurrent: true), isPlaying: true), "Playing")
    }
}
