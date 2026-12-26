import XCTest
@testable import AudioPlayerCore

final class LaunchVolumeTests: XCTestCase {
    func testDefaultsAndSummary() {
        let settings = LaunchVolumeSettings.standard
        XCTAssertEqual(settings.mode, .rememberLast)
        XCTAssertEqual(settings.fixedLevel, 0.4, accuracy: 0.0001)
        XCTAssertEqual(settings.maximumLevel, 0.6, accuracy: 0.0001)
        XCTAssertTrue(settings.respectsShowVolume)
        XCTAssertFalse(settings.isCustomized)
        XCTAssertEqual(settings.summary, "Keep last volume")
        XCTAssertEqual(LaunchVolumeSettings(mode: .fixedLevel, fixedLevel: 0.25).summary, "Always start at a fixed volume (25%)")
        XCTAssertEqual(LaunchVolumeSettings(mode: .capLast, maximumLevel: 0.5).summary, "Keep last volume up to a limit (50%)")
        XCTAssertEqual(LaunchVolumeSettings(mode: .startMuted, fixedLevel: 0.3).summary, "Start muted at 30%")
    }

    func testInitClampsInvalidLevels() {
        let settings = LaunchVolumeSettings(fixedLevel: 4, maximumLevel: -2)
        XCTAssertEqual(settings.fixedLevel, 1, accuracy: 0.0001)
        XCTAssertEqual(settings.maximumLevel, 0, accuracy: 0.0001)
        let nan = LaunchVolumeSettings(fixedLevel: .nan, maximumLevel: .infinity)
        XCTAssertEqual(nan.fixedLevel, 0.4, accuracy: 0.0001)
        XCTAssertEqual(nan.maximumLevel, 0.6, accuracy: 0.0001)
    }

    func testRememberLastKeepsVolumeAndMute() {
        let outcome = LaunchVolumePlanner.outcome(settings: .standard, lastVolume: 0.9, lastMuted: true, hasRememberedShowVolume: false)
        XCTAssertEqual(outcome, LaunchVolumeOutcome(volume: 0.9, isMuted: true, didChange: false))
        XCTAssertEqual(LaunchVolumePlanner.description(for: outcome, settings: .standard), "Started at the last volume 90%")
    }

    func testFixedLevelStartsAtFixedVolumeAndUnmutes() {
        let settings = LaunchVolumeSettings(mode: .fixedLevel, fixedLevel: 0.3)
        let outcome = LaunchVolumePlanner.outcome(settings: settings, lastVolume: 1, lastMuted: true, hasRememberedShowVolume: false)
        XCTAssertEqual(outcome.volume, 0.3, accuracy: 0.0001)
        XCTAssertFalse(outcome.isMuted)
        XCTAssertTrue(outcome.didChange)
        let same = LaunchVolumePlanner.outcome(settings: settings, lastVolume: 0.3, lastMuted: false, hasRememberedShowVolume: false)
        XCTAssertFalse(same.didChange)
        XCTAssertEqual(LaunchVolumePlanner.description(for: outcome, settings: settings), "Started at the fixed volume 30%")
    }

    func testCapLastOnlyLowersLoudVolumes() {
        let settings = LaunchVolumeSettings(mode: .capLast, maximumLevel: 0.5)
        let loud = LaunchVolumePlanner.outcome(settings: settings, lastVolume: 0.8, lastMuted: false, hasRememberedShowVolume: false)
        XCTAssertEqual(loud.volume, 0.5, accuracy: 0.0001)
        XCTAssertTrue(loud.didChange)
        XCTAssertEqual(LaunchVolumePlanner.description(for: loud, settings: settings), "Lowered the starting volume to the limit 50%")
        let quiet = LaunchVolumePlanner.outcome(settings: settings, lastVolume: 0.2, lastMuted: true, hasRememberedShowVolume: false)
        XCTAssertEqual(quiet.volume, 0.2, accuracy: 0.0001)
        XCTAssertTrue(quiet.isMuted)
        XCTAssertFalse(quiet.didChange)
        XCTAssertEqual(LaunchVolumePlanner.description(for: quiet, settings: settings), "Started at the last volume 20%, within the limit")
    }

