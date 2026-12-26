import XCTest
@testable import AudioPlayerCore

final class PreviousTrackRestartTests: XCTestCase {
    func testStandardSettingRestartsAfterThreeSeconds() {
        XCTAssertEqual(PreviousTrackRestartSettings.standard.threshold, .threeSeconds)
        XCTAssertTrue(PreviousTrackRestartSettings.standard.isEnabled)
        XCTAssertEqual(
            PreviousTrackRestartPlanner.decision(settings: .standard, hasCurrentTrack: true, isLoaded: true, currentTime: 42),
            .restartCurrentTrack
        )
    }

    func testTimeAtOrBeforeThresholdGoesToPreviousTrack() {
        for time in [0, 1.5, 3] {
            XCTAssertEqual(
                PreviousTrackRestartPlanner.decision(settings: .standard, hasCurrentTrack: true, isLoaded: true, currentTime: time),
                .goToPreviousTrack,
                "\(time)"
            )
        }
        XCTAssertEqual(
            PreviousTrackRestartPlanner.decision(settings: .standard, hasCurrentTrack: true, isLoaded: true, currentTime: 3.01),
            .restartCurrentTrack
        )
    }

    func testLongerThresholdsMoveTheRestartPoint() {
        let five = PreviousTrackRestartSettings(threshold: .fiveSeconds)
        let ten = PreviousTrackRestartSettings(threshold: .tenSeconds)
        XCTAssertEqual(PreviousTrackRestartPlanner.decision(settings: five, hasCurrentTrack: true, isLoaded: true, currentTime: 4), .goToPreviousTrack)
        XCTAssertEqual(PreviousTrackRestartPlanner.decision(settings: five, hasCurrentTrack: true, isLoaded: true, currentTime: 6), .restartCurrentTrack)
        XCTAssertEqual(PreviousTrackRestartPlanner.decision(settings: ten, hasCurrentTrack: true, isLoaded: true, currentTime: 9), .goToPreviousTrack)
        XCTAssertEqual(PreviousTrackRestartPlanner.decision(settings: ten, hasCurrentTrack: true, isLoaded: true, currentTime: 11), .restartCurrentTrack)
    }

    func testOffNeverRestarts() {
        let off = PreviousTrackRestartSettings(threshold: .off)
        XCTAssertFalse(off.isEnabled)
        XCTAssertEqual(PreviousTrackRestartPlanner.decision(settings: off, hasCurrentTrack: true, isLoaded: true, currentTime: 500), .goToPreviousTrack)
        XCTAssertEqual(off.summary, "Previous always goes to the previous track")
    }

    func testUnloadedMissingOrInvalidPositionGoesToPreviousTrack() {
        XCTAssertEqual(PreviousTrackRestartPlanner.decision(settings: .standard, hasCurrentTrack: false, isLoaded: true, currentTime: 50), .goToPreviousTrack)
        XCTAssertEqual(PreviousTrackRestartPlanner.decision(settings: .standard, hasCurrentTrack: true, isLoaded: false, currentTime: 50), .goToPreviousTrack)
        XCTAssertEqual(PreviousTrackRestartPlanner.decision(settings: .standard, hasCurrentTrack: true, isLoaded: true, currentTime: .nan), .goToPreviousTrack)
        XCTAssertEqual(PreviousTrackRestartPlanner.decision(settings: .standard, hasCurrentTrack: true, isLoaded: true, currentTime: .infinity), .goToPreviousTrack)
    }

    func testThresholdTitlesAndStoredValues() {
        XCTAssertEqual(PreviousTrackRestartThreshold.allCases.map(\.title), ["Off", "After 3 sec", "After 5 sec", "After 10 sec"])
        XCTAssertEqual(PreviousTrackRestartThreshold.stored(nil), .threeSeconds)
        XCTAssertEqual(PreviousTrackRestartThreshold.stored(7), .threeSeconds)
        XCTAssertEqual(PreviousTrackRestartThreshold.stored(0), .off)
        XCTAssertEqual(PreviousTrackRestartThreshold.stored(10), .tenSeconds)
        XCTAssertEqual(PreviousTrackRestartSettings(threshold: .fiveSeconds).summary, "Previous restarts the track when it is more than 5 sec in")
    }

    func testDecodingFallsBackForMissingOrUnknownThreshold() throws {
        let missing = try JSONDecoder().decode(PreviousTrackRestartSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(missing, .standard)
        let unknown = try JSONDecoder().decode(PreviousTrackRestartSettings.self, from: Data("{\"threshold\": 42}".utf8))
        XCTAssertEqual(unknown.threshold, .threeSeconds)
        let wrongType = try JSONDecoder().decode(PreviousTrackRestartSettings.self, from: Data("{\"threshold\": \"five\"}".utf8))
        XCTAssertEqual(wrongType.threshold, .threeSeconds)
        let off = try JSONDecoder().decode(PreviousTrackRestartSettings.self, from: Data("{\"threshold\": 0}".utf8))
        XCTAssertEqual(off.threshold, .off)
    }

    func testFileStoreRoundTripAndCorruptionRecovery() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("previous-restart-\(UUID().uuidString)", isDirectory: true)
        let url = directory.appendingPathComponent("previous-track-restart.json")
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = FilePreviousTrackRestartStore(fileURL: url)
        XCTAssertEqual(store.loadPreviousTrackRestartSettingsWithRecovery(), PreviousTrackRestartStoreLoadResult(settings: .standard))

        store.savePreviousTrackRestartSettings(PreviousTrackRestartSettings(threshold: .tenSeconds))
        let loaded = store.loadPreviousTrackRestartSettingsWithRecovery()
        XCTAssertEqual(loaded.settings.threshold, .tenSeconds)
        XCTAssertNil(loaded.recoveryWarning)

        try Data("not json".utf8).write(to: url)
        let recovered = store.loadPreviousTrackRestartSettingsWithRecovery()
        XCTAssertEqual(recovered.settings, .standard)
        XCTAssertNotNil(recovered.recoveryWarning)
        XCTAssertTrue(recovered.recoveryWarning?.hasPrefix("Previous Restart settings were corrupted") == true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    func testInMemoryStoreKeepsSavedChoice() {
        let store = InMemoryPreviousTrackRestartStore()
        XCTAssertEqual(store.loadPreviousTrackRestartSettingsWithRecovery().settings, .standard)
        store.savePreviousTrackRestartSettings(PreviousTrackRestartSettings(threshold: .off))
        XCTAssertEqual(store.savedSettings.threshold, .off)
        XCTAssertEqual(store.saveCount, 1)
    }
}
