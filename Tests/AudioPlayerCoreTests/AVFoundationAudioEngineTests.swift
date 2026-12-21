import AVFoundation
import XCTest
@testable import AudioPlayerCore

@MainActor
final class AVFoundationAudioEngineTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("engine-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func writeSilentWAV(seconds: TimeInterval = 1.0, name: String = "silence") throws -> URL {
        let url = directory.appendingPathComponent(name).appendingPathExtension("wav")
        try SilentWAV.data(duration: seconds).write(to: url)
        return url
    }

    func testSilentWAVHeaderDescribesOneSecondOfPCM() {
        let data = SilentWAV.data(duration: 1.0, sampleRate: 8_000)
        XCTAssertEqual(data.count, 44 + 8_000 * 2)
        XCTAssertEqual(String(decoding: data[0..<4], as: UTF8.self), "RIFF")
        XCTAssertEqual(String(decoding: data[8..<12], as: UTF8.self), "WAVE")
    }

    func testLoadsGeneratedWAVAndReportsDuration() throws {
        let engine = AVFoundationAudioEngine()
        XCTAssertFalse(engine.isLoaded)
        try engine.load(url: try writeSilentWAV(seconds: 1.0))
        XCTAssertTrue(engine.isLoaded)
        XCTAssertEqual(engine.duration, 1.0, accuracy: 0.05)
        XCTAssertEqual(engine.currentTime, 0, accuracy: 0.01)
        XCTAssertFalse(engine.isPlaying)
    }

    func testSeekSetsCurrentTimeAndClampsToBounds() throws {
        let engine = AVFoundationAudioEngine()
        try engine.load(url: try writeSilentWAV(seconds: 2.0))
        engine.currentTime = 1.25
        XCTAssertEqual(engine.currentTime, 1.25, accuracy: 0.05)
        engine.currentTime = 10
        XCTAssertEqual(engine.currentTime, engine.duration, accuracy: 0.05)
        engine.currentTime = -3
        XCTAssertEqual(engine.currentTime, 0, accuracy: 0.01)
    }

    func testRateIsClampedToSupportedRange() throws {
        let engine = AVFoundationAudioEngine()
        try engine.load(url: try writeSilentWAV())
        engine.rate = 1.5
        XCTAssertEqual(engine.rate, 1.5, accuracy: 0.001)
        engine.rate = 3.0
        XCTAssertEqual(engine.rate, 2.0, accuracy: 0.001)
        engine.rate = 0.1
        XCTAssertEqual(engine.rate, 0.5, accuracy: 0.001)
    }

    func testRateChosenBeforeLoadIsAppliedOnLoad() throws {
        let engine = AVFoundationAudioEngine()
        engine.rate = 1.25
        try engine.load(url: try writeSilentWAV())
        XCTAssertEqual(engine.rate, 1.25, accuracy: 0.001)
    }

    func testPlayPauseAndStopDoNotThrowOnHeadlessRunner() throws {
        let engine = AVFoundationAudioEngine()
        try engine.load(url: try writeSilentWAV(seconds: 2.0))
        engine.play()
        engine.pause()
        XCTAssertFalse(engine.isPlaying)
        engine.currentTime = 1.0
        engine.stop()
        XCTAssertFalse(engine.isPlaying)
        XCTAssertEqual(engine.currentTime, 0, accuracy: 0.01)
        XCTAssertTrue(engine.isLoaded)
    }

    func testUnloadClearsPlayer() throws {
        let engine = AVFoundationAudioEngine()
        try engine.load(url: try writeSilentWAV())
        engine.unload()
        XCTAssertFalse(engine.isLoaded)
        XCTAssertEqual(engine.duration, 0)
        XCTAssertFalse(engine.play())
    }

    func testMissingFileThrowsFileNotFound() {
        let engine = AVFoundationAudioEngine()
        XCTAssertThrowsError(try engine.load(url: directory.appendingPathComponent("missing.wav"))) { error in
            XCTAssertEqual(error as? AudioEngineError, .fileNotFound)
        }
    }

    func testUnsupportedExtensionThrowsUnsupportedFormat() throws {
        let url = directory.appendingPathComponent("notes.txt")
        try Data("hello".utf8).write(to: url)
        let engine = AVFoundationAudioEngine()
        XCTAssertThrowsError(try engine.load(url: url)) { error in
            XCTAssertEqual(error as? AudioEngineError, .unsupportedFormat)
        }
    }

    func testGarbageWAVThrowsCannotDecode() throws {
        let url = directory.appendingPathComponent("broken.wav")
        try Data(repeating: 0x41, count: 256).write(to: url)
        let engine = AVFoundationAudioEngine()
        XCTAssertThrowsError(try engine.load(url: url)) { error in
            XCTAssertEqual(error as? AudioEngineError, .cannotDecode)
        }
        XCTAssertFalse(engine.isLoaded)
    }

    func testFailedLoadKeepsPreviouslyLoadedTrack() throws {
        let engine = AVFoundationAudioEngine()
        try engine.load(url: try writeSilentWAV(seconds: 2.0))
        XCTAssertThrowsError(try engine.load(url: directory.appendingPathComponent("missing.wav")))
        XCTAssertTrue(engine.isLoaded)
        XCTAssertEqual(engine.duration, 2.0, accuracy: 0.05)
    }

    func testControllerDrivesRealEngineThroughLoadSeekRateAndStop() throws {
        let url = try writeSilentWAV(seconds: 2.0)
        let track = AudioTrack(url: url)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track], currentTrackID: track.id),
            engine: AVFoundationAudioEngine()
        )
        XCTAssertTrue(controller.loadCurrentTrack())
        XCTAssertEqual(controller.state, .paused)
        XCTAssertEqual(controller.duration, 2.0, accuracy: 0.05)
        controller.play()
        controller.setRate(1.5)
        XCTAssertEqual(controller.rate.value, 1.5)
        XCTAssertTrue(controller.seek(to: 0.75))
        XCTAssertEqual(controller.currentTime, 0.75, accuracy: 0.05)
        controller.pause()
        XCTAssertEqual(controller.state, .paused)
        XCTAssertTrue(controller.stop())
        XCTAssertEqual(controller.state, .stopped)
        XCTAssertEqual(controller.currentTime, 0, accuracy: 0.01)
    }

    func testControllerReportsMissingFileFromRealEngine() {
        let track = AudioTrack(url: directory.appendingPathComponent("gone.m4a"))
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track], currentTrackID: track.id),
            engine: AVFoundationAudioEngine()
        )
        XCTAssertFalse(controller.loadCurrentTrack())
        XCTAssertEqual(controller.state, .failed(.fileNotFound))
    }
}
