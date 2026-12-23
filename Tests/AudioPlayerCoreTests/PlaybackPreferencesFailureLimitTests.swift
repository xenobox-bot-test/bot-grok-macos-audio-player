import Foundation
import XCTest
@testable import AudioPlayerCore

@MainActor
final class PlaybackPreferencesFailureLimitTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("preferences-failure-limit-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testDefaultConsecutiveFailureLimitIsFive() {
        XCTAssertEqual(PlaybackPreferences.defaults.consecutiveFailureLimit, 5)
    }

    func testConsecutiveFailureLimitIsClampedToOneThroughTwenty() {
        XCTAssertEqual(PlaybackPreferences(consecutiveFailureLimit: 0).consecutiveFailureLimit, 1)
        XCTAssertEqual(PlaybackPreferences(consecutiveFailureLimit: -3).consecutiveFailureLimit, 1)
        XCTAssertEqual(PlaybackPreferences(consecutiveFailureLimit: 21).consecutiveFailureLimit, 20)
        XCTAssertEqual(PlaybackPreferences(consecutiveFailureLimit: 7).consecutiveFailureLimit, 7)
    }

    func testConsecutiveFailureLimitRoundTripsThroughFileStore() {
        let url = directory.appendingPathComponent("preferences.json")
        let store = FilePlaybackPreferencesStore(fileURL: url)
        store.savePreferences(PlaybackPreferences(automaticallySkipsFailedTracks: false, consecutiveFailureLimit: 3))
        let reloaded = FilePlaybackPreferencesStore(fileURL: url)
        XCTAssertEqual(reloaded.loadPreferences().consecutiveFailureLimit, 3)
        XCTAssertFalse(reloaded.loadPreferences().automaticallySkipsFailedTracks)
    }

    func testMissingConsecutiveFailureLimitDecodesAsFive() throws {
        let json = Data(#"{"rate":1.25,"automaticallySkipsFailedTracks":false}"#.utf8)
        let decoded = try JSONDecoder().decode(PlaybackPreferences.self, from: json)
        XCTAssertEqual(decoded.consecutiveFailureLimit, 5)
        XCTAssertFalse(decoded.automaticallySkipsFailedTracks)
    }
}
