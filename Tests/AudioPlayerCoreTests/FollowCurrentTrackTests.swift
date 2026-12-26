import XCTest
@testable import AudioPlayerCore

final class FollowCurrentTrackTests: XCTestCase {
    private let current = UUID()
    private let other = UUID()

    func testDefaultsAndSummary() {
        let settings = FollowCurrentTrackSettings.standard
        XCTAssertFalse(settings.isEnabled)
        XCTAssertTrue(settings.followsLibrary)
        XCTAssertTrue(settings.followsQueue)
        XCTAssertFalse(settings.onlyWhilePlaying)
        XCTAssertTrue(settings.animatesScrolling)
        XCTAssertEqual(settings.anchor, .center)
        XCTAssertEqual(settings.summary, "Off")
        XCTAssertEqual(FollowCurrentTrackSettings(isEnabled: true).summary, "Library, Queue, Center")
        let custom = FollowCurrentTrackSettings(isEnabled: true, followsQueue: false, onlyWhilePlaying: true, animatesScrolling: false, anchor: .top)
        XCTAssertEqual(custom.summary, "Library, Top, Only while playing, No animation")
        XCTAssertEqual(FollowCurrentTrackSettings(isEnabled: true, followsLibrary: false, followsQueue: false).summary, "No lists, Center")
    }

    func testAutomaticOutcomeHonorsSettings() {
        let on = FollowCurrentTrackSettings(isEnabled: true)
        XCTAssertEqual(FollowCurrentTrackPlanner.outcome(settings: .standard, list: .library, currentTrackID: current, isPlaying: true, visibleTrackIDs: [current], collapsedTrackIDs: [], manual: false), .disabled)
        XCTAssertEqual(FollowCurrentTrackPlanner.outcome(settings: on, list: .library, currentTrackID: current, isPlaying: true, visibleTrackIDs: [other, current], collapsedTrackIDs: [], manual: false), .scroll(current))
        var libraryOff = on
        libraryOff.followsLibrary = false
        XCTAssertEqual(FollowCurrentTrackPlanner.outcome(settings: libraryOff, list: .library, currentTrackID: current, isPlaying: true, visibleTrackIDs: [current], collapsedTrackIDs: [], manual: false), .listNotFollowed)
        XCTAssertEqual(FollowCurrentTrackPlanner.outcome(settings: libraryOff, list: .queue, currentTrackID: current, isPlaying: true, visibleTrackIDs: [current], collapsedTrackIDs: [], manual: false), .scroll(current))
        var playingOnly = on
        playingOnly.onlyWhilePlaying = true
        XCTAssertEqual(FollowCurrentTrackPlanner.outcome(settings: playingOnly, list: .queue, currentTrackID: current, isPlaying: false, visibleTrackIDs: [current], collapsedTrackIDs: [], manual: false), .waitingForPlayback)
        XCTAssertEqual(FollowCurrentTrackPlanner.outcome(settings: playingOnly, list: .queue, currentTrackID: current, isPlaying: true, visibleTrackIDs: [current], collapsedTrackIDs: [], manual: false), .scroll(current))
    }

    func testManualOutcomeIgnoresSettingsAndReportsHiddenTracks() {
        XCTAssertEqual(FollowCurrentTrackPlanner.outcome(settings: .standard, list: .library, currentTrackID: current, isPlaying: false, visibleTrackIDs: [current], collapsedTrackIDs: [], manual: true), .scroll(current))
        XCTAssertEqual(FollowCurrentTrackPlanner.outcome(settings: .standard, list: .library, currentTrackID: nil, isPlaying: false, visibleTrackIDs: [current], collapsedTrackIDs: [], manual: true), .noCurrentTrack)
        XCTAssertEqual(FollowCurrentTrackPlanner.outcome(settings: .standard, list: .library, currentTrackID: current, isPlaying: false, visibleTrackIDs: [other], collapsedTrackIDs: [], manual: true), .hiddenByFilter)
        XCTAssertEqual(FollowCurrentTrackPlanner.outcome(settings: .standard, list: .library, currentTrackID: current, isPlaying: false, visibleTrackIDs: [other], collapsedTrackIDs: [current], manual: true), .hiddenInCollapsedGroup)
    }

