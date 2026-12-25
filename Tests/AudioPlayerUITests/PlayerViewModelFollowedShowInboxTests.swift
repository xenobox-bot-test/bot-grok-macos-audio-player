import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelFollowedShowInboxTests: XCTestCase {
    private var store: InMemoryLibraryStore!
    private var dailyOne: AudioTrack!
    private var tech: AudioTrack!

    override func setUp() async throws {
        dailyOne = AudioTrack(url: URL(fileURLWithPath: "/lib/daily1.mp3"), title: "Episode 1", album: "Daily News", duration: 600, kind: .podcast)
        tech = AudioTrack(url: URL(fileURLWithPath: "/lib/tech.mp3"), title: "Tech 1", album: "Tech Talk", duration: 900, kind: .podcast)
        store = InMemoryLibraryStore(tracks: [dailyOne, tech])
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(library: [dailyOne, tech], controller: controller, libraryStore: store)
    }

    private func newDailyEpisode(_ number: Int) -> AudioTrack {
        AudioTrack(url: URL(fileURLWithPath: "/lib/daily\(number).mp3"), title: "Episode \(number)", album: "Daily News", duration: 300, kind: .podcast)
    }

    func testExistingEpisodesAreNotNewWhenTheInboxStarts() {
        let model = makeModel()
        XCTAssertTrue(model.followShow(showKey: ShowIdentity.key(for: dailyOne)!, showName: "Daily News"))
        XCTAssertEqual(model.followedShowInboxCount, 0)
        XCTAssertEqual(model.followedShowInboxSidebarTitle, "New Episodes")
        XCTAssertTrue(store.loadFollowedShowInbox().hasBaseline)
    }

    func testImportedEpisodeOfFollowedShowAppearsInInboxAndPersists() {
        let model = makeModel()
        model.followShow(showKey: ShowIdentity.key(for: dailyOne)!, showName: "Daily News")
        let added = newDailyEpisode(2)
        model.addToLibrary(added)
        XCTAssertEqual(model.followedShowInboxRows.map(\.trackID), [added.id])
        XCTAssertEqual(model.followedShowInboxSidebarTitle, "New Episodes (1)")
        XCTAssertEqual(store.loadFollowedShowInbox().entries.map(\.trackID), [added.id])

        let reloaded = PlayerViewModel(
            controller: PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine()),
            libraryStore: store
        )
        XCTAssertEqual(reloaded.followedShowInboxRows.map(\.trackID), [added.id])
    }

    func testEpisodeOfUnfollowedShowDoesNotAppear() {
        let model = makeModel()
        model.followShow(showKey: ShowIdentity.key(for: dailyOne)!, showName: "Daily News")
        model.addToLibrary(AudioTrack(url: URL(fileURLWithPath: "/lib/tech2.mp3"), title: "Tech 2", album: "Tech Talk", duration: 900, kind: .podcast))
        XCTAssertEqual(model.followedShowInboxCount, 0)
    }

    func testMarkSeenAndMarkAllSeenClearTheInbox() {
        let model = makeModel()
        model.followShow(showKey: ShowIdentity.key(for: dailyOne)!, showName: "Daily News")
        let two = newDailyEpisode(2)
        let three = newDailyEpisode(3)
        model.addToLibrary(two)
        model.addToLibrary(three)
        XCTAssertEqual(model.followedShowInboxCount, 2)
        XCTAssertTrue(model.markNewFollowedEpisodeSeen(trackID: two.id))
        XCTAssertEqual(model.followedShowInboxRows.map(\.trackID), [three.id])
        XCTAssertFalse(model.markNewFollowedEpisodeSeen(trackID: two.id))
        XCTAssertEqual(model.followedShowInboxErrorText, FollowedShowInboxError.episodeNotNew.message)
        XCTAssertEqual(model.markVisibleNewFollowedEpisodesSeen(), 1)
        XCTAssertEqual(model.followedShowInboxCount, 0)
        XCTAssertEqual(model.markVisibleNewFollowedEpisodesSeen(), 0)
        XCTAssertEqual(model.followedShowInboxErrorText, FollowedShowInboxError.nothingNew.message)
        XCTAssertFalse(model.playNextNewFollowedEpisode())
    }

    func testPlayingANewEpisodeMarksItSeen() {
        let model = makeModel()
        model.followShow(showKey: ShowIdentity.key(for: dailyOne)!, showName: "Daily News")
        let two = newDailyEpisode(2)
        model.addToLibrary(two)
        XCTAssertTrue(model.playNextNewFollowedEpisode())
        XCTAssertEqual(model.followedShowInboxStatusText, "Playing Episode 2")
        XCTAssertEqual(model.followedShowInboxCount, 0)
    }

    func testAddingNewEpisodesToUpNextKeepsThemNewAndSkipsDuplicates() {
        let model = makeModel()
        model.followShow(showKey: ShowIdentity.key(for: dailyOne)!, showName: "Daily News")
        let two = newDailyEpisode(2)
        let three = newDailyEpisode(3)
        model.addToLibrary(two)
        model.addToLibrary(three)
        XCTAssertEqual(model.addVisibleNewFollowedEpisodesToQueue(), 2)
        XCTAssertEqual(model.followedShowInboxCount, 2)
        XCTAssertEqual(model.addVisibleNewFollowedEpisodesToQueue(), 0)
        XCTAssertFalse(model.canAddVisibleNewFollowedEpisodesToQueue)
        XCTAssertFalse(model.addNewFollowedEpisodeToQueue(trackID: two.id))
        XCTAssertEqual(model.followedShowInboxStatusText, "Already in Up Next")
    }

    func testShowFilterAndSortChoicesAreSaved() {
        let model = makeModel()
        let dailyKey = ShowIdentity.key(for: dailyOne)!
        let techKey = ShowIdentity.key(for: tech)!
        model.followShow(showKey: dailyKey, showName: "Daily News")
        model.followShow(showKey: techKey, showName: "Tech Talk")
        let two = newDailyEpisode(2)
        let techTwo = AudioTrack(url: URL(fileURLWithPath: "/lib/tech2.mp3"), title: "Tech 2", album: "Tech Talk", duration: 900, kind: .podcast)
        model.addToLibrary(two)
        model.addToLibrary(techTwo)
        XCTAssertEqual(model.followedShowInboxShowFilters.map(\.newCount), [1, 1])
        model.setFollowedShowInboxShowFilter(techKey)
        XCTAssertEqual(model.visibleFollowedShowInboxRows.map(\.trackID), [techTwo.id])
        XCTAssertEqual(model.followedShowInboxSummaryText, "Showing 1 of 2 new episodes from 2 shows, 20 min")
        model.setFollowedShowInboxSort(.showName)
        let reloaded = PlayerViewModel(
            controller: PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine()),
            libraryStore: store
        )
        XCTAssertEqual(reloaded.followedShowInboxSelectedShowFilter, techKey)
        XCTAssertEqual(reloaded.followedShowInbox.preferences.sort, .showName)
        XCTAssertEqual(reloaded.markVisibleNewFollowedEpisodesSeen(), 1)
        XCTAssertNil(reloaded.followedShowInboxSelectedShowFilter)
        XCTAssertEqual(reloaded.followedShowInboxRows.map(\.trackID), [two.id])
    }

    func testUnfollowingAShowRemovesItsNewEpisodes() {
        let model = makeModel()
        let dailyKey = ShowIdentity.key(for: dailyOne)!
        model.followShow(showKey: dailyKey, showName: "Daily News")
        model.addToLibrary(newDailyEpisode(2))
        XCTAssertEqual(model.followedShowInboxCount, 1)
        XCTAssertTrue(model.unfollowShow(showKey: dailyKey))
        XCTAssertEqual(model.followedShowInboxCount, 0)
        XCTAssertEqual(model.followedShowInboxEmptyText, FollowedShowInboxError.noFollowedShows.message)
    }

    func testRemovingANewEpisodeFromTheLibraryDropsItFromTheInbox() {
        let model = makeModel()
        model.followShow(showKey: ShowIdentity.key(for: dailyOne)!, showName: "Daily News")
        let two = newDailyEpisode(2)
        model.addToLibrary(two)
        XCTAssertTrue(model.removeFromLibrary(trackID: two.id))
        XCTAssertEqual(model.followedShowInboxCount, 0)
    }

    func testPresentingAndClosingTheInbox() {
        let model = makeModel()
        model.presentFollowedShowInbox()
        XCTAssertTrue(model.isFollowedShowInboxPresented)
        model.closeFollowedShowInbox()
        XCTAssertFalse(model.isFollowedShowInboxPresented)
    }
}
