import XCTest
@testable import AudioPlayerCore

final class TranscriptTimingOffsetTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("transcript-timing-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testDefaultsClampOffsetsAndSnapSteps() {
        let settings = TranscriptTimingOffsetSettings.standard
        XCTAssertEqual(settings.stepSeconds, 0.5)
        XCTAssertTrue(settings.showsShiftedTimestamps)
        XCTAssertTrue(settings.offsetsByTrackPath.isEmpty)
        XCTAssertFalse(settings.isCustomized)
        XCTAssertEqual(TranscriptTimingOffsetSettings.clampedOffset(45), 30)
        XCTAssertEqual(TranscriptTimingOffsetSettings.clampedOffset(-45), -30)
        XCTAssertEqual(TranscriptTimingOffsetSettings.clampedOffset(.nan), 0)
        XCTAssertEqual(TranscriptTimingOffsetSettings.clampedOffset(1.26), 1.26)
        XCTAssertEqual(TranscriptTimingOffsetSettings.clampedOffset(1.264), 1.26)
        XCTAssertEqual(TranscriptTimingOffset.offsetText(-1.75), "1.75 s later")
        XCTAssertEqual(TranscriptTimingOffsetSettings.clampedOffset(0.04), 0)
        XCTAssertEqual(TranscriptTimingOffsetSettings.sanitizedStep(0.3), 0.25)
        XCTAssertEqual(TranscriptTimingOffsetSettings.sanitizedStep(1.8), 2)
        XCTAssertEqual(TranscriptTimingOffsetSettings.sanitizedStep(.infinity), 0.5)
        let cleaned = TranscriptTimingOffsetSettings(offsetsByTrackPath: [" /a.mp3 ": 2, "": 3, "/b.mp3": 0, "/c.mp3": .nan])
        XCTAssertEqual(cleaned.offsetsByTrackPath, ["/a.mp3": 2])
    }

    func testOffsetMovesLookupAndSeekInOppositeDirections() {
        XCTAssertEqual(TranscriptTimingOffset.transcriptTime(playbackTime: 10, offset: 2), 12)
        XCTAssertEqual(TranscriptTimingOffset.playbackTime(forCueTime: 12, offset: 2), 10)
        XCTAssertEqual(TranscriptTimingOffset.playbackTime(forCueTime: 1, offset: 5), 0)
        XCTAssertEqual(TranscriptTimingOffset.offsetAligning(cueTime: 12, withPlaybackTime: 10), 2)
        XCTAssertEqual(TranscriptTimingOffset.offsetAligning(cueTime: 5, withPlaybackTime: 50), -30)
        XCTAssertEqual(TranscriptTimingOffset.offsetText(0), "In sync")
        XCTAssertEqual(TranscriptTimingOffset.offsetText(1.5), "1.5 s earlier")
        XCTAssertEqual(TranscriptTimingOffset.offsetText(-0.5), "0.5 s later")
        XCTAssertEqual(TranscriptTimingOffset.stepText(0.25), "0.25 s")
        XCTAssertEqual(TranscriptTimingOffset.stepText(0.5), "0.5 s")
        XCTAssertEqual(TranscriptTimingOffset.stepText(1), "1 s")
        XCTAssertEqual(TranscriptTimingOffset.stepText(2), "2 s")
    }

    func testSettingOffsetForPathsAddsAndRemovesEntries() {
        var settings = TranscriptTimingOffset.setting(offset: 1.5, forPaths: ["/a.mp3", "/b.mp3", " "], in: .standard)
        XCTAssertEqual(settings.offsetsByTrackPath, ["/a.mp3": 1.5, "/b.mp3": 1.5])
        XCTAssertEqual(settings.adjustedTrackCount, 2)
        XCTAssertEqual(TranscriptTimingOffset.summary(settings: settings, currentOffset: 1.5), "1.5 s earlier, step 0.5 s, 2 tracks adjusted")
        settings = TranscriptTimingOffset.setting(offset: 0, forPaths: ["/a.mp3"], in: settings)
        XCTAssertEqual(settings.offsetsByTrackPath, ["/b.mp3": 1.5])
        XCTAssertEqual(TranscriptTimingOffset.offset(for: URL(fileURLWithPath: "/b.mp3"), in: settings), 1.5)
        XCTAssertEqual(TranscriptTimingOffset.offset(for: URL(fileURLWithPath: "/a.mp3"), in: settings), 0)
        XCTAssertEqual(TranscriptTimingOffset.summary(settings: .standard, currentOffset: 0), "In sync, step 0.5 s")
    }

    func testFileStoreRoundTripsAndRecoversFromCorruption() throws {
        let url = directory.appendingPathComponent("nested/transcript-timing-offset.json")
        let store = FileTranscriptTimingOffsetStore(fileURL: url)
        XCTAssertEqual(store.loadTranscriptTimingOffsetSettingsWithRecovery(), TranscriptTimingOffsetStoreLoadResult(settings: .standard))
        let saved = TranscriptTimingOffsetSettings(stepSeconds: 1, showsShiftedTimestamps: false, offsetsByTrackPath: ["/lib/episode.mp3": -2.5])
        store.saveTranscriptTimingOffsetSettings(saved)
        let loaded = FileTranscriptTimingOffsetStore(fileURL: url).loadTranscriptTimingOffsetSettingsWithRecovery()
        XCTAssertEqual(loaded.settings, saved)
        XCTAssertNil(loaded.recoveryWarning)

        try Data("{ not json".utf8).write(to: url)
        let recovered = store.loadTranscriptTimingOffsetSettingsWithRecovery()
        XCTAssertEqual(recovered.settings, .standard)
        XCTAssertEqual(recovered.recoveryWarning, "Transcript timing settings were corrupted and backed up to transcript-timing-offset.json.corrupt.")
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path + ".corrupt"))
    }

    func testDecodingPartialAndInvalidFieldsFallsBackPerField() throws {
        let json = "{\"stepSeconds\": 9, \"offsetsByTrackPath\": {\"/a.mp3\": 100}}"
        let decoded = try JSONDecoder().decode(TranscriptTimingOffsetSettings.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.stepSeconds, 2)
        XCTAssertTrue(decoded.showsShiftedTimestamps)
        XCTAssertEqual(decoded.offsetsByTrackPath, ["/a.mp3": 30])
        let wrongTypes = "{\"stepSeconds\": \"fast\", \"showsShiftedTimestamps\": 3}"
        let fallback = try JSONDecoder().decode(TranscriptTimingOffsetSettings.self, from: Data(wrongTypes.utf8))
        XCTAssertEqual(fallback, .standard)
    }

    func testInMemoryStoreKeepsSavedSettings() {
        let store = InMemoryTranscriptTimingOffsetStore(simulatedRecoveryWarning: "warn")
        XCTAssertEqual(store.loadTranscriptTimingOffsetSettingsWithRecovery().recoveryWarning, "warn")
        store.saveTranscriptTimingOffsetSettings(TranscriptTimingOffsetSettings(stepSeconds: 2))
        XCTAssertEqual(store.savedSettings.stepSeconds, 2)
        XCTAssertEqual(store.saveCount, 1)
    }
}
