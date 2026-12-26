import Foundation
import XCTest
@testable import AudioPlayerCore

final class AmbientSoundTests: XCTestCase {
    func testSettingsClampVolumeAndNormalizeCustomPresets() {
        let presets = [
            AmbientSoundPreset(name: "   ", soundscape: .rain, volume: 0.3),
            AmbientSoundPreset(name: "Night Study", soundscape: .brownNoise, volume: 1.5),
            AmbientSoundPreset(name: "night study", soundscape: .pinkNoise, volume: 0.5),
            AmbientSoundPreset(name: "BuiltInLeak", soundscape: .whiteNoise, volume: 0.4, isBuiltIn: true)
        ]
        let settings = AmbientSoundSettings(
            isEnabled: true,
            selectedSoundscape: .oceanWaves,
            volume: -0.4,
            customPresets: presets
        )
        XCTAssertEqual(settings.volume, 0)
        XCTAssertEqual(settings.volumePercent, 0)
        XCTAssertEqual(settings.customPresets.count, 1)
        XCTAssertEqual(settings.customPresets[0].name, "Night Study")
        XCTAssertEqual(settings.customPresets[0].volume, 1)

        let nanSettings = AmbientSoundSettings(volume: .nan)
        XCTAssertEqual(nanSettings.volume, AmbientSoundSettings.defaultVolume, accuracy: 0.0001)
    }

    func testSettingsDecodeHandlesMissingAndCorruptFields() throws {
        let json = #"{"isEnabled":true,"selectedSoundscape":"unknown_sound","volume":2.4}"#
        let decoded = try JSONDecoder().decode(AmbientSoundSettings.self, from: Data(json.utf8))
        XCTAssertTrue(decoded.isEnabled)
        XCTAssertEqual(decoded.selectedSoundscape, .rain)
        XCTAssertEqual(decoded.volume, 1)
        XCTAssertTrue(decoded.playOnlyDuringPlayback)
        XCTAssertTrue(decoded.fadeWithSleepTimer)
        XCTAssertTrue(decoded.customPresets.isEmpty)
    }

    func testPlaybackPlannerRespectsPlaybackSyncAndSleepFade() {
        let synced = AmbientSoundSettings(
            isEnabled: true,
            selectedSoundscape: .rain,
            volume: 0.4,
            playOnlyDuringPlayback: true,
            fadeWithSleepTimer: true
        )
        let pausedPlan = AmbientSoundPlaybackPlanner.effectiveState(
            settings: synced,
            isMainPlaybackPlaying: false
        )
        XCTAssertFalse(pausedPlan.shouldPlay)
        XCTAssertEqual(pausedPlan.effectiveVolume, 0)

        let playingPlan = AmbientSoundPlaybackPlanner.effectiveState(
            settings: synced,
            isMainPlaybackPlaying: true
        )
        XCTAssertTrue(playingPlan.shouldPlay)
        XCTAssertEqual(playingPlan.effectiveVolume, 0.4, accuracy: 0.0001)
        XCTAssertFalse(playingPlan.isFadingForSleepTimer)

        let halfFadePlan = AmbientSoundPlaybackPlanner.effectiveState(
            settings: synced,
            isMainPlaybackPlaying: true,
            sleepTimerRemaining: 15,
            sleepFadeWindow: 30
        )
        XCTAssertTrue(halfFadePlan.shouldPlay)
        XCTAssertTrue(halfFadePlan.isFadingForSleepTimer)
        XCTAssertEqual(halfFadePlan.effectiveVolume, 0.2, accuracy: 0.0001)

        let zeroFadePlan = AmbientSoundPlaybackPlanner.effectiveState(
            settings: synced,
            isMainPlaybackPlaying: true,
            sleepTimerRemaining: 0,
            sleepFadeWindow: 30
        )
        XCTAssertFalse(zeroFadePlan.shouldPlay)
        XCTAssertEqual(zeroFadePlan.effectiveVolume, 0)

        let independent = AmbientSoundSettings(
            isEnabled: true,
            selectedSoundscape: .oceanWaves,
            volume: 0.3,
            playOnlyDuringPlayback: false,
            fadeWithSleepTimer: false
        )
        let independentPlan = AmbientSoundPlaybackPlanner.effectiveState(
            settings: independent,
            isMainPlaybackPlaying: false,
            sleepTimerRemaining: 5,
            sleepFadeWindow: 30
        )
        XCTAssertTrue(independentPlan.shouldPlay)
        XCTAssertFalse(independentPlan.isFadingForSleepTimer)
        XCTAssertEqual(independentPlan.effectiveVolume, 0.3, accuracy: 0.0001)
    }

