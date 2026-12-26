import XCTest
@testable import AudioPlayerCore

final class TrackGapTests: XCTestCase {
    func testDefaultsClampingAndSummary() {
        XCTAssertFalse(TrackGapSettings.standard.isEnabled)
        XCTAssertEqual(TrackGapSettings.standard.seconds, 3)
        XCTAssertEqual(TrackGapSettings.standard.summary, "Off")
        XCTAssertEqual(TrackGapSettings(isEnabled: true).summary, "3 s pause, All Tracks")
        XCTAssertEqual(
            TrackGapSettings(isEnabled: true, seconds: 2.5, scope: .podcastsOnly, appliesToRepeatedTrack: true, showsCountdown: false).summary,
            "2.5 s pause, Podcasts Only, Also repeated tracks, Countdown hidden"
        )
        XCTAssertEqual(TrackGapSettings(seconds: 0.2).seconds, 1)
        XCTAssertEqual(TrackGapSettings(seconds: 90).seconds, 60)
        XCTAssertEqual(TrackGapSettings(seconds: 4.3).seconds, 4.5)
        XCTAssertEqual(TrackGapSettings(seconds: .nan).seconds, 3)
        XCTAssertTrue(TrackGapSettings(seconds: 5).isCustomized)
    }

    func testParsingSecondsText() {
        XCTAssertEqual(TrackGapSettings.parseSeconds("5"), 5)
        XCTAssertEqual(TrackGapSettings.parseSeconds(" 2.5 s "), 2.5)
        XCTAssertEqual(TrackGapSettings.parseSeconds("10 seconds"), 10)
        XCTAssertEqual(TrackGapSettings.parseSeconds("1,5"), 1.5)
        XCTAssertEqual(TrackGapSettings.parseSeconds("2.3"), 2.5)
        XCTAssertNil(TrackGapSettings.parseSeconds(""))
        XCTAssertNil(TrackGapSettings.parseSeconds("soon"))
        XCTAssertNil(TrackGapSettings.parseSeconds("0.5"))
        XCTAssertNil(TrackGapSettings.parseSeconds("61"))
        XCTAssertEqual(TrackGapPlanner.countdownText(remaining: 2.2), "Next track in 3 s")
        XCTAssertEqual(TrackGapPlanner.countdownText(remaining: -1), "Next track in 0 s")
        XCTAssertEqual(TrackGapPlanner.advanced(remaining: 3, by: 0.25), 2.75)
        XCTAssertEqual(TrackGapPlanner.advanced(remaining: 0.1, by: 0.25), 0)
        XCTAssertEqual(TrackGapPlanner.advanced(remaining: 3, by: .nan), 3)
    }

    func testDecisions() {
        let on = TrackGapSettings(isEnabled: true, seconds: 4)
        XCTAssertEqual(TrackGapPlanner.decision(settings: .standard, finishedKind: .podcast, nextKind: .podcast, stoppedBySleep: false, continuedAutomatically: true, repeatedSameTrack: false), .disabled)
        XCTAssertEqual(TrackGapPlanner.decision(settings: on, finishedKind: .podcast, nextKind: .podcast, stoppedBySleep: true, continuedAutomatically: true, repeatedSameTrack: false), .stoppedBySleep)
        XCTAssertEqual(TrackGapPlanner.decision(settings: on, finishedKind: .podcast, nextKind: nil, stoppedBySleep: false, continuedAutomatically: false, repeatedSameTrack: false), .nothingContinued)
        XCTAssertEqual(TrackGapPlanner.decision(settings: on, finishedKind: .podcast, nextKind: .podcast, stoppedBySleep: false, continuedAutomatically: true, repeatedSameTrack: true), .repeatedTrackExcluded)
        var repeated = on
        repeated.appliesToRepeatedTrack = true
        XCTAssertEqual(TrackGapPlanner.decision(settings: repeated, finishedKind: .podcast, nextKind: .podcast, stoppedBySleep: false, continuedAutomatically: true, repeatedSameTrack: true), .hold(seconds: 4))
        var podcasts = on
        podcasts.scope = .podcastsOnly
        XCTAssertEqual(TrackGapPlanner.decision(settings: podcasts, finishedKind: .music, nextKind: .music, stoppedBySleep: false, continuedAutomatically: true, repeatedSameTrack: false), .outOfScope)
        XCTAssertEqual(TrackGapPlanner.decision(settings: podcasts, finishedKind: .music, nextKind: .podcast, stoppedBySleep: false, continuedAutomatically: true, repeatedSameTrack: false), .hold(seconds: 4))
        XCTAssertEqual(TrackGapPlanner.decision(settings: on, finishedKind: .podcast, nextKind: .music, stoppedBySleep: false, continuedAutomatically: true, repeatedSameTrack: false), .hold(seconds: 4))
    }

    func testDecodingFallsBackAndClamps() throws {
        let decoded = try JSONDecoder().decode(TrackGapSettings.self, from: Data(#"{"isEnabled": true, "seconds": 500, "scope": "everything"}"#.utf8))
        XCTAssertTrue(decoded.isEnabled)
        XCTAssertEqual(decoded.seconds, 60)
        XCTAssertEqual(decoded.scope, .allTracks)
        XCTAssertTrue(decoded.showsCountdown)
        XCTAssertEqual(try JSONDecoder().decode(TrackGapSettings.self, from: Data("{}".utf8)), .standard)
        let full = TrackGapSettings(isEnabled: true, seconds: 7.5, scope: .podcastsOnly, appliesToRepeatedTrack: true)
        XCTAssertEqual(try JSONDecoder().decode(TrackGapSettings.self, from: JSONEncoder().encode(full)), full)
    }

    func testFileStoreRoundTripAndCorruptRecovery() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("track-gap.json")
        let store = FileTrackGapStore(fileURL: fileURL)
        let missing = store.loadTrackGapSettingsWithRecovery()
        XCTAssertEqual(missing.settings, .standard)
        XCTAssertNil(missing.recoveryWarning)

        let saved = TrackGapSettings(isEnabled: true, seconds: 5, scope: .podcastsOnly, showsCountdown: false)
        store.saveTrackGapSettings(saved)
        XCTAssertEqual(store.loadTrackGapSettingsWithRecovery().settings, saved)

        try Data("broken".utf8).write(to: fileURL)
        let recovered = store.loadTrackGapSettingsWithRecovery()
        XCTAssertEqual(recovered.settings, .standard)
        XCTAssertEqual(recovered.recoveryWarning, "Track Gap settings were corrupted and backed up to track-gap.json.corrupt.")
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))

        let memory = InMemoryTrackGapStore(simulatedRecoveryWarning: "warn")
        XCTAssertEqual(memory.loadTrackGapSettingsWithRecovery().recoveryWarning, "warn")
        memory.saveTrackGapSettings(saved)
        XCTAssertEqual(memory.savedSettings, saved)
        XCTAssertEqual(memory.saveCount, 1)
    }
}
