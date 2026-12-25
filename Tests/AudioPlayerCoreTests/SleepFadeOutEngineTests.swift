import AVFoundation
import XCTest
@testable import AudioPlayerCore

@MainActor
final class SleepFadeOutEngineTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("sleep-fade-engine-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func writeTrack(_ name: String, seconds: TimeInterval) throws -> AudioTrack {
        let url = directory.appendingPathComponent(name).appendingPathExtension("wav")
        try SilentWAV.data(duration: seconds).write(to: url)
        return AudioTrack(url: url, title: name, duration: seconds)
    }

    func testOutputVolumeDoesNotReplaceSelectedVolumeForNextLoad() throws {
        let engine = AVFoundationAudioEngine()
        let first = try writeTrack("first", seconds: 30)
        let second = try writeTrack("second", seconds: 30)
        try engine.load(url: first.url)
        engine.volume = 0.8
        engine.setOutputVolume(0.2)
        XCTAssertEqual(engine.volume, 0.2, accuracy: 0.001)
        try engine.load(url: second.url)
        XCTAssertEqual(engine.volume, 0.8, accuracy: 0.001)
    }

    func testFadeKeepsUserVolumeForTrackLoadedAfterSleepStop() throws {
        let first = try writeTrack("one", seconds: 60)
        let second = try writeTrack("two", seconds: 60)
        let engine = AVFoundationAudioEngine()
        let controller = PlaybackController(
            playlist: Playlist(tracks: [first, second], currentTrackID: first.id),
            engine: engine
        )
        controller.analyzesSilenceOnLoad = false
        controller.setVolume(0.8)
        controller.play()
        controller.setSleepFadeOut(enabled: true)
        controller.startSleepTimer(duration: 4)
        XCTAssertEqual(engine.volume, 0.32, accuracy: 0.01)
        XCTAssertTrue(controller.advanceSleepTimer(by: 4))
        XCTAssertEqual(engine.volume, 0.8, accuracy: 0.01)
        XCTAssertEqual(controller.next(), .moved(second))
        XCTAssertEqual(engine.volume, 0.8, accuracy: 0.01)
    }
}
