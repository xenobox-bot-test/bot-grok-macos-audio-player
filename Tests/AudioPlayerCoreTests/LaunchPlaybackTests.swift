import XCTest
@testable import AudioPlayerCore

final class LaunchPlaybackTests: XCTestCase {
    private let older = UUID()
    private let newer = UUID()
    private let song = UUID()
    private let hidden = UUID()
    private let fresh = UUID()

    private var candidates: [LaunchPlaybackCandidate] {
        [
            LaunchPlaybackCandidate(id: older, title: "Older", kind: .podcast, status: .inProgress, lastPlayedAt: Date(timeIntervalSince1970: 100), savedPosition: 90),
            LaunchPlaybackCandidate(id: newer, title: "Newer Song", kind: .music, status: .played, lastPlayedAt: Date(timeIntervalSince1970: 300)),
            LaunchPlaybackCandidate(id: song, title: "Middle", kind: .podcast, status: .played, lastPlayedAt: Date(timeIntervalSince1970: 200)),
            LaunchPlaybackCandidate(id: hidden, title: "Hidden", kind: .podcast, status: .inProgress, lastPlayedAt: Date(timeIntervalSince1970: 250)),
            LaunchPlaybackCandidate(id: fresh, title: "Fresh", kind: .podcast, status: .unplayed)
        ]
    }

    func testStandardSettingsAreOffAndSummaryDescribesChoices() {
        XCTAssertEqual(LaunchPlaybackSettings.standard.behavior, .doNothing)
        XCTAssertEqual(LaunchPlaybackSettings.standard.summary, "Off")
        let custom = LaunchPlaybackSettings(behavior: .startPlaying, source: .lastInProgress, position: .beginning, podcastsOnly: true, skipsPlayedTracks: true)
        XCTAssertTrue(custom.isCustomized)
        XCTAssertEqual(custom.summary, "Start Playing, Last In Progress, Beginning, Podcasts only, Skips hidden, Skips played")
        XCTAssertEqual(LaunchPlaybackBehavior.allCases.map(\.title), ["Do Nothing", "Load Paused", "Start Playing"])
        XCTAssertEqual(LaunchPlaybackSource.allCases.map(\.title), ["Last Played", "Last In Progress"])
        XCTAssertEqual(LaunchPlaybackPosition.allCases.map(\.title), ["Saved Position", "Beginning"])
    }

