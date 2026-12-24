import XCTest
@testable import AudioPlayerCore

@MainActor
final class SkipIntervalPreferencesTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("skip-interval-prefs-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private var preferencesURL: URL {
        directory.appendingPathComponent("preferences.json")
    }

    func testPresetsCoverCommonPodcastSkipLengths() {
        XCTAssertEqual(SkipInterval.presets, [5, 10, 15, 30, 45, 60])
        XCTAssertEqual(SkipInterval.defaultSeconds, 15)
    }

    func testNormalizationKeepsPresetsAndFallsBackOtherwise() {
        for preset in SkipInterval.presets {
            XCTAssertEqual(SkipInterval.normalized(preset), preset)
        }
        XCTAssertEqual(SkipInterval.normalized(nil), 15)
        XCTAssertEqual(SkipInterval.normalized(0), 15)
        XCTAssertEqual(SkipInterval.normalized(-30), 15)
        XCTAssertEqual(SkipInterval.normalized(20), 15)
        XCTAssertEqual(SkipInterval.normalized(90), 15)
    }

    func testLabelsAndSymbolsFollowTheChosenInterval() {
        XCTAssertEqual(SkipInterval.label(for: 30), "30s")
        XCTAssertEqual(SkipInterval.label(for: 7), "15s")
        XCTAssertEqual(SkipInterval.symbolName(backward: true, seconds: 30), "gobackward.30")
        XCTAssertEqual(SkipInterval.symbolName(backward: false, seconds: 45), "goforward.45")
        XCTAssertEqual(SkipInterval.symbolName(backward: true, seconds: 5), "gobackward")
        XCTAssertEqual(SkipInterval.symbolName(backward: false, seconds: 5), "goforward")
    }

    func testDefaultPreferencesUseFifteenSecondSkips() {
        XCTAssertEqual(PlaybackPreferences.defaults.backwardSkipSeconds, 15)
        XCTAssertEqual(PlaybackPreferences.defaults.forwardSkipSeconds, 15)
    }

    func testPreferencesNormalizeUnsupportedSkipIntervals() {
        let preferences = PlaybackPreferences(backwardSkipSeconds: 12, forwardSkipSeconds: -5)
        XCTAssertEqual(preferences.backwardSkipSeconds, 15)
        XCTAssertEqual(preferences.forwardSkipSeconds, 15)
        let valid = PlaybackPreferences(backwardSkipSeconds: 5, forwardSkipSeconds: 60)
        XCTAssertEqual(valid.backwardSkipSeconds, 5)
        XCTAssertEqual(valid.forwardSkipSeconds, 60)
    }

    func testSkipIntervalsRoundTripThroughFileStore() {
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        let saved = PlaybackPreferences(rate: 1.5, backwardSkipSeconds: 30, forwardSkipSeconds: 45)
        store.savePreferences(saved)
        XCTAssertNil(store.lastError)
        let loaded = FilePlaybackPreferencesStore(fileURL: preferencesURL).loadPreferences()
        XCTAssertEqual(loaded, saved)
        XCTAssertEqual(loaded.backwardSkipSeconds, 30)
        XCTAssertEqual(loaded.forwardSkipSeconds, 45)
    }

    func testOlderPreferencesWithoutSkipIntervalKeysLoadFifteenSeconds() throws {
        try Data(#"{"rate": 1.25, "silenceSkippingEnabled": true, "consecutiveFailureLimit": 3}"#.utf8).write(to: preferencesURL)
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        let loaded = store.loadPreferences()
        XCTAssertEqual(loaded.rate, 1.25)
        XCTAssertTrue(loaded.silenceSkippingEnabled)
        XCTAssertEqual(loaded.consecutiveFailureLimit, 3)
        XCTAssertEqual(loaded.backwardSkipSeconds, 15)
        XCTAssertEqual(loaded.forwardSkipSeconds, 15)
        XCTAssertFalse(store.recoveredFromCorruption)
    }

    func testMalformedSkipIntervalValueKeepsOtherPreferences() throws {
        try Data(#"{"rate": 1.75, "backwardSkipSeconds": "thirty", "forwardSkipSeconds": 30}"#.utf8).write(to: preferencesURL)
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        let loaded = store.loadPreferences()
        XCTAssertEqual(loaded.rate, 1.75)
        XCTAssertEqual(loaded.backwardSkipSeconds, 15)
        XCTAssertEqual(loaded.forwardSkipSeconds, 30)
        XCTAssertFalse(store.recoveredFromCorruption)
    }

    func testUnsupportedStoredSkipIntervalFallsBackToFifteen() throws {
        try Data(#"{"backwardSkipSeconds": 25, "forwardSkipSeconds": 10}"#.utf8).write(to: preferencesURL)
        let loaded = FilePlaybackPreferencesStore(fileURL: preferencesURL).loadPreferences()
        XCTAssertEqual(loaded.backwardSkipSeconds, 15)
        XCTAssertEqual(loaded.forwardSkipSeconds, 10)
    }
}
