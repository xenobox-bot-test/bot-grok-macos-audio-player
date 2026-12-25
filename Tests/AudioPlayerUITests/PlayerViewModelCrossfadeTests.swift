import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelCrossfadeTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var track: AudioTrack!
    private var nextTrack: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = StubAudioEngine()
        track = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", duration: 300, kind: .podcast)
        nextTrack = AudioTrack(url: URL(fileURLWithPath: "/lib/next.m4a"), title: "Next", duration: 300, kind: .podcast)
        makeModel(store: nil)
    }

    private func makeModel(store: InMemoryPlaybackPreferencesStore?) {
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track, nextTrack], currentTrackID: track.id),
            engine: engine
        )
        model = PlayerViewModel(library: [track, nextTrack], controller: controller, preferencesStore: store)
        model.selectQueueTrack(id: track.id)
    }

    private func startPlaying() {
        if !model.isPlaying {
            XCTAssertTrue(model.togglePlayPause())
        }
        XCTAssertTrue(model.isPlaying)
    }

    func testCrossfadeIsOffUntilTheListenerTurnsItOn() {
        XCTAssertFalse(model.isCrossfadeEnabled)
        XCTAssertEqual(model.crossfadeMenuTitle, "Crossfade Off")
        XCTAssertEqual(model.crossfadeMenuHelp, "Crossfade is off")
        XCTAssertNil(model.crossfadeStatusText)
        XCTAssertEqual(model.crossfadeLength, .fourSeconds)
    }

    func testTurningOnCrossfadeShowsTheChosenLengthInTheMenuTitle() {
        model.setCrossfade(enabled: true)
        XCTAssertTrue(model.isCrossfadeEnabled)
        XCTAssertEqual(model.crossfadeMenuTitle, "Crossfade 4 seconds")
        XCTAssertTrue(model.isCrossfadeLengthSelected(.fourSeconds))
    }

    func testChoosingALengthAlsoTurnsCrossfadeOn() {
        model.setCrossfadeLength(.eightSeconds)
        XCTAssertTrue(model.isCrossfadeEnabled)
        XCTAssertEqual(model.crossfadeLength, .eightSeconds)
        XCTAssertTrue(model.isCrossfadeLengthSelected(.eightSeconds))
        XCTAssertFalse(model.isCrossfadeLengthSelected(.fourSeconds))
    }

    func testToggleCrossfadeTurnsItOnAndOff() {
        model.toggleCrossfade()
        XCTAssertTrue(model.isCrossfadeEnabled)
        model.toggleCrossfade()
        XCTAssertFalse(model.isCrossfadeEnabled)
    }

    func testStatusShowsTheFadeInRightAfterATrackStarts() {
        model.setCrossfade(enabled: true)
        startPlaying()
        XCTAssertEqual(model.crossfadeStatusText, "Fading in 0%")
        model.refreshPlaybackProgress(elapsed: 2)
        XCTAssertEqual(model.crossfadeStatusText, "Fading in 50%")
        model.refreshPlaybackProgress(elapsed: 2)
        XCTAssertNil(model.crossfadeStatusText)
    }

    func testStatusShowsTheCrossfadeOutNearTheEndOfTheTrack() {
        model.setCrossfade(enabled: true)
        startPlaying()
        model.refreshPlaybackProgress(elapsed: 4)
        XCTAssertTrue(model.seek(to: 299))
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(model.crossfadeStatusText, "Crossfading out 25%")
    }

    func testCrossfadeChoiceIsSavedAndRestored() {
        let store = InMemoryPlaybackPreferencesStore()
        makeModel(store: store)
        model.setCrossfadeLength(.sixSeconds)
        XCTAssertTrue(store.loadPreferences().crossfadeEnabled)
        XCTAssertEqual(store.loadPreferences().crossfadeSeconds, 6)
        makeModel(store: store)
        XCTAssertTrue(model.isCrossfadeEnabled)
        XCTAssertEqual(model.crossfadeLength, .sixSeconds)
        model.setCrossfade(enabled: false)
        makeModel(store: store)
        XCTAssertFalse(model.isCrossfadeEnabled)
        XCTAssertEqual(model.crossfadeLength, .sixSeconds)
    }

    func testOlderPreferencesWithoutCrossfadeLoadWithCrossfadeOff() throws {
        let data = Data(#"{"rate":1,"silenceSkippingEnabled":false}"#.utf8)
        let preferences = try JSONDecoder().decode(PlaybackPreferences.self, from: data)
        XCTAssertFalse(preferences.crossfadeEnabled)
        XCTAssertEqual(preferences.crossfadeSeconds, 4)
    }
}