    func testDecodingFallsBackForMissingAndUnknownValues() throws {
        let decoded = try JSONDecoder().decode(LaunchPlaybackSettings.self, from: Data(#"{"behavior": "explode", "source": "lastInProgress", "podcastsOnly": true}"#.utf8))
        XCTAssertEqual(decoded.behavior, .doNothing)
        XCTAssertEqual(decoded.source, .lastInProgress)
        XCTAssertEqual(decoded.position, .savedPosition)
        XCTAssertTrue(decoded.podcastsOnly)
        XCTAssertTrue(decoded.skipsHiddenTracks)
        XCTAssertFalse(decoded.skipsPlayedTracks)
        XCTAssertEqual(try JSONDecoder().decode(LaunchPlaybackSettings.self, from: Data("{}".utf8)), .standard)
        let full = LaunchPlaybackSettings(behavior: .loadPaused, position: .beginning, skipsHiddenTracks: false)
        XCTAssertEqual(try JSONDecoder().decode(LaunchPlaybackSettings.self, from: JSONEncoder().encode(full)), full)
    }

    func testLastPlayedOrderingAndFilters() {
        let settings = LaunchPlaybackSettings(behavior: .loadPaused, skipsHiddenTracks: false)
        XCTAssertEqual(
            LaunchPlaybackPlanner.orderedCandidates(candidates, settings: settings, hiddenTrackIDs: [hidden]).map(\.id),
            [newer, hidden, song, older]
        )
        let skippingHidden = LaunchPlaybackSettings(behavior: .loadPaused)
        XCTAssertEqual(
            LaunchPlaybackPlanner.orderedCandidates(candidates, settings: skippingHidden, hiddenTrackIDs: [hidden]).map(\.id),
            [newer, song, older]
        )
        let podcasts = LaunchPlaybackSettings(behavior: .loadPaused, podcastsOnly: true)
        XCTAssertEqual(
            LaunchPlaybackPlanner.orderedCandidates(candidates, settings: podcasts, hiddenTrackIDs: [hidden]).map(\.id),
            [song, older]
        )
        let unplayedSkipped = LaunchPlaybackSettings(behavior: .loadPaused, podcastsOnly: true, skipsPlayedTracks: true)
        XCTAssertEqual(
            LaunchPlaybackPlanner.orderedCandidates(candidates, settings: unplayedSkipped, hiddenTrackIDs: [hidden]).map(\.id),
            [older]
        )
    }

    func testLastInProgressSourceAndPlans() {
        let settings = LaunchPlaybackSettings(behavior: .startPlaying, source: .lastInProgress, skipsHiddenTracks: false)
        XCTAssertEqual(
            LaunchPlaybackPlanner.orderedCandidates(candidates, settings: settings, hiddenTrackIDs: []).map(\.id),
            [hidden, older]
        )
        XCTAssertEqual(
            LaunchPlaybackPlanner.plan(settings: .standard, candidates: candidates, hiddenTrackIDs: [], hasLoadedTrack: false),
            .disabled
        )
        XCTAssertEqual(
            LaunchPlaybackPlanner.plan(settings: settings, candidates: candidates, hiddenTrackIDs: [], hasLoadedTrack: true),
            .alreadyLoaded
        )
        XCTAssertEqual(
            LaunchPlaybackPlanner.plan(settings: settings, candidates: candidates, hiddenTrackIDs: [], hasLoadedTrack: false),
            .restore(trackID: hidden, startsPlaying: true, startsAtBeginning: false)
        )
        XCTAssertEqual(
            LaunchPlaybackPlanner.plan(settings: LaunchPlaybackSettings(behavior: .loadPaused, position: .beginning), candidates: [candidates[4]], hiddenTrackIDs: [], hasLoadedTrack: false),
            .noCandidate
        )
    }

    func testRestoredTextDescribesPositionAndState() {
        XCTAssertEqual(LaunchPlaybackPlanner.positionText(3725), "1:02:05")
        XCTAssertEqual(LaunchPlaybackPlanner.positionText(-4), "0:00")
        XCTAssertEqual(LaunchPlaybackPlanner.positionText(.nan), "0:00")
        XCTAssertEqual(
            LaunchPlaybackPlanner.restoredText(title: "Older", startsPlaying: false, startsAtBeginning: false, position: 90),
            "Loaded Older at 1:30, paused"
        )
        XCTAssertEqual(
            LaunchPlaybackPlanner.restoredText(title: "Older", startsPlaying: true, startsAtBeginning: true, position: 0),
            "Resumed Older from the beginning"
        )
    }

    func testFileStoreRoundTripAndCorruptRecovery() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("launch-playback.json")
        let store = FileLaunchPlaybackStore(fileURL: fileURL)
        let missing = store.loadLaunchPlaybackSettingsWithRecovery()
        XCTAssertEqual(missing.settings, .standard)
        XCTAssertNil(missing.recoveryWarning)

        let saved = LaunchPlaybackSettings(behavior: .startPlaying, source: .lastInProgress, podcastsOnly: true)
        store.saveLaunchPlaybackSettings(saved)
        XCTAssertEqual(store.loadLaunchPlaybackSettingsWithRecovery().settings, saved)

        try Data("[broken".utf8).write(to: fileURL)
        let recovered = store.loadLaunchPlaybackSettingsWithRecovery()
        XCTAssertEqual(recovered.settings, .standard)
        XCTAssertEqual(recovered.recoveryWarning, "Launch Playback settings were corrupted and backed up to launch-playback.json.corrupt.")
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))

        let memory = InMemoryLaunchPlaybackStore(simulatedRecoveryWarning: "warn")
        XCTAssertEqual(memory.loadLaunchPlaybackSettingsWithRecovery().recoveryWarning, "warn")
        memory.saveLaunchPlaybackSettings(saved)
        XCTAssertEqual(memory.savedSettings, saved)
        XCTAssertEqual(memory.saveCount, 1)
    }
}
