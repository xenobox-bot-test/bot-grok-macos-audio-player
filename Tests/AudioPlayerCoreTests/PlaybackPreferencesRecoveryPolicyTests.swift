import Foundation
import XCTest
@testable import AudioPlayerCore

@MainActor
final class PlaybackPreferencesRecoveryPolicyTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("preferences-recovery-policy-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testDefaultPreferencesAutomaticallySkipFailedTracks() {
        XCTAssertTrue(PlaybackPreferences.defaults.automaticallySkipsFailedTracks)
    }

    func testManualRecoveryPreferenceRoundTripsThroughFileStore() {
        let url = directory.appendingPathComponent("preferences.json")
        let store = FilePlaybackPreferencesStore(fileURL: url)
        store.savePreferences(PlaybackPreferences(rate: 1.5, automaticallySkipsFailedTracks: false))
        let reloaded = FilePlaybackPreferencesStore(fileURL: url)
        XCTAssertFalse(reloaded.loadPreferences().automaticallySkipsFailedTracks)
        XCTAssertEqual(reloaded.loadPreferences().rate, 1.5)
    }

    func testMissingRecoveryPreferenceDecodesAsAutomaticSkip() throws {
        let json = Data(#"{"rate":1.25,"silenceSkippingEnabled":true,"silenceThresholdDBFS":-30}"#.utf8)
        let decoded = try JSONDecoder().decode(PlaybackPreferences.self, from: json)
        XCTAssertTrue(decoded.automaticallySkipsFailedTracks)
        XCTAssertEqual(decoded.rate, 1.25)
        XCTAssertTrue(decoded.silenceSkippingEnabled)
    }

    func testSavingOtherPreferencesKeepsManualRecoveryChoice() {
        let store = InMemoryPlaybackPreferencesStore()
        store.savePreferences(PlaybackPreferences(automaticallySkipsFailedTracks: false))
        var updated = store.loadPreferences()
        updated.rate = 1.75
        store.savePreferences(updated)
        XCTAssertFalse(store.loadPreferences().automaticallySkipsFailedTracks)
        XCTAssertEqual(store.loadPreferences().rate, 1.75)
    }
}
