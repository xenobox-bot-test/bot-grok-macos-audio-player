import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class SpeedBoostEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1
    var outputDeviceUID: String?

    func load(url: URL) throws {
        isLoaded = true
        duration = 600
        currentTime = 0
    }

    func play() -> Bool {
        isPlaying = true
        return true
    }

    func pause() {
        isPlaying = false
    }

    func stop() {
        isPlaying = false
        currentTime = 0
    }
}

@MainActor
final class PlayerViewModelSpeedBoostTests: XCTestCase {
    private var engine: SpeedBoostEngine!
    private var store: InMemorySpeedBoostPreferencesStore!
    private var preferences: InMemoryPlaybackPreferencesStore!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var otherShow: AudioTrack!

    override func setUp() async throws {
        engine = SpeedBoostEngine()
        store = InMemorySpeedBoostPreferencesStore()
        preferences = InMemoryPlaybackPreferencesStore()
        first = AudioTrack(url: URL(fileURLWithPath: "/lib/daily-1.mp3"), title: "Daily 1", artist: "Daily Show", album: "Daily Show", duration: 600, kind: .podcast)
        second = AudioTrack(url: URL(fileURLWithPath: "/lib/daily-2.mp3"), title: "Daily 2", artist: "Daily Show", album: "Daily Show", duration: 600, kind: .podcast)
        otherShow = AudioTrack(url: URL(fileURLWithPath: "/lib/other-1.mp3"), title: "Other 1", artist: "Other Show", album: "Other Show", duration: 600, kind: .podcast)
    }

    private func makeModel(queue: [AudioTrack]? = nil) -> PlayerViewModel {
        let tracks = queue ?? [first!, second!, otherShow!]
        let controller = PlaybackController(playlist: Playlist(tracks: tracks, currentTrackID: tracks.first?.id), engine: engine)
        return PlayerViewModel(
            library: [first, second, otherShow],
            controller: controller,
            preferencesStore: preferences,
            speedBoostPreferencesStore: store
        )
    }

    private func makePlayingModel(queue: [AudioTrack]? = nil) -> PlayerViewModel {
        let model = makeModel(queue: queue)
        let tracks = queue ?? [first!, second!, otherShow!]
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
        XCTAssertTrue(model.isPlaying)
        return model
    }

    func testBoostSpeedDefaultsToDoubleAndButtonInvitesHolding() {
        let model = makeModel()
        XCTAssertEqual(model.speedBoostRate, PlaybackRate(2.0))
        XCTAssertFalse(model.isSpeedBoostActive)
        XCTAssertEqual(model.speedBoostButtonTitle, "Hold to Speed Up")
        XCTAssertEqual(model.speedBoostRateOptions, [1.25, 1.5, 1.75, 2.0])
    }

    func testHoldingWhilePlayingSpeedsUpAndReleasingReturnsToTheEarlierSpeed() {
        let model = makePlayingModel()
        model.setRate(1.5)
        model.beginSpeedBoost()
        XCTAssertTrue(model.isSpeedBoostActive)
        XCTAssertEqual(model.rate, PlaybackRate(2.0))
        XCTAssertEqual(engine.rate, 2.0)
        XCTAssertEqual(model.speedBoostButtonTitle, "Speeding Up 2.0×")
        XCTAssertEqual(model.speedBoostStatus, "Speeding up to 2.0× while held. Release to return to 1.5×.")
        model.endSpeedBoost()
        XCTAssertFalse(model.isSpeedBoostActive)
        XCTAssertEqual(model.rate, PlaybackRate(1.5))
        XCTAssertEqual(engine.rate, 1.5)
        XCTAssertEqual(model.speedBoostStatus, "Back to 1.5×.")
        XCTAssertTrue(model.isPlaying)
    }

    func testHoldingDoesNothingWhilePausedOrStopped() {
        let model = makeModel()
        model.beginSpeedBoost()
        XCTAssertFalse(model.isSpeedBoostActive)
        XCTAssertEqual(model.rate, .normal)
        XCTAssertEqual(model.speedBoostStatus, "Hold to Speed Up works while something is playing.")
    }

