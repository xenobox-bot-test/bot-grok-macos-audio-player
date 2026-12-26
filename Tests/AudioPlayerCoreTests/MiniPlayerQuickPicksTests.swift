import XCTest
@testable import AudioPlayerCore

final class MiniPlayerQuickPicksTests: XCTestCase {
    private func row(
        _ title: String,
        show: String? = "Daily Show",
        duration: TimeInterval = 600,
        status: ListeningStatus = .unplayed,
        isCurrent: Bool = false,
        isPlaying: Bool = false,
        isUpNext: Bool = false,
        resumePosition: TimeInterval? = nil
    ) -> MiniPlayerQuickPickRow {
        MiniPlayerQuickPickRow(
            trackID: UUID(),
            title: title,
            show: show,
            duration: duration,
            status: status,
            isFavorite: false,
            isListenLater: false,
            isCurrent: isCurrent,
            isPlaying: isPlaying,
            isUpNext: isUpNext,
            resumePosition: resumePosition
        )
    }

    func testBuiltInSourcesHaveStableIdentifiersAndTitles() {
        XCTAssertEqual(MiniPlayerQuickPickSource.builtIn.map(\.id), ["unplayed", "inProgress", "shortUnplayed", "favorites", "listenLater"])
        XCTAssertEqual(MiniPlayerQuickPickSource.shortUnplayed.builtInTitle, "Short Unplayed")
        let id = UUID()
        XCTAssertEqual(MiniPlayerQuickPickSource.smartPlaylist(id).id, "smart-" + id.uuidString)
        let item = MiniPlayerQuickPickSourceItem(source: .inProgress, title: "In Progress", count: 2)
        XCTAssertEqual(item.buttonTitle, "In Progress (2)")
    }

    func testShortUnplayedRequiresUnplayedStatusAndUnderFifteenMinutes() {
        XCTAssertTrue(MiniPlayerQuickPicks.isShortUnplayed(duration: 899, status: .unplayed))
        XCTAssertFalse(MiniPlayerQuickPicks.isShortUnplayed(duration: 900, status: .unplayed))
        XCTAssertFalse(MiniPlayerQuickPicks.isShortUnplayed(duration: 0, status: .unplayed))
        XCTAssertFalse(MiniPlayerQuickPicks.isShortUnplayed(duration: 300, status: .inProgress))
        XCTAssertFalse(MiniPlayerQuickPicks.isShortUnplayed(duration: 300, status: .played))
    }

    func testSearchMatchesTitleOrShowIgnoringCase() {
        let rows = [row("Morning Brief"), row("Night Walk", show: "Sleep Cast"), row("Deep Dive", show: nil)]
        XCTAssertEqual(MiniPlayerQuickPicks.visibleRows(rows, query: "  ").count, 3)
        XCTAssertEqual(MiniPlayerQuickPicks.visibleRows(rows, query: "SLEEP").map(\.title), ["Night Walk"])
        XCTAssertEqual(MiniPlayerQuickPicks.visibleRows(rows, query: "deep").map(\.title), ["Deep Dive"])
        XCTAssertTrue(MiniPlayerQuickPicks.visibleRows(rows, query: "missing").isEmpty)
    }

    func testQueueNeedAppendsMissingMovesPassedAndKeepsUpcomingOrCurrent() {
        XCTAssertEqual(MiniPlayerQuickPicks.queueNeed(isCurrent: false, isInQueue: false, isUpNext: false), .append)
        XCTAssertEqual(MiniPlayerQuickPicks.queueNeed(isCurrent: false, isInQueue: true, isUpNext: false), .moveToEnd)
        XCTAssertEqual(MiniPlayerQuickPicks.queueNeed(isCurrent: false, isInQueue: true, isUpNext: true), .none)
        XCTAssertEqual(MiniPlayerQuickPicks.queueNeed(isCurrent: true, isInQueue: true, isUpNext: false), .none)
    }

    func testPlayStartPrefersTheCurrentEpisodeInsideThePick() {
        XCTAssertNil(MiniPlayerQuickPicks.playStartIndex([]))
        let plain = [row("A"), row("B")]
        XCTAssertEqual(MiniPlayerQuickPicks.playStartIndex(plain), 0)
        let withCurrent = [row("A"), row("B", isCurrent: true), row("C")]
        XCTAssertEqual(MiniPlayerQuickPicks.playStartIndex(withCurrent), 1)
    }

