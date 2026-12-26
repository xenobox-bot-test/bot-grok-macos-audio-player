import Foundation
import XCTest
@testable import AudioPlayerCore

final class SpeedTrainerTests: XCTestCase {
    func testAdvanceStepsUpAcrossIntervalAndRecordsMilestones() {
        let state = SpeedTrainerState(
            isEnabled: true,
            startRate: 1.0,
            targetRate: 1.2,
            stepIncrement: 0.1,
            stepIntervalMinutes: 5
        )
        let partial = SpeedTrainerEngine.advance(state: state, elapsed: 180, now: Date(timeIntervalSince1970: 100))
        XCTAssertNil(partial.appliedRate)
        XCTAssertEqual(partial.state.currentRate, 1.0)
        XCTAssertEqual(partial.state.accumulatedSecondsInStep, 180)
        XCTAssertFalse(partial.reachedTarget)

        let firstStep = SpeedTrainerEngine.advance(state: partial.state, elapsed: 120, now: Date(timeIntervalSince1970: 220))
        XCTAssertEqual(firstStep.appliedRate, 1.1)
        XCTAssertEqual(firstStep.state.currentRate, 1.1)
        XCTAssertEqual(firstStep.state.milestones.count, 1)
        XCTAssertFalse(firstStep.reachedTarget)

        let finalStep = SpeedTrainerEngine.advance(state: firstStep.state, elapsed: 300, now: Date(timeIntervalSince1970: 520))
        XCTAssertEqual(finalStep.appliedRate, 1.2)
        XCTAssertTrue(finalStep.reachedTarget)
        XCTAssertTrue(finalStep.state.isComplete)
        XCTAssertEqual(finalStep.state.progressFraction, 1.0, accuracy: 0.001)
    }

    func testAdvanceIgnoresDisabledAndNonPositiveOrNaNElapsed() {
        let disabled = SpeedTrainerState(isEnabled: false, startRate: 1.0, targetRate: 1.5)
        XCTAssertEqual(SpeedTrainerEngine.advance(state: disabled, elapsed: 600).state, disabled)

        let enabled = SpeedTrainerState(isEnabled: true, startRate: 1.0, targetRate: 1.5)
        XCTAssertEqual(SpeedTrainerEngine.advance(state: enabled, elapsed: 0).state, enabled)
        XCTAssertEqual(SpeedTrainerEngine.advance(state: enabled, elapsed: -30).state, enabled)
        XCTAssertEqual(SpeedTrainerEngine.advance(state: enabled, elapsed: .nan).state, enabled)
    }

    func testValidationRejectsInvalidRatesStepAndInterval() {
        XCTAssertEqual(
            SpeedTrainerEngine.validate(startRate: 1.5, targetRate: 1.5, stepIncrement: 0.1, stepIntervalMinutes: 5),
            .targetNotAboveStart
        )
        XCTAssertEqual(
            SpeedTrainerEngine.validate(startRate: 0.2, targetRate: 1.5, stepIncrement: 0.1, stepIntervalMinutes: 5),
            .invalidStartRate
        )
        XCTAssertEqual(
            SpeedTrainerEngine.validate(startRate: 1.0, targetRate: 2.5, stepIncrement: 0.1, stepIntervalMinutes: 5),
            .invalidTargetRate
        )
        XCTAssertEqual(
            SpeedTrainerEngine.validate(startRate: 1.0, targetRate: 1.5, stepIncrement: 0.01, stepIntervalMinutes: 5),
            .invalidStepIncrement
        )
        XCTAssertEqual(
            SpeedTrainerEngine.validate(startRate: 1.0, targetRate: 1.5, stepIncrement: 0.1, stepIntervalMinutes: 0),
            .invalidStepInterval
        )
    }

    func testFileStoreRoundTripsAndBacksUpCorruptJSON() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("speed-trainer.json")
        let store = FileSpeedTrainerStore(fileURL: fileURL)
        let milestone = SpeedTrainerMilestone(
            reachedRate: 1.1,
            reachedAt: Date(timeIntervalSince1970: 5000),
            totalTrainedSeconds: 600
        )
        let saved = SpeedTrainerState(
            isEnabled: true,
            startRate: 1.0,
            targetRate: 1.5,
            stepIncrement: 0.1,
            stepIntervalMinutes: 10,
            currentRate: 1.1,
            accumulatedSecondsInStep: 45,
            totalTrainedSeconds: 645,
            pausesOnManualRateChange: true,
            milestones: [milestone]
        )
        store.saveSpeedTrainerState(saved)
        let loaded = store.loadSpeedTrainerStateWithRecovery()
        XCTAssertNil(loaded.recoveryWarning)
        XCTAssertEqual(loaded.state, saved)

        try Data("broken-json".utf8).write(to: fileURL)
        let recovered = store.loadSpeedTrainerStateWithRecovery()
        XCTAssertEqual(recovered.state, .standard)
        XCTAssertNotNil(recovered.recoveryWarning)
        XCTAssertTrue(FileManager.default.fileExists(atPath: CorruptStoreBackup.backupURL(for: fileURL).path))
    }
}
