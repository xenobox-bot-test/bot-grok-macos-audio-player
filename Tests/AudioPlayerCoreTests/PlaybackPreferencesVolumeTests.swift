import XCTest
@testable import AudioPlayerCore

@MainActor
final class PlaybackPreferencesVolumeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("volume-prefs-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testDefaultsAreFullVolumeAndUnmuted() {
        XCTAssertEqual(PlaybackPreferences.defaults.volume, 1)
        XCTAssertFalse(PlaybackPreferences.defaults.isMuted)
    }

    func testVolumeIsClampedWhenPreferencesAreCreated() {
        XCTAssertEqual(PlaybackPreferences(volume: 2).volume, 1)
        XCTAssertEqual(PlaybackPreferences(volume: -0.5).volume, 0)
        XCTAssertEqual(PlaybackPreferences(volume: .nan).volume, 1)
        XCTAssertEqual(PlaybackPreferences(volume: 0.35, isMuted: true).volume, 0.35, accuracy: 0.0001)
        XCTAssertTrue(PlaybackPreferences(volume: 0.35, isMuted: true).isMuted)
    }

    func testVolumeAndMuteRoundTripThroughFileStore() {
        let store = FilePlaybackPreferencesStore(fileURL: directory.appendingPathComponent("preferences.json"))
        store.savePreferences(PlaybackPreferences(rate: 1.5, volume: 0.42, isMuted: true))
        let loaded = store.loadPreferences()
        XCTAssertEqual(loaded.volume, 0.42, accuracy: 0.0001)
        XCTAssertTrue(loaded.isMuted)
        XCTAssertEqual(loaded.rate, 1.5)
    }

    func testPreferencesSavedBeforeVolumeExistedLoadAtFullVolume() throws {
        let url = directory.appendingPathComponent("legacy.json")
        let legacy = "{\"rate\":1.25,\"silenceSkippingEnabled\":true,\"backwardSkipSeconds\":30,\"forwardSkipSeconds\":10}"
        try Data(legacy.utf8).write(to: url)
        let loaded = FilePlaybackPreferencesStore(fileURL: url).loadPreferences()
        XCTAssertEqual(loaded.rate, 1.25)
        XCTAssertEqual(loaded.backwardSkipSeconds, 30)
        XCTAssertEqual(loaded.volume, 1)
        XCTAssertFalse(loaded.isMuted)
    }

    func testInvalidStoredVolumeFallsBackToFullVolume() throws {
        let url = directory.appendingPathComponent("invalid.json")
        try Data("{\"volume\":\"loud\",\"isMuted\":true}".utf8).write(to: url)
        let loaded = FilePlaybackPreferencesStore(fileURL: url).loadPreferences()
        XCTAssertEqual(loaded.volume, 1)
        XCTAssertTrue(loaded.isMuted)
    }
}
