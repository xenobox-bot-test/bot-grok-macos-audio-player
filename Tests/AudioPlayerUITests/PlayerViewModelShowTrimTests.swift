import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class ShowTrimStubEngine: AudioEngine {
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
final class PlayerViewModelShowTrimTests: XCTestCase {
    private var engine: ShowTrimStubEngine!
    private var store: InMemoryLibraryStore!
    private var techOne: AudioTrack!
    private var techTwo: AudioTrack!
    private var news: AudioTrack!
    private var artistOnly: AudioTrack!
    private var plain: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = ShowTrimStubEngine()
        techOne = AudioTrack(url: URL(fileURLWithPath: "/lib/tech1.m4a"), title: "Tech 1", artist: "Host A", album: "Daily Tech", duration: 600, kind: .podcast)
        techTwo = AudioTrack(url: URL(fileURLWithPath: "/lib/tech2.m4a"), title: "Tech 2", artist: "Host A", album: "Daily Tech", duration: 600, kind: .podcast)
        news = AudioTrack(url: URL(fileURLWithPath: "/lib/news.m4a"), title: "News 1", artist: "Host B", album: "Morning News", duration: 600, kind: .podcast)
        artistOnly = AudioTrack(url: URL(fileURLWithPath: "/lib/solo.mp3"), title: "Solo", artist: "Solo Artist", duration: 600, kind: .music)
        plain = AudioTrack(url: URL(fileURLWithPath: "/lib/plain.mp3"), title: "Plain", duration: 600, kind: .music)
        store = InMemoryLibraryStore(tracks: allTracks)
        model = makeModel()
    }

    private var allTracks: [AudioTrack] {
        [techOne, techTwo, news, artistOnly, plain]
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(
            playlist: Playlist(tracks: allTracks, currentTrackID: techOne.id),
            engine: engine
        )
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(library: allTracks, controller: controller, libraryStore: store)
    }

    func testSettingIntroAndOutroStoresTrimForCurrentShow() {
        model.playFromLibrary(trackID: techOne.id)
        XCTAssertTrue(model.setIntroSkipForCurrentShow(30))
        XCTAssertTrue(model.setOutroSkipForCurrentShow(45))
        XCTAssertEqual(store.loadShowTrims(), [ShowTrim(showKey: "album:daily tech", showName: "Daily Tech", introSeconds: 30, outroSeconds: 45)])
        XCTAssertEqual(model.showTrimBadgeText, "Intro 0:30, Outro 0:45")
        XCTAssertEqual(model.showTrimStatusText, "Daily Tech skips intro 0:30, outro 0:45")
        XCTAssertEqual(model.controller.introSkipSeconds, 30)
        XCTAssertEqual(model.controller.outroSkipSeconds, 45)
    }

    func testSettingSameIntroAgainReportsNoChange() {
        model.playFromLibrary(trackID: techOne.id)
        XCTAssertTrue(model.setIntroSkipForCurrentShow(30))
        XCTAssertFalse(model.setIntroSkipForCurrentShow(30))
    }

    func testOtherEpisodeOfSameShowSkipsRememberedIntroWhenPlayed() {
        model.playFromLibrary(trackID: techOne.id)
        model.setIntroSkipForCurrentShow(30)
        model.playFromLibrary(trackID: techTwo.id)
        XCTAssertEqual(engine.currentTime, 30)
        XCTAssertEqual(model.showTrimBadgeText, "Intro 0:30")
    }

    func testEpisodeOfShowWithoutTrimStartsAtBeginning() {
        model.playFromLibrary(trackID: techOne.id)
        model.setIntroSkipForCurrentShow(30)
        model.playFromLibrary(trackID: news.id)
        XCTAssertEqual(engine.currentTime, 0)
        XCTAssertNil(model.showTrimBadgeText)
        XCTAssertEqual(model.controller.introSkipSeconds, 0)
        XCTAssertEqual(model.showTrimStatusText, "Morning News plays without intro or outro skip")
    }

    func testArtistOnlyTrackUsesArtistAsShow() {
        model.playFromLibrary(trackID: artistOnly.id)
        XCTAssertTrue(model.setOutroSkipForCurrentShow(20))
        XCTAssertEqual(store.loadShowTrims().map(\.showKey), ["artist:solo artist"])
    }

    func testTrackWithoutAlbumOrArtistCannotEditTrim() {
        model.playFromLibrary(trackID: plain.id)
        XCTAssertFalse(model.canEditTrimForCurrentShow)
        XCTAssertFalse(model.setIntroSkipForCurrentShow(30))
        XCTAssertNil(model.showTrimStatusText)
    }

    func testIntroFromCurrentPositionUsesRoundedCurrentTime() {
        model.playFromLibrary(trackID: techOne.id)
        XCTAssertFalse(model.canUseCurrentTimeForIntro)
        model.seek(to: 42.4)
        XCTAssertTrue(model.canUseCurrentTimeForIntro)
        XCTAssertEqual(model.setIntroFromCurrentTimeTitle, "Skip intro up to 0:42")
        XCTAssertTrue(model.setIntroSkipForCurrentShowFromCurrentTime())
        XCTAssertEqual(model.currentShowIntroSeconds, 42)
    }

    func testOutroFromCurrentPositionUsesRemainingTime() {
        model.playFromLibrary(trackID: techOne.id)
        model.seek(to: 540)
        XCTAssertTrue(model.canUseCurrentTimeForOutro)
        XCTAssertEqual(model.setOutroFromCurrentTimeTitle, "Skip outro from 9:00 (1:00 before the end)")
        XCTAssertTrue(model.setOutroSkipForCurrentShowFromCurrentTime())
        XCTAssertEqual(model.currentShowOutroSeconds, 60)
    }

    func testOutroSkipFinishesEpisodeAndContinuesWithNextEpisode() {
        model.controller.setRepeatMode(.all)
        model.playFromLibrary(trackID: techOne.id)
        model.setOutroSkipForCurrentShow(60)
        engine.currentTime = 540
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(model.controller.outroSkipCount, 1)
        XCTAssertEqual(model.currentTrack?.id, techTwo.id)
        XCTAssertTrue(model.isPlaying)
    }

    func testClearingIntroKeepsOutroAndClearingShowRemovesBoth() {
        model.playFromLibrary(trackID: techOne.id)
        model.setIntroSkipForCurrentShow(30)
        model.setOutroSkipForCurrentShow(45)
        XCTAssertTrue(model.clearIntroSkipForCurrentShow())
        XCTAssertEqual(model.currentShowIntroSeconds, 0)
        XCTAssertEqual(model.currentShowOutroSeconds, 45)
        XCTAssertTrue(model.clearTrimForCurrentShow())
        XCTAssertFalse(model.currentShowHasTrim)
        XCTAssertTrue(store.loadShowTrims().isEmpty)
        XCTAssertEqual(model.controller.outroSkipSeconds, 0)
    }

    func testClearingTrimForListedShowAndAllShows() {
        model.playFromLibrary(trackID: techOne.id)
        model.setIntroSkipForCurrentShow(30)
        model.playFromLibrary(trackID: news.id)
        model.setOutroSkipForCurrentShow(15)
        XCTAssertEqual(model.showTrims.count, 2)
        XCTAssertEqual(model.showTrimSummary(for: model.showTrims[0]), "intro 0:30")
        XCTAssertTrue(model.clearTrim(forShowKey: "album:daily tech"))
        XCTAssertEqual(model.showTrims.map(\.showName), ["Morning News"])
        XCTAssertTrue(model.clearAllShowTrims())
        XCTAssertTrue(model.showTrims.isEmpty)
        XCTAssertFalse(model.clearAllShowTrims())
        XCTAssertTrue(store.loadShowTrims().isEmpty)
    }

    func testShowTrimsSurviveRelaunchFromLibraryStore() {
        model.playFromLibrary(trackID: techOne.id)
        model.setIntroSkipForCurrentShow(25)
        model.setOutroSkipForCurrentShow(35)
        let relaunched = makeModel()
        XCTAssertEqual(relaunched.showTrims, [ShowTrim(showKey: "album:daily tech", showName: "Daily Tech", introSeconds: 25, outroSeconds: 35)])
        XCTAssertEqual(relaunched.controller.introSkipSeconds, 25)
        relaunched.togglePlayPause()
        XCTAssertEqual(engine.currentTime, 25)
    }

    func testReloadLibraryFromStorePicksUpShowTrims() {
        model.playFromLibrary(trackID: techOne.id)
        store.saveShowTrims([ShowTrim(showKey: "album:daily tech", showName: "Daily Tech", introSeconds: 10, outroSeconds: 0)])
        XCTAssertTrue(model.reloadLibraryFromStore())
        XCTAssertEqual(model.currentShowIntroSeconds, 10)
        XCTAssertEqual(model.controller.introSkipSeconds, 10)
    }

    func testShowTrimDoesNotChangeRememberedShowSpeed() {
        model.playFromLibrary(trackID: techOne.id)
        model.setRate(1.5)
        XCTAssertTrue(model.rememberCurrentSpeedForCurrentShow())
        model.setIntroSkipForCurrentShow(30)
        XCTAssertEqual(store.loadShowPlaybackSpeeds().map(\.rate), [1.5])
        XCTAssertEqual(model.rate, PlaybackRate(1.5))
    }

    func testNegativeIntroIsTreatedAsNoIntroSkip() {
        model.playFromLibrary(trackID: techOne.id)
        XCTAssertFalse(model.setIntroSkipForCurrentShow(-10))
        XCTAssertTrue(store.loadShowTrims().isEmpty)
    }
}
