import XCTest
@testable import AudioPlayerCore

final class FinishNotificationTests: XCTestCase {
    private let episode = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.mp3"), title: "Episode 12", artist: "Host", album: "Daily Brief", duration: 600, kind: .podcast)
    private let song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.m4a"), title: "Song", duration: 200, kind: .music)

    func testDefaultsAndSummary() {
        let settings = FinishNotificationSettings.standard
        XCTAssertFalse(settings.isEnabled)
        XCTAssertEqual(settings.scope, .podcastsOnly)
        XCTAssertTrue(settings.onlyWhenAppIsInBackground)
        XCTAssertFalse(settings.playsSound)
        XCTAssertTrue(settings.showsUpNext)
        XCTAssertEqual(settings.summary, "Off")
        let enabled = FinishNotificationSettings(isEnabled: true, scope: .allTracks, onlyWhenAppIsInBackground: false, playsSound: true)
        XCTAssertEqual(enabled.summary, "All tracks, Always, Sound, Shows Up Next")
        XCTAssertEqual(FinishNotificationAuthorization.denied.title, "Not allowed in System Settings")
    }

    func testPlannerRespectsEnabledScopeBackgroundAndPermission() {
        let on = FinishNotificationSettings(isEnabled: true)
        XCTAssertFalse(FinishNotificationPlanner.shouldNotify(settings: .standard, kind: .podcast, isAppActive: false, authorization: .granted))
        XCTAssertTrue(FinishNotificationPlanner.shouldNotify(settings: on, kind: .podcast, isAppActive: false, authorization: .granted))
        XCTAssertTrue(FinishNotificationPlanner.shouldNotify(settings: on, kind: .podcast, isAppActive: false, authorization: .unknown))
        XCTAssertFalse(FinishNotificationPlanner.shouldNotify(settings: on, kind: .podcast, isAppActive: true, authorization: .granted))
        XCTAssertFalse(FinishNotificationPlanner.shouldNotify(settings: on, kind: .music, isAppActive: false, authorization: .granted))
        XCTAssertFalse(FinishNotificationPlanner.shouldNotify(settings: on, kind: .podcast, isAppActive: false, authorization: .denied))
        let always = FinishNotificationSettings(isEnabled: true, scope: .allTracks, onlyWhenAppIsInBackground: false)
        XCTAssertTrue(FinishNotificationPlanner.shouldNotify(settings: always, kind: .music, isAppActive: true, authorization: .granted))
    }

    func testContentIncludesShowAndUpNext() {
        let settings = FinishNotificationSettings(isEnabled: true, playsSound: true)
        let content = FinishNotificationPlanner.content(for: episode, displayTitle: "Episode 12", upNextTitle: "Episode 13", settings: settings, identifier: "a")
        XCTAssertEqual(content.identifier, "a")
        XCTAssertEqual(content.title, "Episode finished")
        XCTAssertEqual(content.body, "Episode 12 - Daily Brief. Up Next: Episode 13")
        XCTAssertTrue(content.playsSound)

        let last = FinishNotificationPlanner.content(for: episode, displayTitle: "Episode 12", upNextTitle: "  ", settings: settings, identifier: "b")
        XCTAssertEqual(last.body, "Episode 12 - Daily Brief. Nothing else is queued")

        var quiet = settings
        quiet.showsUpNext = false
        quiet.playsSound = false
        let music = FinishNotificationPlanner.content(for: song, displayTitle: "Song", upNextTitle: "Next", settings: quiet, identifier: "c")
        XCTAssertEqual(music.title, "Track finished")
        XCTAssertEqual(music.body, "Song")
        XCTAssertFalse(music.playsSound)

        let untitled = AudioTrack(url: URL(fileURLWithPath: "/lib/.mp3"), title: " ", duration: 10, kind: .podcast)
        let fallback = FinishNotificationPlanner.content(for: untitled, displayTitle: "", upNextTitle: nil, settings: quiet, identifier: "d")
        XCTAssertFalse(fallback.body.isEmpty)
    }

    func testHistoryKeepsNewestRecordsWithinLimitAndDecodesTolerantly() throws {
        var state = FinishNotificationState.empty
        for index in 0..<25 {
            state = state.adding(FinishNotificationRecord(
                trackID: episode.id,
                title: "Episode finished",
                body: "Episode \(index)",
                deliveredAt: Date(timeIntervalSince1970: TimeInterval(index)),
                wasDelivered: true
            ))
        }
        XCTAssertEqual(state.history.count, FinishNotificationSettings.historyLimit)
        XCTAssertEqual(state.history.first?.body, "Episode 24")
        XCTAssertEqual(state.history.last?.body, "Episode 5")

        let partial = Data(#"{"settings": {"isEnabled": true, "scope": "weird"}, "history": [{"title": "Episode finished"}]}"#.utf8)
        let decoded = try JSONDecoder().decode(FinishNotificationState.self, from: partial)
        XCTAssertTrue(decoded.settings.isEnabled)
        XCTAssertEqual(decoded.settings.scope, .podcastsOnly)
        XCTAssertEqual(decoded.history.count, 1)
        XCTAssertTrue(decoded.history[0].wasDelivered)

        let brokenHistory = Data(#"{"settings": {"isEnabled": true}, "history": "nope"}"#.utf8)
        let recovered = try JSONDecoder().decode(FinishNotificationState.self, from: brokenHistory)
        XCTAssertTrue(recovered.settings.isEnabled)
        XCTAssertTrue(recovered.history.isEmpty)
    }

    func testFileStoreRoundTripAndCorruptRecovery() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("finish-notifications.json")
        let store = FileFinishNotificationStore(fileURL: fileURL)
        let missing = store.loadFinishNotificationStateWithRecovery()
        XCTAssertEqual(missing.state, .empty)
        XCTAssertNil(missing.recoveryWarning)

        let saved = FinishNotificationState(
            settings: FinishNotificationSettings(isEnabled: true, scope: .allTracks, playsSound: true),
            history: [FinishNotificationRecord(trackID: episode.id, title: "Episode finished", body: "Episode 12", deliveredAt: Date(timeIntervalSince1970: 100), wasDelivered: false)]
        )
        store.saveFinishNotificationState(saved)
        XCTAssertEqual(store.loadFinishNotificationStateWithRecovery().state, saved)

        try Data("garbage".utf8).write(to: fileURL)
        let recovered = store.loadFinishNotificationStateWithRecovery()
        XCTAssertEqual(recovered.state, .empty)
        XCTAssertEqual(recovered.recoveryWarning, "Finish Notifications settings were corrupted and backed up to finish-notifications.json.corrupt.")
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))

        let memory = InMemoryFinishNotificationStore(simulatedRecoveryWarning: "warn")
        XCTAssertEqual(memory.loadFinishNotificationStateWithRecovery().recoveryWarning, "warn")
        memory.saveFinishNotificationState(saved)
        XCTAssertEqual(memory.savedState, saved)
        XCTAssertEqual(memory.saveCount, 1)
    }
}
