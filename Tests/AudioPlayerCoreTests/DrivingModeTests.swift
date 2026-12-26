import Foundation
import XCTest
@testable import AudioPlayerCore

final class DrivingModeTests: XCTestCase {
    func testDefaultsKeepDrivingModeOffWithThirtySecondSkips() {
        let settings = DrivingModeSettings.standard
        XCTAssertFalse(settings.isActive)
        XCTAssertEqual(settings.skipInterval, .thirty)
        XCTAssertEqual(settings.textScale, .large)
        XCTAssertFalse(settings.usesHighContrast)
        XCTAssertTrue(settings.showsUpcomingTracks)
        XCTAssertEqual(settings.upcomingTrackLimit, 3)
        XCTAssertTrue(settings.keepsScreenAwake)
        XCTAssertFalse(settings.hasCustomPreferences)
        XCTAssertEqual(settings.summary, "Off, Skip 30 sec, Large text, Up Next 3, Screen awake")
    }

    func testSkipIntervalsAndTextScalesExposeTitlesAndSymbols() {
        XCTAssertEqual(DrivingModeSkipInterval.allCases.map(\.rawValue), [15, 30, 45, 60])
        XCTAssertEqual(DrivingModeSkipInterval.fortyFive.title, "45 sec")
        XCTAssertEqual(DrivingModeSkipInterval.fortyFive.seconds, 45)
        XCTAssertEqual(DrivingModeSkipInterval.fifteen.backwardSymbolName, "gobackward.15")
        XCTAssertEqual(DrivingModeSkipInterval.sixty.forwardSymbolName, "goforward.60")
        XCTAssertEqual(DrivingModeTextScale.allCases.map(\.title), ["Regular", "Large", "Huge"])
        XCTAssertEqual(DrivingModeTextScale.regular.multiplier, 1)
        XCTAssertEqual(DrivingModeTextScale.huge.multiplier, 1.5)
    }

    func testUpcomingTrackLimitIsClampedToRange() {
        XCTAssertEqual(DrivingModeSettings(upcomingTrackLimit: 0).upcomingTrackLimit, 1)
        XCTAssertEqual(DrivingModeSettings(upcomingTrackLimit: 9).upcomingTrackLimit, 5)
        XCTAssertEqual(DrivingModeSettings.clampedUpcomingTrackLimit(4), 4)
    }

    func testSummaryDescribesChangedChoicesAndCustomPreferencesIgnoreActiveFlag() {
        let settings = DrivingModeSettings(isActive: true, skipInterval: .sixty, textScale: .huge, usesHighContrast: true, showsUpcomingTracks: false, keepsScreenAwake: false)
        XCTAssertEqual(settings.summary, "On, Skip 60 sec, Huge text, High contrast")
        XCTAssertTrue(settings.hasCustomPreferences)
        XCTAssertFalse(settings.preferencesOnly.isActive)
        XCTAssertFalse(DrivingModeSettings(isActive: true).hasCustomPreferences)
    }

    func testCodableRoundTripKeepsEveryChoice() throws {
        let settings = DrivingModeSettings(isActive: true, skipInterval: .fifteen, textScale: .regular, usesHighContrast: true, showsUpcomingTracks: false, upcomingTrackLimit: 5, keepsScreenAwake: false)
        let data = try JSONEncoder().encode(settings)
        XCTAssertEqual(try JSONDecoder().decode(DrivingModeSettings.self, from: data), settings)
    }

    func testDecodingPartialOrUnknownValuesFallsBackPerField() throws {
        let partial = try JSONDecoder().decode(DrivingModeSettings.self, from: Data(#"{"isActive": true, "skipInterval": 20, "textScale": "gigantic", "upcomingTrackLimit": 12}"#.utf8))
        XCTAssertTrue(partial.isActive)
        XCTAssertEqual(partial.skipInterval, .thirty)
        XCTAssertEqual(partial.textScale, .large)
        XCTAssertEqual(partial.upcomingTrackLimit, 5)
        XCTAssertTrue(partial.showsUpcomingTracks)
        XCTAssertTrue(partial.keepsScreenAwake)

        let empty = try JSONDecoder().decode(DrivingModeSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(empty, .standard)
    }

    func testProgressFractionAndRemainingClampToTrackBounds() {
        XCTAssertEqual(DrivingModeProgress.fraction(currentTime: 30, duration: 120), 0.25)
        XCTAssertEqual(DrivingModeProgress.fraction(currentTime: 200, duration: 120), 1)
        XCTAssertEqual(DrivingModeProgress.fraction(currentTime: -5, duration: 120), 0)
        XCTAssertEqual(DrivingModeProgress.fraction(currentTime: 10, duration: 0), 0)
        XCTAssertEqual(DrivingModeProgress.fraction(currentTime: .nan, duration: 120), 0)
        XCTAssertEqual(DrivingModeProgress.remaining(currentTime: 30, duration: 120), 90)
        XCTAssertEqual(DrivingModeProgress.remaining(currentTime: 150, duration: 120), 0)
        XCTAssertEqual(DrivingModeProgress.remaining(currentTime: 5, duration: 0), 0)
        XCTAssertEqual(DrivingModeProgress.clock(3725), "1:02:05")
        XCTAssertEqual(DrivingModeProgress.clock(65), "1:05")
        XCTAssertEqual(DrivingModeProgress.clock(-1), "0:00")
    }

    func testFileStoreRoundTripsAndBacksUpCorruptJSON() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("nested/driving-mode.json")
        let store = FileDrivingModeStore(fileURL: fileURL)

        XCTAssertEqual(store.loadDrivingModeSettingsWithRecovery(), DrivingModeStoreLoadResult(settings: .standard))

        let settings = DrivingModeSettings(isActive: true, skipInterval: .fortyFive, usesHighContrast: true)
        store.saveDrivingModeSettings(settings)
        XCTAssertEqual(store.loadDrivingModeSettingsWithRecovery().settings, settings)

        try Data("[not json".utf8).write(to: fileURL)
        let recovered = store.loadDrivingModeSettingsWithRecovery()
        XCTAssertEqual(recovered.settings, .standard)
        XCTAssertEqual(recovered.recoveryWarning, "Driving Mode settings were corrupted and backed up to driving-mode.json.corrupt.")
        XCTAssertTrue(FileManager.default.fileExists(atPath: CorruptStoreBackup.backupURL(for: fileURL).path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
        XCTAssertEqual(store.loadDrivingModeSettingsWithRecovery(), DrivingModeStoreLoadResult(settings: .standard))
    }

    func testInMemoryStoreTracksSavesAndSimulatedWarning() {
        let store = InMemoryDrivingModeStore(simulatedRecoveryWarning: "Driving Mode settings were corrupted and reset.")
        XCTAssertEqual(store.loadDrivingModeSettingsWithRecovery().recoveryWarning, "Driving Mode settings were corrupted and reset.")
        store.saveDrivingModeSettings(DrivingModeSettings(skipInterval: .fifteen))
        XCTAssertEqual(store.saveCount, 1)
        XCTAssertEqual(store.loadDrivingModeSettingsWithRecovery().settings.skipInterval, .fifteen)
    }
}
