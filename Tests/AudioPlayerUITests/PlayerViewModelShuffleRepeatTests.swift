import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelShuffleRepeatTests: XCTestCase {
    private var tracks: [AudioTrack] = []
    private var preferences: InMemoryPlaybackPreferencesStore!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        tracks = ["One", "Two", "Three"].map {
            AudioTrack(url: URL(fileURLWithPath: "/lib/\($0).m4a"), title: $0, duration: 600, kind: .podcast)
        }
        preferences = InMemoryPlaybackPreferencesStore()
        model = makeModel()
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: tracks[0].id),
            engine: StubAudioEngine()
        )
        return PlayerViewModel(library: tracks, controller: controller, preferencesStore: preferences)
    }

    func testButtonsStartWithShuffleOffAndRepeatOff() {
        XCTAssertFalse(model.isShuffleEnabled)
        XCTAssertEqual(model.repeatMode, .off)
        XCTAssertEqual(model.shuffleButtonHelp, "Shuffle Off")
        XCTAssertEqual(model.repeatButtonHelp, "Repeat Off")
        XCTAssertFalse(model.isRepeatActive)
    }

    func testRepeatButtonCyclesModesAndSavesEachChoice() {
        model.cycleRepeatMode()
        XCTAssertEqual(model.repeatButtonHelp, "Repeat All")
        XCTAssertEqual(model.repeatButtonSymbolName, "repeat")
        XCTAssertTrue(model.isRepeatActive)
        XCTAssertEqual(preferences.loadPreferences().repeatMode, .all)
        model.cycleRepeatMode()
        XCTAssertEqual(model.repeatButtonHelp, "Repeat One")
        XCTAssertEqual(model.repeatButtonSymbolName, "repeat.1")
        XCTAssertEqual(preferences.loadPreferences().repeatMode, .one)
        model.cycleRepeatMode()
        XCTAssertEqual(model.repeatMode, .off)
        XCTAssertEqual(preferences.loadPreferences().repeatMode, .off)
    }

    func testChoosingRepeatModeFromMenuSavesIt() {
        model.setRepeatMode(.all)
        XCTAssertEqual(model.repeatMode, .all)
        XCTAssertEqual(preferences.loadPreferences().repeatMode, .all)
    }

    func testShuffleButtonTogglesAndSavesState() {
        model.toggleShuffle()
        XCTAssertTrue(model.isShuffleEnabled)
        XCTAssertEqual(model.shuffleButtonHelp, "Shuffle On")
        XCTAssertTrue(preferences.loadPreferences().shuffleEnabled)
        model.toggleShuffle()
        XCTAssertFalse(model.isShuffleEnabled)
        XCTAssertFalse(preferences.loadPreferences().shuffleEnabled)
    }

    func testRepeatAllContinuesQueueAfterTrackFinishesThroughViewModel() {
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[2].id))
        model.setRepeatMode(.all)
        model.controller.trackDidFinish()
        XCTAssertEqual(model.currentTrack?.id, tracks[0].id)
        XCTAssertTrue(model.isPlaying)
    }

    func testShuffleAndRepeatAreRestoredWhenTheAppRelaunches() {
        model.setRepeatMode(.one)
        model.toggleShuffle()
        let relaunched = makeModel()
        XCTAssertEqual(relaunched.repeatMode, .one)
        XCTAssertTrue(relaunched.isShuffleEnabled)
    }

    func testChangingVolumeKeepsSavedShuffleAndRepeat() {
        model.setRepeatMode(.all)
        model.toggleShuffle()
        model.setVolume(0.4)
        let saved = preferences.loadPreferences()
        XCTAssertEqual(saved.repeatMode, .all)
        XCTAssertTrue(saved.shuffleEnabled)
        XCTAssertEqual(saved.volume, 0.4, accuracy: 0.0001)
    }
}
