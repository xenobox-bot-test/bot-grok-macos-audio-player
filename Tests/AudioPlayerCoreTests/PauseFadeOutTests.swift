import XCTest
@testable import AudioPlayerCore

@MainActor
final class PauseFadeOutTests: XCTestCase {
    private func makeController(engine: MockAudioEngine) -> PlaybackController {
        let first = AudioTrack(url: URL(fileURLWithPath: "/lib/pause-fade-first.m4a"), title: "First", duration: 100)
        let second = AudioTrack(url: URL(fileURLWithPath: "/lib/pause-fade-second.m4a"), title: "Second", duration: 100)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [first, second], currentTrackID: first.id),
            engine: engine
        )
        controller.analyzesSilenceOnLoad = false
        controller.loadCurrentTrack()
        return controller
    }

    private func temporaryFile() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("pause-fade-out-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("pause-fade-out.json")
    }

    func testDurationAndSecondPressTitlesAndStoredFallbacks() {
        XCTAssertEqual(PauseFadeOutDuration.allCases.map(\.title), ["0.5 sec", "1 sec", "2 sec", "3 sec", "5 sec", "8 sec"])
        XCTAssertEqual(PauseFadeOutDuration.stored(5), .fiveSeconds)
        XCTAssertEqual(PauseFadeOutDuration.stored(7), .twoSeconds)
        XCTAssertEqual(PauseFadeOutSecondPress.stored("keepPlaying"), .keepPlaying)
        XCTAssertEqual(PauseFadeOutSecondPress.stored("later"), .pauseNow)
        XCTAssertEqual(PauseFadeOutSecondPress.stored(nil), .pauseNow)
        XCTAssertEqual(PauseFadeOutSettings.standard, PauseFadeOutSettings(isEnabled: false, duration: .twoSeconds, secondPress: .pauseNow))
        XCTAssertEqual(PauseFadeOutSettings.standard.summary, "Off")
        XCTAssertEqual(
            PauseFadeOutSettings(isEnabled: true, duration: .threeSeconds, secondPress: .keepPlaying).summary,
            "On, fades out over 3 sec, pressing pause again will keep playing at full volume"
        )
    }

    func testSettingsDecodeMissingAndUnknownFields() throws {
        let partial = try JSONDecoder().decode(PauseFadeOutSettings.self, from: Data("{\"isEnabled\": true}".utf8))
        XCTAssertEqual(partial, PauseFadeOutSettings(isEnabled: true))
        let unknown = try JSONDecoder().decode(
            PauseFadeOutSettings.self,
            from: Data("{\"isEnabled\": true, \"duration\": 4, \"secondPress\": \"maybe\"}".utf8)
        )
        XCTAssertEqual(unknown.duration, .twoSeconds)
        XCTAssertEqual(unknown.secondPress, .pauseNow)
        let wrongTypes = try JSONDecoder().decode(
            PauseFadeOutSettings.self,
            from: Data("{\"isEnabled\": \"yes\", \"duration\": \"long\"}".utf8)
        )
        XCTAssertEqual(wrongTypes, .standard)
    }

    func testRampLowersGainLinearlyAndCompletes() {
        var ramp = PauseFadeOutRamp()
        XCTAssertEqual(ramp.gain, 1)
        XCTAssertFalse(ramp.begin(duration: 0))
        XCTAssertTrue(ramp.begin(duration: 2))
        XCTAssertTrue(ramp.isActive)
        XCTAssertEqual(ramp.gain, 1, accuracy: 0.001)
        XCTAssertFalse(ramp.advance(by: 0.5))
        XCTAssertEqual(ramp.gain, 0.75, accuracy: 0.001)
        XCTAssertEqual(ramp.remainingSeconds, 1.5, accuracy: 0.001)
        XCTAssertFalse(ramp.advance(by: -1))
        XCTAssertFalse(ramp.advance(by: .nan))
        XCTAssertEqual(ramp.remainingSeconds, 1.5, accuracy: 0.001)
        XCTAssertTrue(ramp.advance(by: 1.5))
        XCTAssertFalse(ramp.isActive)
        XCTAssertEqual(ramp.gain, 1)
        XCTAssertFalse(ramp.advance(by: 1))
    }

    func testCountdownText() {
        XCTAssertEqual(PauseFadeOutFormatting.countdownText(remaining: 1.26), "Pausing in 1.3 sec")
        XCTAssertEqual(PauseFadeOutFormatting.countdownText(remaining: -3), "Pausing in 0.0 sec")
        XCTAssertEqual(PauseFadeOutFormatting.countdownText(remaining: .infinity), "Pausing in 0.0 sec")
    }

    func testFileStoreRoundTripAndCorruptRecovery() throws {
        let url = temporaryFile()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let store = FilePauseFadeOutStore(fileURL: url)
        XCTAssertEqual(store.loadPauseFadeOutSettingsWithRecovery(), PauseFadeOutStoreLoadResult(settings: .standard))
        let saved = PauseFadeOutSettings(isEnabled: true, duration: .fiveSeconds, secondPress: .keepPlaying)
        store.savePauseFadeOutSettings(saved)
        XCTAssertEqual(store.loadPauseFadeOutSettingsWithRecovery().settings, saved)
        try Data("not json".utf8).write(to: url)
        let recovered = store.loadPauseFadeOutSettingsWithRecovery()
        XCTAssertEqual(recovered.settings, .standard)
        XCTAssertNotNil(recovered.recoveryWarning)
        XCTAssertTrue(recovered.recoveryWarning?.contains(".corrupt") ?? false)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        let backups = try FileManager.default.contentsOfDirectory(atPath: url.deletingLastPathComponent().path)
        XCTAssertTrue(backups.contains { $0.hasSuffix(".corrupt") })
    }

    func testInMemoryStoreKeepsSavedSettings() {
        let store = InMemoryPauseFadeOutStore(simulatedRecoveryWarning: "warn")
        XCTAssertEqual(store.loadPauseFadeOutSettingsWithRecovery().recoveryWarning, "warn")
        let saved = PauseFadeOutSettings(isEnabled: true, duration: .eightSeconds)
        store.savePauseFadeOutSettings(saved)
        XCTAssertEqual(store.savedSettings, saved)
        XCTAssertEqual(store.saveCount, 1)
    }

    func testPauseWithoutFadeOutStillPausesImmediately() {
        let engine = MockAudioEngine()
        let controller = makeController(engine: engine)
        XCTAssertTrue(controller.play())
        XCTAssertTrue(controller.togglePlayPause())
        XCTAssertFalse(controller.isPlaying)
        XCTAssertFalse(controller.isPauseFadingOut)
        XCTAssertFalse(engine.isPlaying)
    }

    func testUserPauseFadesVolumeDownThenPauses() {
        let engine = MockAudioEngine()
        let controller = makeController(engine: engine)
        controller.setVolume(0.8)
        controller.setPauseFadeOutSettings(PauseFadeOutSettings(isEnabled: true, duration: .twoSeconds))
        XCTAssertTrue(controller.play())
        XCTAssertTrue(controller.togglePlayPause())
        XCTAssertTrue(controller.isPauseFadingOut)
        XCTAssertTrue(controller.isPlaying)
        XCTAssertTrue(engine.isPlaying)
        XCTAssertEqual(engine.volume, 0.8, accuracy: 0.001)
        _ = controller.tick(elapsed: 0.5)
        XCTAssertEqual(controller.pauseFadeOutGain, 0.75, accuracy: 0.001)
        XCTAssertEqual(engine.volume, 0.6, accuracy: 0.001)
        XCTAssertEqual(controller.pauseFadeOutRemainingSeconds, 1.5, accuracy: 0.001)
        controller.setVolume(0.4)
        XCTAssertEqual(engine.volume, 0.3, accuracy: 0.001)
        _ = controller.tick(elapsed: 1.5)
        XCTAssertFalse(controller.isPauseFadingOut)
        XCTAssertFalse(controller.isPlaying)
        XCTAssertFalse(engine.isPlaying)
        XCTAssertEqual(controller.state, .paused)
        XCTAssertEqual(controller.completedPauseFadeOutCount, 1)
        XCTAssertEqual(engine.volume, 0.4, accuracy: 0.001)
        XCTAssertTrue(controller.play())
        XCTAssertTrue(controller.isPlaying)
        XCTAssertEqual(engine.volume, 0.4, accuracy: 0.001)
    }

    func testSecondPressPausesRightAwayByDefault() {
        let engine = MockAudioEngine()
        let controller = makeController(engine: engine)
        controller.setPauseFadeOutSettings(PauseFadeOutSettings(isEnabled: true, duration: .fiveSeconds))
        XCTAssertTrue(controller.play())
        XCTAssertTrue(controller.togglePlayPause())
        _ = controller.tick(elapsed: 1)
        XCTAssertLessThan(engine.volume, 1)
        XCTAssertTrue(controller.togglePlayPause())
        XCTAssertFalse(controller.isPauseFadingOut)
        XCTAssertFalse(controller.isPlaying)
        XCTAssertEqual(engine.volume, 1, accuracy: 0.001)
        XCTAssertEqual(controller.completedPauseFadeOutCount, 0)
    }

    func testSecondPressCanKeepPlayingAtFullVolume() {
        let engine = MockAudioEngine()
        let controller = makeController(engine: engine)
        controller.setPauseFadeOutSettings(PauseFadeOutSettings(isEnabled: true, duration: .fiveSeconds, secondPress: .keepPlaying))
        XCTAssertTrue(controller.play())
        XCTAssertTrue(controller.togglePlayPause())
        _ = controller.tick(elapsed: 2)
        XCTAssertEqual(engine.volume, 0.6, accuracy: 0.001)
        XCTAssertTrue(controller.togglePlayPause())
        XCTAssertFalse(controller.isPauseFadingOut)
        XCTAssertTrue(controller.isPlaying)
        XCTAssertEqual(engine.volume, 1, accuracy: 0.001)
        _ = controller.tick(elapsed: 5)
        XCTAssertTrue(controller.isPlaying)
    }

    func testExplicitPlayDuringFadeKeepsPlaying() {
        let engine = MockAudioEngine()
        let controller = makeController(engine: engine)
        controller.setPauseFadeOutSettings(PauseFadeOutSettings(isEnabled: true, duration: .threeSeconds))
        XCTAssertTrue(controller.play())
        XCTAssertTrue(controller.togglePlayPause())
        _ = controller.tick(elapsed: 1)
        XCTAssertTrue(controller.play())
        XCTAssertFalse(controller.isPauseFadingOut)
        XCTAssertTrue(controller.isPlaying)
        XCTAssertEqual(engine.volume, 1, accuracy: 0.001)
    }

    func testDirectPauseStopAndTrackChangeCancelTheFade() {
        let engine = MockAudioEngine()
        let controller = makeController(engine: engine)
        controller.setPauseFadeOutSettings(PauseFadeOutSettings(isEnabled: true, duration: .threeSeconds))
        XCTAssertTrue(controller.play())
        XCTAssertTrue(controller.togglePlayPause())
        _ = controller.tick(elapsed: 1)
        XCTAssertTrue(controller.pause())
        XCTAssertFalse(controller.isPauseFadingOut)
        XCTAssertEqual(engine.volume, 1, accuracy: 0.001)

        XCTAssertTrue(controller.play())
        XCTAssertTrue(controller.togglePlayPause())
        _ = controller.tick(elapsed: 1)
        XCTAssertTrue(controller.stop())
        XCTAssertFalse(controller.isPauseFadingOut)
        XCTAssertEqual(engine.volume, 1, accuracy: 0.001)

        XCTAssertTrue(controller.play())
        XCTAssertTrue(controller.togglePlayPause())
        _ = controller.tick(elapsed: 1)
        XCTAssertEqual(controller.next(), .moved(controller.playlist.tracks[1]))
        XCTAssertFalse(controller.isPauseFadingOut)
        XCTAssertEqual(engine.volume, 1, accuracy: 0.001)
    }

    func testTurningFadeOutOffDuringFadePausesRightAway() {
        let engine = MockAudioEngine()
        let controller = makeController(engine: engine)
        controller.setPauseFadeOutSettings(PauseFadeOutSettings(isEnabled: true, duration: .threeSeconds))
        XCTAssertTrue(controller.play())
        XCTAssertTrue(controller.togglePlayPause())
        _ = controller.tick(elapsed: 1)
        controller.setPauseFadeOutSettings(PauseFadeOutSettings(isEnabled: false, duration: .threeSeconds))
        XCTAssertFalse(controller.isPauseFadingOut)
        XCTAssertFalse(controller.isPlaying)
        XCTAssertEqual(engine.volume, 1, accuracy: 0.001)
    }

    func testFadeOutDoesNotStartWhenNothingIsPlaying() {
        let engine = MockAudioEngine()
        let controller = makeController(engine: engine)
        controller.setPauseFadeOutSettings(PauseFadeOutSettings(isEnabled: true))
        XCTAssertFalse(controller.beginPauseFadeOut())
        XCTAssertFalse(controller.keepPlayingEndingFadeOut())
        XCTAssertTrue(controller.togglePlayPause())
        XCTAssertTrue(controller.isPlaying)
        XCTAssertFalse(controller.isPauseFadingOut)
    }

    func testPauseFadeOutCancelsAnActiveFadeIn() {
        let engine = MockAudioEngine()
        let controller = makeController(engine: engine)
        controller.setPlaybackFadeInSettings(PlaybackFadeInSettings(isEnabled: true, duration: .fiveSeconds))
        controller.setPauseFadeOutSettings(PauseFadeOutSettings(isEnabled: true, duration: .twoSeconds))
        XCTAssertTrue(controller.play())
        _ = controller.tick(elapsed: 1)
        XCTAssertTrue(controller.isPlaybackFadingIn)
        XCTAssertTrue(controller.togglePlayPause())
        XCTAssertFalse(controller.isPlaybackFadingIn)
        XCTAssertTrue(controller.isPauseFadingOut)
        XCTAssertEqual(engine.volume, 1, accuracy: 0.001)
        _ = controller.tick(elapsed: 1)
        XCTAssertEqual(engine.volume, 0.5, accuracy: 0.001)
    }

    func testTrackFinishingDuringFadeClearsTheFade() {
        let engine = MockAudioEngine()
        let controller = makeController(engine: engine)
        controller.setPauseFadeOutSettings(PauseFadeOutSettings(isEnabled: true, duration: .eightSeconds))
        XCTAssertTrue(controller.play())
        XCTAssertTrue(controller.togglePlayPause())
        _ = controller.tick(elapsed: 1)
        controller.trackDidFinish()
        XCTAssertFalse(controller.isPauseFadingOut)
        XCTAssertEqual(controller.pauseFadeOutGain, 1)
    }
}
