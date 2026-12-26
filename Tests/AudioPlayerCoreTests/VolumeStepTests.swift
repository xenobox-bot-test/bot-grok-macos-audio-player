import XCTest
@testable import AudioPlayerCore

final class VolumeStepTests: XCTestCase {
    func testDefaultsAndSummary() {
        let settings = VolumeStepSettings.standard
        XCTAssertEqual(settings.stepSize, .fivePercent)
        XCTAssertFalse(settings.snapsSliderToStep)
        XCTAssertTrue(settings.unmutesOnVolumeUp)
        XCTAssertFalse(settings.stopsAtStepGrid)
        XCTAssertFalse(settings.isCustomized)
        XCTAssertEqual(settings.summary, "Step 5%, Volume up unmutes")
        let custom = VolumeStepSettings(stepSize: .tenPercent, snapsSliderToStep: true, unmutesOnVolumeUp: false, stopsAtStepGrid: true)
        XCTAssertTrue(custom.isCustomized)
        XCTAssertEqual(custom.summary, "Step 10%, Lands on multiples of the step, Slider snaps, Volume up keeps mute")
        XCTAssertEqual(VolumeStepSize.stored(20), .twentyPercent)
        XCTAssertEqual(VolumeStepSize.stored(7), .fivePercent)
        XCTAssertEqual(VolumeStepSize.twoPercent.fraction, 0.02, accuracy: 0.0001)
    }

    func testTargetMovesByStepAndClampsAtBounds() {
        let settings = VolumeStepSettings(stepSize: .tenPercent)
        XCTAssertEqual(VolumeStepCalculator.target(from: 0.5, direction: .up, settings: settings), 0.6, accuracy: 0.0001)
        XCTAssertEqual(VolumeStepCalculator.target(from: 0.5, direction: .down, settings: settings), 0.4, accuracy: 0.0001)
        XCTAssertEqual(VolumeStepCalculator.target(from: 0.95, direction: .up, settings: settings), 1, accuracy: 0.0001)
        XCTAssertEqual(VolumeStepCalculator.target(from: 0.05, direction: .down, settings: settings), 0, accuracy: 0.0001)
        XCTAssertEqual(VolumeStepCalculator.target(from: .nan, direction: .up, settings: settings), 1, accuracy: 0.0001)
    }

    func testGridModeLandsOnMultiplesOfStep() {
        let settings = VolumeStepSettings(stepSize: .tenPercent, stopsAtStepGrid: true)
        XCTAssertEqual(VolumeStepCalculator.target(from: 0.53, direction: .up, settings: settings), 0.6, accuracy: 0.0001)
        XCTAssertEqual(VolumeStepCalculator.target(from: 0.53, direction: .down, settings: settings), 0.5, accuracy: 0.0001)
        XCTAssertEqual(VolumeStepCalculator.target(from: 0.5, direction: .up, settings: settings), 0.6, accuracy: 0.0001)
        XCTAssertEqual(VolumeStepCalculator.target(from: 0.5, direction: .down, settings: settings), 0.4, accuracy: 0.0001)
        XCTAssertEqual(VolumeStepCalculator.target(from: 0, direction: .down, settings: settings), 0, accuracy: 0.0001)
        XCTAssertEqual(VolumeStepCalculator.target(from: 1, direction: .up, settings: settings), 1, accuracy: 0.0001)
    }

    func testSnappingAndSliderBehavior() {
        XCTAssertEqual(VolumeStepCalculator.snapped(0.53, to: .tenPercent), 0.5, accuracy: 0.0001)
        XCTAssertEqual(VolumeStepCalculator.snapped(0.56, to: .tenPercent), 0.6, accuracy: 0.0001)
        XCTAssertEqual(VolumeStepCalculator.snapped(0.333, to: .fivePercent), 0.35, accuracy: 0.0001)
        XCTAssertEqual(VolumeStepCalculator.snapped(2, to: .fivePercent), 1, accuracy: 0.0001)
        XCTAssertEqual(VolumeStepCalculator.sliderValue(0.53, settings: .standard), 0.53, accuracy: 0.0001)
        XCTAssertEqual(VolumeStepCalculator.sliderValue(0.53, settings: VolumeStepSettings(stepSize: .tenPercent, snapsSliderToStep: true)), 0.5, accuracy: 0.0001)
        XCTAssertEqual(VolumeStepCalculator.percentText(0.456), "46%")
        XCTAssertEqual(VolumeStepCalculator.percentText(-1), "0%")
    }

    func testDecodeHandlesMissingAndUnknownFields() throws {
        let partial = Data(#"{"stepSize": 3, "snapsSliderToStep": true}"#.utf8)
        let decoded = try JSONDecoder().decode(VolumeStepSettings.self, from: partial)
        XCTAssertEqual(decoded.stepSize, .fivePercent)
        XCTAssertTrue(decoded.snapsSliderToStep)
        XCTAssertTrue(decoded.unmutesOnVolumeUp)
        let wrongTypes = Data(#"{"stepSize": "big", "stopsAtStepGrid": 1}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(VolumeStepSettings.self, from: wrongTypes), .standard)
        let full = VolumeStepSettings(stepSize: .onePercent, snapsSliderToStep: true, unmutesOnVolumeUp: false, stopsAtStepGrid: true)
        XCTAssertEqual(try JSONDecoder().decode(VolumeStepSettings.self, from: JSONEncoder().encode(full)), full)
    }

    func testFileStoreRoundTripAndCorruptRecovery() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("volume-step.json")
        let store = FileVolumeStepStore(fileURL: fileURL)
        let missing = store.loadVolumeStepSettingsWithRecovery()
        XCTAssertEqual(missing.settings, .standard)
        XCTAssertNil(missing.recoveryWarning)

        let saved = VolumeStepSettings(stepSize: .twentyPercent, snapsSliderToStep: true, unmutesOnVolumeUp: false, stopsAtStepGrid: true)
        store.saveVolumeStepSettings(saved)
        XCTAssertEqual(store.loadVolumeStepSettingsWithRecovery().settings, saved)

        try Data("nope".utf8).write(to: fileURL)
        let recovered = store.loadVolumeStepSettingsWithRecovery()
        XCTAssertEqual(recovered.settings, .standard)
        XCTAssertEqual(recovered.recoveryWarning, "Volume Step settings were corrupted and backed up to volume-step.json.corrupt.")
        XCTAssertTrue(FileManager.default.fileExists(atPath: fileURL.appendingPathExtension("corrupt").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))

        let memory = InMemoryVolumeStepStore(simulatedRecoveryWarning: "warn")
        XCTAssertEqual(memory.loadVolumeStepSettingsWithRecovery().recoveryWarning, "warn")
        memory.saveVolumeStepSettings(saved)
        XCTAssertEqual(memory.savedSettings, saved)
        XCTAssertEqual(memory.saveCount, 1)
    }
}
