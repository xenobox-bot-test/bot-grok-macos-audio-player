import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelContinuousPlayTests: XCTestCase {
    private let one = AudioTrack(url: URL(fileURLWithPath: "/lib/one.mp3"), title: "Episode One", album: "Daily Brief", duration: 600, kind: .podcast)
    private let two = AudioTrack(url: URL(fileURLWithPath: "/lib/two.mp3"), title: "Episode Two", album: "Daily Brief", duration: 600, kind: .podcast)
    private let three = AudioTrack(url: URL(fileURLWithPath: "/lib/three.mp3"), title: "Episode Three", album: "Daily Brief", duration: 600, kind: .podcast)
    private let song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.mp3"), title: "Song", duration: 200, kind: .music)

    private func makeModel(
        store: InMemoryContinuousPlayStore = InMemoryContinuousPlayStore(),
        engine: StubAudioEngine? = nil,
        queue: [AudioTrack]? = nil
    ) -> PlayerViewModel {
        let list = [one, two, three, song]
        let controller = PlaybackController(playlist: Playlist(tracks: queue ?? list), engine: engine ?? StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(library: list, controller: controller, continuousPlayStore: store)
    }

    private func finishCurrentTrack(_ model: PlayerViewModel) {
        model.controller.trackDidFinish()
        model.refreshPlaybackProgress(elapsed: 0.25)
    }

    func testDefaultsKeepStoppingAfterEachTrack() {
        let model = makeModel()
        XCTAssertFalse(model.isContinuousPlayEnabled)
        XCTAssertEqual(model.continuousPlayButtonTitle, "Continuous Play")
        XCTAssertEqual(model.continuousPlaySummaryText, "Off")
        XCTAssertTrue(model.playFromLibrary(trackID: one.id))
        finishCurrentTrack(model)
        XCTAssertEqual(model.currentTrack?.id, one.id)
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.continuousPlayContinuedCount, 0)
    }

    func testLoadsPersistedSettingsAndRecoveryWarning() {
        let store = InMemoryContinuousPlayStore(
            settings: ContinuousPlaySettings(isEnabled: true, endBehavior: .restartQueue),
            simulatedRecoveryWarning: "Continuous Play settings were corrupted and reset."
        )
        let model = makeModel(store: store)
        XCTAssertTrue(model.isContinuousPlayEnabled)
        XCTAssertEqual(model.continuousPlaySettings.endBehavior, .restartQueue)
        XCTAssertEqual(model.continuousPlayButtonTitle, "Continuous Play On")
        XCTAssertEqual(model.continuousPlayRecoveryWarningText, "Continuous Play settings were corrupted and reset.")
        model.dismissContinuousPlayRecoveryWarning()
        XCTAssertNil(model.continuousPlayRecoveryWarningText)
    }

    func testEnabledContinuousPlayAdvancesThroughTheQueueAndStopsAtTheEnd() {
        let store = InMemoryContinuousPlayStore()
        let model = makeModel(store: store, queue: [one, two, three])
        XCTAssertTrue(model.setContinuousPlayEnabled(true))
        XCTAssertFalse(model.setContinuousPlayEnabled(true))
        XCTAssertTrue(store.savedSettings.isEnabled)
        XCTAssertEqual(store.saveCount, 1)
        XCTAssertTrue(model.playFromLibrary(trackID: one.id))
        XCTAssertEqual(model.continuousPlayPreviewText, "After this track: Episode Two")
        finishCurrentTrack(model)
        XCTAssertEqual(model.currentTrack?.id, two.id)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.continuousPlayLastEventText, "Continuing with Episode Two")
        XCTAssertEqual(model.listeningStatus(for: one.id), .played)
        finishCurrentTrack(model)
        XCTAssertEqual(model.currentTrack?.id, three.id)
        XCTAssertTrue(model.isPlaying)
        finishCurrentTrack(model)
        XCTAssertEqual(model.currentTrack?.id, three.id)
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.continuousPlayLastEventText, "Stopped at the end of the queue")
        XCTAssertEqual(model.continuousPlayContinuedCount, 2)
        model.touch()
        XCTAssertEqual(model.continuousPlayContinuedCount, 2)
    }

    func testRestartQueueAtEndWrapsToTheFirstTrack() {
        let model = makeModel(queue: [one, two])
        model.setContinuousPlayEnabled(true)
        XCTAssertTrue(model.setContinuousPlayEndBehavior(.restartQueue))
        XCTAssertFalse(model.setContinuousPlayEndBehavior(.restartQueue))
        model.playFromLibrary(trackID: two.id)
        XCTAssertEqual(model.continuousPlayPreviewText, "At the end of the queue, restart with Episode One")
        finishCurrentTrack(model)
        XCTAssertEqual(model.currentTrack?.id, one.id)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.continuousPlayLastEventText, "Restarted the queue with Episode One")
    }

    func testPlayNextUnplayedAtEndPicksAnUnplayedLibraryTrack() {
        let model = makeModel(queue: [one])
        model.setContinuousPlayEnabled(true)
        model.setContinuousPlayEndBehavior(.playNextUnplayed)
        model.playFromLibrary(trackID: one.id)
        XCTAssertEqual(model.continuousPlayPreviewText, "At the end of the queue, play Episode Two from the library")
        finishCurrentTrack(model)
        XCTAssertEqual(model.currentTrack?.id, two.id)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.continuousPlayLastEventText, "Playing Episode Two from the library")
        XCTAssertTrue(model.queue.contains { $0.id == two.id })
    }

    func testHiddenTracksAreSkippedWhenConfigured() {
        let model = makeModel(queue: [one, two, three])
        model.setContinuousPlayEnabled(true)
        XCTAssertTrue(model.hideTrack(two.id))
        model.playFromLibrary(trackID: one.id)
        finishCurrentTrack(model)
        XCTAssertEqual(model.currentTrack?.id, three.id)
        XCTAssertTrue(model.setContinuousPlaySkipsHiddenTracks(false))
        finishCurrentTrack(model)
        XCTAssertFalse(model.isPlaying)
    }

    func testPodcastsOnlyScopeStopsAfterMusicAndSkipsMusicInQueue() {
        let model = makeModel(queue: [one, song, two])
        model.setContinuousPlayEnabled(true)
        XCTAssertTrue(model.setContinuousPlayScope(.podcastsOnly))
        model.playFromLibrary(trackID: one.id)
        finishCurrentTrack(model)
        XCTAssertEqual(model.currentTrack?.id, two.id)
        model.playFromLibrary(trackID: song.id)
        finishCurrentTrack(model)
        XCTAssertEqual(model.currentTrack?.id, song.id)
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.continuousPlayLastEventText, "Stopped because Song is not a podcast")
    }

    func testUnplayableNextTrackIsSkippedOrStopsPlayback() {
        let engine = StubAudioEngine()
        engine.missingURLs = [two.url]
        let model = makeModel(engine: engine, queue: [one, two, three])
        model.setContinuousPlayEnabled(true)
        model.playFromLibrary(trackID: one.id)
        finishCurrentTrack(model)
        XCTAssertEqual(model.currentTrack?.id, three.id)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.continuousPlayLastEventText, "Continuing with Episode Three, skipping 1 unplayable")

        let stoppingEngine = StubAudioEngine()
        stoppingEngine.missingURLs = [two.url]
        let stopping = makeModel(engine: stoppingEngine, queue: [one, two, three])
        stopping.setContinuousPlayEnabled(true)
        XCTAssertTrue(stopping.setContinuousPlaySkipsUnplayableTracks(false))
        stopping.playFromLibrary(trackID: one.id)
        finishCurrentTrack(stopping)
        XCTAssertFalse(stopping.isPlaying)
        XCTAssertEqual(stopping.continuousPlayErrorText, "Could not continue because the next track failed to open")
    }

    func testStopAfterCurrentOverridesContinuousPlayOnce() {
        let model = makeModel(queue: [one, two, three])
        model.setContinuousPlayEnabled(true)
        XCTAssertTrue(model.setContinuousPlayStopAfterCurrent(true))
        XCTAssertTrue(model.continuousPlayStopAfterCurrentArmed)
        XCTAssertEqual(model.continuousPlayButtonTitle, "Continuous Play: Stop After")
        XCTAssertEqual(model.continuousPlayStopAfterCurrentTitle, "Keep Playing After This Track")
        model.playFromLibrary(trackID: one.id)
        finishCurrentTrack(model)
        XCTAssertEqual(model.currentTrack?.id, one.id)
        XCTAssertFalse(model.isPlaying)
        XCTAssertFalse(model.continuousPlayStopAfterCurrentArmed)
        XCTAssertEqual(model.continuousPlayLastEventText, "Stopped after Episode One")
        model.playFromLibrary(trackID: one.id)
        finishCurrentTrack(model)
        XCTAssertEqual(model.currentTrack?.id, two.id)
        XCTAssertTrue(model.isPlaying)
    }

    func testStopAfterCurrentPausesRepeatAllContinuation() {
        let model = makeModel(queue: [one, two])
        model.setRepeatMode(.all)
        model.playFromLibrary(trackID: one.id)
        XCTAssertTrue(model.setContinuousPlayStopAfterCurrent(true))
        finishCurrentTrack(model)
        XCTAssertEqual(model.currentTrack?.id, one.id)
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.continuousPlayLastEventText, "Stopped after Episode One as requested")
    }

    func testStopAfterCurrentWithoutTrackReportsErrorAndRepeatPreviewExplains() {
        let model = makeModel(queue: [])
        XCTAssertFalse(model.canArmContinuousPlayStopAfterCurrent)
        XCTAssertFalse(model.setContinuousPlayStopAfterCurrent(true))
        XCTAssertEqual(model.continuousPlayErrorText, "Play a track before choosing Stop After This Track")
        XCTAssertEqual(model.continuousPlayPreviewText, "Play a track to preview what comes next")
        model.playFromLibrary(trackID: one.id)
        model.setRepeatMode(.one)
        XCTAssertEqual(model.continuousPlayPreviewText, "Repeat or shuffle is on, so it already decides what plays next")
    }

    func testSettingsPersistAndResetRestoresDefaults() {
        let store = InMemoryContinuousPlayStore()
        let model = makeModel(store: store)
        model.setContinuousPlayEnabled(true)
        model.setContinuousPlayScope(.podcastsOnly)
        model.setContinuousPlayEndBehavior(.playNextUnplayed)
        model.setContinuousPlaySkipsHiddenTracks(false)
        XCTAssertEqual(store.savedSettings, model.continuousPlaySettings)
        XCTAssertEqual(model.continuousPlaySummaryText, "On, Podcasts Only, At end: Play Next Unplayed, Skips unplayable")
        model.presentContinuousPlay()
        XCTAssertTrue(model.isContinuousPlayPresented)
        model.closeContinuousPlay()
        XCTAssertFalse(model.isContinuousPlayPresented)
        XCTAssertTrue(model.resetContinuousPlaySettings())
        XCTAssertEqual(model.continuousPlaySettings, .standard)
        XCTAssertEqual(store.savedSettings, .standard)
        XCTAssertEqual(model.continuousPlayStatusText, "Continuous Play settings reset to defaults")
        XCTAssertFalse(model.toggleContinuousPlay() == false)
        XCTAssertTrue(model.isContinuousPlayEnabled)
    }
}
