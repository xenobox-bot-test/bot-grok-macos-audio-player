import AVFoundation
import XCTest
@testable import AudioPlayerCore

@MainActor
final class AVFoundationAudioEngineEdgeCaseTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("engine-edge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func writeSilentWAV(seconds: TimeInterval = 1.0, name: String = "silence", ext: String = "wav") throws -> URL {
        let url = directory.appendingPathComponent(name).appendingPathExtension(ext)
        try SilentWAV.data(duration: seconds).write(to: url)
        return url
    }

    func testZeroByteWAVThrowsCannotDecode() throws {
        let url = directory.appendingPathComponent("empty.wav")
        try Data().write(to: url)
        let engine = AVFoundationAudioEngine()
        XCTAssertThrowsError(try engine.load(url: url)) { error in
            XCTAssertEqual(error as? AudioEngineError, .cannotDecode)
        }
        XCTAssertFalse(engine.isLoaded)
    }

    func testTruncatedWAVHeaderThrowsCannotDecode() throws {
        let url = directory.appendingPathComponent("truncated.wav")
        try SilentWAV.data(duration: 1.0).prefix(20).write(to: url)
        let engine = AVFoundationAudioEngine()
        XCTAssertThrowsError(try engine.load(url: url)) { error in
            XCTAssertEqual(error as? AudioEngineError, .cannotDecode)
        }
    }

    func testDirectoryWithoutAudioExtensionThrowsUnsupportedFormat() {
        let engine = AVFoundationAudioEngine()
        XCTAssertThrowsError(try engine.load(url: directory)) { error in
            XCTAssertEqual(error as? AudioEngineError, .unsupportedFormat)
        }
    }

    func testDirectoryNamedLikeWAVThrowsCannotDecode() throws {
        let url = directory.appendingPathComponent("folder.wav")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let engine = AVFoundationAudioEngine()
        XCTAssertThrowsError(try engine.load(url: url)) { error in
            XCTAssertEqual(error as? AudioEngineError, .cannotDecode)
        }
    }

    func testUppercaseExtensionIsAccepted() throws {
        let engine = AVFoundationAudioEngine()
        try engine.load(url: try writeSilentWAV(name: "upper", ext: "WAV"))
        XCTAssertTrue(engine.isLoaded)
    }

    func testRepeatedLoadAndUnloadCycles() throws {
        let engine = AVFoundationAudioEngine()
        let short = try writeSilentWAV(seconds: 1.0, name: "short")
        let long = try writeSilentWAV(seconds: 3.0, name: "long")
        for _ in 0..<3 {
            try engine.load(url: short)
            XCTAssertEqual(engine.duration, 1.0, accuracy: 0.05)
            try engine.load(url: long)
            XCTAssertEqual(engine.duration, 3.0, accuracy: 0.05)
            engine.unload()
            XCTAssertFalse(engine.isLoaded)
        }
        engine.unload()
        XCTAssertFalse(engine.isLoaded)
    }

    func testLoadingNewTrackResetsPositionAndKeepsRate() throws {
        let engine = AVFoundationAudioEngine()
        try engine.load(url: try writeSilentWAV(seconds: 3.0, name: "first"))
        engine.currentTime = 2.0
        engine.rate = 1.5
        try engine.load(url: try writeSilentWAV(seconds: 2.0, name: "second"))
        XCTAssertEqual(engine.currentTime, 0, accuracy: 0.01)
        XCTAssertEqual(engine.duration, 2.0, accuracy: 0.05)
        XCTAssertEqual(engine.rate, 1.5, accuracy: 0.001)
    }

    func testSeekAndRateBeforeLoadAreIgnoredSafely() {
        let engine = AVFoundationAudioEngine()
        engine.currentTime = 5
        XCTAssertEqual(engine.currentTime, 0)
        engine.pause()
        engine.stop()
        XCTAssertFalse(engine.play())
        XCTAssertFalse(engine.isPlaying)
    }

    func testNonFiniteSeekIsClampedToBounds() throws {
        let engine = AVFoundationAudioEngine()
        try engine.load(url: try writeSilentWAV(seconds: 2.0))
        engine.currentTime = .infinity
        XCTAssertEqual(engine.currentTime, engine.duration, accuracy: 0.05)
        engine.currentTime = .nan
        XCTAssertEqual(engine.currentTime, 0, accuracy: 0.01)
    }

    func testStereoWAVReportsCorrectDuration() throws {
        let url = directory.appendingPathComponent("stereo.wav")
        try SilentWAV.data(duration: 1.5, sampleRate: 44_100, channels: 2).write(to: url)
        let engine = AVFoundationAudioEngine()
        try engine.load(url: url)
        XCTAssertEqual(engine.duration, 1.5, accuracy: 0.05)
    }

    func testFinishDelegateCallbackMarksFinishedAndInvokesHandler() throws {
        let url = try writeSilentWAV()
        let engine = AVFoundationAudioEngine()
        try engine.load(url: url)
        let finished = expectation(description: "finish handler called")
        engine.onFinish = { finished.fulfill() }
        engine.audioPlayerDidFinishPlaying(try AVAudioPlayer(contentsOf: url), successfully: true)
        wait(for: [finished], timeout: 5)
        XCTAssertTrue(engine.didFinishPlaying)
    }

    func testLoadingAgainClearsFinishedFlag() throws {
        let url = try writeSilentWAV()
        let engine = AVFoundationAudioEngine()
        try engine.load(url: url)
        let finished = expectation(description: "finish handler called")
        engine.onFinish = { finished.fulfill() }
        engine.audioPlayerDidFinishPlaying(try AVAudioPlayer(contentsOf: url), successfully: true)
        wait(for: [finished], timeout: 5)
        engine.onFinish = nil
        try engine.load(url: url)
        XCTAssertFalse(engine.didFinishPlaying)
    }

    func testControllerMovesThroughQueueOfRealFiles() throws {
        let first = AudioTrack(url: try writeSilentWAV(seconds: 1.0, name: "one"))
        let second = AudioTrack(url: try writeSilentWAV(seconds: 2.0, name: "two"))
        let controller = PlaybackController(
            playlist: Playlist(tracks: [first, second], currentTrackID: first.id),
            engine: AVFoundationAudioEngine()
        )
        controller.setRate(1.5)
        controller.play()
        XCTAssertEqual(controller.next(), .moved(second))
        XCTAssertEqual(controller.duration, 2.0, accuracy: 0.05)
        XCTAssertEqual(controller.rate.value, 1.5)
        XCTAssertEqual(controller.next(), .reachedBoundary)
        XCTAssertEqual(controller.previous(), .moved(first))
        XCTAssertEqual(controller.duration, 1.0, accuracy: 0.05)
        controller.trackDidFinish()
        XCTAssertEqual(controller.state, .stopped)
    }

    func testControllerReportsCorruptAndUnsupportedRealFiles() throws {
        let corruptURL = directory.appendingPathComponent("corrupt.wav")
        try Data(count: 0).write(to: corruptURL)
        let textURL = directory.appendingPathComponent("readme.md")
        try Data("text".utf8).write(to: textURL)
        let corrupt = AudioTrack(url: corruptURL)
        let text = AudioTrack(url: textURL)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [corrupt, text], currentTrackID: corrupt.id),
            engine: AVFoundationAudioEngine()
        )
        XCTAssertFalse(controller.loadCurrentTrack())
        XCTAssertEqual(controller.state, .failed(.corruptedFile))
        XCTAssertEqual(controller.next(), .failed(.unsupportedFormat))
        XCTAssertEqual(controller.state, .failed(.unsupportedFormat))
    }
}
