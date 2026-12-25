import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelResumeRewindTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var episode: AudioTrack!
    private var preferences: InMemoryPlaybackPreferencesStore!
    private var resumeStore: InMemoryResumePositionStore!

    override func setUp() async throws {
        engine = StubAudioEngine()
        episode = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", duration: 600, kind: .podcast)
        preferences = InMemoryPlaybackPreferencesStore()
        resumeStore = InMemoryResumePositionStore()
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(
            playlist: Playlist(tracks: [episode], currentTrackID: episode.id),
            engine: engine,
            resumeStore: resumeStore
        )
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(library: [episode], controller: controller, preferencesStore: preferences)
    }

    func testResumeRewindDefaultsToOff() {
        let model = makeModel()
        XCTAssertEqual(model.resumeRewindSeconds, 0)
        XCTAssertFalse(model.isResumeRewindEnabled)
        XCTAssertEqual(model.resumeRewindMenuTitle, "Resume rewind off")
        XCTAssertEqual(model.resumeRewindPresets, [0, 5, 10, 15, 30])
    }

    func testChoosingResumeRewindPersistsAndRestores() {
        let model = makeModel()
        XCTAssertTrue(model.setResumeRewind(seconds: 10))
        XCTAssertTrue(model.isResumeRewindEnabled)
        XCTAssertEqual(model.resumeRewindMenuTitle, "Resume rewind 10s")
        XCTAssertEqual(preferences.loadPreferences().resumeRewindSeconds, 10)
        XCTAssertFalse(model.setResumeRewind(seconds: 10))

        let restored = makeModel()
        XCTAssertEqual(restored.resumeRewindSeconds, 10)
    }

    func testTogglePlayPauseStepsBackWhenResumingPausedEpisode() {
        let model = makeModel()
        model.setResumeRewind(seconds: 5)
        XCTAssertTrue(model.playFromLibrary(trackID: episode.id))
        XCTAssertTrue(model.seek(to: 120))
        XCTAssertTrue(model.togglePlayPause())
        XCTAssertFalse(model.isPlaying)
        XCTAssertTrue(model.togglePlayPause())
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.currentTime, 115)
    }

    func testPlayingEpisodeWithSavedProgressStepsBack() {
        resumeStore.save(position: 240, duration: 300, for: episode.id)
        let model = makeModel()
        model.setResumeRewind(seconds: 30)
        XCTAssertTrue(model.playFromLibrary(trackID: episode.id))
        XCTAssertEqual(model.currentTime, 210)
    }

    func testTurningResumeRewindOffKeepsPositionOnResume() {
        let model = makeModel()
        model.setResumeRewind(seconds: 15)
        model.setResumeRewind(seconds: 0)
        XCTAssertTrue(model.playFromLibrary(trackID: episode.id))
        XCTAssertTrue(model.seek(to: 120))
        model.togglePlayPause()
        model.togglePlayPause()
        XCTAssertEqual(model.currentTime, 120)
        XCTAssertEqual(preferences.loadPreferences().resumeRewindSeconds, 0)
    }
}
