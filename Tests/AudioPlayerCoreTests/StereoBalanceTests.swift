import AVFoundation
import XCTest
@testable import AudioPlayerCore

@MainActor
final class StereoBalanceTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("stereo-balance-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeController(tracks: [AudioTrack], engine: MockAudioEngine) -> PlaybackController {
        PlaybackController(playlist: Playlist(tracks: tracks, currentTrackID: tracks.first?.id), engine: engine)
    }

    func testBalanceIsClampedToLeftAndRightEnds() {
        XCTAssertEqual(StereoBalance.clamped(-4), -1)
        XCTAssertEqual(StereoBalance.clamped(3), 1)
        XCTAssertEqual(StereoBalance.clamped(-0.25), -0.25)
        XCTAssertEqual(StereoBalance.clamped(.nan), 0)
        XCTAssertEqual(StereoBalance.clamped(.infinity), 0)
    }

    func testBalanceLabelNamesTheSideAndPercent() {
        XCTAssertEqual(StereoBalance.label(0), "Center")
        XCTAssertEqual(StereoBalance.label(0.001), "Center")
        XCTAssertEqual(StereoBalance.label(-0.4), "Left 40%")
        XCTAssertEqual(StereoBalance.label(0.25), "Right 25%")
        XCTAssertEqual(StereoBalance.label(-1), "Left 100%")
        XCTAssertEqual(StereoBalance.label(1), "Right 100%")
        XCTAssertEqual(StereoBalance.label(-2), "Left 100%")
    }

    func testPresetsCoverBothSidesAndCenter() {
        XCTAssertEqual(StereoBalancePreset.allCases.map(\.title), ["Left Only", "Left", "Center", "Right", "Right Only"])
        XCTAssertEqual(StereoBalancePreset.leftOnly.value, -1)
        XCTAssertEqual(StereoBalancePreset.left.value, -0.5)
        XCTAssertEqual(StereoBalancePreset.center.value, 0)
        XCTAssertEqual(StereoBalancePreset.right.value, 0.5)
        XCTAssertEqual(StereoBalancePreset.rightOnly.value, 1)
        XCTAssertTrue(StereoBalancePreset.left.matches(-0.5))
        XCTAssertFalse(StereoBalancePreset.left.matches(-0.4))
        XCTAssertTrue(StereoBalancePreset.center.matches(0.001))
    }

    func testControllerStartsCenteredAndSendsBalanceToTheEngine() {
        let engine = MockAudioEngine()
        let controller = makeController(tracks: [], engine: engine)
        XCTAssertEqual(controller.stereoBalance, 0)
        controller.setStereoBalance(-0.6)
        XCTAssertEqual(controller.stereoBalance, -0.6, accuracy: 0.0001)
        XCTAssertEqual(engine.pan, -0.6, accuracy: 0.0001)
        controller.setStereoBalance(5)
        XCTAssertEqual(controller.stereoBalance, 1)
        XCTAssertEqual(engine.pan, 1)
    }

    func testAdjustingBalanceMovesByStepAndStopsAtEachEnd() {
        let engine = MockAudioEngine()
        let controller = makeController(tracks: [], engine: engine)
        XCTAssertTrue(controller.adjustStereoBalance(by: -StereoBalance.step))
        XCTAssertEqual(controller.stereoBalance, -0.1, accuracy: 0.0001)
        XCTAssertTrue(controller.adjustStereoBalance(by: StereoBalance.step))
        XCTAssertEqual(controller.stereoBalance, 0, accuracy: 0.0001)
        controller.setStereoBalance(-1)
        XCTAssertFalse(controller.adjustStereoBalance(by: -StereoBalance.step))
        XCTAssertEqual(controller.stereoBalance, -1)
        controller.setStereoBalance(1)
        XCTAssertFalse(controller.adjustStereoBalance(by: StereoBalance.step))
        XCTAssertFalse(controller.adjustStereoBalance(by: .nan))
        XCTAssertEqual(engine.pan, 1)
    }

    func testCenteringBalanceReturnsEnginePanToCenter() {
        let engine = MockAudioEngine()
        let controller = makeController(tracks: [], engine: engine)
        controller.setStereoBalance(0.8)
        controller.centerStereoBalance()
        XCTAssertEqual(controller.stereoBalance, 0)
        XCTAssertEqual(engine.pan, 0)
    }

    func testLoadingAnotherTrackKeepsTheChosenBalance() {
        let engine = MockAudioEngine()
        let first = AudioTrack(url: URL(fileURLWithPath: "/lib/first.m4a"), title: "First", duration: 120, kind: .podcast)
        let second = AudioTrack(url: URL(fileURLWithPath: "/lib/second.m4a"), title: "Second", duration: 120, kind: .podcast)
        let controller = makeController(tracks: [first, second], engine: engine)
        controller.setStereoBalance(-0.7)
        XCTAssertTrue(controller.loadCurrentTrack())
        XCTAssertEqual(engine.pan, -0.7, accuracy: 0.0001)
        engine.pan = 0
        XCTAssertTrue(controller.load(trackID: second.id))
        XCTAssertEqual(engine.pan, -0.7, accuracy: 0.0001)
    }

    func testRealEngineAppliesBalanceAndKeepsItAcrossLoads() throws {
        let url = directory.appendingPathComponent("stereo.wav")
        try SilentWAV.data(duration: 1.0, channels: 2).write(to: url)
        let engine = AVFoundationAudioEngine()
        engine.pan = -0.5
        XCTAssertEqual(engine.pan, -0.5, accuracy: 0.001)
        try engine.load(url: url)
        XCTAssertEqual(engine.pan, -0.5, accuracy: 0.001)
        engine.pan = 0.75
        XCTAssertEqual(engine.pan, 0.75, accuracy: 0.001)
        try engine.load(url: url)
        XCTAssertEqual(engine.pan, 0.75, accuracy: 0.001)
        engine.pan = 4
        XCTAssertEqual(engine.pan, 1, accuracy: 0.001)
    }

    func testBalanceRoundTripsThroughThePreferencesFile() {
        let store = FilePlaybackPreferencesStore(fileURL: directory.appendingPathComponent("preferences.json"))
        store.savePreferences(PlaybackPreferences(volume: 0.5, stereoBalance: -0.35))
        let loaded = store.loadPreferences()
        XCTAssertEqual(loaded.stereoBalance, -0.35, accuracy: 0.0001)
        XCTAssertEqual(loaded.volume, 0.5, accuracy: 0.0001)
    }

    func testPreferencesSavedBeforeBalanceExistedLoadCentered() throws {
        let url = directory.appendingPathComponent("legacy.json")
        try Data(#"{"rate":1.25,"volume":0.8}"#.utf8).write(to: url)
        let loaded = FilePlaybackPreferencesStore(fileURL: url).loadPreferences()
        XCTAssertEqual(loaded.stereoBalance, 0)
        XCTAssertEqual(loaded.rate, 1.25)
    }

    func testUnreadableBalanceValueLoadsCenteredWithoutLosingOtherPreferences() throws {
        let url = directory.appendingPathComponent("bad-balance.json")
        try Data(#"{"rate":1.5,"stereoBalance":"left"}"#.utf8).write(to: url)
        let store = FilePlaybackPreferencesStore(fileURL: url)
        let loaded = store.loadPreferences()
        XCTAssertEqual(loaded.stereoBalance, 0)
        XCTAssertEqual(loaded.rate, 1.5)
        XCTAssertFalse(store.recoveredFromCorruption)
    }

    func testStoredBalanceOutsideRangeIsClamped() {
        XCTAssertEqual(PlaybackPreferences(stereoBalance: -3).stereoBalance, -1)
        XCTAssertEqual(PlaybackPreferences(stereoBalance: 3).stereoBalance, 1)
        XCTAssertEqual(PlaybackPreferences(stereoBalance: .nan).stereoBalance, 0)
        XCTAssertEqual(PlaybackPreferences.defaults.stereoBalance, 0)
    }
}
