import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelTrackTimeDisplayTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var track: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = StubAudioEngine()
        track = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", duration: 300, kind: .podcast)
        makeModel(store: nil)
    }

    private func makeModel(store: InMemoryPlaybackPreferencesStore?) {
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track], currentTrackID: track.id),
            engine: engine
        )
        model = PlayerViewModel(library: [track], controller: controller, preferencesStore: store)
    }

    private func loadTrack() {
        model.selectQueueTrack(id: track.id)
        XCTAssertEqual(model.duration, 300)
    }

    func testTrailingLabelShowsTheTrackLengthByDefault() {
        loadTrack()
        XCTAssertEqual(model.trackTimeDisplayMode, .duration)
        XCTAssertEqual(model.trailingTimeText(), "5:00")
    }

    func testClickingTheTrailingLabelCyclesThroughTheThreeModes() {
        loadTrack()
        XCTAssertTrue(model.seek(to: 60))
        model.cycleTrackTimeDisplayMode()
        XCTAssertEqual(model.trackTimeDisplayMode, .remaining)
        XCTAssertEqual(model.trailingTimeText(), "-4:00")
        model.cycleTrackTimeDisplayMode()
        XCTAssertEqual(model.trackTimeDisplayMode, .remainingAtCurrentSpeed)
        model.cycleTrackTimeDisplayMode()
        XCTAssertEqual(model.trackTimeDisplayMode, .duration)
        XCTAssertEqual(model.trailingTimeText(), "5:00")
    }

    func testRemainingAtCurrentSpeedShrinksWhenPlaybackIsFaster() {
        loadTrack()
        XCTAssertTrue(model.seek(to: 60))
        model.setRate(2)
        model.setTrackTimeDisplayMode(.remainingAtCurrentSpeed)
        XCTAssertEqual(model.trailingTimeText(), "-2:00")
        model.setTrackTimeDisplayMode(.remaining)
        XCTAssertEqual(model.trailingTimeText(), "-4:00")
    }

    func testRemainingLabelFollowsTheSliderWhileScrubbing() {
        loadTrack()
        XCTAssertTrue(model.seek(to: 60))
        model.setTrackTimeDisplayMode(.remaining)
        XCTAssertEqual(model.trailingTimeText(scrubProgress: 0.9), "-0:30")
        XCTAssertEqual(model.trailingTimeText(scrubProgress: nil), "-4:00")
    }

    func testRemainingModesShowZeroWithoutAMinusSignWhenNothingIsLoaded() {
        model.setTrackTimeDisplayMode(.remaining)
        XCTAssertEqual(model.duration, 0)
        XCTAssertEqual(model.trailingTimeText(), "0:00")
    }

    func testHelpTextNamesTheCurrentModeAndTheNextMode() {
        XCTAssertEqual(model.trackTimeDisplayHelp, "Showing track length. Click to show time remaining")
        model.setTrackTimeDisplayMode(.remainingAtCurrentSpeed)
        XCTAssertEqual(model.trackTimeDisplayHelp, "Showing time remaining at current speed. Click to show track length")
        XCTAssertTrue(model.isTrackTimeDisplayModeSelected(.remainingAtCurrentSpeed))
        XCTAssertFalse(model.isTrackTimeDisplayModeSelected(.duration))
        XCTAssertEqual(model.trackTimeDisplayModes, [.duration, .remaining, .remainingAtCurrentSpeed])
    }

    func testChosenModeIsSavedAndRestored() {
        let store = InMemoryPlaybackPreferencesStore()
        makeModel(store: store)
        model.setTrackTimeDisplayMode(.remainingAtCurrentSpeed)
        XCTAssertEqual(store.loadPreferences().trackTimeDisplayMode, "remainingAtCurrentSpeed")
        makeModel(store: store)
        XCTAssertEqual(model.trackTimeDisplayMode, .remainingAtCurrentSpeed)
        model.cycleTrackTimeDisplayMode()
        makeModel(store: store)
        XCTAssertEqual(model.trackTimeDisplayMode, .duration)
    }

    func testOlderPreferencesWithoutTheModeLoadWithTrackLength() throws {
        let data = Data(#"{"rate":1,"silenceSkippingEnabled":false}"#.utf8)
        let preferences = try JSONDecoder().decode(PlaybackPreferences.self, from: data)
        XCTAssertEqual(preferences.trackTimeDisplayMode, "duration")
    }

    func testUnknownStoredModeInPreferencesLoadsWithTrackLength() {
        let store = InMemoryPlaybackPreferencesStore(preferences: PlaybackPreferences(trackTimeDisplayMode: "countdown"))
        makeModel(store: store)
        XCTAssertEqual(model.trackTimeDisplayMode, .duration)
    }
}