    func testSynthesizerGeneratesDeterministicFiniteSamplesAndValidWAVForAllSoundscapes() {
        let config = AmbientSoundSynthesisConfig(sampleRate: 8000, durationSeconds: 0.5, seed: 42)
        var wavBySoundscape: [AmbientSoundscape: Data] = [:]

        for soundscape in AmbientSoundscape.allCases {
            let first = AmbientSoundSynthesizer.generateSamples(for: soundscape, config: config)
            let second = AmbientSoundSynthesizer.generateSamples(for: soundscape, config: config)
            XCTAssertEqual(first, second)
            XCTAssertEqual(first.count, 4000)
            XCTAssertTrue(first.allSatisfy { $0.isFinite && $0 >= -1.0 && $0 <= 1.0 })
            let energy = first.reduce(0.0) { $0 + Double($1 * $1) } / Double(first.count)
            XCTAssertGreaterThan(energy, 0.0001, "Expected non-silent output for \(soundscape.rawValue)")

            let wav = AmbientSoundSynthesizer.makeWAVData(for: soundscape, config: config)
            XCTAssertEqual(wav.count, 44 + 4000 * 2)
            XCTAssertEqual(String(data: wav.subdata(in: 0..<4), encoding: .ascii), "RIFF")
            XCTAssertEqual(String(data: wav.subdata(in: 8..<12), encoding: .ascii), "WAVE")
            XCTAssertEqual(String(data: wav.subdata(in: 12..<16), encoding: .ascii), "fmt ")
            XCTAssertEqual(String(data: wav.subdata(in: 36..<40), encoding: .ascii), "data")
            wavBySoundscape[soundscape] = wav
        }

        XCTAssertNotEqual(wavBySoundscape[.rain], wavBySoundscape[.brownNoise])
        XCTAssertNotEqual(wavBySoundscape[.pinkNoise], wavBySoundscape[.whiteNoise])
        XCTAssertNotEqual(wavBySoundscape[.oceanWaves], wavBySoundscape[.fireplace])
    }

    func testFileAmbientSoundStoreRoundTripAndCorruptRecovery() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ambient-sound-store-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let fileURL = tempDir.appendingPathComponent("ambient-sound.json")
        let store = FileAmbientSoundStore(fileURL: fileURL)

        let initial = store.loadAmbientSoundSettingsWithRecovery()
        XCTAssertEqual(initial.settings, .standard)
        XCTAssertNil(initial.recoveryWarning)

        let saved = AmbientSoundSettings(
            isEnabled: true,
            selectedSoundscape: .fireplace,
            volume: 0.35,
            playOnlyDuringPlayback: false,
            fadeWithSleepTimer: false,
            customPresets: [
                AmbientSoundPreset(name: "Late Night", soundscape: .fireplace, volume: 0.35)
            ]
        )
        store.saveAmbientSoundSettings(saved)

        let reloaded = store.loadAmbientSoundSettingsWithRecovery()
        XCTAssertEqual(reloaded.settings, saved)
        XCTAssertNil(reloaded.recoveryWarning)

        try Data("not valid json {{{".utf8).write(to: fileURL)
        let recovered = store.loadAmbientSoundSettingsWithRecovery()
        XCTAssertEqual(recovered.settings, .standard)
        XCTAssertNotNil(recovered.recoveryWarning)
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
    }
}
