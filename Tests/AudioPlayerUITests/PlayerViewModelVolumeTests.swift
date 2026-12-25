import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelVolumeTests: XCTestCase {
    private var episode: AudioTrack!
    private var preferences: InMemoryPlaybackPreferencesStore!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        episode = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", duration: 600, kind: .podcast)
        preferences = InMemoryPlaybackPreferencesStore()
        model = makeModel()
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(
            playlist: Playlist(tracks: [episode], currentTrackID: episode.id),
            engine: StubAudioEngine()
        )
        return PlayerViewModel(library: [episode], controller: controller, preferencesStore: preferences)
    }

    func testVolumeControlStartsAtFullVolume() {
        XCTAssertEqual(model.volume, 1)
        XCTAssertFalse(model.isMuted)
        XCTAssertEqual(model.displayedVolume, 1)
        XCTAssertEqual(model.volumePercentLabel, "100%")
        XCTAssertEqual(model.volumeSymbolName, "speaker.wave.3.fill")
        XCTAssertEqual(model.muteButtonHelp, "Mute")
    }

    func testSettingVolumeUpdatesLabelAndSavesPreferences() {
        model.setVolume(0.4)
        XCTAssertEqual(model.volume, 0.4, accuracy: 0.0001)
        XCTAssertEqual(model.volumePercentLabel, "40%")
        XCTAssertEqual(preferences.loadPreferences().volume, 0.4, accuracy: 0.0001)
    }

    func testMuteShowsZeroOnSliderAndKeepsChosenVolumeForUnmute() {
        model.setVolume(0.7)
        model.toggleMute()
        XCTAssertTrue(model.isMuted)
        XCTAssertEqual(model.displayedVolume, 0)
        XCTAssertEqual(model.volumePercentLabel, "0%")
        XCTAssertEqual(model.volumeSymbolName, "speaker.slash.fill")
        XCTAssertEqual(model.muteButtonHelp, "Unmute")
        XCTAssertEqual(model.volume, 0.7, accuracy: 0.0001)
        XCTAssertTrue(preferences.loadPreferences().isMuted)
        model.toggleMute()
        XCTAssertFalse(model.isMuted)
        XCTAssertEqual(model.displayedVolume, 0.7, accuracy: 0.0001)
        XCTAssertFalse(preferences.loadPreferences().isMuted)
    }

    func testDraggingSliderWhileMutedUnmutesAtDraggedLevel() {
        model.setVolume(0.7)
        model.toggleMute()
        model.setVolumeFromSlider(0.3)
        XCTAssertFalse(model.isMuted)
        XCTAssertEqual(model.volume, 0.3, accuracy: 0.0001)
        XCTAssertFalse(preferences.loadPreferences().isMuted)
        XCTAssertEqual(preferences.loadPreferences().volume, 0.3, accuracy: 0.0001)
    }

    func testDraggingSliderToZeroWhileMutedKeepsMuteAndChosenVolume() {
        model.setVolume(0.7)
        model.toggleMute()
        model.setVolumeFromSlider(0)
        XCTAssertTrue(model.isMuted)
        XCTAssertEqual(model.volume, 0.7, accuracy: 0.0001)
    }

    func testVolumeStepButtonsMoveByFivePercentAndUnmute() {
        model.setVolume(0.5)
        XCTAssertTrue(model.increaseVolume())
        XCTAssertEqual(model.volume, 0.55, accuracy: 0.0001)
        XCTAssertTrue(model.decreaseVolume())
        XCTAssertEqual(model.volume, 0.5, accuracy: 0.0001)
        model.toggleMute()
        XCTAssertTrue(model.decreaseVolume())
        XCTAssertFalse(model.isMuted)
        XCTAssertEqual(model.volume, 0.45, accuracy: 0.0001)
        XCTAssertEqual(preferences.loadPreferences().volume, 0.45, accuracy: 0.0001)
    }

    func testVolumeStepButtonsReportNoChangeAtBounds() {
        XCTAssertFalse(model.increaseVolume())
        model.setVolume(0)
        XCTAssertFalse(model.decreaseVolume())
    }

    func testVolumeAndMuteAreRestoredWhenTheAppRelaunches() {
        model.setVolume(0.25)
        model.toggleMute()
        let relaunched = makeModel()
        XCTAssertEqual(relaunched.volume, 0.25, accuracy: 0.0001)
        XCTAssertTrue(relaunched.isMuted)
        XCTAssertEqual(relaunched.displayedVolume, 0)
        relaunched.toggleMute()
        XCTAssertEqual(relaunched.displayedVolume, 0.25, accuracy: 0.0001)
    }

    func testChangingSpeedKeepsSavedVolumeAndMute() {
        model.setVolume(0.6)
        model.toggleMute()
        model.setRate(1.5)
        let saved = preferences.loadPreferences()
        XCTAssertEqual(saved.rate, 1.5)
        XCTAssertEqual(saved.volume, 0.6, accuracy: 0.0001)
        XCTAssertTrue(saved.isMuted)
    }
}
