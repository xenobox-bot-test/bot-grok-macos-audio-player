import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class ShowSpeedStubEngine: AudioEngine {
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
final class PlayerViewModelShowSpeedTests: XCTestCase {
    private var engine: ShowSpeedStubEngine!
    private var store: InMemoryLibraryStore!
    private var preferences: InMemoryPlaybackPreferencesStore!
    private var techOne: AudioTrack!
    private var techTwo: AudioTrack!
    private var techByCase: AudioTrack!
    private var news: AudioTrack!
    private var artistOnly: AudioTrack!
    private var plain: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = ShowSpeedStubEngine()
        techOne = AudioTrack(url: URL(fileURLWithPath: "/lib/tech1.m4a"), title: "Tech 1", artist: "Host A", album: "Daily Tech", duration: 600, kind: .podcast)
        techTwo = AudioTrack(url: URL(fileURLWithPath: "/lib/tech2.m4a"), title: "Tech 2", artist: "Host A", album: "Daily Tech", duration: 600, kind: .podcast)
        techByCase = AudioTrack(url: URL(fileURLWithPath: "/lib/tech3.m4a"), title: "Tech 3", artist: "Host A", album: "daily tech", duration: 600, kind: .podcast)
        news = AudioTrack(url: URL(fileURLWithPath: "/lib/news.m4a"), title: "News 1", artist: "Host B", album: "Morning News", duration: 600, kind: .podcast)
        artistOnly = AudioTrack(url: URL(fileURLWithPath: "/lib/solo.mp3"), title: "Solo", artist: "Solo Artist", duration: 600, kind: .music)
        plain = AudioTrack(url: URL(fileURLWithPath: "/lib/plain.mp3"), title: "Plain", duration: 600, kind: .music)
        store = InMemoryLibraryStore(tracks: allTracks)
        preferences = InMemoryPlaybackPreferencesStore()
        model = makeModel()
    }

    private var allTracks: [AudioTrack] {
        [techOne, techTwo, techByCase, news, artistOnly, plain]
    }

    private func makeModel(queue: [AudioTrack]? = nil) -> PlayerViewModel {
        let tracks = queue ?? allTracks
        let controller = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: tracks.first?.id),
            engine: engine
        )
        return PlayerViewModel(library: allTracks, controller: controller, libraryStore: store, preferencesStore: preferences)
    }

    private func rememberSpeed(_ rate: Float, for track: AudioTrack) {
        model.playFromLibrary(trackID: track.id)
        model.setRate(rate)
        XCTAssertTrue(model.rememberCurrentSpeedForCurrentShow())
    }

    func testRememberingCurrentSpeedStoresItForTheShow() {
        model.playFromLibrary(trackID: techOne.id)
        model.setRate(1.5)
        XCTAssertEqual(model.currentShowName, "Daily Tech")
        XCTAssertEqual(model.rememberSpeedForCurrentShowTitle, "Remember 1.5x for Daily Tech")
        XCTAssertTrue(model.canRememberSpeedForCurrentShow)
        XCTAssertTrue(model.rememberCurrentSpeedForCurrentShow())
        XCTAssertEqual(store.loadShowPlaybackSpeeds(), [ShowPlaybackSpeed(showKey: "album:daily tech", showName: "Daily Tech", rate: 1.5)])
        XCTAssertTrue(model.currentShowHasRememberedSpeed)
        XCTAssertFalse(model.canRememberSpeedForCurrentShow)
        XCTAssertEqual(model.showSpeedBadgeText, "Show 1.5x")
        XCTAssertEqual(model.showSpeedStatusText, "Daily Tech plays at 1.5x")
    }

    func testRememberingSameSpeedAgainReportsNoChange() {
        rememberSpeed(1.5, for: techOne)
        XCTAssertFalse(model.rememberCurrentSpeedForCurrentShow())
    }

    func testOtherEpisodeOfSameShowPlaysAtRememberedSpeed() {
        rememberSpeed(1.5, for: techOne)
        model.setRate(1.0)
        XCTAssertEqual(model.rate, PlaybackRate(1.0))
        model.playFromLibrary(trackID: techTwo.id)
        XCTAssertEqual(model.rate, PlaybackRate(1.5))
        XCTAssertEqual(engine.rate, 1.5)
    }

    func testShowMatchingIgnoresAlbumLetterCase() {
        rememberSpeed(1.75, for: techOne)
        model.playFromLibrary(trackID: techByCase.id)
        XCTAssertEqual(model.rate, PlaybackRate(1.75))
    }

    func testTrackFromAnotherShowRestoresDefaultSpeed() {
        model.setRate(1.25)
        rememberSpeed(2.0, for: techOne)
        XCTAssertEqual(model.defaultPlaybackRate, PlaybackRate(1.25))
        model.playFromLibrary(trackID: news.id)
        XCTAssertEqual(model.rate, PlaybackRate(1.25))
        XCTAssertNil(model.showSpeedBadgeText)
    }

    func testTrackWithoutShowRestoresDefaultSpeed() {
        model.setRate(0.75)
        rememberSpeed(1.5, for: techOne)
        model.playFromLibrary(trackID: plain.id)
        XCTAssertEqual(model.rate, PlaybackRate(0.75))
        XCTAssertNil(model.currentShowName)
        XCTAssertFalse(model.rememberCurrentSpeedForCurrentShow())
    }

    func testArtistIsUsedAsShowWhenAlbumIsMissing() {
        rememberSpeed(1.5, for: artistOnly)
        XCTAssertEqual(store.loadShowPlaybackSpeeds().first?.showKey, "artist:solo artist")
        XCTAssertEqual(model.currentShowName, "Solo Artist")
    }

    func testNextAndPreviousApplyShowSpeeds() {
        rememberSpeed(1.5, for: techOne)
        model.playFromLibrary(trackID: news.id)
        model.setRate(1.25)
        model.previous()
        XCTAssertEqual(model.currentTrack, techByCase)
        XCTAssertEqual(model.rate, PlaybackRate(1.5))
        model.next()
        XCTAssertEqual(model.currentTrack, news)
        XCTAssertEqual(model.rate, PlaybackRate(1.25))
    }

    func testSelectingQueueTrackAppliesShowSpeed() {
        rememberSpeed(2.0, for: techOne)
        model.selectQueueTrack(id: news.id)
        XCTAssertEqual(model.rate, PlaybackRate(1.0))
        model.selectQueueTrack(id: techTwo.id)
        XCTAssertEqual(model.rate, PlaybackRate(2.0))
    }

    func testAutomaticAdvanceToNextEpisodeKeepsShowSpeedOnRefresh() {
        rememberSpeed(1.5, for: techOne)
        model.playFromLibrary(trackID: techOne.id)
        model.setRepeatMode(.all)
        model.controller.trackDidFinish()
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(model.currentTrack, techTwo)
        XCTAssertEqual(model.rate, PlaybackRate(1.5))
    }

    func testChangingSpeedWhileShowSpeedIsActiveDoesNotChangeDefaultSpeed() {
        model.setRate(1.25)
        rememberSpeed(1.5, for: techOne)
        model.setRate(1.75)
        XCTAssertEqual(model.rate, PlaybackRate(1.75))
        XCTAssertEqual(model.defaultPlaybackRate, PlaybackRate(1.25))
        XCTAssertEqual(preferences.loadPreferences().rate, 1.25)
        XCTAssertEqual(model.showSpeedStatusText, "Daily Tech remembers 1.5x")
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(model.rate, PlaybackRate(1.75))
    }

    func testTemporarySpeedChangeIsReplacedByRememberedSpeedOnReturn() {
        rememberSpeed(1.5, for: techOne)
        model.setRate(0.5)
        model.playFromLibrary(trackID: news.id)
        model.playFromLibrary(trackID: techOne.id)
        XCTAssertEqual(model.rate, PlaybackRate(1.5))
    }

    func testChangingSpeedOnTrackWithoutShowSpeedUpdatesDefaultSpeed() {
        rememberSpeed(1.5, for: techOne)
        model.playFromLibrary(trackID: news.id)
        model.setRate(1.75)
        XCTAssertEqual(model.defaultPlaybackRate, PlaybackRate(1.75))
        XCTAssertEqual(preferences.loadPreferences().rate, 1.75)
        XCTAssertEqual(model.defaultPlaybackRateLabel, "Default speed 1.75x")
    }

    func testSavingOtherPreferencesKeepsDefaultSpeedWhileShowSpeedIsActive() {
        model.setRate(1.25)
        rememberSpeed(1.5, for: techOne)
        model.toggleMute()
        XCTAssertEqual(preferences.loadPreferences().rate, 1.25)
    }

    func testClearingShowSpeedRestoresDefaultSpeedForCurrentTrack() {
        model.setRate(1.25)
        rememberSpeed(2.0, for: techOne)
        XCTAssertEqual(model.clearSpeedForCurrentShowTitle, "Use default speed for Daily Tech")
        XCTAssertTrue(model.clearSpeedForCurrentShow())
        XCTAssertEqual(model.rate, PlaybackRate(1.25))
        XCTAssertFalse(model.currentShowHasRememberedSpeed)
        XCTAssertNil(model.showSpeedBadgeText)
        XCTAssertEqual(store.loadShowPlaybackSpeeds(), [])
        XCTAssertFalse(model.clearSpeedForCurrentShow())
    }

    func testForgettingAnotherShowKeepsCurrentShowSpeed() {
        rememberSpeed(1.5, for: techOne)
        rememberSpeed(2.0, for: news)
        model.playFromLibrary(trackID: techOne.id)
        XCTAssertTrue(model.clearSpeed(forShowKey: "album:morning news"))
        XCTAssertEqual(model.rate, PlaybackRate(1.5))
        XCTAssertEqual(model.showPlaybackSpeeds.map(\.showName), ["Daily Tech"])
        XCTAssertFalse(model.clearSpeed(forShowKey: "album:missing"))
    }

    func testClearingAllShowSpeedsRestoresDefaultSpeed() {
        model.setRate(0.75)
        rememberSpeed(1.5, for: techOne)
        rememberSpeed(2.0, for: news)
        model.playFromLibrary(trackID: techTwo.id)
        XCTAssertTrue(model.clearAllShowSpeeds())
        XCTAssertEqual(model.rate, PlaybackRate(0.75))
        XCTAssertTrue(model.showPlaybackSpeeds.isEmpty)
        XCTAssertFalse(model.clearAllShowSpeeds())
    }

    func testShowSpeedsAndDefaultSpeedSurviveRelaunch() {
        model.setRate(1.25)
        rememberSpeed(1.5, for: techOne)
        model.playFromLibrary(trackID: news.id)
        let relaunched = makeModel(queue: [techTwo, news])
        XCTAssertEqual(relaunched.currentTrack, techTwo)
        XCTAssertEqual(relaunched.rate, PlaybackRate(1.5))
        XCTAssertEqual(relaunched.defaultPlaybackRate, PlaybackRate(1.25))
        relaunched.playFromLibrary(trackID: news.id)
        XCTAssertEqual(relaunched.rate, PlaybackRate(1.25))
    }

    func testRememberedSpeedForTrackLookup() {
        rememberSpeed(1.5, for: techOne)
        XCTAssertEqual(model.rememberedSpeed(for: techTwo), PlaybackRate(1.5))
        XCTAssertNil(model.rememberedSpeed(for: news))
        XCTAssertNil(model.rememberedSpeed(for: plain))
    }

    func testReloadingLibraryFromStorePicksUpShowSpeeds() {
        model.playFromLibrary(trackID: techOne.id)
        store.saveShowPlaybackSpeeds([ShowPlaybackSpeed(showKey: "album:daily tech", showName: "Daily Tech", rate: 1.75)])
        XCTAssertTrue(model.reloadLibraryFromStore())
        XCTAssertEqual(model.rate, PlaybackRate(1.75))
    }
}
