import Foundation
import XCTest
@testable import AudioPlayerCore

@MainActor
final class PlaybackPreferencesRecoveryPolicyEdgeTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("preferences-recovery-policy-edge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testNullRecoveryPreferenceDecodesAsAutomaticSkip() throws {
        let json = Data(#"{"rate":1,"automaticallySkipsFailedTracks":null}"#.utf8)
        let decoded = try JSONDecoder().decode(PlaybackPreferences.self, from: json)
        XCTAssertTrue(decoded.automaticallySkipsFailedTracks)
    }

    func testExplicitAutomaticRecoveryPreferenceRoundTrips() throws {
        let original = PlaybackPreferences(automaticallySkipsFailedTracks: true)
        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(PlaybackPreferences.self, from: data)
        XCTAssertTrue(decoded.automaticallySkipsFailedTracks)
        XCTAssertEqual(decoded, original)
    }

    func testPreferencesDifferingOnlyByRecoveryChoiceAreNotEqual() {
        let automatic = PlaybackPreferences(rate: 1.25, automaticallySkipsFailedTracks: true)
        let manual = PlaybackPreferences(rate: 1.25, automaticallySkipsFailedTracks: false)
        XCTAssertNotEqual(automatic, manual)
    }

    func testCorruptedPreferencesFileFallsBackToAutomaticSkip() throws {
        let url = directory.appendingPathComponent("preferences.json")
        try Data("not-json".utf8).write(to: url)
        let store = FilePlaybackPreferencesStore(fileURL: url)
        let loaded = store.loadPreferences()
        XCTAssertTrue(loaded.automaticallySkipsFailedTracks)
        XCTAssertTrue(store.recoveredFromCorruption)
        XCTAssertNotNil(store.corruptionBackupURL)
    }

    func testRememberedSleepMinutesStayWhenRecoveryChoiceChanges() {
        let store = InMemoryPlaybackPreferencesStore()
        store.savePreferences(PlaybackPreferences(lastCustomSleepMinutes: 25, automaticallySkipsFailedTracks: false))
        var updated = store.loadPreferences()
        updated.automaticallySkipsFailedTracks = true
        store.savePreferences(updated)
        XCTAssertEqual(store.loadPreferences().lastCustomSleepMinutes, 25)
        XCTAssertTrue(store.loadPreferences().automaticallySkipsFailedTracks)
    }
}
