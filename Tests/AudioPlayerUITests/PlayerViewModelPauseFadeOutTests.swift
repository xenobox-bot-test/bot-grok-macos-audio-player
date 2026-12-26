import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class PauseFadeStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1
    var volume: Float = 1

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
    }
}

@MainActor
final class PlayerViewModelPauseFadeOutTests: XCTestCase {
    private func makeModel(store: InMemoryPauseFadeOutStore? = nil) -> PlayerViewModel {
        let engine = PauseFadeStubEngine()
        let track = AudioTrack(
            url: URL(fileURLWithPath: "/lib/pause-fade-episode.mp3"),
            title: "Evening Podcast",
            album: "Daily Brief",
            duration: 600,
            kind: .podcast
        )
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track], currentTrackID: track.id),
            engine: engine
        )
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(library: [track], controller: controller, pauseFadeOutStore: store)
    }

    private func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("pause-fade-vm-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("pause-fade-out.json")
    }

    func testDefaultsWhenNoStoreIsProvided() {
        let model = makeModel()
        XCTAssertEqual(model.pauseFadeOutSettings, .standard)
        XCTAssertFalse(model.isPauseFadeOutEnabled)
        XCTAssertFalse(model.isPauseFadingOut)
        XCTAssertEqual(model.pauseFadeOutButtonTitle, "Pause Fade")
        XCTAssertEqual(model.pauseFadeOutToggleTitle, "Turn On Pause Fade-Out")
        XCTAssertEqual(model.pauseFadeOutLiveStateText, "Off")
        XCTAssertEqual(model.pauseFadeOutSummaryText, "Off")
        XCTAssertEqual(model.pauseFadeOutGainPercent, 100)
        XCTAssertNil(model.pauseFadeOutRecoveryWarningText)
        XCTAssertEqual(model.playPauseButtonSystemImage, "play.circle.fill")
        XCTAssertEqual(model.playPauseButtonHelp, "Play")
        XCTAssertEqual(model.pauseFadeOutDurationChoices.count, 6)
        XCTAssertEqual(model.pauseFadeOutSecondPressChoices, [.pauseNow, .keepPlaying])
    }

    func testEnablingSavesSettingsAndUpdatesTitles() {
        let store = InMemoryPauseFadeOutStore()
        let model = makeModel(store: store)
        XCTAssertTrue(model.setPauseFadeOutEnabled(true))
        XCTAssertFalse(model.setPauseFadeOutEnabled(true))
        XCTAssertTrue(store.savedSettings.isEnabled)
        XCTAssertEqual(store.saveCount, 1)
        XCTAssertEqual(model.pauseFadeOutButtonTitle, "Pause Fade 2 sec")
        XCTAssertEqual(model.pauseFadeOutToggleTitle, "Turn Off Pause Fade-Out")
        XCTAssertEqual(model.pauseFadeOutLiveStateText, "Ready")
        XCTAssertEqual(model.pauseFadeOutStatusText, "Pause Fade-Out on, pauses fade out over 2 sec")
        XCTAssertTrue(model.togglePauseFadeOut())
        XCTAssertFalse(model.isPauseFadeOutEnabled)
        XCTAssertEqual(model.pauseFadeOutStatusText, "Pause Fade-Out turned off")
    }

    func testChangingLengthAndSecondPressSavesThem() {
        let store = InMemoryPauseFadeOutStore()
        let model = makeModel(store: store)
        model.setPauseFadeOutEnabled(true)
        XCTAssertTrue(model.setPauseFadeOutDuration(.fiveSeconds))
        XCTAssertFalse(model.setPauseFadeOutDuration(.fiveSeconds))
        XCTAssertEqual(model.pauseFadeOutStatusText, "Pause fade-out length set to 5 sec")
        XCTAssertEqual(model.pauseFadeOutButtonTitle, "Pause Fade 5 sec")
        XCTAssertTrue(model.setPauseFadeOutSecondPress(.keepPlaying))
        XCTAssertFalse(model.setPauseFadeOutSecondPress(.keepPlaying))
        XCTAssertEqual(model.pauseFadeOutStatusText, "Pressing pause again will keep playing at full volume")
        XCTAssertEqual(store.savedSettings, PauseFadeOutSettings(isEnabled: true, duration: .fiveSeconds, secondPress: .keepPlaying))
    }

    func testStoredSettingsAreLoadedAndAppliedToTheController() {
        let store = InMemoryPauseFadeOutStore(settings: PauseFadeOutSettings(isEnabled: true, duration: .oneSecond))
        let model = makeModel(store: store)
        XCTAssertTrue(model.isPauseFadeOutEnabled)
        XCTAssertEqual(model.controller.pauseFadeOutSettings.duration, .oneSecond)
        model.togglePlayPause()
        XCTAssertTrue(model.isPlaying)
        model.togglePlayPause()
        XCTAssertTrue(model.isPauseFadingOut)
        model.refreshPlaybackProgress(elapsed: 0.5)
        XCTAssertEqual(model.pauseFadeOutGainPercent, 50)
        XCTAssertEqual(model.pauseFadeOutLiveStateText, "Pausing in 0.5 sec")
        XCTAssertEqual(model.playPauseButtonSystemImage, "pause.circle")
        XCTAssertEqual(model.playPauseButtonHelp, "Pausing with a fade-out. Press again to pause right away")
        model.refreshPlaybackProgress(elapsed: 0.5)
        XCTAssertFalse(model.isPauseFadingOut)
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.playPauseButtonSystemImage, "play.circle.fill")
        XCTAssertEqual(model.pauseFadeOutGainPercent, 100)
    }

    func testPauseNowAndKeepPlayingButtonsEndTheFade() {
        let model = makeModel()
        model.setPauseFadeOutEnabled(true)
        model.setPauseFadeOutDuration(.fiveSeconds)
        XCTAssertFalse(model.pauseNowEndingPauseFadeOut())
        XCTAssertFalse(model.keepPlayingEndingPauseFadeOut())
        model.togglePlayPause()
        model.togglePlayPause()
        XCTAssertTrue(model.isPauseFadingOut)
        XCTAssertTrue(model.keepPlayingEndingPauseFadeOut())
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.pauseFadeOutStatusText, "Kept playing at full volume")
        model.togglePlayPause()
        XCTAssertTrue(model.isPauseFadingOut)
        XCTAssertTrue(model.pauseNowEndingPauseFadeOut())
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.pauseFadeOutStatusText, "Paused right away")
    }

    func testSecondPressChoiceChangesThePlayPauseHelp() {
        let model = makeModel()
        model.setPauseFadeOutEnabled(true)
        model.setPauseFadeOutSecondPress(.keepPlaying)
        model.togglePlayPause()
        XCTAssertEqual(model.playPauseButtonHelp, "Pause")
        model.togglePlayPause()
        XCTAssertEqual(model.playPauseButtonHelp, "Pausing with a fade-out. Press again to keep playing")
        model.togglePlayPause()
        XCTAssertTrue(model.isPlaying)
        XCTAssertFalse(model.isPauseFadingOut)
    }

    func testResetRestoresDefaultsAndSaves() {
        let store = InMemoryPauseFadeOutStore()
        let model = makeModel(store: store)
        XCTAssertFalse(model.resetPauseFadeOutSettings())
        model.setPauseFadeOutEnabled(true)
        model.setPauseFadeOutDuration(.eightSeconds)
        XCTAssertTrue(model.resetPauseFadeOutSettings())
        XCTAssertEqual(model.pauseFadeOutSettings, .standard)
        XCTAssertEqual(store.savedSettings, .standard)
        XCTAssertEqual(model.controller.pauseFadeOutSettings, .standard)
        XCTAssertEqual(model.pauseFadeOutStatusText, "Pause Fade-Out settings reset to defaults")
    }

    func testPresentationFlags() {
        let model = makeModel()
        XCTAssertFalse(model.isPauseFadeOutPresented)
        model.presentPauseFadeOut()
        XCTAssertTrue(model.isPauseFadeOutPresented)
        model.closePauseFadeOut()
        XCTAssertFalse(model.isPauseFadeOutPresented)
    }

    func testCorruptFileShowsRecoveryWarningThatCanBeDismissed() throws {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{broken".utf8).write(to: url)
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/corrupt-pause-fade.mp3"), title: "Corrupt", duration: 60)
        let model = PlayerViewModel(
            library: [track],
            controller: PlaybackController(playlist: Playlist(tracks: [track], currentTrackID: track.id), engine: PauseFadeStubEngine()),
            pauseFadeOutStore: FilePauseFadeOutStore(fileURL: url)
        )
        XCTAssertEqual(model.pauseFadeOutSettings, .standard)
        XCTAssertTrue(model.pauseFadeOutRecoveryWarningText?.contains("backed up to pause-fade-out.json.corrupt") ?? false)
        model.dismissPauseFadeOutRecoveryWarning()
        XCTAssertNil(model.pauseFadeOutRecoveryWarningText)
    }

    func testFileStoreRestoresSavedChoiceInANewModel() {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/persist-pause-fade.mp3"), title: "Persist", duration: 60)
        let first = PlayerViewModel(
            library: [track],
            controller: PlaybackController(playlist: Playlist(tracks: [track], currentTrackID: track.id), engine: PauseFadeStubEngine()),
            pauseFadeOutStore: FilePauseFadeOutStore(fileURL: url)
        )
        first.setPauseFadeOutEnabled(true)
        first.setPauseFadeOutDuration(.halfSecond)
        let second = PlayerViewModel(
            library: [track],
            controller: PlaybackController(playlist: Playlist(tracks: [track], currentTrackID: track.id), engine: PauseFadeStubEngine()),
            pauseFadeOutStore: FilePauseFadeOutStore(fileURL: url)
        )
        XCTAssertEqual(second.pauseFadeOutSettings, PauseFadeOutSettings(isEnabled: true, duration: .halfSecond))
        XCTAssertNil(second.pauseFadeOutRecoveryWarningText)
    }

    private func makeFadingModel(secondPress: PauseFadeOutSecondPress = .pauseNow) -> PlayerViewModel {
        let model = makeModel()
        model.setPauseFadeOutEnabled(true)
        model.setPauseFadeOutDuration(.fiveSeconds)
        model.setPauseFadeOutSecondPress(secondPress)
        model.togglePlayPause()
        model.togglePlayPause()
        model.refreshPlaybackProgress(elapsed: 1)
        return model
    }

    func testRemotePlayDuringPauseFadeOutKeepsPlayingAtFullVolume() {
        let model = makeFadingModel()
        XCTAssertTrue(model.isPauseFadingOut)
        XCTAssertLessThan(model.pauseFadeOutGainPercent, 100)
        XCTAssertTrue(model.handleRemotePlaybackCommand(.play))
        XCTAssertFalse(model.isPauseFadingOut)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.pauseFadeOutGainPercent, 100)
        model.refreshPlaybackProgress(elapsed: 5)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.pauseFadeOutGainPercent, 100)
    }

    func testRemotePauseDuringPauseFadeOutPausesRightAwayWhenSecondPressKeepsPlaying() {
        let model = makeFadingModel(secondPress: .keepPlaying)
        XCTAssertTrue(model.isPauseFadingOut)
        XCTAssertTrue(model.handleRemotePlaybackCommand(.pause))
        XCTAssertFalse(model.isPauseFadingOut)
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.pauseFadeOutGainPercent, 100)
    }

    func testRemotePauseDuringPauseFadeOutPausesRightAwayByDefault() {
        let model = makeFadingModel()
        XCTAssertTrue(model.handleRemotePlaybackCommand(.pause))
        XCTAssertFalse(model.isPauseFadingOut)
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.pauseFadeOutGainPercent, 100)
    }

    func testRemoteToggleDuringPauseFadeOutStillFollowsSecondPressChoice() {
        let model = makeFadingModel(secondPress: .keepPlaying)
        XCTAssertTrue(model.handleRemotePlaybackCommand(.togglePlayPause))
        XCTAssertFalse(model.isPauseFadingOut)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.pauseFadeOutGainPercent, 100)
    }

    func testRemotePlayAndPauseOutsidePauseFadeOutKeepTheirUsualBehavior() {
        let model = makeModel()
        model.setPauseFadeOutEnabled(true)
        XCTAssertTrue(model.handleRemotePlaybackCommand(.play))
        XCTAssertTrue(model.isPlaying)
        XCTAssertTrue(model.handleRemotePlaybackCommand(.play))
        XCTAssertTrue(model.isPlaying)
        XCTAssertTrue(model.handleRemotePlaybackCommand(.pause))
        XCTAssertTrue(model.isPauseFadingOut)
        model.refreshPlaybackProgress(elapsed: 2)
        XCTAssertFalse(model.isPlaying)
        XCTAssertTrue(model.handleRemotePlaybackCommand(.pause))
        XCTAssertFalse(model.isPlaying)
        XCTAssertTrue(model.handleRemotePlaybackCommand(.play))
        XCTAssertTrue(model.isPlaying)
    }
}
