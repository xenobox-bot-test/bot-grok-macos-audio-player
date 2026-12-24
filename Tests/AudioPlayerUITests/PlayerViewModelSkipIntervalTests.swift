import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class SkipIntervalStubEngine: AudioEngine {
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
final class PlayerViewModelSkipIntervalTests: XCTestCase {
    private var engine: SkipIntervalStubEngine!
    private var episode: AudioTrack!
    private var preferences: InMemoryPlaybackPreferencesStore!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = SkipIntervalStubEngine()
        episode = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", duration: 600, kind: .podcast)
        preferences = InMemoryPlaybackPreferencesStore()
        model = makeModel()
        XCTAssertTrue(model.playFromLibrary(trackID: episode.id))
        XCTAssertTrue(model.seek(to: 300))
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(
            playlist: Playlist(tracks: [episode], currentTrackID: episode.id),
            engine: engine
        )
        return PlayerViewModel(library: [episode], controller: controller, preferencesStore: preferences)
    }

    func testSkipButtonsDefaultToFifteenSeconds() {
        XCTAssertEqual(model.backwardSkipSeconds, 15)
        XCTAssertEqual(model.forwardSkipSeconds, 15)
        XCTAssertTrue(model.usesDefaultSkipIntervals)
        XCTAssertTrue(model.skipForward())
        XCTAssertEqual(model.currentTime, 315)
        XCTAssertTrue(model.skipBackward())
        XCTAssertEqual(model.currentTime, 300)
    }

    func testBackwardAndForwardIntervalsAreIndependent() {
        model.setBackwardSkipSeconds(5)
        model.setForwardSkipSeconds(30)
        XCTAssertEqual(model.backwardSkipSeconds, 5)
        XCTAssertEqual(model.forwardSkipSeconds, 30)
        XCTAssertTrue(model.skipForward())
        XCTAssertEqual(model.currentTime, 330)
        XCTAssertTrue(model.skipBackward())
        XCTAssertEqual(model.currentTime, 325)
    }

    func testSkipIntervalsClampAtTrackBoundaries() {
        model.setBackwardSkipSeconds(60)
        model.setForwardSkipSeconds(60)
        XCTAssertTrue(model.seek(to: 20))
        XCTAssertTrue(model.skipBackward())
        XCTAssertEqual(model.currentTime, 0)
        XCTAssertTrue(model.seek(to: 580))
        XCTAssertTrue(model.skipForward())
        XCTAssertEqual(model.currentTime, 600)
    }

    func testUnsupportedIntervalIsIgnoredWithoutSaving() {
        let before = preferences.saveCount
        model.setBackwardSkipSeconds(20)
        model.setForwardSkipSeconds(0)
        model.setBothSkipSeconds(7)
        XCTAssertEqual(model.backwardSkipSeconds, 15)
        XCTAssertEqual(model.forwardSkipSeconds, 15)
        XCTAssertEqual(preferences.saveCount, before)
    }

    func testChoosingTheSameIntervalAgainDoesNotSaveAgain() {
        model.setForwardSkipSeconds(45)
        let afterChange = preferences.saveCount
        model.setForwardSkipSeconds(45)
        model.setBackwardSkipSeconds(15)
        XCTAssertEqual(preferences.saveCount, afterChange)
    }

    func testSetBothAppliesOneIntervalToBothDirections() {
        model.setBothSkipSeconds(10)
        XCTAssertEqual(model.backwardSkipSeconds, 10)
        XCTAssertEqual(model.forwardSkipSeconds, 10)
        XCTAssertFalse(model.usesDefaultSkipIntervals)
        model.setBothSkipSeconds(15)
        XCTAssertTrue(model.usesDefaultSkipIntervals)
    }

    func testResetRestoresFifteenSecondsAndPersists() {
        model.setBackwardSkipSeconds(60)
        model.setForwardSkipSeconds(5)
        model.resetSkipIntervals()
        XCTAssertTrue(model.usesDefaultSkipIntervals)
        XCTAssertEqual(preferences.loadPreferences().backwardSkipSeconds, 15)
        XCTAssertEqual(preferences.loadPreferences().forwardSkipSeconds, 15)
        let afterReset = preferences.saveCount
        model.resetSkipIntervals()
        XCTAssertEqual(preferences.saveCount, afterReset)
    }

    func testSkipIntervalsPersistAndReloadInANewModel() {
        model.setBackwardSkipSeconds(10)
        model.setForwardSkipSeconds(60)
        let saved = preferences.loadPreferences()
        XCTAssertEqual(saved.backwardSkipSeconds, 10)
        XCTAssertEqual(saved.forwardSkipSeconds, 60)
        let reloaded = makeModel()
        XCTAssertEqual(reloaded.backwardSkipSeconds, 10)
        XCTAssertEqual(reloaded.forwardSkipSeconds, 60)
        XCTAssertTrue(reloaded.playFromLibrary(trackID: episode.id))
        XCTAssertTrue(reloaded.seek(to: 100))
        XCTAssertTrue(reloaded.skipForward())
        XCTAssertEqual(reloaded.currentTime, 160)
        XCTAssertTrue(reloaded.skipBackward())
        XCTAssertEqual(reloaded.currentTime, 150)
    }

    func testChangingSpeedKeepsSavedSkipIntervals() {
        model.setBackwardSkipSeconds(30)
        model.setRate(1.5)
        XCTAssertEqual(preferences.loadPreferences().backwardSkipSeconds, 30)
        XCTAssertEqual(preferences.loadPreferences().rate, 1.5)
    }

    func testStoredPreferencesProvideSkipButtonPresentation() {
        preferences.savePreferences(PlaybackPreferences(backwardSkipSeconds: 5, forwardSkipSeconds: 45))
        let loaded = makeModel()
        XCTAssertEqual(loaded.backwardSkipSymbolName, "gobackward")
        XCTAssertEqual(loaded.forwardSkipSymbolName, "goforward.45")
        XCTAssertEqual(loaded.backwardSkipHelp, "Skip back 5 seconds")
        XCTAssertEqual(loaded.forwardSkipHelp, "Skip forward 45 seconds")
        XCTAssertEqual(loaded.skipIntervalPresets, [5, 10, 15, 30, 45, 60])
        XCTAssertEqual(loaded.skipIntervalLabel(45), "45s")
    }

    func testSkipButtonsDoNothingWithoutALoadedTrack() {
        let empty = PlayerViewModel(controller: PlaybackController(engine: SkipIntervalStubEngine()), preferencesStore: InMemoryPlaybackPreferencesStore())
        XCTAssertFalse(empty.skipForward())
        XCTAssertFalse(empty.skipBackward())
    }
}
