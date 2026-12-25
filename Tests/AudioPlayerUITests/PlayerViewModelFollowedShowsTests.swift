import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelFollowedShowsTests: XCTestCase {
    private var store: InMemoryLibraryStore!
    private var dailyOne: AudioTrack!
    private var dailyTwo: AudioTrack!
    private var dailyThree: AudioTrack!
    private var tech: AudioTrack!
    private var song: AudioTrack!

    override func setUp() async throws {
        dailyOne = AudioTrack(url: URL(fileURLWithPath: "/lib/daily1.mp3"), title: "Episode 1", album: "Daily News", duration: 600, kind: .podcast)
        dailyTwo = AudioTrack(url: URL(fileURLWithPath: "/lib/daily2.mp3"), title: "Episode 2", album: "Daily News", duration: 600, kind: .podcast)
        dailyThree = AudioTrack(url: URL(fileURLWithPath: "/lib/daily3.mp3"), title: "Episode 3", album: "Daily News", duration: 300, kind: .podcast)
        tech = AudioTrack(url: URL(fileURLWithPath: "/lib/tech.mp3"), title: "Tech 1", album: "Tech Talk", duration: 900, kind: .podcast)
        song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.mp3"), title: "Song", duration: 200)
        store = InMemoryLibraryStore(tracks: [dailyOne, dailyTwo, dailyThree, tech, song])
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(library: [dailyOne, dailyTwo, dailyThree, tech, song], controller: controller, libraryStore: store)
    }

    private var dailyKey: String { ShowIdentity.key(for: dailyOne)! }
    private var techKey: String { ShowIdentity.key(for: tech)! }

    func testFollowingAShowFromATrackPersistsAndListsTheNextEpisode() {
        let model = makeModel()
        XCTAssertEqual(model.followShowToggleTitle(forTrackID: dailyTwo.id), "Follow Daily News")
        XCTAssertNil(model.followShowToggleTitle(forTrackID: song.id))
        XCTAssertFalse(model.toggleFollowCurrentShow())
        XCTAssertEqual(model.followedShowErrorText, FollowedShowError.noTrackLoaded.message)

        XCTAssertTrue(model.toggleFollowShow(forTrackID: dailyTwo.id))
        XCTAssertEqual(model.followedShowStatusText, "Following Daily News")
        XCTAssertEqual(store.loadFollowedShows().map(\.showKey), [dailyKey])
        XCTAssertEqual(model.followShowToggleTitle(forTrackID: dailyOne.id), "Unfollow Daily News")
        XCTAssertEqual(model.followedShowsButtonTitle, "Followed Shows (1)")
        XCTAssertFalse(model.followShow(showKey: dailyKey, showName: "Daily News"))
        XCTAssertEqual(model.followedShowErrorText, FollowedShowError.alreadyFollowed.message)

        let row = model.followedShowRows[0]
        XCTAssertEqual(row.showName, "Daily News")
        XCTAssertEqual(row.episodeCount, 3)
        XCTAssertEqual(row.unplayedCount, 3)
        XCTAssertEqual(row.nextEpisodeTitle, "Episode 1")
        XCTAssertEqual(model.followedShowsSummaryText, "1 followed show, 3 episodes to hear")
        XCTAssertEqual(model.followedShowCandidates.map(\.showName), ["Tech Talk"])
        XCTAssertEqual(model.followedShowBadgeText(forShow: dailyKey), "3")

        let relaunched = makeModel()
        XCTAssertEqual(relaunched.followedShowRows.map(\.showName), ["Daily News"])
        XCTAssertTrue(relaunched.toggleFollowShow(forTrackID: dailyThree.id))
        XCTAssertEqual(relaunched.followedShowStatusText, "Unfollowed Daily News")
        XCTAssertTrue(store.loadFollowedShows().isEmpty)
    }

    func testPlayingTheNextEpisodeMovesThroughUnplayedEpisodesInSeriesOrder() {
        let model = makeModel()
        XCTAssertTrue(model.followShow(showKey: dailyKey, showName: "Daily News"))
        XCTAssertEqual(model.nextEpisodeButtonTitle(forShow: dailyKey), "Play Next")
        XCTAssertTrue(model.playNextEpisode(ofShow: dailyKey))
        XCTAssertEqual(model.currentTrack?.id, dailyOne.id)
        XCTAssertEqual(model.followedShowStatusText, "Playing Episode 1")

        model.markPlayed(trackID: dailyOne.id)
        XCTAssertEqual(model.followedShowRows[0].nextEpisodeTitle, "Episode 2")
        XCTAssertEqual(model.followedShowRows[0].playedCount, 1)
        XCTAssertTrue(model.playNextEpisode(ofShow: dailyKey))
        XCTAssertEqual(model.currentTrack?.id, dailyTwo.id)

        model.markPlayed(trackID: dailyTwo.id)
        model.markPlayed(trackID: dailyThree.id)
        XCTAssertTrue(model.followedShowRows[0].isCaughtUp)
        XCTAssertEqual(model.nextEpisodeButtonTitle(forShow: dailyKey), "Caught Up")
        XCTAssertFalse(model.playNextEpisode(ofShow: dailyKey))
        XCTAssertEqual(model.followedShowErrorText, FollowedShowError.nothingUnfinished.message)
        XCTAssertEqual(model.followedShowBadgeText(forShow: dailyKey), "✓")
        XCTAssertFalse(model.playNextEpisode(ofShow: techKey))
        XCTAssertEqual(model.followedShowErrorText, FollowedShowError.notFollowed.message)
    }

    func testAddingUnplayedEpisodesQueuesThemInSeriesOrderWithoutDuplicates() {
        let model = makeModel()
        XCTAssertTrue(model.followShowCandidate(dailyKey))
        model.markPlayed(trackID: dailyOne.id)
        XCTAssertEqual(model.addUnfinishedEpisodesToQueue(ofShow: dailyKey), 2)
        XCTAssertEqual(model.followedShowStatusText, "Added 2 episodes of Daily News to Up Next")
        XCTAssertEqual(model.addUnfinishedEpisodesToQueue(ofShow: dailyKey), 0)
        XCTAssertEqual(model.followedShowStatusText, "Unplayed episodes of Daily News are already in Up Next")
        XCTAssertEqual(model.unfinishedEpisodeCount(ofShow: dailyKey), 2)

        XCTAssertTrue(model.followShowCandidate(techKey))
        XCTAssertTrue(model.playAllUnfinishedFollowedEpisodes())
        XCTAssertEqual(model.currentTrack?.id, dailyTwo.id)
        XCTAssertEqual(model.followedShowStatusText, "Playing 3 unplayed episodes from followed shows")

        model.markPlayed(trackID: tech.id)
        XCTAssertEqual(model.addUnfinishedEpisodesToQueue(ofShow: techKey), 0)
        XCTAssertEqual(model.followedShowErrorText, FollowedShowError.nothingUnfinished.message)
    }

    func testBulkFollowSortAndFilterChoicesAreSaved() {
        let model = makeModel()
        model.markPlayed(trackID: tech.id)
        XCTAssertTrue(model.canFollowShowsWithUnfinishedEpisodes)
        XCTAssertTrue(model.followShowsWithUnfinishedEpisodes())
        XCTAssertEqual(model.followedShowStatusText, "Followed 1 show with unplayed episodes")
        XCTAssertEqual(model.followedShowRows.map(\.showName), ["Daily News"])
        XCTAssertFalse(model.followShowsWithUnfinishedEpisodes())
        XCTAssertEqual(model.followedShowErrorText, FollowedShowError.nothingToFollow.message)

        XCTAssertTrue(model.followShowCandidate(techKey))
        model.setFollowedShowsSort(.mostUnfinished)
        model.setFollowedShowsOnlyWithUnfinished(true)
        XCTAssertEqual(model.visibleFollowedShowRows.map(\.showName), ["Daily News"])
        model.followedShowsSearchText = "tech"
        XCTAssertTrue(model.visibleFollowedShowRows.isEmpty)
        XCTAssertEqual(model.followedShowsEmptyText, "You are caught up on every followed show")
        model.setFollowedShowsOnlyWithUnfinished(false)
        XCTAssertEqual(model.visibleFollowedShowRows.map(\.showName), ["Tech Talk"])
        XCTAssertEqual(model.followedShowsSummaryText, "Showing 1 of 2 followed shows, 3 episodes to hear")

        let relaunched = makeModel()
        XCTAssertEqual(relaunched.followedShowsPreferences, FollowedShowsPreferences(sort: .mostUnfinished, showsOnlyWithUnfinished: false))
        XCTAssertEqual(relaunched.followedShowsSidebarRows.map(\.showName), ["Daily News", "Tech Talk"])

        XCTAssertTrue(relaunched.unfollowAllShows())
        XCTAssertEqual(relaunched.followedShowStatusText, "Unfollowed 2 shows")
        XCTAssertFalse(relaunched.unfollowAllShows())
        XCTAssertEqual(relaunched.followedShowErrorText, FollowedShowError.nothingToUnfollow.message)
        XCTAssertTrue(store.loadFollowedShows().isEmpty)

        relaunched.presentFollowedShows()
        XCTAssertTrue(relaunched.isFollowedShowsPresented)
        XCTAssertNil(relaunched.followedShowErrorText)
        relaunched.closeFollowedShows()
        XCTAssertFalse(relaunched.isFollowedShowsPresented)
    }

    func testShowGroupFollowToggleUsesTheGroupAndHiddenEpisodesAreLeftOut() {
        let model = makeModel()
        model.groupsLibraryByShow = true
        XCTAssertEqual(model.followShowToggleTitle(forShowGroup: dailyKey), "Follow Daily News")
        XCTAssertTrue(model.toggleFollowShowGroup(dailyKey))
        XCTAssertEqual(model.followShowToggleTitle(forShowGroup: dailyKey), "Unfollow Daily News")
        XCTAssertNil(model.followShowToggleTitle(forShowGroup: LibraryShowGrouping.pinnedGroupID))

        model.hideTrack(dailyOne.id)
        XCTAssertEqual(model.followedShowRows[0].episodeCount, 2)
        XCTAssertEqual(model.followedShowRows[0].nextEpisodeTitle, "Episode 2")

        XCTAssertTrue(model.toggleFollowShowGroup(dailyKey))
        XCTAssertTrue(model.followedShows.isEmpty)
    }
}
