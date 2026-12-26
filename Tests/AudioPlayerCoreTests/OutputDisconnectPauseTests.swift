import XCTest
@testable import AudioPlayerCore

final class OutputDisconnectPauseTests: XCTestCase {
    private let speakers = AudioOutputDevice(id: 1, uid: "builtin-speakers", name: "MacBook Pro Speakers", transport: .builtIn, outputChannelCount: 2, isSystemDefault: true)
    private let airpods = AudioOutputDevice(id: 3, uid: "airpods", name: "AirPods Pro", transport: .bluetooth, outputChannelCount: 2)
    private let trackID = UUID()

    func testMissingKeysDecodeToOff() throws {
        let decoded = try JSONDecoder().decode(OutputDisconnectPausePreferences.self, from: Data("{}".utf8))
        XCTAssertEqual(decoded, OutputDisconnectPausePreferences(pausesWhenOutputDisconnects: false, resumesWhenOutputReconnects: false))
    }

    func testFileStoreRoundTripsAndFallsBackWhenUnreadable() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("disconnect.json")
        let store = FileOutputDisconnectPausePreferencesStore(fileURL: url)
        XCTAssertEqual(store.loadOutputDisconnectPausePreferences(), OutputDisconnectPausePreferences())
        let saved = OutputDisconnectPausePreferences(pausesWhenOutputDisconnects: true, resumesWhenOutputReconnects: true)
        store.saveOutputDisconnectPausePreferences(saved)
        XCTAssertEqual(store.loadOutputDisconnectPausePreferences(), saved)
        try Data("not json".utf8).write(to: url)
        XCTAssertEqual(store.loadOutputDisconnectPausePreferences(), OutputDisconnectPausePreferences())
    }

    func testDisconnectedPlayingOutputPausesOnlyWhenEnabled() {
        let on = OutputDisconnectPausePreferences(pausesWhenOutputDisconnects: true)
        XCTAssertEqual(
            OutputDisconnectPausePolicy.action(
                previousActiveDevice: airpods, devices: [speakers], isPlaying: true, isPaused: false,
                currentTrackID: trackID, currentPosition: 10, playbackStopCount: 0, arm: nil, preferences: on
            ),
            .pause(device: airpods)
        )
        XCTAssertEqual(
            OutputDisconnectPausePolicy.action(
                previousActiveDevice: airpods, devices: [speakers], isPlaying: true, isPaused: false,
                currentTrackID: trackID, currentPosition: 10, playbackStopCount: 0, arm: nil, preferences: OutputDisconnectPausePreferences()
            ),
            .none
        )
        XCTAssertEqual(
            OutputDisconnectPausePolicy.action(
                previousActiveDevice: nil, devices: [speakers], isPlaying: true, isPaused: false,
                currentTrackID: trackID, currentPosition: 10, playbackStopCount: 0, arm: nil, preferences: on
            ),
            .none
        )
    }

    func testArmedDeviceReconnectResumesOnlyWhenUntouched() {
        let arm = OutputDisconnectPauseArm(device: airpods, trackID: trackID, position: 42, playbackStopCount: 1)
        let both = OutputDisconnectPausePreferences(pausesWhenOutputDisconnects: true, resumesWhenOutputReconnects: true)
        XCTAssertEqual(
            OutputDisconnectPausePolicy.action(
                previousActiveDevice: speakers, devices: [speakers], isPlaying: false, isPaused: true,
                currentTrackID: trackID, currentPosition: 42, playbackStopCount: 1, arm: arm, preferences: both
            ),
            .none
        )
        XCTAssertEqual(
            OutputDisconnectPausePolicy.action(
                previousActiveDevice: speakers, devices: [speakers, airpods], isPlaying: false, isPaused: true,
                currentTrackID: trackID, currentPosition: 42, playbackStopCount: 1, arm: arm, preferences: both
            ),
            .resume(device: airpods)
        )
        XCTAssertEqual(
            OutputDisconnectPausePolicy.action(
                previousActiveDevice: speakers, devices: [speakers, airpods], isPlaying: false, isPaused: true,
                currentTrackID: trackID, currentPosition: 50, playbackStopCount: 1, arm: arm, preferences: both
            ),
            .dropArm
        )
        XCTAssertEqual(
            OutputDisconnectPausePolicy.action(
                previousActiveDevice: speakers, devices: [speakers, airpods], isPlaying: false, isPaused: true,
                currentTrackID: trackID, currentPosition: 42, playbackStopCount: 2, arm: arm, preferences: both
            ),
            .dropArm
        )
        XCTAssertEqual(
            OutputDisconnectPausePolicy.action(
                previousActiveDevice: speakers, devices: [speakers], isPlaying: true, isPaused: false,
                currentTrackID: trackID, currentPosition: 45, playbackStopCount: 1, arm: arm, preferences: both
            ),
            .dropArm
        )
    }

    func testStatusSentences() {
        XCTAssertEqual(
            OutputDisconnectPausePolicy.pausedStatus(deviceName: "AirPods Pro", fellBackTo: "MacBook Pro Speakers"),
            "Paused because AirPods Pro disconnected. Audio would continue on MacBook Pro Speakers."
        )
        XCTAssertEqual(OutputDisconnectPausePolicy.pausedStatus(deviceName: "AirPods Pro", fellBackTo: nil), "Paused because AirPods Pro disconnected.")
        XCTAssertEqual(OutputDisconnectPausePolicy.resumedStatus(deviceName: "AirPods Pro"), "Resumed because AirPods Pro reconnected.")
    }
}