    func testStatusTexts() {
        XCTAssertEqual(FollowCurrentTrackPlanner.statusText(for: .scroll(current), list: .library), "Scrolled the library to the current track")
        XCTAssertEqual(FollowCurrentTrackPlanner.statusText(for: .disabled, list: .queue), "Follow Current Track is off")
        XCTAssertEqual(FollowCurrentTrackPlanner.statusText(for: .listNotFollowed, list: .queue), "The queue does not follow the current track")
        XCTAssertEqual(FollowCurrentTrackPlanner.statusText(for: .waitingForPlayback, list: .queue), "Waiting for playback to follow the current track")
        XCTAssertEqual(FollowCurrentTrackPlanner.statusText(for: .noCurrentTrack, list: .library), "No track is selected to follow")
        XCTAssertEqual(FollowCurrentTrackPlanner.statusText(for: .hiddenByFilter, list: .library), "The current track is hidden by the library search or filters")
        XCTAssertEqual(FollowCurrentTrackPlanner.statusText(for: .hiddenInCollapsedGroup, list: .library), "The current track is inside a collapsed show")
    }

    func testDecodeHandlesMissingAndUnknownFields() throws {
        let partial = Data(#"{"isEnabled": true, "anchor": "middle", "followsQueue": false}"#.utf8)
        let decoded = try JSONDecoder().decode(FollowCurrentTrackSettings.self, from: partial)
        XCTAssertTrue(decoded.isEnabled)
        XCTAssertEqual(decoded.anchor, .center)
        XCTAssertFalse(decoded.followsQueue)
        XCTAssertTrue(decoded.followsLibrary)
        XCTAssertEqual(try JSONDecoder().decode(FollowCurrentTrackSettings.self, from: Data("{}".utf8)), .standard)
        let full = FollowCurrentTrackSettings(isEnabled: true, followsLibrary: false, followsQueue: true, onlyWhilePlaying: true, animatesScrolling: false, anchor: .bottom)
        XCTAssertEqual(try JSONDecoder().decode(FollowCurrentTrackSettings.self, from: JSONEncoder().encode(full)), full)
    }

    func testFileStoreRoundTripAndCorruptRecovery() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("follow-current-track.json")
        let store = FileFollowCurrentTrackStore(fileURL: fileURL)
        let missing = store.loadFollowCurrentTrackSettingsWithRecovery()
        XCTAssertEqual(missing.settings, .standard)
        XCTAssertNil(missing.recoveryWarning)

        let saved = FollowCurrentTrackSettings(isEnabled: true, followsQueue: false, onlyWhilePlaying: true, anchor: .bottom)
        store.saveFollowCurrentTrackSettings(saved)
        XCTAssertEqual(store.loadFollowCurrentTrackSettingsWithRecovery().settings, saved)

        try Data("broken".utf8).write(to: fileURL)
        let recovered = store.loadFollowCurrentTrackSettingsWithRecovery()
        XCTAssertEqual(recovered.settings, .standard)
        XCTAssertEqual(recovered.recoveryWarning, "Follow Current Track settings were corrupted and backed up to follow-current-track.json.corrupt.")
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))

        let memory = InMemoryFollowCurrentTrackStore(simulatedRecoveryWarning: "warn")
        XCTAssertEqual(memory.loadFollowCurrentTrackSettingsWithRecovery().recoveryWarning, "warn")
        memory.saveFollowCurrentTrackSettings(saved)
        XCTAssertEqual(memory.savedSettings, saved)
        XCTAssertEqual(memory.saveCount, 1)
    }
}
