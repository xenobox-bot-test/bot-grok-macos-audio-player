import AVFoundation
import XCTest
@testable import AudioPlayerCore

enum ToneWAVFixture {
    static func samples(segments: [(seconds: Double, amplitude: Float)], sampleRate: Double = 8_000) -> [Float] {
        var result: [Float] = []
        for segment in segments {
            let count = Int(segment.seconds * sampleRate)
            for index in 0..<count {
                let phase = 2 * Double.pi * 440 * Double(index) / sampleRate
                result.append(segment.amplitude * Float(sin(phase)))
            }
        }
        return result
    }

    static func data(segments: [(seconds: Double, amplitude: Float)], sampleRate: UInt32 = 8_000) -> Data {
        let pcm = samples(segments: segments, sampleRate: Double(sampleRate))
        var data = Data()
        let dataSize = UInt32(pcm.count * 2)
        data.append(contentsOf: Array("RIFF".utf8))
        append(36 + dataSize, to: &data)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        append(UInt32(16), to: &data)
        append(UInt16(1), to: &data)
        append(UInt16(1), to: &data)
        append(sampleRate, to: &data)
        append(sampleRate * 2, to: &data)
        append(UInt16(2), to: &data)
        append(UInt16(16), to: &data)
        data.append(contentsOf: Array("data".utf8))
        append(dataSize, to: &data)
        for sample in pcm {
            let value = Int16(max(-1, min(0.999, sample)) * 32767)
            append(UInt16(bitPattern: value), to: &data)
        }
        return data
    }

    static func append<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        var little = value.littleEndian
        withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
    }
}

final class SilenceDetectionTests: XCTestCase {
    private let mixed: [(seconds: Double, amplitude: Float)] = [
        (1.0, 0.5),
        (2.0, 0.0),
        (1.0, 0.5),
        (0.2, 0.0),
        (1.0, 0.5)
    ]

    func testDetectsSilentSegmentBetweenTones() {
        let ranges = SilenceDetector.detectSilence(samples: ToneWAVFixture.samples(segments: mixed), sampleRate: 8_000)
        XCTAssertEqual(ranges.count, 1)
        XCTAssertEqual(ranges[0].start, 1.0, accuracy: 0.06)
        XCTAssertEqual(ranges[0].end, 3.0, accuracy: 0.06)
    }

    func testDetectsSilenceFromWAVData() throws {
        let ranges = try SilenceDetector.detectSilence(inWAV: ToneWAVFixture.data(segments: mixed))
        XCTAssertEqual(ranges.count, 1)
        XCTAssertEqual(ranges[0].start, 1.0, accuracy: 0.06)
        XCTAssertEqual(ranges[0].end, 3.0, accuracy: 0.06)
    }

    func testDetectsSilenceFromAudioFileIncludingTrailingSilence() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("silence-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try ToneWAVFixture.data(segments: [(1.0, 0.5), (1.5, 0.0)]).write(to: url)
        let ranges = try SilenceDetector.detectSilence(inFileAt: url)
        XCTAssertEqual(ranges.count, 1)
        XCTAssertEqual(ranges[0].start, 1.0, accuracy: 0.06)
        XCTAssertEqual(ranges[0].end, 2.5, accuracy: 0.06)
    }

    func testUnreadableFileThrows() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("bad-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("nope".utf8).write(to: url)
        XCTAssertThrowsError(try SilenceDetector.detectSilence(inFileAt: url))
        XCTAssertThrowsError(try SilenceDetector.detectSilence(inWAV: Data("nope".utf8)))
    }

    func testShortSilenceBelowMinimumDurationIsIgnored() {
        let ranges = SilenceDetector.detectSilence(
            samples: ToneWAVFixture.samples(segments: mixed),
            sampleRate: 8_000,
            settings: SilenceDetectionSettings(minimumSilenceDuration: 0.5)
        )
        XCTAssertFalse(ranges.contains { $0.start > 3.5 })
        let permissive = SilenceDetector.detectSilence(
            samples: ToneWAVFixture.samples(segments: mixed),
            sampleRate: 8_000,
            settings: SilenceDetectionSettings(minimumSilenceDuration: 0.1)
        )
        XCTAssertEqual(permissive.count, 2)
    }

    func testThresholdDecidesWhetherQuietToneCountsAsSilence() {
        let quiet = ToneWAVFixture.samples(segments: [(1.0, 0.5), (1.0, 0.005), (1.0, 0.5)])
        let strict = SilenceDetector.detectSilence(samples: quiet, sampleRate: 8_000, settings: SilenceDetectionSettings(thresholdDBFS: -60))
        XCTAssertTrue(strict.isEmpty)
        let loose = SilenceDetector.detectSilence(samples: quiet, sampleRate: 8_000, settings: SilenceDetectionSettings(thresholdDBFS: -30))
        XCTAssertEqual(loose.count, 1)
    }

    func testFullySilentAudioIsOneRangeAndToneOnlyHasNone() {
        let silent = SilenceDetector.detectSilence(samples: ToneWAVFixture.samples(segments: [(2.0, 0.0)]), sampleRate: 8_000)
        XCTAssertEqual(silent, [SilenceRange(start: 0, end: 2.0)])
        let tone = SilenceDetector.detectSilence(samples: ToneWAVFixture.samples(segments: [(2.0, 0.5)]), sampleRate: 8_000)
        XCTAssertTrue(tone.isEmpty)
        XCTAssertTrue(SilenceDetector.detectSilence(samples: [], sampleRate: 8_000).isEmpty)
    }

