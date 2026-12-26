import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelLaunchPlaybackTests: XCTestCase {
    private let one = AudioTrack(url: URL(fileURLWithPath: "/lib/one.mp3"), title: "Episode One", album: "Daily Brief", duration: 600, kind: .podcast)
    private let two = AudioTrack(url: URL(fileURLWithPath: "/lib/two.mp3"), title: "Episode Two", album: "Daily Brief", duration: 600, kind: .podcast)
    private let song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.mp3"), title: "Song", duration: 200, kind: .music)

    private func makeModel(
        store: InMemoryLaunchPlaybackStore = InMemoryLaunchPlaybackStore(),
        libraryStore: InMemoryLibraryStore,
        resumeStore: InMemoryResumePositionStore? = nil,
        engine: StubAudioEngine? = nil,
        queue: [AudioTrack] = [],
        current: UUID? = nil
    ) -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: queue, currentTrackID: current), engine: engine ?? StubAudioEngine(), resumeStore: resumeStore ?? InMemoryResumePositionStore())
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(
            library: [one, two, song],
            controller: controller,
            libraryStore: libraryStore,
            launchPlaybackStore: store
        )
    }

    private func libraryStoreWithHistory() -> InMemoryLibraryStore {
        let store = InMemoryLibraryStore(tracks: [one, two, song])
        let session = PlayerViewModel(
            library: [one, two, song],
            controller: PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine()),
            libraryStore: store
        )
        session.playFromLibrary(trackID: one.id)
        session.playFromLibrary(trackID: two.id)
        return store
    }

    func testDefaultsRestoreNothingAtLaunch() {
        let model = makeModel(libraryStore: libraryStoreWithHistory())
        XCTAssertFalse(model.isLaunchPlaybackEnabled)
        XCTAssertEqual(model.launchPlaybackButtonTitle, "Launch Playback")
        XCTAssertEqual(model.launchPlaybackSummaryText, "Off")
        XCTAssertNil(model.currentTrack)
        XCTAssertNil(model.launchPlaybackAppliedText)
        XCTAssertEqual(model.launchPlaybackPreviewText, "Launch Playback is off, so nothing is restored at launch")
    }

    func testLoadsPausedLastPlayedTrackAtSavedPositionOnLaunch() {
        let libraryStore = libraryStoreWithHistory()
        let resumeStore = InMemoryResumePositionStore(positions: [two.id: 120])
        let store = InMemoryLaunchPlaybackStore(settings: LaunchPlaybackSettings(behavior: .loadPaused))
        let model = makeModel(store: store, libraryStore: libraryStore, resumeStore: resumeStore)
        XCTAssertEqual(model.currentTrack?.id, two.id)
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.controller.currentTime, 120, accuracy: 0.5)
        XCTAssertEqual(model.launchPlaybackAppliedText, "Loaded Episode Two at 2:00, paused")
        XCTAssertEqual(model.launchPlaybackButtonTitle, "Launch: Load Paused")
        XCTAssertTrue(model.queue.contains { $0.id == two.id })
        XCTAssertEqual(model.launchPlaybackCandidateRows.map(\.id), [two.id, one.id])
        XCTAssertEqual(model.launchPlaybackRowText(model.launchPlaybackCandidateRows[0]), "Episode Two, In Progress, saved at 2:00")
    }

    func testStartPlayingFromBeginningOnLaunch() {
        let store = InMemoryLaunchPlaybackStore(settings: LaunchPlaybackSettings(behavior: .startPlaying, position: .beginning))
        let resumeStore = InMemoryResumePositionStore(positions: [two.id: 120])
        let model = makeModel(store: store, libraryStore: libraryStoreWithHistory(), resumeStore: resumeStore)
        XCTAssertEqual(model.currentTrack?.id, two.id)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.controller.currentTime, 0, accuracy: 0.5)
        XCTAssertEqual(model.launchPlaybackAppliedText, "Resumed Episode Two from the beginning")
    }

    func testFiltersSkipHiddenPlayedAndMusicTracks() {
        let libraryStore = libraryStoreWithHistory()
        let session = PlayerViewModel(library: [one, two, song], controller: PlaybackController(engine: StubAudioEngine()), libraryStore: libraryStore)
        session.playFromLibrary(trackID: song.id)
        XCTAssertTrue(session.hideTrack(song.id))

        let hiddenSkipped = makeModel(
            store: InMemoryLaunchPlaybackStore(settings: LaunchPlaybackSettings(behavior: .loadPaused)),
            libraryStore: libraryStore
        )
        XCTAssertEqual(hiddenSkipped.currentTrack?.id, two.id)

        let hiddenAllowed = makeModel(
            store: InMemoryLaunchPlaybackStore(settings: LaunchPlaybackSettings(behavior: .loadPaused, skipsHiddenTracks: false)),
            libraryStore: libraryStore
        )
        XCTAssertEqual(hiddenAllowed.currentTrack?.id, song.id)

        let podcastsOnly = makeModel(
            store: InMemoryLaunchPlaybackStore(settings: LaunchPlaybackSettings(behavior: .loadPaused, podcastsOnly: true, skipsHiddenTracks: false)),
            libraryStore: libraryStore
        )
        XCTAssertEqual(podcastsOnly.currentTrack?.id, two.id)
    }

    func testNoMatchingTrackReportsNothingToRestore() {
        let store = InMemoryLaunchPlaybackStore(settings: LaunchPlaybackSettings(behavior: .loadPaused, source: .lastInProgress))
        let model = makeModel(store: store, libraryStore: InMemoryLibraryStore(tracks: [one, two, song]))
        XCTAssertNil(model.currentTrack)
        XCTAssertEqual(model.launchPlaybackAppliedText, "Nothing to restore at launch")
        XCTAssertEqual(model.launchPlaybackPreviewText, "No in-progress track matches these options")
    }

    func testAlreadyLoadedQueueIsKept() {
        let store = InMemoryLaunchPlaybackStore(settings: LaunchPlaybackSettings(behavior: .startPlaying))
        let model = makeModel(store: store, libraryStore: libraryStoreWithHistory(), queue: [one], current: one.id)
        XCTAssertEqual(model.currentTrack?.id, one.id)
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.launchPlaybackAppliedText, "Kept the track that was already loaded")
    }

    func testUnplayableTrackFallsBackToTheNextCandidate() {
        let engine = StubAudioEngine()
        engine.missingURLs = [two.url]
        let store = InMemoryLaunchPlaybackStore(settings: LaunchPlaybackSettings(behavior: .startPlaying))
        let model = makeModel(store: store, libraryStore: libraryStoreWithHistory(), engine: engine)
        XCTAssertEqual(model.currentTrack?.id, one.id)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.launchPlaybackAppliedText, "Resumed Episode One at 0:00, skipping 1 that failed to open")
    }

    func testSettingsPersistPreviewAndRestoreNow() {
        let store = InMemoryLaunchPlaybackStore()
        let libraryStore = libraryStoreWithHistory()
        let model = makeModel(store: store, libraryStore: libraryStore)
        XCTAssertFalse(model.applyLaunchPlaybackNow())
        XCTAssertEqual(model.launchPlaybackErrorText, "Choose Load Paused or Start Playing first")

        XCTAssertTrue(model.setLaunchPlaybackBehavior(.loadPaused))
        XCTAssertFalse(model.setLaunchPlaybackBehavior(.loadPaused))
        XCTAssertEqual(store.savedSettings.behavior, .loadPaused)
        XCTAssertTrue(model.setLaunchPlaybackSource(.lastInProgress))
        XCTAssertTrue(model.setLaunchPlaybackPosition(.beginning))
        XCTAssertTrue(model.setLaunchPlaybackPodcastsOnly(true))
        XCTAssertTrue(model.setLaunchPlaybackSkipsPlayedTracks(true))
        XCTAssertFalse(model.setLaunchPlaybackSkipsPlayedTracks(true))
        XCTAssertEqual(store.savedSettings, model.launchPlaybackSettings)
        XCTAssertEqual(model.launchPlaybackPreviewText, "Loads paused Episode Two from the beginning at launch")

        XCTAssertTrue(model.applyLaunchPlaybackNow())
        XCTAssertEqual(model.currentTrack?.id, two.id)
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.controller.currentTime, 0, accuracy: 0.5)
        XCTAssertEqual(model.launchPlaybackAppliedText, "Loaded Episode Two from the beginning, paused")

        model.presentLaunchPlayback()
        XCTAssertTrue(model.isLaunchPlaybackPresented)
        model.closeLaunchPlayback()
        XCTAssertFalse(model.isLaunchPlaybackPresented)

        XCTAssertTrue(model.resetLaunchPlaybackSettings())
        XCTAssertEqual(model.launchPlaybackSettings, .standard)
        XCTAssertEqual(store.savedSettings, .standard)
        XCTAssertEqual(model.launchPlaybackStatusText, "Launch Playback settings reset to defaults")
    }

    func testRecoveryWarningIsShownAndDismissed() {
        let store = InMemoryLaunchPlaybackStore(simulatedRecoveryWarning: "Launch Playback settings were corrupted and reset.")
        let model = makeModel(store: store, libraryStore: InMemoryLibraryStore(tracks: [one, two, song]))
        XCTAssertEqual(model.launchPlaybackRecoveryWarningText, "Launch Playback settings were corrupted and reset.")
        model.dismissLaunchPlaybackRecoveryWarning()
        XCTAssertNil(model.launchPlaybackRecoveryWarningText)
    }
}
