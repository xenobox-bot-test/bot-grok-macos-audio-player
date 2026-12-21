import AVFoundation
import XCTest
@testable import AudioPlayerCore

enum WAVFixtureBuilder {
    static func pcm16(segments: [(seconds: Double, amplitude: Float)], sampleRate: Double, channels: Int) -> [UInt8] {
        var bytes: [UInt8] = []
        for segment in segments {
            let count = Int(segment.seconds * sampleRate)
            for index in 0..<count {
                let phase = 2 * Double.pi * 440 * Double(index) / sampleRate
                let value = Int16(max(-1, min(0.999, segment.amplitude * Float(sin(phase)))) * 32767)
                for _ in 0..<channels {
                    bytes.append(UInt8(UInt16(bitPattern: value) & 0xFF))
                    bytes.append(UInt8(UInt16(bitPattern: value) >> 8))
                }
            }
        }
        return bytes
    }

    static func wav(
        segments: [(seconds: Double, amplitude: Float)],
        sampleRate: UInt32 = 8_000,
        channels: UInt16 = 1,
        extraChunksBeforeData: [(String, [UInt8])] = []
    ) -> Data {
        let audio = pcm16(segments: segments, sampleRate: Double(sampleRate), channels: Int(channels))
        var body = Data()
        body.append(contentsOf: Array("WAVE".utf8))
        body.append(contentsOf: Array("fmt ".utf8))
        append(UInt32(16), to: &body)
        append(UInt16(1), to: &body)
        append(channels, to: &body)
        append(sampleRate, to: &body)
        append(sampleRate * UInt32(channels) * 2, to: &body)
        append(channels * 2, to: &body)
        append(UInt16(16), to: &body)
        for (id, chunk) in extraChunksBeforeData {
            body.append(contentsOf: Array(id.utf8))
            append(UInt32(chunk.count), to: &body)
            body.append(contentsOf: chunk)
            if chunk.count % 2 == 1 { body.append(0) }
        }
        body.append(contentsOf: Array("data".utf8))
        append(UInt32(audio.count), to: &body)
        body.append(contentsOf: audio)
        var data = Data()
        data.append(contentsOf: Array("RIFF".utf8))
        append(UInt32(body.count), to: &data)
        data.append(body)
        return data
    }

    static func append<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        var little = value.littleEndian
        withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
    }
}