    func testHoldingWhenAlreadyAtBoostSpeedKeepsTheSpeed() {
        let model = makePlayingModel()
        model.setRate(2.0)
        model.beginSpeedBoost()
        XCTAssertFalse(model.isSpeedBoostActive)
        XCTAssertEqual(model.rate, PlaybackRate(2.0))
        XCTAssertEqual(model.speedBoostStatus, "Already playing at 2.0×.")
    }

    func testRepeatedHoldEventsDoNotForgetTheSpeedToReturnTo() {
        let model = makePlayingModel()
        model.beginSpeedBoost()
        model.beginSpeedBoost()
        model.beginSpeedBoost()
        XCTAssertEqual(model.rate, PlaybackRate(2.0))
        model.endSpeedBoost()
        XCTAssertEqual(model.rate, .normal)
    }

    func testReleasingWithoutHoldingChangesNothing() {
        let model = makePlayingModel()
        model.setRate(1.25)
        model.endSpeedBoost()
        XCTAssertEqual(model.rate, PlaybackRate(1.25))
        XCTAssertNil(model.speedBoostStatus)
    }

    func testBoostDoesNotChangeTheSavedDefaultSpeed() {
        let model = makePlayingModel()
        model.beginSpeedBoost()
        model.persistPlaybackPreferences()
        XCTAssertEqual(preferences.loadPreferences().rate, 1.0)
        model.endSpeedBoost()
        let reloaded = makeModel()
        XCTAssertEqual(reloaded.rate, .normal)
    }

    func testSpeedChosenWhileHoldingIsKeptAfterRelease() {
        let model = makePlayingModel()
        model.beginSpeedBoost()
        model.setRate(0.75)
        model.endSpeedBoost()
        XCTAssertFalse(model.isSpeedBoostActive)
        XCTAssertEqual(model.rate, PlaybackRate(0.75))
        XCTAssertNil(model.speedBoostStatus)
    }

    func testSpeedSteppedDownAndBackToTheBoostSpeedWhileHeldStaysAfterRelease() {
        let model = makePlayingModel()
        model.beginSpeedBoost()
        XCTAssertEqual(model.rate, PlaybackRate(2.0))
        XCTAssertTrue(model.changeSpeedByShortcut(faster: false))
        XCTAssertEqual(model.rate, PlaybackRate(1.75))
        XCTAssertTrue(model.changeSpeedByShortcut(faster: true))
        XCTAssertEqual(model.rate, PlaybackRate(2.0))
        model.endSpeedBoost()
        XCTAssertFalse(model.isSpeedBoostActive)
        XCTAssertEqual(model.rate, PlaybackRate(2.0))
        XCTAssertEqual(engine.rate, 2.0)
    }

    func testChoosingTheBoostSpeedAgainWhileHeldStaysAfterRelease() {
        let model = makePlayingModel()
        model.setRate(1.5)
        model.beginSpeedBoost()
        XCTAssertEqual(model.rate, PlaybackRate(2.0))
        model.setRate(2.0)
        model.endSpeedBoost()
        XCTAssertEqual(model.rate, PlaybackRate(2.0))
    }

    func testSpeedChosenBackToTheBoostSpeedIsForgottenAfterTheBoostEnds() {
        let model = makePlayingModel()
        model.beginSpeedBoost()
        model.setRate(1.75)
        model.setRate(2.0)
        model.endSpeedBoost()
        model.beginSpeedBoost()
        XCTAssertFalse(model.isSpeedBoostActive)
        model.setRate(1.0)
        model.beginSpeedBoost()
        XCTAssertTrue(model.isSpeedBoostActive)
        model.endSpeedBoost()
        XCTAssertEqual(model.rate, PlaybackRate(1.0))
    }

    func testPausingWhileHeldEndsTheBoostAndRestoresTheSpeed() {
        let model = makePlayingModel()
        model.setRate(1.25)
        model.beginSpeedBoost()
        XCTAssertTrue(model.togglePlayPause())
        XCTAssertFalse(model.isPlaying)
        XCTAssertFalse(model.isSpeedBoostActive)
        XCTAssertEqual(model.rate, PlaybackRate(1.25))
    }

    func testStoppingWhileHeldEndsTheBoostAndRestoresTheSpeed() {
        let model = makePlayingModel()
        model.beginSpeedBoost()
        XCTAssertTrue(model.stop())
        XCTAssertFalse(model.isSpeedBoostActive)
        XCTAssertEqual(model.rate, .normal)
    }

