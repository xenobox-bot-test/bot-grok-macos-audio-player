import XCTest
@testable import AudioPlayerCore

@MainActor
final class PlaybackPreferencesShuffleRepeatTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("mode-prefs-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testDefaultsAreRepeatOffAndShuffleOff() {
        XCTAssertEqual(PlaybackPreferences.defaults.repeatMode, .off)
        XCTAssertFalse(PlaybackPreferences.defaults.shuffleEnabled)
    }

    func testRepeatAndShuffleRoundTripThroughFileStore() {
        let store = FilePlaybackPreferencesStore(fileURL: directory.appendingPathComponent("preferences.json"))
        store.savePreferences(PlaybackPreferences(volume: 0.5, repeatMode: .one, shuffleEnabled: true))
        let loaded = store.loadPreferences()
        XCTAssertEqual(loaded.repeatMode, .one)
        XCTAssertTrue(loaded.shuffleEnabled)
        XCTAssertEqual(loaded.volume, 0.5, accuracy: 0.0001)
    }

    func testPreferencesSavedBeforeModesExistedLoadWithModesOff() throws {
        let url = directory.appendingPathComponent("legacy.json")
        try Data(#"{"rate":1.5,"volume":0.3,"isMuted":true,"backwardSkipSeconds":30}"#.utf8).write(to: url)
        let loaded = FilePlaybackPreferencesStore(fileURL: url).loadPreferences()
        XCTAssertEqual(loaded.rate, 1.5)
        XCTAssertEqual(loaded.backwardSkipSeconds, 30)
        XCTAssertTrue(loaded.isMuted)
        XCTAssertEqual(loaded.repeatMode, .off)
        XCTAssertFalse(loaded.shuffleEnabled)
    }

    func testUnknownStoredRepeatModeFallsBackToOffWithoutCorruption() throws {
        let url = directory.appendingPathComponent("unknown.json")
        try Data(#"{"repeatMode":"loopTwice","shuffleEnabled":true}"#.utf8).write(to: url)
        let store = FilePlaybackPreferencesStore(fileURL: url)
        let loaded = store.loadPreferences()
        XCTAssertEqual(loaded.repeatMode, .off)
        XCTAssertTrue(loaded.shuffleEnabled)
        XCTAssertFalse(store.recoveredFromCorruption)
    }
}
