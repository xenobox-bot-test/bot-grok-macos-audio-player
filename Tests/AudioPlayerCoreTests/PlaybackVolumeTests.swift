import AVFoundation
import XCTest
@testable import AudioPlayerCore

@MainActor
final class PlaybackVolumeTests: XCTestCase {
    private var directory: URL!
    private var engine: MockAudioEngine!
    private var tracks: [AudioTrack] = []

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("volume-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        engine = MockAudioEngine()
        tracks = ["a", "b"].map { AudioTrack(url: URL(fileURLWithPath: "/lib/\($0).mp3"), duration: 100) }
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeController() -> PlaybackController {
        PlaybackController(playlist: Playlist(tracks: tracks, currentTrackID: tracks[0].id), engine: engine)
    }

    private func writeSilentWAV(name: String) throws -> URL {
        let url = directory.appendingPathComponent(name).appendingPathExtension("wav")
        try SilentWAV.data(duration: 1.0).write(to: url)
        return url
    }

    func testVolumeStartsAtFullLevelAndUnmuted() {
        let controller = makeController()
        XCTAssertEqual(controller.volume, 1)
        XCTAssertFalse(controller.isMuted)
        XCTAssertEqual(controller.effectiveVolume, 1)
    }

    func testSetVolumeClampsToZeroThroughOneAndRejectsNonFiniteValues() {
        let controller = makeController()
        controller.setVolume(0.4)
        XCTAssertEqual(controller.volume, 0.4, accuracy: 0.0001)
        XCTAssertEqual(engine.volume, 0.4, accuracy: 0.0001)
        controller.setVolume(3)
        XCTAssertEqual(controller.volume, 1)
        controller.setVolume(-2)
        XCTAssertEqual(controller.volume, 0)
        controller.setVolume(.nan)
        XCTAssertEqual(controller.volume, 1)
        controller.setVolume(.infinity)
        XCTAssertEqual(controller.volume, 1)
    }

    func testMuteSilencesEngineAndUnmuteRestoresChosenVolume() {
        let controller = makeController()
        controller.setVolume(0.6)
        controller.setMuted(true)
        XCTAssertTrue(controller.isMuted)
        XCTAssertEqual(controller.volume, 0.6, accuracy: 0.0001)
        XCTAssertEqual(controller.effectiveVolume, 0)
        XCTAssertEqual(engine.volume, 0)
        controller.toggleMute()
        XCTAssertFalse(controller.isMuted)
        XCTAssertEqual(engine.volume, 0.6, accuracy: 0.0001)
    }

    func testChangingVolumeWhileMutedKeepsMuteUntilAdjusted() {
        let controller = makeController()
        controller.setMuted(true)
        controller.setVolume(0.3)
        XCTAssertTrue(controller.isMuted)
        XCTAssertEqual(engine.volume, 0)
        XCTAssertTrue(controller.adjustVolume(by: 0.05))
        XCTAssertFalse(controller.isMuted)
        XCTAssertEqual(controller.volume, 0.35, accuracy: 0.0001)
        XCTAssertEqual(engine.volume, 0.35, accuracy: 0.0001)
    }

    func testAdjustVolumeStepsAndStopsAtBounds() {
        let controller = makeController()
        controller.setVolume(0.5)
        XCTAssertTrue(controller.adjustVolume(by: PlaybackVolume.step))
        XCTAssertEqual(controller.volume, 0.55, accuracy: 0.0001)
        XCTAssertTrue(controller.adjustVolume(by: -PlaybackVolume.step))
        XCTAssertEqual(controller.volume, 0.5, accuracy: 0.0001)
        controller.setVolume(1)
        XCTAssertFalse(controller.adjustVolume(by: PlaybackVolume.step))
        controller.setVolume(0)
        XCTAssertFalse(controller.adjustVolume(by: -PlaybackVolume.step))
        XCTAssertFalse(controller.adjustVolume(by: .nan))
        XCTAssertEqual(controller.volume, 0)
    }

    func testAdjustVolumeAtFullLevelWhileMutedOnlyUnmutes() {
        let controller = makeController()
        controller.setMuted(true)
        XCTAssertTrue(controller.adjustVolume(by: PlaybackVolume.step))
        XCTAssertFalse(controller.isMuted)
        XCTAssertEqual(engine.volume, 1)
    }

    func testVolumeAndMuteSurviveLoadingAnotherTrack() {
        let controller = makeController()
        XCTAssertTrue(controller.load(trackID: tracks[0].id))
        controller.setVolume(0.25)
        engine.volume = 1
        XCTAssertTrue(controller.load(trackID: tracks[1].id))
        XCTAssertEqual(engine.volume, 0.25, accuracy: 0.0001)
        controller.setMuted(true)
        engine.volume = 1
        XCTAssertTrue(controller.load(trackID: tracks[0].id))
        XCTAssertEqual(engine.volume, 0)
    }

    func testRealEngineAppliesVolumeChosenBeforeLoadToNewPlayer() throws {
        let real = AVFoundationAudioEngine()
        XCTAssertEqual(real.volume, 1)
        real.volume = 0.3
        XCTAssertEqual(real.volume, 0.3, accuracy: 0.001)
        try real.load(url: try writeSilentWAV(name: "first"))
        XCTAssertEqual(real.volume, 0.3, accuracy: 0.001)
        real.volume = 0.8
        XCTAssertEqual(real.volume, 0.8, accuracy: 0.001)
        try real.load(url: try writeSilentWAV(name: "second"))
        XCTAssertEqual(real.volume, 0.8, accuracy: 0.001)
        real.volume = 4
        XCTAssertEqual(real.volume, 1, accuracy: 0.001)
        real.volume = -1
        XCTAssertEqual(real.volume, 0, accuracy: 0.001)
    }

    func testRealEngineKeepsVolumeWhenLoadFails() throws {
        let real = AVFoundationAudioEngine()
        try real.load(url: try writeSilentWAV(name: "ok"))
        real.volume = 0.45
        XCTAssertThrowsError(try real.load(url: directory.appendingPathComponent("missing.wav")))
        XCTAssertEqual(real.volume, 0.45, accuracy: 0.001)
    }

    func testControllerDrivesRealEngineVolumeAndMute() throws {
        let real = AVFoundationAudioEngine()
        let url = try writeSilentWAV(name: "controller")
        let track = AudioTrack(url: url, duration: 1)
        let controller = PlaybackController(playlist: Playlist(tracks: [track], currentTrackID: track.id), engine: real)
        controller.setVolume(0.2)
        XCTAssertTrue(controller.load(trackID: track.id))
        XCTAssertEqual(real.volume, 0.2, accuracy: 0.001)
        controller.toggleMute()
        XCTAssertEqual(real.volume, 0, accuracy: 0.001)
        controller.toggleMute()
        XCTAssertEqual(real.volume, 0.2, accuracy: 0.001)
    }

    func testVolumeLabelsAndSymbolsFollowLevelAndMute() {
        XCTAssertEqual(PlaybackVolume.percentLabel(1), "100%")
        XCTAssertEqual(PlaybackVolume.percentLabel(0.456), "46%")
        XCTAssertEqual(PlaybackVolume.percentLabel(0), "0%")
        XCTAssertEqual(PlaybackVolume.percentLabel(7), "100%")
        XCTAssertEqual(PlaybackVolume.symbolName(volume: 1, isMuted: false), "speaker.wave.3.fill")
        XCTAssertEqual(PlaybackVolume.symbolName(volume: 0.5, isMuted: false), "speaker.wave.2.fill")
        XCTAssertEqual(PlaybackVolume.symbolName(volume: 0.1, isMuted: false), "speaker.wave.1.fill")
        XCTAssertEqual(PlaybackVolume.symbolName(volume: 0, isMuted: false), "speaker.slash.fill")
        XCTAssertEqual(PlaybackVolume.symbolName(volume: 0.9, isMuted: true), "speaker.slash.fill")
    }
}