    func testStartMutedAndRememberedShowVolume() {
        let muted = LaunchVolumeSettings(mode: .startMuted, fixedLevel: 0.35)
        let outcome = LaunchVolumePlanner.outcome(settings: muted, lastVolume: 1, lastMuted: false, hasRememberedShowVolume: true)
        XCTAssertEqual(outcome.volume, 0.35, accuracy: 0.0001)
        XCTAssertTrue(outcome.isMuted)
        XCTAssertTrue(outcome.didChange)
        XCTAssertFalse(outcome.keptShowVolume)
        XCTAssertEqual(LaunchVolumePlanner.description(for: outcome, settings: muted), "Started muted at 35%")

        let fixed = LaunchVolumeSettings(mode: .fixedLevel, fixedLevel: 0.3)
        let kept = LaunchVolumePlanner.outcome(settings: fixed, lastVolume: 0.7, lastMuted: false, hasRememberedShowVolume: true)
        XCTAssertTrue(kept.keptShowVolume)
        XCTAssertFalse(kept.didChange)
        XCTAssertEqual(kept.volume, 0.7, accuracy: 0.0001)
        XCTAssertEqual(LaunchVolumePlanner.description(for: kept, settings: fixed), "Kept the remembered volume for the current show")

        var overriding = fixed
        overriding.respectsShowVolume = false
        let applied = LaunchVolumePlanner.outcome(settings: overriding, lastVolume: 0.7, lastMuted: false, hasRememberedShowVolume: true)
        XCTAssertEqual(applied.volume, 0.3, accuracy: 0.0001)
        XCTAssertTrue(applied.didChange)
    }

    func testDecodeHandlesMissingAndUnknownFields() throws {
        let partial = Data(#"{"mode": "fixedLevel", "fixedLevel": 7}"#.utf8)
        let decoded = try JSONDecoder().decode(LaunchVolumeSettings.self, from: partial)
        XCTAssertEqual(decoded.mode, .fixedLevel)
        XCTAssertEqual(decoded.fixedLevel, 1, accuracy: 0.0001)
        XCTAssertEqual(decoded.maximumLevel, 0.6, accuracy: 0.0001)
        let unknown = try JSONDecoder().decode(LaunchVolumeSettings.self, from: Data(#"{"mode": "loud"}"#.utf8))
        XCTAssertEqual(unknown, .standard)
        let full = LaunchVolumeSettings(mode: .capLast, fixedLevel: 0.2, maximumLevel: 0.45, respectsShowVolume: false)
        XCTAssertEqual(try JSONDecoder().decode(LaunchVolumeSettings.self, from: JSONEncoder().encode(full)), full)
    }

    func testFileStoreRoundTripAndCorruptRecovery() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("launch-volume.json")
        let store = FileLaunchVolumeStore(fileURL: fileURL)
        let missing = store.loadLaunchVolumeSettingsWithRecovery()
        XCTAssertEqual(missing.settings, .standard)
        XCTAssertNil(missing.recoveryWarning)

        let saved = LaunchVolumeSettings(mode: .startMuted, fixedLevel: 0.25, maximumLevel: 0.5, respectsShowVolume: false)
        store.saveLaunchVolumeSettings(saved)
        XCTAssertEqual(store.loadLaunchVolumeSettingsWithRecovery().settings, saved)

        try Data("[broken".utf8).write(to: fileURL)
        let recovered = store.loadLaunchVolumeSettingsWithRecovery()
        XCTAssertEqual(recovered.settings, .standard)
        XCTAssertEqual(recovered.recoveryWarning, "Launch Volume settings were corrupted and backed up to launch-volume.json.corrupt.")
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))

        let memory = InMemoryLaunchVolumeStore(simulatedRecoveryWarning: "warn")
        XCTAssertEqual(memory.loadLaunchVolumeSettingsWithRecovery().recoveryWarning, "warn")
        memory.saveLaunchVolumeSettings(saved)
        XCTAssertEqual(memory.savedSettings, saved)
        XCTAssertEqual(memory.saveCount, 1)
    }
}
