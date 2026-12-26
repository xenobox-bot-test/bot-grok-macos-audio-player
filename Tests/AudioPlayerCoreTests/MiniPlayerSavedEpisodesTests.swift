import XCTest
@testable import AudioPlayerCore

final class MiniPlayerSavedEpisodesTests: XCTestCase {
    private let a = UUID()
    private let b = UUID()
    private let c = UUID()

    private func row(
        title: String = "Episode",
        show: String? = "Daily Show",
        duration: TimeInterval = 600,
        favorite: Bool = false,
        later: Bool = true,
        current: Bool = false,
        playing: Bool = false,
        resume: TimeInterval? = nil
    ) -> MiniPlayerSavedRow {
        MiniPlayerSavedRow(
            trackID: UUID(),
            title: title,
            show: show,
            duration: duration,
            isFavorite: favorite,
            isListenLater: later,
            isCurrent: current,
            isPlaying: playing,
            resumePosition: resume
        )
    }

    func testFiltersKeepListenLaterOrderFavoritesOrderAndMergeWithoutDuplicates() {
        XCTAssertEqual(MiniPlayerSavedEpisodes.orderedTrackIDs(filter: .listenLater, listenLaterIDs: [b, a], favoriteIDs: [c]), [b, a])
        XCTAssertEqual(MiniPlayerSavedEpisodes.orderedTrackIDs(filter: .favorites, listenLaterIDs: [b, a], favoriteIDs: [c, a]), [c, a])
        XCTAssertEqual(MiniPlayerSavedEpisodes.orderedTrackIDs(filter: .allSaved, listenLaterIDs: [b, a], favoriteIDs: [c, a]), [b, a, c])
        XCTAssertEqual(MiniPlayerSavedEpisodes.savedCount(listenLaterIDs: [b, a], favoriteIDs: [c, a]), 3)
        XCTAssertEqual(MiniPlayerSavedFilter.allCases.map(\.title), ["Listen Later", "Favorites", "All Saved"])
    }

    func testSearchMatchesEpisodeOrShowTitleIgnoringCaseAndSpaces() {
        let rows = [row(title: "Morning Brief", show: "Daily Show"), row(title: "Night Walk", show: "Sleep Cast")]
        XCTAssertEqual(MiniPlayerSavedEpisodes.visibleRows(rows, query: "  morning ").map(\.title), ["Morning Brief"])
        XCTAssertEqual(MiniPlayerSavedEpisodes.visibleRows(rows, query: "sleep").map(\.title), ["Night Walk"])
        XCTAssertEqual(MiniPlayerSavedEpisodes.visibleRows(rows, query: "   ").count, 2)
        XCTAssertTrue(MiniPlayerSavedEpisodes.visibleRows(rows, query: "missing").isEmpty)
    }

    func testBadgeShowsHeartWhenCurrentEpisodeIsFavoriteAndCountsOtherwise() {
        XCTAssertEqual(MiniPlayerSavedEpisodes.badgeText(listenLaterCount: 0, savedCount: 0, currentIsFavorite: false), "Saved")
        XCTAssertEqual(MiniPlayerSavedEpisodes.badgeText(listenLaterCount: 2, savedCount: 3, currentIsFavorite: false), "2")
        XCTAssertEqual(MiniPlayerSavedEpisodes.badgeText(listenLaterCount: 0, savedCount: 3, currentIsFavorite: false), "3")
        XCTAssertEqual(MiniPlayerSavedEpisodes.badgeText(listenLaterCount: 0, savedCount: 1, currentIsFavorite: true), "♥")
        XCTAssertEqual(MiniPlayerSavedEpisodes.badgeText(listenLaterCount: 2, savedCount: 3, currentIsFavorite: true), "♥ 2")
        XCTAssertFalse(MiniPlayerSavedEpisodes.isHighlighted(savedCount: 0, currentIsFavorite: false, currentIsListenLater: false))
        XCTAssertTrue(MiniPlayerSavedEpisodes.isHighlighted(savedCount: 0, currentIsFavorite: false, currentIsListenLater: true))
    }