    func testDetailAndSummaryTextsDescribeRowsAndPicks() {
        XCTAssertEqual(MiniPlayerQuickPicks.detailText(row("A", duration: 600)), "Unplayed, 10:00")
        XCTAssertEqual(MiniPlayerQuickPicks.detailText(row("A", status: .inProgress, resumePosition: 65)), "Resume at 1:05, 10:00")
        XCTAssertEqual(MiniPlayerQuickPicks.detailText(row("A", isCurrent: true, isPlaying: true)), "Playing, 10:00")
        XCTAssertEqual(MiniPlayerQuickPicks.detailText(row("A", isUpNext: true)), "Unplayed, 10:00, In Up Next")
        XCTAssertEqual(MiniPlayerQuickPicks.summaryText(pick: "Unplayed", total: 0, visible: 0, query: "", totalDuration: 0), "Unplayed has no episodes")
        XCTAssertEqual(MiniPlayerQuickPicks.summaryText(pick: "Unplayed", total: 3, visible: 0, query: " zz ", totalDuration: 0), "No episodes in Unplayed match \"zz\"")
        XCTAssertEqual(MiniPlayerQuickPicks.summaryText(pick: "Unplayed", total: 1, visible: 1, query: "", totalDuration: 600), "Unplayed: 1 episode, 10:00 total")
        XCTAssertEqual(MiniPlayerQuickPicks.summaryText(pick: "Favorites", total: 3, visible: 2, query: "a", totalDuration: 1200), "Favorites: 2 of 3 episodes, 20:00 total")
    }

    func testBadgeHelpAndStatusTexts() {
        XCTAssertEqual(MiniPlayerQuickPicks.badgeText(unplayedCount: 0), "Picks")
        XCTAssertEqual(MiniPlayerQuickPicks.badgeText(unplayedCount: 4), "4")
        XCTAssertEqual(MiniPlayerQuickPicks.buttonHelp(unplayedCount: 4, inProgressCount: 1, smartPlaylistCount: 2), "Quick Picks, 4 episodes unplayed, 1 in progress, 2 smart playlists")
        XCTAssertEqual(MiniPlayerQuickPicksText.playingPick("Unplayed", first: "A", queued: 2), "Playing Unplayed from A, 2 episodes queued after it")
        XCTAssertEqual(MiniPlayerQuickPicksText.playingPick("Unplayed", first: "A", queued: 0), "Playing Unplayed from A")
        XCTAssertEqual(MiniPlayerQuickPicksText.continuedPick("In Progress", current: "B", queued: 1), "Continuing B, 1 episode from In Progress queued after it")
        XCTAssertEqual(MiniPlayerQuickPicksText.addedPick("Listen Later", count: 3), "Added 3 episodes from Listen Later to the end of Up Next")
        let id = UUID()
        XCTAssertEqual(
            MiniPlayerQuickPicks.signature(sourceID: "unplayed", query: " Ab ", currentTrackID: id, rowIDs: [id]),
            "unplayed|ab|\(id.uuidString)|\(id.uuidString)"
        )
    }

    func testQueueMatchesReplacementOnlyWhenQueueIsThePickAndStartsAtItsFirstEpisode() {
        let a = UUID()
        let b = UUID()
        XCTAssertFalse(MiniPlayerQuickPicks.queueMatchesReplacement(queueIDs: [], currentID: nil, pickIDs: []))
        XCTAssertTrue(MiniPlayerQuickPicks.queueMatchesReplacement(queueIDs: [a, b], currentID: a, pickIDs: [a, b]))
        XCTAssertFalse(MiniPlayerQuickPicks.queueMatchesReplacement(queueIDs: [a, b], currentID: b, pickIDs: [a, b]))
        XCTAssertFalse(MiniPlayerQuickPicks.queueMatchesReplacement(queueIDs: [b, a], currentID: a, pickIDs: [a, b]))
        XCTAssertFalse(MiniPlayerQuickPicks.queueMatchesReplacement(queueIDs: [a], currentID: a, pickIDs: [a, b]))
    }

    func testReplaceQueueStatusTextsDescribeReplacementAndUndo() {
        XCTAssertEqual(MiniPlayerQuickPicksText.replaceQueueTitle, "Replace Queue")
        XCTAssertEqual(MiniPlayerQuickPicksText.undoReplaceQueueTitle, "Undo Replace")
        XCTAssertEqual(
            MiniPlayerQuickPicksText.replacedQueue("Favorites", start: "Daily Show — Deep Dive", queued: 1, resumedAt: nil),
            "Replaced the queue with Favorites. Playing Daily Show — Deep Dive, 1 episode from Favorites after it"
        )
        XCTAssertEqual(
            MiniPlayerQuickPicksText.replacedQueue("Favorites", start: "A", queued: 0, resumedAt: nil),
            "Replaced the queue with Favorites. Playing A"
        )
        XCTAssertEqual(
            MiniPlayerQuickPicksText.replacedQueue("Favorites", start: "A", queued: 2, resumedAt: 90),
            "Replaced the queue with Favorites. Resumed A at 1:30, 2 episodes from Favorites after it"
        )
        XCTAssertEqual(MiniPlayerQuickPicksText.queueAlreadyPick("Listen Later"), "The queue is already Listen Later")
        XCTAssertEqual(
            MiniPlayerQuickPicksText.restoredQueueBeforeReplace("Unplayed"),
            "Restored the queue from before replacing it with Unplayed"
        )
    }
}
