import XCTest
@testable import AudioPlayerCore

@MainActor
final class PlaybackPreferencesSleepMinutesEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("sleep-minutes-edge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private var preferencesURL: URL {
        directory.appendingPathComponent("preferences.json")
    }

    func testStoredBoundarySleepMinutesRoundTripThroughFile() throws {
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        store.savePreferences(PlaybackPreferences(lastCustomSleepMinutes: 1))
        XCTAssertEqual(FilePlaybackPreferencesStore(fileURL: preferencesURL).loadPreferences().lastCustomSleepMinutes, 1)
        store.savePreferences(PlaybackPreferences(lastCustomSleepMinutes: 720))
        XCTAssertEqual(FilePlaybackPreferencesStore(fileURL: preferencesURL).loadPreferences().lastCustomSleepMinutes, 720)
    }

    func testNegativeInfinitySleepMinutesAreIgnored() {
        XCTAssertNil(PlaybackPreferences(lastCustomSleepMinutes: -.infinity).lastCustomSleepMinutes)
    }

    func testNullStoredSleepMinutesLoadNil() throws {
        try Data(#"{"rate": 1, "lastCustomSleepMinutes": null}"#.utf8).write(to: preferencesURL)
        XCTAssertNil(FilePlaybackPreferencesStore(fileURL: preferencesURL).loadPreferences().lastCustomSleepMinutes)
    }

    func testPreferencesDifferWhenOnlyRememberedSleepMinutesDiffer() {
        let left = PlaybackPreferences(rate: 1.25, lastCustomSleepMinutes: 10)
        let right = PlaybackPreferences(rate: 1.25, lastCustomSleepMinutes: 11)
        XCTAssertNotEqual(left, right)
        XCTAssertEqual(left, PlaybackPreferences(rate: 1.25, lastCustomSleepMinutes: 10))
    }

    func testSavingOtherPreferencesKeepsRememberedSleepMinutes() {
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        store.savePreferences(PlaybackPreferences(rate: 1, silenceSkippingEnabled: false, lastCustomSleepMinutes: 35))
        var loaded = store.loadPreferences()
        loaded.silenceSkippingEnabled = true
        store.savePreferences(loaded)
        let again = FilePlaybackPreferencesStore(fileURL: preferencesURL).loadPreferences()
        XCTAssertTrue(again.silenceSkippingEnabled)
        XCTAssertEqual(again.lastCustomSleepMinutes, 35)
    }
}