    func testLeadingSilenceIsDetectedFromZero() {
        let ranges = SilenceDetector.detectSilence(
            samples: ToneWAVFixture.samples(segments: [(1.0, 0.0), (1.0, 0.5)]),
            sampleRate: 8_000
        )
        XCTAssertEqual(ranges.count, 1)
        XCTAssertEqual(ranges[0].start, 0)
        XCTAssertEqual(ranges[0].end, 1.0, accuracy: 0.06)
    }

    func testSkipTargetIsEndOfContainingRange() {
        let ranges = [SilenceRange(start: 1, end: 3), SilenceRange(start: 5, end: 6)]
        XCTAssertEqual(SilenceSkipper.skipTarget(at: 1, ranges: ranges), 3)
        XCTAssertEqual(SilenceSkipper.skipTarget(at: 2.9, ranges: ranges), 3)
        XCTAssertNil(SilenceSkipper.skipTarget(at: 3, ranges: ranges))
        XCTAssertNil(SilenceSkipper.skipTarget(at: 0.5, ranges: ranges))
        XCTAssertEqual(SilenceSkipper.skipTarget(at: 5.5, ranges: ranges), 6)
    }

    func testMergingOverlappingAndAdjacentRanges() {
        let merged = SilenceSkipper.merged([
            SilenceRange(start: 5, end: 6),
            SilenceRange(start: 1, end: 3),
            SilenceRange(start: 2, end: 4),
            SilenceRange(start: 6, end: 7)
        ])
        XCTAssertEqual(merged, [SilenceRange(start: 1, end: 4), SilenceRange(start: 5, end: 7)])
    }

    func testRangeNormalizesInvalidBounds() {
        XCTAssertEqual(SilenceRange(start: -1, end: 2).start, 0)
        XCTAssertEqual(SilenceRange(start: 5, end: 3).end, 5)
        XCTAssertEqual(SilenceRange(start: 1, end: 3).duration, 2)
    }
}

@MainActor
final class SilenceSkippingControllerTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("skip-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeController(engine: MockAudioEngine, segments: [(seconds: Double, amplitude: Float)]) throws -> (PlaybackController, AudioTrack) {
        let url = directory.appendingPathComponent("fixture-\(UUID().uuidString).wav")
        try ToneWAVFixture.data(segments: segments).write(to: url)
        let track = AudioTrack(url: url, duration: 5)
        engine.durationsByURL[url] = 5.2
        return (PlaybackController(playlist: Playlist(tracks: [track], currentTrackID: track.id), engine: engine), track)
    }

    func testLoadingTrackAnalyzesSilenceRanges() throws {
        let engine = MockAudioEngine()
        let (controller, _) = try makeController(engine: engine, segments: [(1, 0.5), (2, 0), (1, 0.5), (0.2, 0), (1, 0.5)])
        controller.loadCurrentTrack()
        XCTAssertEqual(controller.silenceRanges.count, 1)
        XCTAssertEqual(controller.silenceRanges[0].start, 1.0, accuracy: 0.06)
    }

    func testSkipDoesNothingWhenDisabled() throws {
        let engine = MockAudioEngine()
        let (controller, _) = try makeController(engine: engine, segments: [(1, 0.5), (2, 0), (1, 0.5)])
        controller.play()
        engine.currentTime = 1.5
        XCTAssertFalse(controller.skipSilenceIfNeeded())
        XCTAssertEqual(controller.currentTime, 1.5)
    }

    func testEnablingSkippingJumpsToEndOfCurrentSilence() throws {
        let engine = MockAudioEngine()
        let (controller, _) = try makeController(engine: engine, segments: [(1, 0.5), (2, 0), (1, 0.5)])
        controller.play()
        engine.currentTime = 1.5
        controller.setSilenceSkipping(enabled: true)
        XCTAssertTrue(controller.isSilenceSkippingEnabled)
        XCTAssertEqual(controller.currentTime, 3.0, accuracy: 0.06)
    }

    func testTickSkipsSilenceOnlyWhilePlaying() throws {
        let engine = MockAudioEngine()
        let (controller, _) = try makeController(engine: engine, segments: [(1, 0.5), (2, 0), (1, 0.5)])
        controller.setSilenceSkipping(enabled: true)
        controller.loadCurrentTrack()
        engine.currentTime = 2.0
        controller.tick(elapsed: 0.5)
        XCTAssertEqual(controller.currentTime, 2.0)
        controller.play()
        engine.currentTime = 2.0
        controller.tick(elapsed: 0.5)
        XCTAssertEqual(controller.currentTime, 3.0, accuracy: 0.06)
    }

    func testTimeOutsideSilenceIsNotMoved() throws {
        let engine = MockAudioEngine()
        let (controller, _) = try makeController(engine: engine, segments: [(1, 0.5), (2, 0), (1, 0.5)])
        controller.setSilenceSkipping(enabled: true)
        controller.play()
        engine.currentTime = 0.5
        XCTAssertFalse(controller.skipSilenceIfNeeded())
        XCTAssertEqual(controller.currentTime, 0.5)
    }

    func testTrailingSilenceFinishesTrack() throws {
        let engine = MockAudioEngine()
        let (controller, _) = try makeController(engine: engine, segments: [(1, 0.5), (4.2, 0)])
        controller.setSilenceSkipping(enabled: true)
        controller.play()
        engine.currentTime = 1.5
        XCTAssertTrue(controller.skipSilenceIfNeeded())
        XCTAssertEqual(controller.state, .stopped)
    }

    func testManuallyProvidedRangesAreMerged() {
        let controller = PlaybackController(engine: MockAudioEngine())
        controller.setSilenceRanges([SilenceRange(start: 2, end: 3), SilenceRange(start: 1, end: 2.5)])
        XCTAssertEqual(controller.silenceRanges, [SilenceRange(start: 1, end: 3)])
    }
}