    func testSummaryDescribesEmptyListsSearchesAndDurations() {
        XCTAssertEqual(MiniPlayerSavedEpisodes.summaryText(filter: .listenLater, total: 0, visible: 0, query: "", totalDuration: 0), "Listen Later is empty")
        XCTAssertEqual(MiniPlayerSavedEpisodes.summaryText(filter: .favorites, total: 0, visible: 0, query: "", totalDuration: 0), "No favorites yet")
        XCTAssertEqual(MiniPlayerSavedEpisodes.summaryText(filter: .allSaved, total: 0, visible: 0, query: "x", totalDuration: 0), "Nothing saved yet")
        XCTAssertEqual(MiniPlayerSavedEpisodes.summaryText(filter: .favorites, total: 3, visible: 1, query: "daily", totalDuration: 600), "1 of 3 episodes in Favorites")
        XCTAssertEqual(MiniPlayerSavedEpisodes.summaryText(filter: .listenLater, total: 1, visible: 1, query: "", totalDuration: 600), "1 episode in Listen Later, 10 min")
        XCTAssertEqual(MiniPlayerSavedEpisodes.summaryText(filter: .allSaved, total: 2, visible: 2, query: "", totalDuration: 5400), "2 episodes in All Saved, 1 h 30 min")
    }

    func testRowDetailAndPlayTitleReflectProgressAndSavedLists() {
        XCTAssertEqual(MiniPlayerSavedEpisodes.detailText(row(resume: 75)), "Resume at 1:15, 10:00, Listen Later")
        XCTAssertEqual(MiniPlayerSavedEpisodes.detailText(row(favorite: true, later: false, current: true, playing: true)), "Playing, 10:00, Favorite")
        XCTAssertEqual(MiniPlayerSavedEpisodes.playTitle(row(resume: 75)), "Resume")
        XCTAssertEqual(MiniPlayerSavedEpisodes.playTitle(row()), "Play")
        XCTAssertEqual(MiniPlayerSavedEpisodes.playTitle(row(current: true, playing: true)), "Playing")
        XCTAssertEqual(MiniPlayerSavedEpisodes.playTitle(row(current: true)), "Resume")
        XCTAssertEqual(MiniPlayerSavedEpisodes.displayTitle(show: "Daily Show", title: "Episode"), "Daily Show — Episode")
        XCTAssertEqual(MiniPlayerSavedEpisodes.displayTitle(show: nil, title: "Episode"), "Episode")
    }

    func testSignatureChangesWithTrackFilterQueryAndSavedLists() {
        let base = MiniPlayerSavedEpisodes.signature(currentTrackID: a, filter: .listenLater, query: "", listenLaterIDs: [b], favoriteIDs: [])
        XCTAssertNotEqual(base, MiniPlayerSavedEpisodes.signature(currentTrackID: c, filter: .listenLater, query: "", listenLaterIDs: [b], favoriteIDs: []))
        XCTAssertNotEqual(base, MiniPlayerSavedEpisodes.signature(currentTrackID: a, filter: .favorites, query: "", listenLaterIDs: [b], favoriteIDs: []))
        XCTAssertNotEqual(base, MiniPlayerSavedEpisodes.signature(currentTrackID: a, filter: .listenLater, query: "daily", listenLaterIDs: [b], favoriteIDs: []))
        XCTAssertNotEqual(base, MiniPlayerSavedEpisodes.signature(currentTrackID: a, filter: .listenLater, query: "", listenLaterIDs: [], favoriteIDs: []))
        XCTAssertNotEqual(base, MiniPlayerSavedEpisodes.signature(currentTrackID: a, filter: .listenLater, query: "", listenLaterIDs: [b], favoriteIDs: [c]))
        XCTAssertEqual(base, MiniPlayerSavedEpisodes.signature(currentTrackID: a, filter: .listenLater, query: " ", listenLaterIDs: [b], favoriteIDs: []))
    }

