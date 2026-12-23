import XCTest
@testable import AudioPlayerCore

@MainActor
final class PlaybackPreferencesSleepMinutesTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("sleep-minutes-prefs-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private var preferencesURL: URL {
        directory.appendingPathComponent("preferences.json")
    }

    func testDefaultsHaveNoLastCustomSleepMinutes() {
        XCTAssertNil(PlaybackPreferences.defaults.lastCustomSleepMinutes)
    }

    func testLastCustomSleepMinutesRoundTripThroughFileStore() {
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        let saved = PlaybackPreferences(rate: 1.25, silenceSkippingEnabled: true, silenceThresholdDBFS: -35, lastCustomSleepMinutes: 12.5)
        store.savePreferences(saved)
        XCTAssertNil(store.lastError)
        let loaded = FilePlaybackPreferencesStore(fileURL: preferencesURL).loadPreferences()
        XCTAssertEqual(loaded, saved)
        XCTAssertEqual(loaded.lastCustomSleepMinutes, 12.5)
    }

    func testOlderPreferencesWithoutSleepMinutesKeyLoadNil() throws {
        try Data(#"{"rate": 1.25, "silenceSkippingEnabled": true, "silenceThresholdDBFS": -30}"#.utf8).write(to: preferencesURL)
        let loaded = FilePlaybackPreferencesStore(fileURL: preferencesURL).loadPreferences()
        XCTAssertEqual(loaded.rate, 1.25)
        XCTAssertNil(loaded.lastCustomSleepMinutes)
    }

    func testOutOfRangeStoredSleepMinutesAreIgnored() throws {
        try Data(#"{"rate": 1, "lastCustomSleepMinutes": 0}"#.utf8).write(to: preferencesURL)
        XCTAssertNil(FilePlaybackPreferencesStore(fileURL: preferencesURL).loadPreferences().lastCustomSleepMinutes)
        try Data(#"{"rate": 1, "lastCustomSleepMinutes": 721}"#.utf8).write(to: preferencesURL)
        XCTAssertNil(FilePlaybackPreferencesStore(fileURL: preferencesURL).loadPreferences().lastCustomSleepMinutes)
        try Data(#"{"rate": 1, "lastCustomSleepMinutes": -4}"#.utf8).write(to: preferencesURL)
        XCTAssertNil(FilePlaybackPreferencesStore(fileURL: preferencesURL).loadPreferences().lastCustomSleepMinutes)
    }

    func testBoundarySleepMinutesAreKept() {
        XCTAssertEqual(PlaybackPreferences(lastCustomSleepMinutes: 1).lastCustomSleepMinutes, 1)
        XCTAssertEqual(PlaybackPreferences(lastCustomSleepMinutes: 720).lastCustomSleepMinutes, 720)
    }

    func testNonFiniteSleepMinutesAreIgnored() {
        XCTAssertNil(PlaybackPreferences(lastCustomSleepMinutes: .nan).lastCustomSleepMinutes)
        XCTAssertNil(PlaybackPreferences(lastCustomSleepMinutes: .infinity).lastCustomSleepMinutes)
    }
}