@MainActor
final class ResumeStoreEdgeCaseTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("resume-edge-\(UUID().uuidString)")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testFileStoreCreatesMissingNestedDirectories() {
        let url = directory.appendingPathComponent("a/b/c/resume.json")
        let store = FileResumePositionStore(fileURL: url)
        let id = UUID()
        store.save(position: 20, duration: 100, for: id)
        XCTAssertNil(store.lastError)
        XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
    }

    func testOverwritingPositionKeepsLatestValueAfterReload() {
        let url = directory.appendingPathComponent("resume.json")
        let id = UUID()
        let store = FileResumePositionStore(fileURL: url)
        store.save(position: 20, duration: 100, for: id)
        store.save(position: 45, duration: 100, for: id)
        XCTAssertEqual(FileResumePositionStore(fileURL: url).position(for: id), 45)
    }

    func testDeletedPositionStaysDeletedAfterReload() {
        let url = directory.appendingPathComponent("resume.json")
        let id = UUID()
        let store = FileResumePositionStore(fileURL: url)
        store.save(position: 20, duration: 100, for: id)
        store.remove(trackID: id)
        XCTAssertNil(FileResumePositionStore(fileURL: url).position(for: id))
        store.save(position: 30, duration: 100, for: id)
        store.removeAll()
        XCTAssertTrue(FileResumePositionStore(fileURL: url).savedTrackIDs.isEmpty)
    }

    func testFileStoreSkipsInvalidEntriesInJSON() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("mixed.json")
        let valid = UUID()
        let json = "{\"\(valid.uuidString)\": 33, \"not-a-uuid\": 12, \"\(UUID().uuidString)\": -4}"
        try Data(json.utf8).write(to: url)
        let store = FileResumePositionStore(fileURL: url)
        XCTAssertEqual(store.savedTrackIDs, [valid])
        XCTAssertEqual(store.position(for: valid), 33)
    }

    func testFileStoreWithTruncatedJSONStartsEmpty() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("truncated.json")
        try Data("{\"abc\": ".utf8).write(to: url)
        XCTAssertTrue(FileResumePositionStore(fileURL: url).savedTrackIDs.isEmpty)
    }

    func testExactStartThresholdIsStoredAndJustBelowIsNot() {
        let store = InMemoryResumePositionStore(minimumPosition: 5)
        let a = UUID(), b = UUID()
        store.save(position: 5, duration: 100, for: a)
        store.save(position: 4.999, duration: 100, for: b)
        XCTAssertEqual(store.position(for: a), 5)
        XCTAssertNil(store.position(for: b))
    }

    func testExactCompletionThresholdClearsPosition() {
        let store = InMemoryResumePositionStore(completionThreshold: 10)
        let a = UUID(), b = UUID()
        store.save(position: 90, duration: 100, for: a)
        store.save(position: 89.9, duration: 100, for: b)
        XCTAssertNil(store.position(for: a))
        XCTAssertEqual(store.position(for: b), 89.9)
    }

    func testSavingNearEndRemovesPreviouslySavedPosition() {
        let store = InMemoryResumePositionStore()
        let id = UUID()
        store.save(position: 50, duration: 100, for: id)
        store.save(position: 2, duration: 100, for: id)
        XCTAssertNil(store.position(for: id))
    }

    func testSavedTrackIDsAreSortedDeterministically() {
        let store = InMemoryResumePositionStore()
        let ids = (0..<5).map { _ in UUID() }
        for id in ids { store.save(position: 20, duration: 100, for: id) }
        XCTAssertEqual(store.savedTrackIDs, ids.sorted { $0.uuidString < $1.uuidString })
    }

    func testControllerResumeIsSkippedWhenSavedPositionExceedsLoadedDuration() {
        let store = InMemoryResumePositionStore()
        let engine = MockAudioEngine()
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/short.mp3"), duration: 100)
        engine.durationsByURL[track.url] = 30
        store.save(position: 50, duration: 100, for: track.id)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track], currentTrackID: track.id),
            engine: engine,
            resumeStore: store
        )
        controller.loadCurrentTrack()
        XCTAssertEqual(controller.currentTime, 0)
    }

    func testRemovingCurrentTrackFromQueueClearsItsResumePosition() {
        let store = InMemoryResumePositionStore()
        let engine = MockAudioEngine()
        let tracks = ["a", "b"].map { AudioTrack(url: URL(fileURLWithPath: "/lib/\($0).mp3"), duration: 100) }
        let controller = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: tracks[0].id),
            engine: engine,
            resumeStore: store
        )
        controller.play()
        engine.currentTime = 40
        controller.pause()
        XCTAssertEqual(store.position(for: tracks[0].id), 40)
        controller.removeFromQueue(id: tracks[0].id)
        XCTAssertNil(store.position(for: tracks[0].id))
    }

    func testSetPlaylistSavesCurrentPosition() {
        let store = InMemoryResumePositionStore()
        let engine = MockAudioEngine()
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/a.mp3"), duration: 100)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track], currentTrackID: track.id),
            engine: engine,
            resumeStore: store
        )
        controller.play()
        engine.currentTime = 35
        controller.setPlaylist(Playlist())
        XCTAssertEqual(store.position(for: track.id), 35)
    }
}

final class SilenceEdgeCaseTests: XCTestCase {
    func testStereoWAVSilenceIsDetected() throws {
        let data = WAVFixtureBuilder.wav(segments: [(1, 0.5), (1.5, 0), (1, 0.5)], channels: 2)
        let ranges = try SilenceDetector.detectSilence(inWAV: data)
        XCTAssertEqual(ranges.count, 1)
        XCTAssertEqual(ranges[0].start, 1.0, accuracy: 0.06)
        XCTAssertEqual(ranges[0].end, 2.5, accuracy: 0.06)
    }

    func testNonStandardChunksBeforeDataAreSkippedIncludingOddSizedOnes() throws {
        let data = WAVFixtureBuilder.wav(
            segments: [(1, 0.5), (1.5, 0), (1, 0.5)],
            extraChunksBeforeData: [("LIST", Array("INFOabc".utf8)), ("JUNK", [1, 2, 3, 4])]
        )
        let ranges = try SilenceDetector.detectSilence(inWAV: data)
        XCTAssertEqual(ranges.count, 1)
        XCTAssertEqual(ranges[0].start, 1.0, accuracy: 0.06)
    }

    func testTruncatedAndHeaderOnlyWAVThrow() {
        let full = WAVFixtureBuilder.wav(segments: [(1, 0)])
        XCTAssertThrowsError(try SilenceDetector.detectSilence(inWAV: full.prefix(30)))
        XCTAssertThrowsError(try SilenceDetector.detectSilence(inWAV: full.prefix(44).prefix(20)))
        XCTAssertThrowsError(try SilenceDetector.detectSilence(inWAV: Data()))
    }

    func testEmptyAudioFileThrowsEmptyAudio() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("empty-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try WAVFixtureBuilder.wav(segments: []).write(to: url)
        XCTAssertThrowsError(try SilenceDetector.detectSilence(inFileAt: url)) { error in
            XCTAssertEqual(error as? SilenceDetectionError, .emptyAudio)
        }
    }