    func testRemovalStatusNamesTheListTheRowWasRemovedFrom() {
        XCTAssertEqual(MiniPlayerSavedEpisodesText.removed("A", from: .listenLater), "Removed A from Listen Later")
        XCTAssertEqual(MiniPlayerSavedEpisodesText.removed("A", from: .favorites), "Removed A from Favorites")
        XCTAssertEqual(MiniPlayerSavedEpisodesText.removed("A", from: .allSaved), "Removed A from saved episodes")
        XCTAssertEqual(MiniPlayerSavedEpisodesText.queuedAll(1), "Added 1 Listen Later episode to Up Next")
        XCTAssertEqual(MiniPlayerSavedEpisodesText.queuedAll(3), "Added 3 Listen Later episodes to Up Next")
    }

    func testListenLaterReorderControlsShowOnlyOnUnfilteredListenLater() {
        XCTAssertTrue(MiniPlayerSavedEpisodes.showsListenLaterReorder(filter: .listenLater, query: ""))
        XCTAssertTrue(MiniPlayerSavedEpisodes.showsListenLaterReorder(filter: .listenLater, query: "   "))
        XCTAssertFalse(MiniPlayerSavedEpisodes.showsListenLaterReorder(filter: .listenLater, query: "daily"))
        XCTAssertFalse(MiniPlayerSavedEpisodes.showsListenLaterReorder(filter: .favorites, query: ""))
        XCTAssertFalse(MiniPlayerSavedEpisodes.showsListenLaterReorder(filter: .allSaved, query: ""))
    }

    func testListenLaterPositionCountsFromOneAndSkipsUnlistedTracks() {
        XCTAssertEqual(MiniPlayerSavedEpisodes.listenLaterPosition(of: a, in: [b, a, c]), 2)
        XCTAssertEqual(MiniPlayerSavedEpisodes.listenLaterPosition(of: b, in: [b, a, c]), 1)
        XCTAssertNil(MiniPlayerSavedEpisodes.listenLaterPosition(of: c, in: [b, a]))
    }

    func testRowToggleAndMoveHelpDescribeTheRowState() {
        XCTAssertEqual(MiniPlayerSavedEpisodes.favoriteHelp(for: row(favorite: false), name: "A"), "Add A to Favorites")
        XCTAssertEqual(MiniPlayerSavedEpisodes.favoriteHelp(for: row(favorite: true), name: "A"), "Remove A from Favorites")
        XCTAssertEqual(MiniPlayerSavedEpisodes.listenLaterHelp(for: row(later: false), name: "A"), "Add A to Listen Later")
        XCTAssertEqual(MiniPlayerSavedEpisodes.listenLaterHelp(for: row(later: true), name: "A"), "Remove A from Listen Later")
        XCTAssertEqual(MiniPlayerSavedEpisodes.moveHelp(.top, name: "A"), "Move A to the top of Listen Later")
        XCTAssertEqual(MiniPlayerSavedEpisodes.moveHelp(.down, name: "A"), "Move A down in Listen Later")
    }

    func testMoveStatusReportsTheNewListenLaterPosition() {
        XCTAssertEqual(MiniPlayerSavedEpisodesText.moved("A", .top, to: 1, of: 3), "Moved A to the top of Listen Later")
        XCTAssertEqual(MiniPlayerSavedEpisodesText.moved("A", .bottom, to: 3, of: 3), "Moved A to the bottom of Listen Later")
        XCTAssertEqual(MiniPlayerSavedEpisodesText.moved("A", .up, to: 2, of: 3), "Moved A to 2 of 3 in Listen Later")
        XCTAssertEqual(MiniPlayerSavedEpisodesText.moved("A", .down, to: 3, of: 3), "Moved A to 3 of 3 in Listen Later")
        XCTAssertEqual(MiniPlayerSavedEpisodesText.cannotMove("A", .up), "A is already at the top of Listen Later")
        XCTAssertEqual(MiniPlayerSavedEpisodesText.cannotMove("A", .bottom), "A is already at the bottom of Listen Later")
        XCTAssertEqual(MiniPlayerSavedEpisodesText.addedFavorite("A"), "Added A to Favorites")
        XCTAssertEqual(MiniPlayerSavedEpisodesText.removedListenLater("A"), "Removed A from Listen Later")
        XCTAssertEqual(MiniPlayerSavedEpisodesText.notInListenLater("A"), "A is not in Listen Later")
    }
}
