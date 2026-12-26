import XCTest
@testable import AudioPlayerCore

final class PlayedThresholdTests: XCTestCase {
    private func podcast(album: String? = "Daily Tech", kind: MediaKind = .podcast) -> AudioTrack {
        AudioTrack(url: URL(fileURLWithPath: "/lib/ep.mp3"), title: "Episode 12", artist: "Hosts", album: album, duration: 1000, kind: kind)
    }

    func testSettingsClampPercentAndDeduplicateOverrides() {
        let low = PlayedThresholdSettings(defaultPercent: 10)
        XCTAssertEqual(low.defaultPercent, 50)
        let high = PlayedThresholdSettings(defaultPercent: 150)
        XCTAssertEqual(high.defaultPercent, 99)
        let settings = PlayedThresholdSettings(showOverrides: [
            PlayedThresholdShowOverride(showKey: "album:a", showName: "A", percent: 80),
            PlayedThresholdShowOverride(showKey: "album:a", showName: "A again", percent: 70),
            PlayedThresholdShowOverride(showKey: "", showName: "Empty", percent: 70)
        ])
        XCTAssertEqual(settings.showOverrides.count, 1)
        XCTAssertEqual(settings.showOverrides.first?.percent, 80)
        XCTAssertFalse(PlayedThresholdSettings.isValidPercent(49))
        XCTAssertTrue(PlayedThresholdSettings.isValidPercent(99))
    }

    func testDecisionUsesThresholdShowOverrideAndMusicScope() {
        let track = podcast()
        var settings = PlayedThresholdSettings(isEnabled: true, defaultPercent: 90)
        XCTAssertFalse(PlayedThresholdEngine.decision(for: track, position: 899, duration: 1000, currentStatus: .inProgress, settings: settings).shouldMark)
        XCTAssertTrue(PlayedThresholdEngine.decision(for: track, position: 900, duration: 1000, currentStatus: .inProgress, settings: settings).shouldMark)
        XCTAssertFalse(PlayedThresholdEngine.decision(for: track, position: 950, duration: 1000, currentStatus: .played, settings: settings).shouldMark)
        XCTAssertFalse(PlayedThresholdEngine.decision(for: track, position: 950, duration: 0, currentStatus: .inProgress, settings: settings).shouldMark)

        let music = podcast(kind: .music)
        XCTAssertNil(PlayedThresholdEngine.effectiveThreshold(for: music, settings: settings))
        settings.appliesToMusic = true
        XCTAssertEqual(PlayedThresholdEngine.effectiveThreshold(for: music, settings: settings), 90)

        let key = ShowIdentity.key(for: track) ?? ""
        settings = PlayedThresholdEngine.settingOverride(showKey: key, showName: "Daily Tech", percent: 70, isEnabled: true, in: settings)
        XCTAssertTrue(PlayedThresholdEngine.decision(for: track, position: 700, duration: 1000, currentStatus: .unplayed, settings: settings).shouldMark)
        settings = PlayedThresholdEngine.settingOverride(showKey: key, showName: "Daily Tech", percent: 70, isEnabled: false, in: settings)
        XCTAssertEqual(settings.showOverrides.count, 1)
        XCTAssertFalse(PlayedThresholdEngine.decision(for: track, position: 990, duration: 1000, currentStatus: .unplayed, settings: settings).shouldMark)
        settings = PlayedThresholdEngine.removingOverride(showKey: key, in: settings)
        XCTAssertTrue(settings.showOverrides.isEmpty)

        settings.isEnabled = false
        XCTAssertFalse(PlayedThresholdEngine.decision(for: track, position: 990, duration: 1000, currentStatus: .unplayed, settings: settings).shouldMark)
    }

    func testHistoryCapsUndoFlagsAndDropsMissingTracks() {
        var settings = PlayedThresholdSettings()
        var ids: [UUID] = []
        for index in 0..<55 {
            let id = UUID()
            ids.append(id)
            settings = PlayedThresholdEngine.recording(
                PlayedThresholdMark(trackID: id, trackTitle: "E\(index)", previousStatus: .inProgress, positionSeconds: 910, durationSeconds: 1000, thresholdPercent: 90),
                in: settings
            )
        }
        XCTAssertEqual(settings.history.count, PlayedThresholdSettings.maximumHistory)
        XCTAssertEqual(settings.history.first?.trackID, ids[5])
        let latest = PlayedThresholdEngine.latestUndoableMark(in: settings)
        XCTAssertEqual(latest?.trackID, ids[54])
        XCTAssertEqual(latest?.progressPercent, 91)
        settings = PlayedThresholdEngine.markingUndone(markID: latest!.id, in: settings)
        XCTAssertEqual(PlayedThresholdEngine.latestUndoableMark(in: settings)?.trackID, ids[53])
        XCTAssertTrue(PlayedThresholdEngine.summaryText(for: settings.history.last!).hasSuffix(", undone"))

        let kept = PlayedThresholdEngine.droppingHistory(forMissingTrackIDs: [ids[54]], in: settings)
        XCTAssertEqual(kept.history.map(\.trackID), [ids[54]])
        XCTAssertEqual(PlayedThresholdEngine.formatClock(3725), "1:02:05")
        XCTAssertEqual(PlayedThresholdEngine.formatClock(.nan), "0:00")
    }

    func testDecodingToleratesMissingAndOutOfRangeFields() throws {
        let json = """
        {"isEnabled": true, "defaultPercent": 5, "showOverrides": [{"showKey": "album:x", "percent": 120}]}
        """
        let decoded = try JSONDecoder().decode(PlayedThresholdSettings.self, from: Data(json.utf8))
        XCTAssertTrue(decoded.isEnabled)
        XCTAssertEqual(decoded.defaultPercent, 50)
        XCTAssertFalse(decoded.appliesToMusic)
        XCTAssertEqual(decoded.showOverrides.first?.percent, 99)
        XCTAssertEqual(decoded.showOverrides.first?.showName, "album:x")
        XCTAssertTrue(decoded.history.isEmpty)
    }

    func testFileStoreRoundTripsAndBacksUpCorruptJSON() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("played-threshold.json")
        let store = FilePlayedThresholdStore(fileURL: fileURL)
        XCTAssertEqual(store.loadPlayedThresholdSettingsWithRecovery().settings, .standard)

        let mark = PlayedThresholdMark(
            trackID: UUID(),
            trackTitle: "Episode 3",
            showName: "Daily Tech",
            previousStatus: .inProgress,
            markedAt: Date(timeIntervalSince1970: 9000),
            positionSeconds: 800,
            durationSeconds: 1000,
            thresholdPercent: 80
        )
        let saved = PlayedThresholdSettings(
            isEnabled: true,
            defaultPercent: 80,
            appliesToMusic: true,
            showOverrides: [PlayedThresholdShowOverride(showKey: "album:daily tech", showName: "Daily Tech", percent: 75, isEnabled: false)],
            history: [mark]
        )
        store.savePlayedThresholdSettings(saved)
        let loaded = store.loadPlayedThresholdSettingsWithRecovery()
        XCTAssertNil(loaded.recoveryWarning)
        XCTAssertEqual(loaded.settings, saved)

        try Data("broken-json".utf8).write(to: fileURL)
        let recovered = store.loadPlayedThresholdSettingsWithRecovery()
        XCTAssertEqual(recovered.settings, .standard)
        XCTAssertNotNil(recovered.recoveryWarning)
        XCTAssertTrue(FileManager.default.fileExists(atPath: CorruptStoreBackup.backupURL(for: fileURL).path))
    }
}
