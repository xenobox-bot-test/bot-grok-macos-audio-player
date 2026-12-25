import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class ShowSilenceStubEngine: AudioEngine {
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
final class PlayerViewModelShowSilenceSkippingTests: XCTestCase {
    private var engine: ShowSilenceStubEngine!
    private var store: InMemoryLibraryStore!
    private var preferences: InMemoryPlaybackPreferencesStore!
    private var techOne: AudioTrack!
    private var techTwo: AudioTrack!
    private var news: AudioTrack!
    private var plain: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = ShowSilenceStubEngine()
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

    private func rememberSilenceSkipping(_ enabled: Bool, threshold: Double? = nil, for track: AudioTrack) {
        model.playFromLibrary(trackID: track.id)
        model.setSilenceSkipping(enabled: enabled)
        if let threshold {
            model.setSilenceThreshold(dBFS: threshold)
        }
        XCTAssertTrue(model.rememberCurrentSilenceSkippingForCurrentShow())
    }

    func testRememberingStoresCurrentSkipSilenceAndThresholdForTheShow() {
        rememberSilenceSkipping(true, threshold: -50, for: techOne)
        XCTAssertEqual(store.loadShowSilenceSettings().map(\.showName), ["Daily Tech"])
        XCTAssertEqual(store.loadShowSilenceSettings().first?.isEnabled, true)
        XCTAssertEqual(store.loadShowSilenceSettings().first?.thresholdDBFS, -50)
        XCTAssertEqual(model.showSilenceSkippingBadgeText, "Show skip on")
    }

    func testRememberingIsUnavailableForTrackWithoutAlbumOrArtist() {
        model.playFromLibrary(trackID: plain.id)
        XCTAssertFalse(model.canRememberSilenceSkippingForCurrentShow)
        XCTAssertFalse(model.rememberCurrentSilenceSkippingForCurrentShow())
    }

    func testNextEpisodeOfRememberedShowTurnsSkipSilenceOnWhenDefaultIsOff() {
        rememberSilenceSkipping(true, for: techOne)
        model.playFromLibrary(trackID: news.id)
        model.setSilenceSkipping(enabled: false)
        XCTAssertFalse(model.isSilenceSkippingEnabled)
        model.playFromLibrary(trackID: techTwo.id)
        XCTAssertTrue(model.isSilenceSkippingEnabled)
    }

    func testSwitchingToShowWithoutSettingRestoresDefaultSkipSilence() {
        model.setSilenceSkipping(enabled: false)
        rememberSilenceSkipping(true, threshold: -30, for: techOne)
        model.playFromLibrary(trackID: news.id)
        XCTAssertFalse(model.isSilenceSkippingEnabled)
        XCTAssertEqual(model.silenceThresholdDBFS, -40)
        XCTAssertNil(model.showSilenceSkippingBadgeText)
    }

    func testRememberedShowThresholdAppliesWhenSwitchingEpisodes() {
        rememberSilenceSkipping(true, threshold: -30, for: techOne)
        model.playFromLibrary(trackID: news.id)
        XCTAssertEqual(model.silenceThresholdDBFS, -40)
        model.next()
        if model.currentTrack?.id != techTwo.id {
            model.playFromLibrary(trackID: techTwo.id)
        }
        XCTAssertEqual(model.silenceThresholdDBFS, -30)
    }

    func testTogglingSkipSilenceOnRememberedShowUpdatesThatShowWithoutChangingDefault() {
        rememberSilenceSkipping(true, for: techOne)
        model.setSilenceSkipping(enabled: false)
        XCTAssertEqual(store.loadShowSilenceSettings().first?.isEnabled, false)
        XCTAssertFalse(model.defaultSilenceSkippingEnabled)
        model.playFromLibrary(trackID: news.id)
        XCTAssertFalse(model.isSilenceSkippingEnabled)
        model.setSilenceSkipping(enabled: true)
        model.playFromLibrary(trackID: techTwo.id)
        XCTAssertFalse(model.isSilenceSkippingEnabled)
        XCTAssertEqual(model.showSilenceSkippingBadgeText, "Show skip off")
    }

    func testChangingThresholdOnRememberedShowUpdatesThatShowOnly() {
        rememberSilenceSkipping(true, threshold: -50, for: techOne)
        model.setSilenceThreshold(dBFS: -25)
        XCTAssertEqual(store.loadShowSilenceSettings().first?.thresholdDBFS, -25)
        XCTAssertEqual(model.defaultSilenceThresholdDBFS, -40)
        model.playFromLibrary(trackID: news.id)
        XCTAssertEqual(model.silenceThresholdDBFS, -40)
    }

    func testClearingShowSettingRestoresDefaultOnCurrentEpisode() {
        model.setSilenceSkipping(enabled: false)
        rememberSilenceSkipping(true, threshold: -30, for: techOne)
        XCTAssertTrue(model.clearSilenceSkippingForCurrentShow())
        XCTAssertFalse(model.isSilenceSkippingEnabled)
        XCTAssertEqual(model.silenceThresholdDBFS, -40)
        XCTAssertTrue(store.loadShowSilenceSettings().isEmpty)
    }

    func testForgettingOneShowFromListKeepsOtherShows() {
        rememberSilenceSkipping(true, for: techOne)
        rememberSilenceSkipping(true, for: news)
        XCTAssertTrue(model.clearSilenceSkipping(forShowKey: "album:daily tech"))
        XCTAssertEqual(model.showSilenceSettings.map(\.showName), ["Morning News"])
    }

    func testForgetAllShowSettingsRestoresDefault() {
        model.setSilenceSkipping(enabled: false)
        rememberSilenceSkipping(true, for: techOne)
        XCTAssertTrue(model.clearAllShowSilenceSettings())
        XCTAssertFalse(model.isSilenceSkippingEnabled)
        XCTAssertFalse(model.clearAllShowSilenceSettings())
    }

    func testShowSettingsSurviveRelaunchAndApplyToCurrentEpisode() {
        rememberSilenceSkipping(true, threshold: -50, for: techOne)
        model.playFromLibrary(trackID: news.id)
        model.setSilenceSkipping(enabled: false)
        let relaunched = makeModel()
        relaunched.playFromLibrary(trackID: techTwo.id)
        XCTAssertTrue(relaunched.isSilenceSkippingEnabled)
        XCTAssertEqual(relaunched.silenceThresholdDBFS, -50)
        XCTAssertFalse(relaunched.defaultSilenceSkippingEnabled)
    }

    func testRememberingShowSettingRestoresDefaultChangedOnThatEpisode() {
        model.playFromLibrary(trackID: news.id)
        model.setSilenceSkipping(enabled: true)
        model.playFromLibrary(trackID: techOne.id)
        model.setSilenceSkipping(enabled: false)
        model.setSilenceThreshold(dBFS: -30)
        XCTAssertTrue(model.rememberCurrentSilenceSkippingForCurrentShow())
        XCTAssertTrue(model.defaultSilenceSkippingEnabled)
        XCTAssertEqual(model.defaultSilenceThresholdDBFS, -40)
        XCTAssertTrue(preferences.loadPreferences().silenceSkippingEnabled)
        model.playFromLibrary(trackID: news.id)
        XCTAssertTrue(model.isSilenceSkippingEnabled)
        XCTAssertEqual(model.silenceThresholdDBFS, -40)
    }

    func testRememberedShowChangeDoesNotOverwriteSavedDefaultSkipSilence() {
        model.playFromLibrary(trackID: news.id)
        model.setSilenceSkipping(enabled: true)
        rememberSilenceSkipping(false, for: techOne)
        model.setSilenceSkipping(enabled: true)
        model.setSilenceThreshold(dBFS: -25)
        XCTAssertTrue(preferences.loadPreferences().silenceSkippingEnabled)
        XCTAssertEqual(preferences.loadPreferences().silenceThresholdDBFS, -40)
        model.playFromLibrary(trackID: news.id)
        XCTAssertTrue(model.isSilenceSkippingEnabled)
        XCTAssertEqual(model.silenceThresholdDBFS, -40)
    }

    func testStatusAndMenuTitlesNameTheShow() {
        model.playFromLibrary(trackID: techOne.id)
        XCTAssertEqual(model.rememberSilenceSkippingForCurrentShowTitle, "Remember skip silence off for Daily Tech")
        model.setSilenceSkipping(enabled: true)
        XCTAssertEqual(model.rememberSilenceSkippingForCurrentShowTitle, "Remember skip silence on for Daily Tech")
        model.rememberCurrentSilenceSkippingForCurrentShow()
        XCTAssertEqual(model.showSilenceSkippingStatusText, "Daily Tech remembers skip silence on at -40 dB")
        XCTAssertFalse(model.canRememberSilenceSkippingForCurrentShow)
        XCTAssertEqual(model.clearSilenceSkippingForCurrentShowTitle, "Use default skip silence for Daily Tech")
    }
}
