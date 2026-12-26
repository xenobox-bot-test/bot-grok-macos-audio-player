import XCTest
@testable import AudioPlayerCore

final class KeepAwakeTests: XCTestCase {
    func testDefaultsClampingAndSummary() {
        let settings = KeepAwakeSettings.standard
        XCTAssertEqual(settings.mode, .off)
        XCTAssertEqual(settings.target, .display)
        XCTAssertEqual(settings.graceSeconds, 0)
        XCTAssertFalse(settings.podcastsOnly)
        XCTAssertFalse(settings.isCustomized)
        XCTAssertEqual(settings.summary, "Off")
        XCTAssertEqual(KeepAwakeSettings(graceSeconds: -5).graceSeconds, 0)
        XCTAssertEqual(KeepAwakeSettings(graceSeconds: 900).graceSeconds, 600)
        XCTAssertEqual(KeepAwakeSettings(graceSeconds: 29.6).graceSeconds, 30)
        XCTAssertEqual(KeepAwakeSettings(graceSeconds: .nan).graceSeconds, 0)
        let custom = KeepAwakeSettings(mode: .whilePlaying, target: .displayAndSystem, graceSeconds: 120, podcastsOnly: true)
        XCTAssertTrue(custom.isCustomized)
        XCTAssertEqual(custom.summary, "While Playing, Display and System, 2 min grace, Podcasts only")
        XCTAssertEqual(KeepAwakePlanner.graceText(45), "45 s")
        XCTAssertEqual(KeepAwakePlanner.graceText(60), "1 min")
        XCTAssertTrue(KeepAwakeTarget.display.keepsDisplayAwake)
        XCTAssertFalse(KeepAwakeTarget.display.keepsSystemAwake)
        XCTAssertFalse(KeepAwakeTarget.system.keepsDisplayAwake)
        XCTAssertTrue(KeepAwakeTarget.system.keepsSystemAwake)
        XCTAssertTrue(KeepAwakeTarget.displayAndSystem.keepsDisplayAwake)
        XCTAssertTrue(KeepAwakeTarget.displayAndSystem.keepsSystemAwake)
    }

    func testPlannerDecisions() {
        let off = KeepAwakeSettings()
        XCTAssertFalse(KeepAwakePlanner.wantsAwake(settings: off, isPlaying: true, hasLoadedTrack: true, currentKind: .podcast))
        let playing = KeepAwakeSettings(mode: .whilePlaying)
        XCTAssertTrue(KeepAwakePlanner.wantsAwake(settings: playing, isPlaying: true, hasLoadedTrack: true, currentKind: .music))
        XCTAssertFalse(KeepAwakePlanner.wantsAwake(settings: playing, isPlaying: false, hasLoadedTrack: true, currentKind: .music))
        let loaded = KeepAwakeSettings(mode: .whileTrackLoaded)
        XCTAssertTrue(KeepAwakePlanner.wantsAwake(settings: loaded, isPlaying: false, hasLoadedTrack: true, currentKind: .music))
        XCTAssertFalse(KeepAwakePlanner.wantsAwake(settings: loaded, isPlaying: false, hasLoadedTrack: false, currentKind: nil))
        let podcasts = KeepAwakeSettings(mode: .whilePlaying, podcastsOnly: true)
        XCTAssertTrue(KeepAwakePlanner.wantsAwake(settings: podcasts, isPlaying: true, hasLoadedTrack: true, currentKind: .podcast))
        XCTAssertFalse(KeepAwakePlanner.wantsAwake(settings: podcasts, isPlaying: true, hasLoadedTrack: true, currentKind: .music))
        XCTAssertFalse(KeepAwakePlanner.wantsAwake(settings: podcasts, isPlaying: true, hasLoadedTrack: true, currentKind: nil))
    }

    func testStatusText() {
        let settings = KeepAwakeSettings(mode: .whilePlaying, target: .system)
        XCTAssertEqual(KeepAwakePlanner.statusText(isHolding: true, settings: settings, graceRemaining: nil), "Keeping the system awake")
        XCTAssertEqual(KeepAwakePlanner.statusText(isHolding: true, settings: settings, graceRemaining: 12.2), "Keeping the system awake for 13 s more")
        XCTAssertEqual(KeepAwakePlanner.statusText(isHolding: false, settings: settings, graceRemaining: nil), "Not keeping the Mac awake right now")
        XCTAssertEqual(KeepAwakePlanner.statusText(isHolding: false, settings: .standard, graceRemaining: nil), "The Mac can sleep normally")
    }

    func testDecodingFallsBackAndClamps() throws {
        let empty = try JSONDecoder().decode(KeepAwakeSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(empty, .standard)
        let unknown = try JSONDecoder().decode(
            KeepAwakeSettings.self,
            from: Data(#"{"mode":"forever","target":"moon","graceSeconds":"soon","podcastsOnly":"yes"}"#.utf8)
        )
        XCTAssertEqual(unknown, .standard)
        let partial = try JSONDecoder().decode(
            KeepAwakeSettings.self,
            from: Data(#"{"mode":"whileTrackLoaded","graceSeconds":5000}"#.utf8)
        )
        XCTAssertEqual(partial.mode, .whileTrackLoaded)
        XCTAssertEqual(partial.target, .display)
        XCTAssertEqual(partial.graceSeconds, 600)
    }

    func testActivityManagers() {
        let memory = InMemoryKeepAwakeActivityManager()
        XCTAssertFalse(memory.isActive)
        let token = memory.beginKeepingAwake(display: true, system: false, reason: "test")
        XCTAssertNotNil(token)
        XCTAssertTrue(memory.isActive)
        XCTAssertTrue(memory.lastDisplay)
        XCTAssertFalse(memory.lastSystem)
        if let token { memory.endKeepingAwake(token) }
        XCTAssertEqual(memory.endCount, 1)
        XCTAssertFalse(memory.isActive)
        memory.failsToBegin = true
        XCTAssertNil(memory.beginKeepingAwake(display: true, system: true, reason: "test"))
    }

    func testFileStoreRoundTripAndCorruptRecovery() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("keep-awake.json")
        let store = FileKeepAwakeStore(fileURL: fileURL)
        let missing = store.loadKeepAwakeSettingsWithRecovery()
        XCTAssertEqual(missing.settings, .standard)
        XCTAssertNil(missing.recoveryWarning)

        let saved = KeepAwakeSettings(mode: .whileTrackLoaded, target: .system, graceSeconds: 60, podcastsOnly: true)
        store.saveKeepAwakeSettings(saved)
        XCTAssertEqual(store.loadKeepAwakeSettingsWithRecovery().settings, saved)

        try Data("broken".utf8).write(to: fileURL)
        let recovered = store.loadKeepAwakeSettingsWithRecovery()
        XCTAssertEqual(recovered.settings, .standard)
        XCTAssertEqual(recovered.recoveryWarning, "Keep Awake settings were corrupted and backed up to keep-awake.json.corrupt.")
        XCTAssertFalse(FileManager.default.fileExists(atPath: fileURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: directory.appendingPathComponent("keep-awake.json.corrupt").path))

        let memory = InMemoryKeepAwakeStore(simulatedRecoveryWarning: "warn")
        XCTAssertEqual(memory.loadKeepAwakeSettingsWithRecovery().recoveryWarning, "warn")
        memory.saveKeepAwakeSettings(saved)
        XCTAssertEqual(memory.savedSettings, saved)
        XCTAssertEqual(memory.saveCount, 1)
    }
}
