import AVFoundation
import XCTest
@testable import AudioPlayerCore

@MainActor
final class PlaybackStopCountTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("stop-count-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testStopAndFinishIncreaseStopCountWhilePauseDoesNot() {
        let engine = MockAudioEngine()
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/a.mp3"), duration: 100)
        let controller = PlaybackController(playlist: Playlist(tracks: [track], currentTrackID: track.id), engine: engine)
        XCTAssertEqual(controller.playbackStopCount, 0)
        controller.play()
        controller.pause()
        XCTAssertEqual(controller.playbackStopCount, 0)
        controller.play()
        controller.stop()
        XCTAssertEqual(controller.playbackStopCount, 1)
        controller.play()
        controller.trackDidFinish()
        XCTAssertEqual(controller.playbackStopCount, 2)
        XCTAssertEqual(controller.state, .stopped)
        controller.trackDidFinish()
        XCTAssertEqual(controller.playbackStopCount, 2)
    }

    func testRealEngineFinishCallbackStopsController() async throws {
        let url = directory.appendingPathComponent("short.wav")
        try SilentWAV.data(duration: 0.3).write(to: url)
        let track = AudioTrack(url: url, duration: 0.3)
        let engine = AVFoundationAudioEngine()
        let controller = PlaybackController(playlist: Playlist(tracks: [track], currentTrackID: track.id), engine: engine)
        XCTAssertTrue(controller.load(trackID: track.id))
        controller.play()
        XCTAssertEqual(controller.state, .playing)
        engine.audioPlayerDidFinishPlaying(try AVAudioPlayer(contentsOf: url), successfully: true)
        let deadline = Date().addingTimeInterval(5)
        while controller.state != .stopped, Date() < deadline {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTAssertEqual(controller.state, .stopped)
        XCTAssertEqual(controller.playbackStopCount, 1)
        XCTAssertTrue(engine.didFinishPlaying)
    }
}