    func testFullySilentAndFullyAudibleAudio() throws {
        let silent = try SilenceDetector.detectSilence(inWAV: WAVFixtureBuilder.wav(segments: [(3, 0)]))
        XCTAssertEqual(silent, [SilenceRange(start: 0, end: 3)])
        let audible = try SilenceDetector.detectSilence(inWAV: WAVFixtureBuilder.wav(segments: [(3, 0.8)]))
        XCTAssertTrue(audible.isEmpty)
    }

    func testSilenceExactlyAtMinimumDurationIsKept() {
        let samples = ToneWAVFixture.samples(segments: [(1, 0.5), (0.5, 0), (1, 0.5)])
        let ranges = SilenceDetector.detectSilence(samples: samples, sampleRate: 8_000, settings: SilenceDetectionSettings(minimumSilenceDuration: 0.5))
        XCTAssertEqual(ranges.count, 1)
        let stricter = SilenceDetector.detectSilence(samples: samples, sampleRate: 8_000, settings: SilenceDetectionSettings(minimumSilenceDuration: 0.6))
        XCTAssertTrue(stricter.isEmpty)
    }

    func testInvalidWindowDurationFallsBackToDefault() {
        XCTAssertEqual(SilenceDetectionSettings(windowDuration: 0).windowDuration, 0.05)
        XCTAssertEqual(SilenceDetectionSettings(windowDuration: -1).windowDuration, 0.05)
        XCTAssertEqual(SilenceDetectionSettings(minimumSilenceDuration: -2).minimumSilenceDuration, 0)
        XCTAssertEqual(SilenceDetectionSettings(thresholdDBFS: 0).amplitudeThreshold, 1, accuracy: 1e-9)
    }

    func testInvalidSampleRateReturnsNoRanges() {
        XCTAssertTrue(SilenceDetector.detectSilence(samples: [0, 0, 0], sampleRate: 0).isEmpty)
    }

    func testSkipTargetDoesNotRejumpAtSilenceEnd() {
        let ranges = [SilenceRange(start: 1, end: 3)]
        XCTAssertEqual(SilenceSkipper.skipTarget(at: 2, ranges: ranges), 3)
        XCTAssertNil(SilenceSkipper.skipTarget(at: 3, ranges: ranges))
        XCTAssertNil(SilenceSkipper.skipTarget(at: 3.01, ranges: ranges))
    }

    func testMergingKeepsSeparateRangesAndAbsorbsContainedOnes() {
        XCTAssertEqual(
            SilenceSkipper.merged([SilenceRange(start: 0, end: 10), SilenceRange(start: 2, end: 3), SilenceRange(start: 12, end: 13)]),
            [SilenceRange(start: 0, end: 10), SilenceRange(start: 12, end: 13)]
        )
        XCTAssertTrue(SilenceSkipper.merged([]).isEmpty)
    }

    func testContainsExcludesEndBoundary() {
        let range = SilenceRange(start: 1, end: 2)
        XCTAssertTrue(range.contains(1))
        XCTAssertTrue(range.contains(1.999))
        XCTAssertFalse(range.contains(2))
        XCTAssertFalse(range.contains(0.5))
    }
}

@MainActor
final class SilenceSkippingEdgeCaseTests: XCTestCase {
    func testConsecutiveSilenceSkipsAdvanceOnlyOncePerTick() {
        let engine = MockAudioEngine()
        let track = AudioTrack(url: URL(fileURLWithPath: "/missing/none.mp3"), duration: 100)
        let controller = PlaybackController(playlist: Playlist(tracks: [track], currentTrackID: track.id), engine: engine)
        engine.durationsByURL[track.url] = 100
        controller.play()
        controller.setSilenceRanges([SilenceRange(start: 10, end: 20), SilenceRange(start: 30, end: 40)])
        controller.setSilenceSkipping(enabled: true)
        engine.currentTime = 15
        XCTAssertTrue(controller.skipSilenceIfNeeded())
        XCTAssertEqual(controller.currentTime, 20)
        XCTAssertFalse(controller.skipSilenceIfNeeded())
        engine.currentTime = 35
        XCTAssertTrue(controller.skipSilenceIfNeeded())
        XCTAssertEqual(controller.currentTime, 40)
    }

    func testDisablingSkippingStopsJumps() {
        let engine = MockAudioEngine()
        let track = AudioTrack(url: URL(fileURLWithPath: "/missing/none.mp3"), duration: 100)
        let controller = PlaybackController(playlist: Playlist(tracks: [track], currentTrackID: track.id), engine: engine)
        controller.play()
        controller.setSilenceRanges([SilenceRange(start: 10, end: 20)])
        controller.setSilenceSkipping(enabled: true)
        controller.setSilenceSkipping(enabled: false)
        engine.currentTime = 15
        XCTAssertFalse(controller.skipSilenceIfNeeded())
        XCTAssertEqual(controller.currentTime, 15)
    }

