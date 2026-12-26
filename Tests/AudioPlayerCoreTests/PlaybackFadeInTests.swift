import XCTest
@testable import AudioPlayerCore

@MainActor
final class PlaybackFadeInTests: XCTestCase {
    private func makeController(engine: MockAudioEngine) -> PlaybackController {
        let first = AudioTrack(url: URL(fileURLWithPath: "/lib/first.m4a"), title: "First", duration: 100)
        let second = AudioTrack(url: URL(fileURLWithPath: "/lib/second.m4a"), title: "Second", duration: 100)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [first, second], currentTrackID: first.id),
            engine: engine
        )
        controller.loadCurrentTrack()
        return controller
    }

    func testSettingsDefaultsAndSummaries() {
        let settings = PlaybackFadeInSettings.standard
        XCTAssertFalse(settings.isEnabled)
        XCTAssertEqual(settings.duration, .twoSeconds)
        XCTAssertEqual(settings.startLevel, .silent)
        XCTAssertEqual(settings.trigger, .everyPlay)
        XCTAssertEqual(settings.summary, "Off")
        let enabled = PlaybackFadeInSettings(isEnabled: true, duration: .fiveSeconds, startLevel: .quarter, trigger: .resumeOnly)
        XCTAssertEqual(enabled.summary, "On, 5 sec from 25%, only when resuming from pause")
        XCTAssertEqual(PlaybackFadeInDuration.stored(3), .threeSeconds)
        XCTAssertEqual(PlaybackFadeInDuration.stored(7), .twoSeconds)
        XCTAssertEqual(PlaybackFadeInStartLevel.stored(50), .half)
        XCTAssertEqual(PlaybackFadeInStartLevel.stored(33), .silent)
        XCTAssertEqual(PlaybackFadeInStartLevel.silent.title, "Silence")
        XCTAssertEqual(PlaybackFadeInStartLevel.tenPercent.title, "10%")
    }

    func testTriggersDecideWhenFadeApplies() {
        XCTAssertTrue(PlaybackFadeInTrigger.everyPlay.applies(isResume: true))
        XCTAssertTrue(PlaybackFadeInTrigger.everyPlay.applies(isResume: false))
        XCTAssertTrue(PlaybackFadeInTrigger.resumeOnly.applies(isResume: true))
        XCTAssertFalse(PlaybackFadeInTrigger.resumeOnly.applies(isResume: false))
        XCTAssertFalse(PlaybackFadeInTrigger.trackStartOnly.applies(isResume: true))
        XCTAssertTrue(PlaybackFadeInTrigger.trackStartOnly.applies(isResume: false))
    }

    func testRampRisesLinearlyAndCompletes() {
        var ramp = PlaybackFadeInRamp(settings: PlaybackFadeInSettings(isEnabled: true, duration: .twoSeconds, startLevel: .quarter))
        XCTAssertEqual(ramp.gain, 1)
        XCTAssertTrue(ramp.begin(isResume: false))
        XCTAssertEqual(ramp.gain, 0.25, accuracy: 0.001)
        ramp.advance(by: 1, isPlaying: true)
        XCTAssertEqual(ramp.gain, 0.625, accuracy: 0.001)
        XCTAssertEqual(ramp.progress, 0.5, accuracy: 0.001)
        ramp.advance(by: 0.5, isPlaying: false)
        XCTAssertEqual(ramp.gain, 0.625, accuracy: 0.001)
        ramp.advance(by: .nan, isPlaying: true)
        ramp.advance(by: -3, isPlaying: true)
        XCTAssertEqual(ramp.gain, 0.625, accuracy: 0.001)
        ramp.advance(by: 1, isPlaying: true)
        XCTAssertFalse(ramp.isActive)
        XCTAssertEqual(ramp.gain, 1)
    }

    func testRampDoesNotStartWhenDisabledOrTriggerDoesNotMatch() {
        var disabled = PlaybackFadeInRamp()
        XCTAssertFalse(disabled.begin(isResume: false))
        XCTAssertFalse(disabled.isActive)
        var resumeOnly = PlaybackFadeInRamp(settings: PlaybackFadeInSettings(isEnabled: true, trigger: .resumeOnly))
        XCTAssertFalse(resumeOnly.begin(isResume: false))
        XCTAssertTrue(resumeOnly.begin(isResume: true))
        resumeOnly.updateSettings(PlaybackFadeInSettings(isEnabled: false, trigger: .resumeOnly))
        XCTAssertFalse(resumeOnly.isActive)
        XCTAssertEqual(resumeOnly.gain, 1)
    }

    func testSettingsDecodeHandlesMissingAndUnknownFields() throws {
        let partial = Data(#"{"isEnabled": true, "duration": 9, "startLevel": 12, "trigger": "later"}"#.utf8)
        let decoded = try JSONDecoder().decode(PlaybackFadeInSettings.self, from: partial)
        XCTAssertTrue(decoded.isEnabled)
        XCTAssertEqual(decoded.duration, .twoSeconds)
        XCTAssertEqual(decoded.startLevel, .silent)
        XCTAssertEqual(decoded.trigger, .everyPlay)
        let empty = try JSONDecoder().decode(PlaybackFadeInSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(empty, .standard)
        let full = PlaybackFadeInSettings(isEnabled: true, duration: .halfSecond, startLevel: .half, trigger: .trackStartOnly)
        let roundTrip = try JSONDecoder().decode(PlaybackFadeInSettings.self, from: JSONEncoder().encode(full))
        XCTAssertEqual(roundTrip, full)
    }

    func testFileStoreRoundTripAndCorruptRecovery() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("playback-fade-in.json")
        let store = FilePlaybackFadeInStore(fileURL: fileURL)
        let missing = store.loadPlaybackFadeInSettingsWithRecovery()
        XCTAssertEqual(missing.settings, .standard)
        XCTAssertNil(missing.recoveryWarning)

        let saved = PlaybackFadeInSettings(isEnabled: true, duration: .threeSeconds, startLevel: .tenPercent, trigger: .resumeOnly)
        store.savePlaybackFadeInSettings(saved)
        let loaded = store.loadPlaybackFadeInSettingsWithRecovery()
        XCTAssertEqual(loaded.settings, saved)
        XCTAssertNil(loaded.recoveryWarning)

        try Data("not json".utf8).write(to: fileURL)
        let recovered = store.loadPlaybackFadeInSettingsWithRecovery()
        XCTAssertEqual(recovered.settings, .standard)
        XCTAssertEqual(recovered.recoveryWarning, "Playback Fade-In settings were corrupted and backed up to playback-fade-in.json.corrupt.")
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.appendingPathExtension("corrupt").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))

        let memory = InMemoryPlaybackFadeInStore(simulatedRecoveryWarning: "warn")
        XCTAssertEqual(memory.loadPlaybackFadeInSettingsWithRecovery().recoveryWarning, "warn")
        memory.savePlaybackFadeInSettings(saved)
        XCTAssertEqual(memory.savedSettings, saved)
        XCTAssertEqual(memory.saveCount, 1)
    }

    func testControllerFadesOutputVolumeUpAfterPlay() {
        let engine = MockAudioEngine()
        let controller = makeController(engine: engine)
        controller.setVolume(0.8)
        controller.setPlaybackFadeInSettings(PlaybackFadeInSettings(isEnabled: true, duration: .twoSeconds))
        XCTAssertTrue(controller.play())
        XCTAssertTrue(controller.isPlaybackFadingIn)
        XCTAssertEqual(engine.volume, 0, accuracy: 0.001)
        _ = controller.tick(elapsed: 1)
        XCTAssertEqual(engine.volume, 0.4, accuracy: 0.001)
        XCTAssertEqual(controller.playbackFadeInGain, 0.5, accuracy: 0.001)
        controller.setVolume(0.6)
        XCTAssertEqual(engine.volume, 0.3, accuracy: 0.001)
        _ = controller.tick(elapsed: 1)
        XCTAssertFalse(controller.isPlaybackFadingIn)
        XCTAssertEqual(engine.volume, 0.6, accuracy: 0.001)
    }

    func testControllerRestoresVolumeWhenPausedOrFadeInTurnedOff() {
        let engine = MockAudioEngine()
        let controller = makeController(engine: engine)
        controller.setPlaybackFadeInSettings(PlaybackFadeInSettings(isEnabled: true, duration: .fiveSeconds))
        XCTAssertTrue(controller.play())
        _ = controller.tick(elapsed: 0.5)
        XCTAssertLessThan(engine.volume, 1)
        XCTAssertTrue(controller.pause())
        XCTAssertFalse(controller.isPlaybackFadingIn)
        XCTAssertEqual(engine.volume, 1, accuracy: 0.001)

        XCTAssertTrue(controller.play())
        XCTAssertEqual(engine.volume, 0, accuracy: 0.001)
        controller.setPlaybackFadeInSettings(PlaybackFadeInSettings(isEnabled: false))
        XCTAssertFalse(controller.isPlaybackFadingIn)
        XCTAssertEqual(engine.volume, 1, accuracy: 0.001)
        _ = controller.tick(elapsed: 1)
        XCTAssertEqual(engine.volume, 1, accuracy: 0.001)
    }

    func testControllerHonorsResumeOnlyTriggerAndStop() {
        let engine = MockAudioEngine()
        let controller = makeController(engine: engine)
        controller.setPlaybackFadeInSettings(PlaybackFadeInSettings(isEnabled: true, duration: .twoSeconds, trigger: .resumeOnly))
        XCTAssertTrue(controller.play())
        XCTAssertFalse(controller.isPlaybackFadingIn)
        XCTAssertEqual(engine.volume, 1, accuracy: 0.001)
        XCTAssertTrue(controller.pause())
        XCTAssertTrue(controller.play())
        XCTAssertTrue(controller.isPlaybackFadingIn)
        XCTAssertEqual(engine.volume, 0, accuracy: 0.001)
        XCTAssertTrue(controller.stop())
        XCTAssertFalse(controller.isPlaybackFadingIn)
        XCTAssertEqual(engine.volume, 1, accuracy: 0.001)
    }

    func testControllerDoesNotFadeWhenPlayFailsOrFeatureIsOff() {
        let engine = MockAudioEngine()
        let controller = makeController(engine: engine)
        XCTAssertTrue(controller.play())
        XCTAssertFalse(controller.isPlaybackFadingIn)
        XCTAssertEqual(engine.volume, 1, accuracy: 0.001)
        controller.pause()
        controller.setPlaybackFadeInSettings(PlaybackFadeInSettings(isEnabled: true))
        engine.playResult = false
        XCTAssertFalse(controller.play())
        XCTAssertFalse(controller.isPlaybackFadingIn)
    }
}
