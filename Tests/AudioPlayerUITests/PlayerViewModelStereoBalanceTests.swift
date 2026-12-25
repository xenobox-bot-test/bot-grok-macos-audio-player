import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelStereoBalanceTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var episode: AudioTrack!
    private var nextEpisode: AudioTrack!
    private var preferences: InMemoryPlaybackPreferencesStore!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = StubAudioEngine()
        episode = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", duration: 600, kind: .podcast)
        nextEpisode = AudioTrack(url: URL(fileURLWithPath: "/lib/next.m4a"), title: "Next", duration: 600, kind: .podcast)
        preferences = InMemoryPlaybackPreferencesStore()
        model = makeModel()
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(
            playlist: Playlist(tracks: [episode, nextEpisode], currentTrackID: episode.id),
            engine: engine
        )
        return PlayerViewModel(library: [episode, nextEpisode], controller: controller, preferencesStore: preferences)
    }

    func testBalanceStartsCenteredWithNoStatusText() {
        XCTAssertEqual(model.stereoBalance, 0)
        XCTAssertTrue(model.isStereoBalanceCentered)
        XCTAssertEqual(model.stereoBalanceLabel, "Center")
        XCTAssertEqual(model.stereoBalanceMenuTitle, "Balance Center")
        XCTAssertEqual(model.stereoBalanceMenuHelp, "Stereo balance is centered")
        XCTAssertNil(model.stereoBalanceStatusText)
        XCTAssertEqual(model.stereoBalanceSymbolName, "circle")
        XCTAssertTrue(model.isStereoBalancePresetSelected(.center))
    }

    func testMovingBalanceLeftShowsLeftStatusAndSavesIt() {
        model.setStereoBalance(-0.4)
        XCTAssertEqual(model.stereoBalance, -0.4, accuracy: 0.0001)
        XCTAssertEqual(engine.pan, -0.4, accuracy: 0.0001)
        XCTAssertFalse(model.isStereoBalanceCentered)
        XCTAssertEqual(model.stereoBalanceLabel, "Left 40%")
        XCTAssertEqual(model.stereoBalanceMenuTitle, "Balance Left 40%")
        XCTAssertEqual(model.stereoBalanceMenuHelp, "Stereo balance is Left 40%")
        XCTAssertEqual(model.stereoBalanceStatusText, "Left 40%")
        XCTAssertEqual(model.stereoBalanceSymbolName, "circle.lefthalf.filled")
        XCTAssertEqual(preferences.loadPreferences().stereoBalance, -0.4, accuracy: 0.0001)
    }

    func testSliderMovesBalanceRightAndClampsPastTheEnd() {
        model.setStereoBalanceFromSlider(0.3)
        XCTAssertEqual(model.stereoBalanceLabel, "Right 30%")
        XCTAssertEqual(model.stereoBalanceSymbolName, "circle.righthalf.filled")
        model.setStereoBalanceFromSlider(4)
        XCTAssertEqual(model.stereoBalance, 1)
        XCTAssertFalse(model.canMoveStereoBalanceRight)
        XCTAssertTrue(model.canMoveStereoBalanceLeft)
        model.setStereoBalanceFromSlider(.nan)
        XCTAssertEqual(model.stereoBalance, 1)
    }

    func testMoveLeftAndRightStepByTenPercentAndStopAtEnds() {
        XCTAssertTrue(model.moveStereoBalanceLeft())
        XCTAssertEqual(model.stereoBalance, -0.1, accuracy: 0.0001)
        XCTAssertTrue(model.moveStereoBalanceRight())
        XCTAssertEqual(model.stereoBalance, 0, accuracy: 0.0001)
        model.applyStereoBalancePreset(.leftOnly)
        XCTAssertFalse(model.moveStereoBalanceLeft())
        XCTAssertEqual(model.stereoBalance, -1)
        XCTAssertEqual(preferences.loadPreferences().stereoBalance, -1)
    }

    func testPresetSelectionMarksOnlyTheMatchingPreset() {
        XCTAssertTrue(model.applyStereoBalancePreset(.right))
        XCTAssertEqual(model.stereoBalance, 0.5)
        XCTAssertTrue(model.isStereoBalancePresetSelected(.right))
        XCTAssertFalse(model.isStereoBalancePresetSelected(.center))
        XCTAssertFalse(model.applyStereoBalancePreset(.right))
        XCTAssertEqual(preferences.loadPreferences().stereoBalance, 0.5)
    }

    func testCenterBalanceClearsStatusAndSavedOffset() {
        model.setStereoBalance(0.6)
        model.centerStereoBalance()
        XCTAssertEqual(model.stereoBalance, 0)
        XCTAssertEqual(engine.pan, 0)
        XCTAssertNil(model.stereoBalanceStatusText)
        XCTAssertEqual(preferences.loadPreferences().stereoBalance, 0)
    }

    func testSavedBalanceIsRestoredAndAppliedWhenTheModelStarts() {
        preferences.savePreferences(PlaybackPreferences(stereoBalance: -0.8))
        model = makeModel()
        XCTAssertEqual(model.stereoBalance, -0.8, accuracy: 0.0001)
        XCTAssertEqual(engine.pan, -0.8, accuracy: 0.0001)
        XCTAssertEqual(model.stereoBalanceStatusText, "Left 80%")
    }

    func testBalanceStaysWhenPlaybackMovesToTheNextEpisode() {
        model.selectQueueTrack(id: episode.id)
        model.setStereoBalance(0.45)
        engine.pan = 0
        model.selectQueueTrack(id: nextEpisode.id)
        XCTAssertEqual(engine.pan, 0.45, accuracy: 0.0001)
        XCTAssertEqual(model.stereoBalanceLabel, "Right 45%")
    }
}
