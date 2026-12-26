import XCTest
@testable import AudioPlayerCore

final class DockBadgeTests: XCTestCase {
    private func track(_ name: String, kind: MediaKind = .podcast) -> AudioTrack {
        AudioTrack(url: URL(fileURLWithPath: "/lib/\(name).mp3"), title: name, duration: 300, kind: kind)
    }

    func testDefaultsAndSummaries() {
        let settings = DockBadgeSettings.standard
        XCTAssertFalse(settings.isEnabled)
        XCTAssertEqual(settings.countMode, .unplayedOnly)
        XCTAssertEqual(settings.scope, .wholeLibrary)
        XCTAssertTrue(settings.excludesHiddenTracks)
        XCTAssertEqual(settings.summary, "Off")
        let enabled = DockBadgeSettings(isEnabled: true, countMode: .unplayedAndInProgress, scope: .podcastsOnly)
        XCTAssertEqual(enabled.summary, "Unplayed and in progress, Podcasts only, Hidden tracks excluded")
    }

    func testCountsUnplayedAndInProgressByModeScopeAndHiddenState() {
        let unplayed = track("unplayed")
        let started = track("started")
        let done = track("done")
        let hidden = track("hidden")
        let song = track("song", kind: .music)
        let tracks = [unplayed, started, done, hidden, song, unplayed]
        let statuses = [
            ListeningStatusRecord(trackID: started.id, status: .inProgress),
            ListeningStatusRecord(trackID: done.id, status: .played)
        ]
        let hiddenIDs: Set<UUID> = [hidden.id]

        let unplayedOnly = DockBadgeCounter.count(tracks: tracks, statuses: statuses, hiddenTrackIDs: hiddenIDs, settings: DockBadgeSettings(isEnabled: true))
        XCTAssertEqual(unplayedOnly, DockBadgeCount(unplayed: 2, inProgress: 0))

        let withProgress = DockBadgeCounter.count(tracks: tracks, statuses: statuses, hiddenTrackIDs: hiddenIDs, settings: DockBadgeSettings(isEnabled: true, countMode: .unplayedAndInProgress))
        XCTAssertEqual(withProgress, DockBadgeCount(unplayed: 2, inProgress: 1))
        XCTAssertEqual(withProgress.total, 3)

        let podcasts = DockBadgeCounter.count(tracks: tracks, statuses: statuses, hiddenTrackIDs: hiddenIDs, settings: DockBadgeSettings(isEnabled: true, scope: .podcastsOnly))
        XCTAssertEqual(podcasts.unplayed, 1)

        let includingHidden = DockBadgeCounter.count(tracks: tracks, statuses: statuses, hiddenTrackIDs: hiddenIDs, settings: DockBadgeSettings(isEnabled: true, excludesHiddenTracks: false))
        XCTAssertEqual(includingHidden.unplayed, 3)

        let empty = DockBadgeCounter.count(tracks: [], statuses: statuses, hiddenTrackIDs: [], settings: .standard)
        XCTAssertEqual(empty.total, 0)
        XCTAssertEqual(DockBadgeCount(unplayed: -4, inProgress: -1).total, 0)
    }

    func testBadgeLabelAndDescription() {
        let off = DockBadgeSettings.standard
        XCTAssertNil(DockBadgeCounter.badgeLabel(for: 5, settings: off))
        let on = DockBadgeSettings(isEnabled: true)
        XCTAssertNil(DockBadgeCounter.badgeLabel(for: 0, settings: on))
        XCTAssertEqual(DockBadgeCounter.badgeLabel(for: 7, settings: on), "7")
        XCTAssertEqual(DockBadgeCounter.badgeLabel(for: 999, settings: on), "999")
        XCTAssertEqual(DockBadgeCounter.badgeLabel(for: 1500, settings: on), "999+")

        XCTAssertEqual(DockBadgeCounter.description(for: DockBadgeCount(unplayed: 3), settings: off), "Dock badge is off")
        XCTAssertEqual(DockBadgeCounter.description(for: DockBadgeCount(), settings: on), "Nothing left to listen to")
        XCTAssertEqual(DockBadgeCounter.description(for: DockBadgeCount(unplayed: 1), settings: on), "1 unplayed track")
        XCTAssertEqual(DockBadgeCounter.description(for: DockBadgeCount(unplayed: 2), settings: on), "2 unplayed tracks")
        let both = DockBadgeSettings(isEnabled: true, countMode: .unplayedAndInProgress)
        XCTAssertEqual(DockBadgeCounter.description(for: DockBadgeCount(unplayed: 2, inProgress: 1), settings: both), "2 unplayed, 1 in progress")
    }

    func testSettingsDecodeHandlesMissingAndUnknownFields() throws {
        let partial = Data(#"{"isEnabled": true, "countMode": "everything", "scope": 4}"#.utf8)
        let decoded = try JSONDecoder().decode(DockBadgeSettings.self, from: partial)
        XCTAssertTrue(decoded.isEnabled)
        XCTAssertEqual(decoded.countMode, .unplayedOnly)
        XCTAssertEqual(decoded.scope, .wholeLibrary)
        XCTAssertTrue(decoded.excludesHiddenTracks)
        let empty = try JSONDecoder().decode(DockBadgeSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(empty, .standard)
        let full = DockBadgeSettings(isEnabled: true, countMode: .unplayedAndInProgress, scope: .podcastsOnly, excludesHiddenTracks: false)
        let roundTrip = try JSONDecoder().decode(DockBadgeSettings.self, from: JSONEncoder().encode(full))
        XCTAssertEqual(roundTrip, full)
    }

    func testFileStoreRoundTripAndCorruptRecovery() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("dock-badge.json")
        let store = FileDockBadgeStore(fileURL: fileURL)
        let missing = store.loadDockBadgeSettingsWithRecovery()
        XCTAssertEqual(missing.settings, .standard)
        XCTAssertNil(missing.recoveryWarning)

        let saved = DockBadgeSettings(isEnabled: true, countMode: .unplayedAndInProgress, scope: .podcastsOnly, excludesHiddenTracks: false)
        store.saveDockBadgeSettings(saved)
        XCTAssertEqual(store.loadDockBadgeSettingsWithRecovery().settings, saved)

        try Data("{broken".utf8).write(to: fileURL)
        let recovered = store.loadDockBadgeSettingsWithRecovery()
        XCTAssertEqual(recovered.settings, .standard)
        XCTAssertEqual(recovered.recoveryWarning, "Dock Badge settings were corrupted and backed up to dock-badge.json.corrupt.")
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))

        let memory = InMemoryDockBadgeStore(simulatedRecoveryWarning: "warn")
        XCTAssertEqual(memory.loadDockBadgeSettingsWithRecovery().recoveryWarning, "warn")
        memory.saveDockBadgeSettings(saved)
        XCTAssertEqual(memory.savedSettings, saved)
        XCTAssertEqual(memory.saveCount, 1)
    }
}