    func testMovingToTheNextTrackWhileHeldEndsTheBoost() {
        let model = makePlayingModel()
        model.setRate(1.5)
        model.beginSpeedBoost()
        _ = model.next()
        XCTAssertEqual(model.currentTrack?.id, second.id)
        XCTAssertFalse(model.isSpeedBoostActive)
        XCTAssertEqual(model.rate, PlaybackRate(1.5))
    }

    func testNextTrackWithItsOwnShowSpeedUsesThatShowSpeedAfterBoostEnds() {
        let model = makePlayingModel()
        model.playFromLibrary(trackID: otherShow.id)
        model.setRate(1.25)
        XCTAssertTrue(model.rememberCurrentSpeedForCurrentShow())
        XCTAssertTrue(model.playFromLibrary(trackID: first.id))
        model.setRate(1.0)
        _ = model.next()
        XCTAssertEqual(model.currentTrack?.id, second.id)
        _ = model.next()
        XCTAssertEqual(model.currentTrack?.id, otherShow.id)
        XCTAssertEqual(model.rate, PlaybackRate(1.25))
        XCTAssertTrue(model.playFromLibrary(trackID: second.id))
        model.beginSpeedBoost()
        XCTAssertEqual(model.rate, PlaybackRate(2.0))
        _ = model.next()
        XCTAssertEqual(model.currentTrack?.id, otherShow.id)
        XCTAssertFalse(model.isSpeedBoostActive)
        XCTAssertEqual(model.rate, PlaybackRate(1.25))
    }

    func testChoosingAFasterBoostSpeedWhileHeldChangesTheHeldSpeed() {
        let model = makePlayingModel()
        model.setSpeedBoostRate(1.5)
        model.beginSpeedBoost()
        XCTAssertEqual(model.rate, PlaybackRate(1.5))
        model.setSpeedBoostRate(1.75)
        XCTAssertTrue(model.isSpeedBoostActive)
        XCTAssertEqual(model.rate, PlaybackRate(1.75))
        model.endSpeedBoost()
        XCTAssertEqual(model.rate, .normal)
    }

    func testChoosingABoostSpeedNotFasterThanTheEarlierSpeedEndsTheBoost() {
        let model = makePlayingModel()
        model.setRate(1.5)
        model.beginSpeedBoost()
        model.setSpeedBoostRate(1.25)
        XCTAssertFalse(model.isSpeedBoostActive)
        XCTAssertEqual(model.rate, PlaybackRate(1.5))
    }

    func testBoostSpeedChoiceIsSavedAndRestored() {
        let model = makeModel()
        model.setSpeedBoostRate(1.5)
        XCTAssertEqual(store.saveCount, 1)
        model.setSpeedBoostRate(1.5)
        XCTAssertEqual(store.saveCount, 1)
        let reloaded = makeModel()
        XCTAssertEqual(reloaded.speedBoostRate, PlaybackRate(1.5))
        reloaded.setSpeedBoostRate(1.6)
        XCTAssertEqual(reloaded.speedBoostRate, PlaybackRate(1.5))
    }

    func testChosenBoostSpeedIsUsedWhenHolding() {
        let model = makePlayingModel()
        model.setSpeedBoostRate(1.75)
        model.beginSpeedBoost()
        XCTAssertEqual(model.rate, PlaybackRate(1.75))
        XCTAssertEqual(model.speedBoostHelp, "Press and hold to play at 1.75×. Release to return to the speed you were using.")
        model.endSpeedBoost()
        XCTAssertEqual(model.rate, .normal)
    }

    func testClearingTheStatusRemovesTheMessage() {
        let model = makePlayingModel()
        model.beginSpeedBoost()
        model.endSpeedBoost()
        XCTAssertNotNil(model.speedBoostStatus)
        model.clearSpeedBoostStatus()
        XCTAssertNil(model.speedBoostStatus)
    }

    func testPlaybackProgressUpdatesKeepTheBoostWhileStillHeld() {
        let model = makePlayingModel()
        model.beginSpeedBoost()
        _ = model.refreshPlaybackProgress(elapsed: 0.5)
        _ = model.synchronizePlayback(elapsed: 0.5)
        XCTAssertTrue(model.isSpeedBoostActive)
        XCTAssertEqual(model.rate, PlaybackRate(2.0))
    }
}
