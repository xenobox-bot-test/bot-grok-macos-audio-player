import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class ShowSkipIntervalStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1

    func load(url: URL) throws {
        isLoaded = true
        isPlaying = false
        duration = 600
        currentTime = 0
    }

    func play() -> Bool {
        guard isLoaded else { return false }
        isPlaying = true
        return true
    }

    func pause() { isPlaying = false }

    func stop() {
        isPlaying = false
        currentTime = 0
    }
}

@MainActor
final class PlayerViewModelShowSkipIntervalTests: XCTestCase {
    private var engine: ShowSkipIntervalStubEngine!
    private var store: InMemoryLibraryStore!
    private var preferences: InMemoryPlaybackPreferencesStore!
    private var techOne: AudioTrack!
    private var techTwo: AudioTrack!
    private var news: AudioTrack!
    private var plain: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = ShowSkipIntervalStubEngine()
        techOne = AudioTrack(url: URL(fileURLWithPath: "/lib/tech1.m4a"), title: "Tech 1", artist: "Host A", album: "Daily Tech", duration: 600, kind: .podcast)
        techTwo = AudioTrack(url: URL(fileURLWithPath: "/lib/tech2.m4a"), title: "Tech 2", artist: "Host A", album: "Daily Tech", duration: 600, kind: .podcast)
        news = AudioTrack(url: URL(fileURLWithPath: "/lib/news.m4a"), title: "News 1", artist: "Host B", album: "Morning News", duration: 600, kind: .podcast)
        plain = AudioTrack(url: URL(fileURLWithPath: "/lib/plain.mp3"), title: "Plain", duration: 600, kind: .music)
        store = InMemoryLibraryStore(tracks: allTracks)
        preferences = InMemoryPlaybackPreferencesStore()
        model = makeModel()
    }

    private var allTracks: [AudioTrack] {
        [techOne, techTwo, news, plain]
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(
            playlist: Playlist(tracks: allTracks, currentTrackID: allTracks.first?.id),
            engine: engine
        )
        return PlayerViewModel(library: allTracks, controller: controller, libraryStore: store, preferencesStore: preferences)
    }

    private func rememberSkipIntervals(backward: Int, forward: Int, for track: AudioTrack) {
        model.playFromLibrary(trackID: track.id)
        model.setBackwardSkipSeconds(backward)
        model.setForwardSkipSeconds(forward)
        XCTAssertTrue(model.rememberCurrentSkipIntervalsForCurrentShow())
    }

    func testRememberingStoresCurrentSkipIntervalsForTheShow() {
        rememberSkipIntervals(backward: 10, forward: 30, for: techOne)
        XCTAssertEqual(store.loadShowSkipIntervals().map(\.showName), ["Daily Tech"])
        XCTAssertEqual(store.loadShowSkipIntervals().first?.backwardSeconds, 10)
        XCTAssertEqual(store.loadShowSkipIntervals().first?.forwardSeconds, 30)
        XCTAssertEqual(model.showSkipIntervalBadgeText, "Show -10s/+30s")
    }

    func testRememberingIsUnavailableForTrackWithoutAlbumOrArtist() {
        model.playFromLibrary(trackID: plain.id)
        XCTAssertFalse(model.canRememberSkipIntervalsForCurrentShow)
        XCTAssertFalse(model.rememberCurrentSkipIntervalsForCurrentShow())
    }

    func testNextEpisodeOfRememberedShowUsesItsSkipIntervals() {
        rememberSkipIntervals(backward: 10, forward: 30, for: techOne)
        model.playFromLibrary(trackID: news.id)
        XCTAssertEqual(model.backwardSkipSeconds, 15)
        XCTAssertEqual(model.forwardSkipSeconds, 15)
        model.playFromLibrary(trackID: techTwo.id)
        XCTAssertEqual(model.backwardSkipSeconds, 10)
        XCTAssertEqual(model.forwardSkipSeconds, 30)
    }

    func testSkipButtonsMoveByTheRememberedShowIntervals() {
        rememberSkipIntervals(backward: 10, forward: 30, for: techOne)
        model.seek(to: 100)
        model.skipForward()
        XCTAssertEqual(model.currentTime, 130, accuracy: 0.5)
        model.skipBackward()
        XCTAssertEqual(model.currentTime, 120, accuracy: 0.5)
        XCTAssertEqual(model.forwardSkipHelp, "Skip forward 30 seconds")
    }

    func testSwitchingToShowWithoutSettingRestoresDefaultSkipIntervals() {
        model.playFromLibrary(trackID: news.id)
        model.setBothSkipSeconds(45)
        rememberSkipIntervals(backward: 5, forward: 60, for: techOne)
        model.playFromLibrary(trackID: news.id)
        XCTAssertEqual(model.backwardSkipSeconds, 45)
        XCTAssertEqual(model.forwardSkipSeconds, 45)
        XCTAssertNil(model.showSkipIntervalBadgeText)
    }

    func testChangingSkipIntervalOnRememberedShowUpdatesThatShowWithoutChangingDefault() {
        rememberSkipIntervals(backward: 10, forward: 30, for: techOne)
        model.setForwardSkipSeconds(60)
        XCTAssertEqual(store.loadShowSkipIntervals().first?.forwardSeconds, 60)
        XCTAssertEqual(model.defaultForwardSkipSeconds, 15)
        XCTAssertEqual(preferences.loadPreferences().forwardSkipSeconds, 15)
        model.playFromLibrary(trackID: news.id)
        XCTAssertEqual(model.forwardSkipSeconds, 15)
        model.playFromLibrary(trackID: techTwo.id)
        XCTAssertEqual(model.forwardSkipSeconds, 60)
    }

    func testRememberingShowIntervalsRestoresDefaultChangedOnThatEpisode() {
        model.playFromLibrary(trackID: news.id)
        model.setBothSkipSeconds(30)
        model.playFromLibrary(trackID: techOne.id)
        model.setBackwardSkipSeconds(5)
        model.setForwardSkipSeconds(60)
        XCTAssertTrue(model.rememberCurrentSkipIntervalsForCurrentShow())
        XCTAssertEqual(model.defaultBackwardSkipSeconds, 30)
        XCTAssertEqual(model.defaultForwardSkipSeconds, 30)
        XCTAssertEqual(preferences.loadPreferences().backwardSkipSeconds, 30)
        model.playFromLibrary(trackID: news.id)
        XCTAssertEqual(model.backwardSkipSeconds, 30)
        XCTAssertEqual(model.forwardSkipSeconds, 30)
    }

    func testClearingShowSettingRestoresDefaultOnCurrentEpisode() {
        model.playFromLibrary(trackID: news.id)
        model.setBothSkipSeconds(45)
        rememberSkipIntervals(backward: 5, forward: 60, for: techOne)
        XCTAssertTrue(model.clearSkipIntervalsForCurrentShow())
        XCTAssertEqual(model.backwardSkipSeconds, 45)
        XCTAssertEqual(model.forwardSkipSeconds, 45)
        XCTAssertTrue(store.loadShowSkipIntervals().isEmpty)
        XCTAssertFalse(model.clearSkipIntervalsForCurrentShow())
    }

    func testForgettingOneShowFromListKeepsOtherShows() {
        rememberSkipIntervals(backward: 10, forward: 30, for: techOne)
        rememberSkipIntervals(backward: 5, forward: 5, for: news)
        XCTAssertTrue(model.clearSkipIntervals(forShowKey: "album:daily tech"))
        XCTAssertEqual(model.showSkipIntervals.map(\.showName), ["Morning News"])
    }

    func testForgetAllShowSettingsRestoresDefault() {
        model.playFromLibrary(trackID: news.id)
        model.setBothSkipSeconds(30)
        rememberSkipIntervals(backward: 5, forward: 60, for: techOne)
        XCTAssertTrue(model.clearAllShowSkipIntervals())
        XCTAssertEqual(model.backwardSkipSeconds, 30)
        XCTAssertEqual(model.forwardSkipSeconds, 30)
        XCTAssertFalse(model.clearAllShowSkipIntervals())
    }

    func testShowSkipIntervalsSurviveRelaunchAndApplyToCurrentEpisode() {
        rememberSkipIntervals(backward: 10, forward: 30, for: techOne)
        model.playFromLibrary(trackID: news.id)
        model.setBothSkipSeconds(45)
        let relaunched = makeModel()
        XCTAssertEqual(relaunched.backwardSkipSeconds, 10)
        XCTAssertEqual(relaunched.forwardSkipSeconds, 30)
        relaunched.playFromLibrary(trackID: news.id)
        XCTAssertEqual(relaunched.backwardSkipSeconds, 45)
        XCTAssertEqual(relaunched.forwardSkipSeconds, 45)
    }

    func testStatusAndMenuTitlesNameTheShow() {
        model.playFromLibrary(trackID: techOne.id)
        XCTAssertEqual(model.rememberSkipIntervalsForCurrentShowTitle, "Remember skip intervals back 15s, forward 15s for Daily Tech")
        model.setForwardSkipSeconds(30)
        XCTAssertEqual(model.rememberSkipIntervalsForCurrentShowTitle, "Remember skip intervals back 15s, forward 30s for Daily Tech")
        model.rememberCurrentSkipIntervalsForCurrentShow()
        XCTAssertEqual(model.showSkipIntervalStatusText, "Daily Tech uses skip back 15s and forward 30s")
        XCTAssertFalse(model.canRememberSkipIntervalsForCurrentShow)
        XCTAssertEqual(model.clearSkipIntervalsForCurrentShowTitle, "Use default skip intervals for Daily Tech")
        XCTAssertEqual(model.defaultSkipIntervalsLabel, "Default skip back 15s, forward 15s")
        XCTAssertEqual(model.showSkipIntervalSummary(for: model.showSkipIntervals[0]), "Forget Daily Tech (back 15s, forward 30s)")
    }

    func testResetOnRememberedShowSetsThatShowToFifteenSeconds() {
        model.playFromLibrary(trackID: news.id)
        model.setBothSkipSeconds(30)
        rememberSkipIntervals(backward: 5, forward: 60, for: techOne)
        model.resetSkipIntervals()
        XCTAssertEqual(store.loadShowSkipIntervals().first?.backwardSeconds, 15)
        XCTAssertEqual(store.loadShowSkipIntervals().first?.forwardSeconds, 15)
        XCTAssertEqual(model.defaultBackwardSkipSeconds, 30)
    }

    func testReloadingLibraryOnCurrentEpisodeKeepsDefaultSkipIntervalsFromBeforeIt() {
        model.playFromLibrary(trackID: news.id)
        model.setBothSkipSeconds(30)
        model.playFromLibrary(trackID: techOne.id)
        model.setBackwardSkipSeconds(5)
        model.setForwardSkipSeconds(60)
        XCTAssertTrue(model.reloadLibraryFromStore())
        XCTAssertTrue(model.rememberCurrentSkipIntervalsForCurrentShow())
        XCTAssertEqual(model.defaultBackwardSkipSeconds, 30)
        XCTAssertEqual(model.defaultForwardSkipSeconds, 30)
        XCTAssertEqual(preferences.loadPreferences().backwardSkipSeconds, 30)
        model.playFromLibrary(trackID: news.id)
        XCTAssertEqual(model.backwardSkipSeconds, 30)
        XCTAssertEqual(model.forwardSkipSeconds, 30)
        model.playFromLibrary(trackID: techTwo.id)
        XCTAssertEqual(model.backwardSkipSeconds, 5)
        XCTAssertEqual(model.forwardSkipSeconds, 60)
    }

    func testReloadingLibraryAfterSwitchingEpisodesStillSnapshotsDefaultsForTheNewEpisode() {
        model.playFromLibrary(trackID: news.id)
        model.setBothSkipSeconds(45)
        XCTAssertTrue(model.reloadLibraryFromStore())
        model.playFromLibrary(trackID: techOne.id)
        model.setBothSkipSeconds(10)
        XCTAssertTrue(model.rememberCurrentSkipIntervalsForCurrentShow())
        XCTAssertEqual(model.defaultBackwardSkipSeconds, 45)
        model.playFromLibrary(trackID: news.id)
        XCTAssertEqual(model.backwardSkipSeconds, 45)
    }
}