    func testFailedTrackLoadLeavesNoSilenceRanges() {
        let engine = MockAudioEngine()
        let track = AudioTrack(url: URL(fileURLWithPath: "/missing/none.mp3"), duration: 100)
        engine.errorsByURL[track.url] = .fileNotFound
        let controller = PlaybackController(playlist: Playlist(tracks: [track], currentTrackID: track.id), engine: engine)
        controller.loadCurrentTrack()
        XCTAssertEqual(controller.state, .failed(.fileNotFound))
        XCTAssertTrue(controller.silenceRanges.isEmpty)
    }
}

final class SleepTimerEdgeCaseTests: XCTestCase {
    func testRestartingTimerReplacesPreviousSchedule() {
        var timer = SleepTimer()
        timer.start(duration: 60)
        timer.advance(by: 30)
        timer.start(minutes: 2)
        XCTAssertEqual(timer.remaining, 120)
        XCTAssertEqual(timer.mode, .countdown)
    }

    func testSwitchingFromEndOfTrackToCountdownResetsMode() {
        var timer = SleepTimer()
        timer.startAtEndOfTrack()
        timer.start(duration: 30)
        XCTAssertEqual(timer.mode, .countdown)
        XCTAssertFalse(timer.trackDidFinish())
        XCTAssertTrue(timer.isActive)
    }

    func testExtendAndAdvanceAfterExpirationAreIgnored() {
        var timer = SleepTimer()
        timer.start(duration: 5)
        timer.advance(by: 5)
        XCTAssertFalse(timer.extend(by: 10))
        XCTAssertFalse(timer.advance(by: 1))
        XCTAssertEqual(timer.state, .expired)
    }

    func testEndOfTrackModeCannotBeExtended() {
        var timer = SleepTimer()
        timer.startAtEndOfTrack()
        XCTAssertFalse(timer.extend(by: 10))
    }

    func testAcknowledgeWithoutExpirationKeepsRunning() {
        var timer = SleepTimer()
        timer.start(duration: 10)
        timer.acknowledgeExpiration()
        XCTAssertTrue(timer.isActive)
    }

    func testInfiniteExtensionIsIgnored() {
        var timer = SleepTimer()
        timer.start(duration: 10)
        XCTAssertFalse(timer.extend(by: .infinity))
        XCTAssertEqual(timer.remaining, 10)
    }
}

@MainActor
final class SleepTimerControllerEdgeCaseTests: XCTestCase {
    private func makeController(store: InMemoryResumePositionStore? = nil) -> (PlaybackController, MockAudioEngine, AudioTrack) {
        let engine = MockAudioEngine()
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/a.mp3"), duration: 100)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track], currentTrackID: track.id),
            engine: engine,
            resumeStore: store
        )
        return (controller, engine, track)
    }

    func testExpirySavesResumePosition() {
        let store = InMemoryResumePositionStore()
        let (controller, engine, track) = makeController(store: store)
        controller.play()
        engine.currentTime = 45
        controller.startSleepTimer(duration: 1)
        XCTAssertTrue(controller.advanceSleepTimer(by: 1))
        XCTAssertEqual(store.position(for: track.id), 45)
    }

    func testExpiryWhileIdleDoesNotChangeState() {
        let (controller, _, _) = makeController()
        controller.startSleepTimer(duration: 1)
        XCTAssertTrue(controller.advanceSleepTimer(by: 1))
        XCTAssertEqual(controller.state, .idle)
    }

    func testExpiryWhileStoppedKeepsStopped() {
        let (controller, _, _) = makeController()
        controller.play()
        controller.stop()
        controller.startSleepTimer(duration: 1)
        controller.advanceSleepTimer(by: 1)
        XCTAssertEqual(controller.state, .stopped)
    }

    func testEndOfTrackTimerSurvivesPauseAndResumeBeforeFinish() {
        let (controller, _, _) = makeController()
        controller.play()
        controller.startSleepTimerAtEndOfTrack()
        controller.pause()
        controller.play()
        XCTAssertTrue(controller.sleepTimer.isActive)
        controller.trackDidFinish()
        XCTAssertEqual(controller.state, .stopped)
        XCTAssertFalse(controller.sleepTimer.isActive)
    }

    func testFinishWithoutEndOfTrackTimerKeepsCountdownRunning() {
        let (controller, _, _) = makeController()
        controller.play()
        controller.startSleepTimer(duration: 100)
        controller.trackDidFinish()
        XCTAssertTrue(controller.sleepTimer.isActive)
        XCTAssertEqual(controller.sleepTimer.remaining, 100)
    }
}
