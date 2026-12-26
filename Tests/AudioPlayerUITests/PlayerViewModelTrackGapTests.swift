import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelTrackGapTests: XCTestCase {
    private let one = AudioTrack(url: URL(fileURLWithPath: "/lib/one.mp3"), title: "Episode One", album: "Daily Brief", duration: 600, kind: .podcast)
    private let two = AudioTrack(url: URL(fileURLWithPath: "/lib/two.mp3"), title: "Episode Two", album: "Daily Brief", duration: 600, kind: .podcast)
    private let song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.mp3"), title: "Song", duration: 200, kind: .music)
    private let tune = AudioTrack(url: URL(fileURLWithPath: "/lib/tune.mp3"), title: "Tune", duration: 200, kind: .music)

    private func makeModel(
        store: InMemoryTrackGapStore = InMemoryTrackGapStore(),
        queue: [AudioTrack]? = nil
    ) -> PlayerViewModel {
        let list = queue ?? [one, two, song, tune]
        let controller = PlaybackController(playlist: Playlist(tracks: list), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(library: list, controller: controller, trackGapStore: store)
    }

    private func finishCurrentTrack(_ model: PlayerViewModel) {
        model.controller.trackDidFinish()
        model.refreshPlaybackProgress(elapsed: 0.25)
    }

    private func advance(_ model: PlayerViewModel, seconds: Double) {
        var elapsed = 0.0
        while elapsed < seconds - 0.0001 {
            model.refreshPlaybackProgress(elapsed: 0.25)
            elapsed += 0.25
        }
    }

    func testDefaultsDoNotHoldTheNextTrack() {
        let model = makeModel()
        XCTAssertFalse(model.isTrackGapEnabled)
        XCTAssertEqual(model.trackGapButtonTitle, "Track Gap")
        XCTAssertEqual(model.trackGapSummaryText, "Off")
        XCTAssertEqual(model.trackGapPreviewText, "Tracks follow each other without a pause")
        model.setRepeatMode(.all)
        model.playFromLibrary(trackID: one.id)
        finishCurrentTrack(model)
        XCTAssertEqual(model.currentTrack?.id, two.id)
        XCTAssertTrue(model.isPlaying)
        XCTAssertFalse(model.isTrackGapHolding)
    }

    func testLoadsPersistedSettingsAndRecoveryWarning() {
        let store = InMemoryTrackGapStore(
            settings: TrackGapSettings(isEnabled: true, seconds: 5),
            simulatedRecoveryWarning: "Track Gap settings were corrupted and reset."
        )
        let model = makeModel(store: store)
        XCTAssertTrue(model.isTrackGapEnabled)
        XCTAssertEqual(model.trackGapSecondsText, "5 s")
        XCTAssertEqual(model.trackGapButtonTitle, "Track Gap On")
        XCTAssertEqual(model.trackGapRecoveryWarningText, "Track Gap settings were corrupted and reset.")
        model.dismissTrackGapRecoveryWarning()
        XCTAssertNil(model.trackGapRecoveryWarningText)
    }

    func testRepeatAllContinuationWaitsForTheGapThenStarts() {
        let store = InMemoryTrackGapStore()
        let model = makeModel(store: store)
        XCTAssertTrue(model.setTrackGapEnabled(true))
        XCTAssertFalse(model.setTrackGapEnabled(true))
        XCTAssertTrue(store.savedSettings.isEnabled)
        model.setRepeatMode(.all)
        model.playFromLibrary(trackID: one.id)
        finishCurrentTrack(model)
        XCTAssertEqual(model.currentTrack?.id, two.id)
        XCTAssertFalse(model.isPlaying)
        XCTAssertTrue(model.isTrackGapHolding)
        XCTAssertEqual(model.trackGapCountdownText, "Next track in 3 s")
        XCTAssertEqual(model.trackGapHeldCount, 1)
        advance(model, seconds: 2)
        XCTAssertFalse(model.isPlaying)
        XCTAssertTrue(model.isTrackGapHolding)
        advance(model, seconds: 1)
        XCTAssertTrue(model.isPlaying)
        XCTAssertFalse(model.isTrackGapHolding)
        XCTAssertEqual(model.currentTrack?.id, two.id)
        XCTAssertEqual(model.trackGapStatusText, "Started the next track after the gap")
    }

    func testContinuousPlayContinuationAlsoWaits() {
        let model = makeModel()
        model.setTrackGapEnabled(true)
        model.setTrackGapSeconds(2)
        model.setContinuousPlayEnabled(true)
        model.playFromLibrary(trackID: one.id)
        finishCurrentTrack(model)
        XCTAssertEqual(model.currentTrack?.id, two.id)
        XCTAssertFalse(model.isPlaying)
        XCTAssertTrue(model.isTrackGapHolding)
        advance(model, seconds: 2)
        XCTAssertTrue(model.isPlaying)
    }

    func testStoppedPlaybackDoesNotStartAGap() {
        let model = makeModel()
        model.setTrackGapEnabled(true)
        model.playFromLibrary(trackID: one.id)
        finishCurrentTrack(model)
        XCTAssertFalse(model.isPlaying)
        XCTAssertFalse(model.isTrackGapHolding)
        XCTAssertEqual(model.trackGapHeldCount, 0)
    }

    func testStartNextTrackNowAndManualSelectionCancelTheHold() {
        let model = makeModel()
        model.setTrackGapEnabled(true)
        model.setRepeatMode(.all)
        model.playFromLibrary(trackID: one.id)
        finishCurrentTrack(model)
        XCTAssertTrue(model.isTrackGapHolding)
        XCTAssertTrue(model.startNextTrackNow())
        XCTAssertTrue(model.isPlaying)
        XCTAssertFalse(model.isTrackGapHolding)
        XCTAssertFalse(model.startNextTrackNow())

        finishCurrentTrack(model)
        XCTAssertTrue(model.isTrackGapHolding)
        XCTAssertTrue(model.playFromLibrary(trackID: song.id))
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertFalse(model.isTrackGapHolding)
        XCTAssertEqual(model.currentTrack?.id, song.id)
        XCTAssertTrue(model.isPlaying)
    }

    func testRepeatedTrackAndPodcastScope() {
        let model = makeModel()
        model.setTrackGapEnabled(true)
        model.setRepeatMode(.one)
        model.playFromLibrary(trackID: one.id)
        finishCurrentTrack(model)
        XCTAssertTrue(model.isPlaying)
        XCTAssertFalse(model.isTrackGapHolding)
        XCTAssertTrue(model.setTrackGapAppliesToRepeatedTrack(true))
        finishCurrentTrack(model)
        XCTAssertFalse(model.isPlaying)
        XCTAssertTrue(model.isTrackGapHolding)

        let music = makeModel(queue: [song, tune])
        music.setTrackGapEnabled(true)
        XCTAssertTrue(music.setTrackGapScope(.podcastsOnly))
        music.setRepeatMode(.all)
        music.playFromLibrary(trackID: song.id)
        finishCurrentTrack(music)
        XCTAssertTrue(music.isPlaying)
        XCTAssertFalse(music.isTrackGapHolding)
    }

    func testSecondsInputValidationCountdownToggleAndReset() {
        let store = InMemoryTrackGapStore()
        let model = makeModel(store: store)
        XCTAssertFalse(model.setTrackGapSeconds(text: "later"))
        XCTAssertEqual(model.trackGapErrorText, "Enter a pause from 1 to 60 seconds")
        XCTAssertFalse(model.setTrackGapSeconds(120))
        XCTAssertEqual(model.trackGapErrorText, "Choose a pause from 1 to 60 seconds")
        XCTAssertTrue(model.setTrackGapSeconds(text: "4.5 s"))
        XCTAssertEqual(model.trackGapSettings.seconds, 4.5)
        XCTAssertEqual(store.savedSettings.seconds, 4.5)
        XCTAssertTrue(model.setTrackGapShowsCountdown(false))
        model.setTrackGapEnabled(true)
        model.setRepeatMode(.all)
        model.playFromLibrary(trackID: one.id)
        finishCurrentTrack(model)
        XCTAssertTrue(model.isTrackGapHolding)
        XCTAssertNil(model.trackGapCountdownText)
        model.presentTrackGap()
        XCTAssertTrue(model.isTrackGapPresented)
        model.closeTrackGap()
        XCTAssertFalse(model.isTrackGapPresented)
        XCTAssertTrue(model.resetTrackGapSettings())
        XCTAssertEqual(model.trackGapSettings, .standard)
        XCTAssertFalse(model.isTrackGapHolding)
        XCTAssertEqual(store.savedSettings, .standard)
    }
}
