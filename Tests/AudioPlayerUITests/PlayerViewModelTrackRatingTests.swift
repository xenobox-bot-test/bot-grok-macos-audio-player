import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelTrackRatingTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var episodeOne: AudioTrack!
    private var episodeTwo: AudioTrack!
    private var song: AudioTrack!
    private var store: InMemoryLibraryStore!
    private var preferences: InMemoryPlaybackPreferencesStore!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = StubAudioEngine()
        episodeOne = AudioTrack(url: URL(fileURLWithPath: "/lib/one.m4a"), title: "Episode One", album: "Daily Show", duration: 600, kind: .podcast)
        episodeTwo = AudioTrack(url: URL(fileURLWithPath: "/lib/two.m4a"), title: "Episode Two", album: "Daily Show", duration: 300, kind: .podcast)
        song = AudioTrack(url: URL(fileURLWithPath: "/lib/three.mp3"), title: "Song Three", duration: 200, kind: .music)
        store = InMemoryLibraryStore(tracks: [episodeOne, episodeTwo, song])
        preferences = InMemoryPlaybackPreferencesStore()
        model = makeModel()
    }

    private var allTracks: [AudioTrack] {
        [episodeOne, episodeTwo, song]
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: engine)
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(library: allTracks, controller: controller, libraryStore: store, preferencesStore: preferences)
    }

    func testTracksStartUnratedWithoutBadges() {
        XCTAssertNil(model.trackRating(for: episodeOne.id))
        XCTAssertNil(model.trackRatingBadgeText(for: episodeOne.id))
        XCTAssertFalse(model.canClearTrackRating(for: episodeOne.id))
        XCTAssertEqual(model.ratedTrackCount, 0)
        XCTAssertEqual(model.libraryRatingFilterMenuTitle, "Rating")
    }

    func testRatingATrackShowsStarsAndSavesThem() {
        XCTAssertTrue(model.setTrackRating(4, for: episodeOne.id))
        XCTAssertFalse(model.setTrackRating(4, for: episodeOne.id))
        XCTAssertEqual(model.trackRating(for: episodeOne.id), 4)
        XCTAssertEqual(model.trackRatingBadgeText(for: episodeOne.id), "★★★★")
        XCTAssertEqual(model.trackRatingHelp(for: episodeOne.id), "Rated 4 stars")
        XCTAssertTrue(model.isTrackRatingSelected(stars: 4, for: episodeOne.id))
        XCTAssertEqual(model.trackRatingChoiceTitle(stars: 4, for: episodeOne.id), "★★★★ 4 stars (current)")
        XCTAssertEqual(store.loadTrackRatings(), [TrackRating(trackID: episodeOne.id, stars: 4)])
        XCTAssertEqual(model.ratedTrackCount, 1)
    }

    func testChangingARatingReplacesTheStars() {
        model.setTrackRating(2, for: song.id)
        XCTAssertTrue(model.setTrackRating(5, for: song.id))
        XCTAssertEqual(model.trackRating(for: song.id), 5)
        XCTAssertEqual(store.loadTrackRatings(), [TrackRating(trackID: song.id, stars: 5)])
    }

    func testInvalidStarsAndUnknownTracksReportAnError() {
        XCTAssertFalse(model.setTrackRating(0, for: episodeOne.id))
        XCTAssertEqual(model.trackRatingErrorText, "Choose a rating from 1 to 5 stars")
        XCTAssertFalse(model.setTrackRating(6, for: episodeOne.id))
        XCTAssertFalse(model.setTrackRating(3, for: UUID()))
        XCTAssertEqual(model.trackRatingErrorText, "That track is no longer in the library")
        XCTAssertTrue(store.loadTrackRatings().isEmpty)
        XCTAssertTrue(model.setTrackRating(3, for: episodeOne.id))
        XCTAssertNil(model.trackRatingErrorText)
    }

    func testClearingARatingRemovesTheBadgeAndTheSavedRating() {
        model.setTrackRating(3, for: episodeTwo.id)
        XCTAssertTrue(model.clearTrackRating(for: episodeTwo.id))
        XCTAssertFalse(model.clearTrackRating(for: episodeTwo.id))
        XCTAssertNil(model.trackRatingBadgeText(for: episodeTwo.id))
        XCTAssertTrue(store.loadTrackRatings().isEmpty)
    }

    func testClearAllRatingsRemovesEveryRating() {
        model.setTrackRating(1, for: episodeOne.id)
        model.setTrackRating(5, for: song.id)
        XCTAssertTrue(model.canClearAllTrackRatings)
        XCTAssertTrue(model.clearAllTrackRatings())
        XCTAssertFalse(model.clearAllTrackRatings())
        XCTAssertEqual(model.ratedTrackCount, 0)
        XCTAssertTrue(store.loadTrackRatings().isEmpty)
    }

    func testRatingFilterShowsOnlyMatchingTracksAndSavesTheChoice() {
        model.setTrackRating(5, for: episodeOne.id)
        model.setTrackRating(3, for: episodeTwo.id)
        XCTAssertTrue(model.setLibraryRatingFilter(.threeStarsOrMore))
        XCTAssertEqual(Set(model.visibleTracks.map(\.id)), [episodeOne.id, episodeTwo.id])
        XCTAssertEqual(model.libraryRatingFilterMenuTitle, "Rating: 3 Stars or More")
        XCTAssertEqual(preferences.loadPreferences().libraryRatingFilter, "threeStarsOrMore")
        model.setLibraryRatingFilter(.fiveStars)
        XCTAssertEqual(model.visibleTracks.map(\.id), [episodeOne.id])
        model.setLibraryRatingFilter(.unrated)
        XCTAssertEqual(model.visibleTracks.map(\.id), [song.id])
        XCTAssertTrue(model.resetLibraryRatingFilter())
        XCTAssertEqual(model.visibleTracks.count, 3)
    }

    func testRatingFilterCountsAndEmptyText() {
        model.setTrackRating(4, for: episodeOne.id)
        XCTAssertEqual(model.libraryRatingFilterOptionTitle(.fourStarsOrMore), "4 Stars or More (1)")
        XCTAssertEqual(model.libraryRatingFilterCount(.unrated), 2)
        model.setLibraryRatingFilter(.fiveStars)
        XCTAssertTrue(model.visibleTracks.isEmpty)
        XCTAssertEqual(model.emptyTrackListText, "No tracks match 5 Stars")
    }

    func testRatingSortOrdersRatedTracksAndLeavesUnratedLast() {
        model.setTrackRating(2, for: episodeOne.id)
        model.setTrackRating(5, for: song.id)
        model.setLibrarySortOrder(.highestRatedFirst)
        XCTAssertEqual(model.visibleTracks.map(\.id), [song.id, episodeOne.id, episodeTwo.id])
        model.setLibrarySortOrder(.lowestRatedFirst)
        XCTAssertEqual(model.visibleTracks.map(\.id), [episodeOne.id, song.id, episodeTwo.id])
    }

    func testRemovingATrackFromTheLibraryDropsItsRating() {
        model.setTrackRating(4, for: song.id)
        XCTAssertTrue(model.removeFromLibrary(trackID: song.id))
        XCTAssertTrue(store.loadTrackRatings().isEmpty)
        XCTAssertEqual(model.ratedTrackCount, 0)
    }

    func testSavedRatingsAndFilterAreRestoredWhenTheModelIsCreatedAgain() {
        model.setTrackRating(5, for: episodeTwo.id)
        model.setLibraryRatingFilter(.fourStarsOrMore)
        let restored = makeModel()
        XCTAssertEqual(restored.trackRating(for: episodeTwo.id), 5)
        XCTAssertEqual(restored.libraryRatingFilter, .fourStarsOrMore)
        XCTAssertEqual(restored.visibleTracks.map(\.id), [episodeTwo.id])
    }

    func testReloadingTheLibraryFromTheStoreKeepsRatingsSavedElsewhere() {
        model.setTrackRating(3, for: episodeOne.id)
        store.saveTrackRatings([TrackRating(trackID: song.id, stars: 1)])
        XCTAssertTrue(model.reloadLibraryFromStore())
        XCTAssertNil(model.trackRating(for: episodeOne.id))
        XCTAssertEqual(model.trackRating(for: song.id), 1)
    }
}
