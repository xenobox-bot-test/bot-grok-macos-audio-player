import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelSilenceThresholdEdgeTests: XCTestCase {
    private var directory: URL!
    private var quietMiddleTrack: AudioTrack!
    private var silentMiddleTrack: AudioTrack!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("silence-threshold-edge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let quietURL = directory.appendingPathComponent("quiet-middle.wav")
        try Self.wavData(segments: [(1, 0.5), (2, 0.005), (1, 0.5)]).write(to: quietURL)
        quietMiddleTrack = AudioTrack(url: quietURL, title: "quiet middle", duration: 4)
        let silentURL = directory.appendingPathComponent("silent-middle.wav")
        try Self.wavData(segments: [(1, 0.5), (2, 0), (1, 0.5)]).write(to: silentURL)
        silentMiddleTrack = AudioTrack(url: silentURL, title: "silent middle", duration: 4)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private var preferencesURL: URL {
        directory.appendingPathComponent("preferences.json")
    }

    private static func wavData(segments: [(TimeInterval, Double)], sampleRate: Int = 8_000) -> Data {
        var samples: [Int16] = []
        for (duration, amplitude) in segments {
            let frames = Int(duration * Double(sampleRate))
            for frame in 0..<frames {
                let value = amplitude * sin(2 * Double.pi * 440 * Double(frame) / Double(sampleRate))
                samples.append(Int16(max(-1, min(1, value)) * 32767))
            }
        }
        let dataSize = UInt32(samples.count * 2)
        var data = Data()
        func appendLE<T: FixedWidthInteger>(_ value: T) {
            var little = value.littleEndian
            withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: Array("RIFF".utf8))
        appendLE(UInt32(36) + dataSize)
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8))
        appendLE(UInt32(16))
        appendLE(UInt16(1))
        appendLE(UInt16(1))
        appendLE(UInt32(sampleRate))
        appendLE(UInt32(sampleRate * 2))
        appendLE(UInt16(2))
        appendLE(UInt16(16))
        data.append(contentsOf: Array("data".utf8))
        appendLE(dataSize)
        for sample in samples {
            appendLE(sample)
        }
        return data
    }

    private func render<V: View>(_ view: V, width: CGFloat = 1100, height: CGFloat = 720) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, width)
    }

    private func makeModel(preferencesStore: (any PlaybackPreferencesStore)? = nil) -> PlayerViewModel {
        PlayerViewModel(
            library: [quietMiddleTrack, silentMiddleTrack],
            controller: PlaybackController(engine: AVFoundationAudioEngine()),
            preferencesStore: preferencesStore
        )
    }

    func testNegativeInfinityAndNaNThresholdsAreRejectedByController() {
        let model = makeModel()
        model.setSilenceThreshold(dBFS: -35)
        XCTAssertFalse(model.controller.setSilenceThreshold(dBFS: -.infinity))
        XCTAssertFalse(model.controller.setSilenceThreshold(dBFS: .nan))
        XCTAssertFalse(model.controller.setSilenceThreshold(dBFS: .infinity))
        XCTAssertEqual(model.silenceThresholdDBFS, -35)
        model.setSilenceThreshold(dBFS: -.infinity)
        model.setSilenceThreshold(dBFS: .nan)
        XCTAssertEqual(model.silenceThresholdDBFS, -35)
    }

    func testZeroAndNegativeZeroThresholdsAreAcceptedAsZeroDecibels() {
        let model = makeModel()
        XCTAssertTrue(model.controller.setSilenceThreshold(dBFS: 0.0))
        XCTAssertEqual(model.silenceThresholdDBFS, 0)
        XCTAssertEqual(model.silenceThresholdLabel, "0 dB")
        model.setSilenceThreshold(dBFS: -30)
        model.setSilenceThreshold(dBFS: -0.0)
        XCTAssertEqual(model.silenceThresholdDBFS, 0)
        XCTAssertEqual(model.silenceThresholdLabel, "0 dB")
        XCTAssertFalse(model.silenceThresholdLabel.contains("-0"))
    }

    func testVeryLowThresholdIsKeptAndDetectsOnlyDigitalSilence() {
        let model = makeModel()
        model.setSilenceThreshold(dBFS: -120)
        XCTAssertEqual(model.silenceThresholdDBFS, -120)
        XCTAssertEqual(model.silenceThresholdLabel, "-120 dB")
        XCTAssertTrue(model.playFromLibrary(trackID: quietMiddleTrack.id))
        XCTAssertEqual(model.silenceRangeCount, 0)
        XCTAssertTrue(model.playFromLibrary(trackID: silentMiddleTrack.id))
        XCTAssertEqual(model.silenceRangeCount, 1)
    }

    func testZeroDecibelThresholdTreatsQuietSectionAsSilence() {
        let model = makeModel()
        model.setSilenceThreshold(dBFS: 0)
        XCTAssertTrue(model.playFromLibrary(trackID: quietMiddleTrack.id))
        XCTAssertEqual(model.silenceRangeCount, 1)
    }

    func testFractionalLabelsRoundToOneDecimal() {
        XCTAssertEqual(SilenceThresholdOption.label(for: -32.54), "-32.5 dB")
        XCTAssertEqual(SilenceThresholdOption.label(for: -32.46), "-32.5 dB")
        XCTAssertEqual(SilenceThresholdOption.label(for: -39.96), "-40 dB")
        XCTAssertEqual(SilenceThresholdOption.label(for: -0.04), "0 dB")
    }

    func testCustomThresholdOutsidePresetRangeIsSortedIntoPlace() {
        XCTAssertEqual(SilenceThresholdOption.options(including: -80), [-80, -60, -50, -45, -40, -35, -30, -25, -20])
        XCTAssertEqual(SilenceThresholdOption.options(including: -10), [-60, -50, -45, -40, -35, -30, -25, -20, -10])
        XCTAssertEqual(SilenceThresholdOption.options(including: 0), [-60, -50, -45, -40, -35, -30, -25, -20, 0])
        XCTAssertEqual(SilenceThresholdOption.options(including: .nan), SilenceThresholdOption.presets)
        XCTAssertEqual(SilenceThresholdOption.options(including: -.infinity), SilenceThresholdOption.presets)
    }

    func testSettingSameThresholdAgainKeepsRangesAndSavesAgain() {
        let store = InMemoryPlaybackPreferencesStore()
        let model = makeModel(preferencesStore: store)
        XCTAssertTrue(model.playFromLibrary(trackID: quietMiddleTrack.id))
        model.setSilenceThreshold(dBFS: -45)
        let ranges = model.controller.silenceRanges
        XCTAssertEqual(store.saveCount, 1)
        model.setSilenceThreshold(dBFS: -45)
        XCTAssertEqual(model.silenceThresholdDBFS, -45)
        XCTAssertEqual(model.controller.silenceRanges, ranges)
        XCTAssertEqual(store.saveCount, 2)
    }

    func testThresholdChangeWhilePausedKeepsPositionAndPausedState() {
        let model = makeModel()
        XCTAssertTrue(model.playFromLibrary(trackID: quietMiddleTrack.id))
        XCTAssertTrue(model.seek(to: 1.5))
        model.togglePlayPause()
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.state, .paused)
        model.setSilenceThreshold(dBFS: -50)
        XCTAssertEqual(model.state, .paused)
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.currentTime, 1.5, accuracy: 0.01)
        XCTAssertEqual(model.currentTrack?.id, quietMiddleTrack.id)
        XCTAssertEqual(model.silenceRangeCount, 0)
    }

    func testThresholdChangeWhilePlayingKeepsPlayingStateAndTrack() {
        let model = makeModel()
        XCTAssertTrue(model.playFromLibrary(trackID: quietMiddleTrack.id))
        XCTAssertTrue(model.seek(to: 0.2))
        XCTAssertTrue(model.isPlaying)
        model.setSilenceThreshold(dBFS: -50)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.state, .playing)
        XCTAssertEqual(model.currentTrack?.id, quietMiddleTrack.id)
        XCTAssertGreaterThanOrEqual(model.currentTime, 0.2)
        XCTAssertEqual(model.silenceRangeCount, 0)
        model.togglePlayPause()
    }

    func testRefreshAfterLoadedFileIsDeletedClearsRangesWithoutChangingState() throws {
        let model = makeModel()
        XCTAssertTrue(model.playFromLibrary(trackID: quietMiddleTrack.id))
        XCTAssertTrue(model.seek(to: 0.5))
        model.togglePlayPause()
        XCTAssertEqual(model.silenceRangeCount, 1)
        try FileManager.default.removeItem(at: quietMiddleTrack.url)
        model.controller.refreshSilenceAnalysis()
        XCTAssertEqual(model.silenceRangeCount, 0)
        XCTAssertEqual(model.state, .paused)
        XCTAssertEqual(model.currentTime, 0.5, accuracy: 0.01)
        model.setSilenceThreshold(dBFS: -30)
        XCTAssertEqual(model.silenceThresholdDBFS, -30)
        XCTAssertEqual(model.silenceRangeCount, 0)
    }

    func testRefreshAfterLoadedFileIsCorruptedClearsRangesSafely() throws {
        let model = makeModel()
        XCTAssertTrue(model.playFromLibrary(trackID: silentMiddleTrack.id))
        XCTAssertEqual(model.silenceRangeCount, 1)
        try Data("not an audio file".utf8).write(to: silentMiddleTrack.url)
        model.setSilenceThreshold(dBFS: -45)
        XCTAssertEqual(model.silenceRangeCount, 0)
        XCTAssertEqual(model.currentTrack?.id, silentMiddleTrack.id)
        XCTAssertTrue(model.isPlaying)
        model.togglePlayPause()
    }

    func testThresholdChangeAfterFailedLoadOfMissingFileIsSafe() throws {
        let missingURL = directory.appendingPathComponent("missing.wav")
        let missing = AudioTrack(url: missingURL, title: "missing", duration: 4)
        let model = PlayerViewModel(
            library: [missing],
            controller: PlaybackController(engine: AVFoundationAudioEngine())
        )
        XCTAssertFalse(model.playFromLibrary(trackID: missing.id))
        model.setSilenceThreshold(dBFS: -30)
        model.controller.refreshSilenceAnalysis()
        XCTAssertEqual(model.silenceThresholdDBFS, -30)
        XCTAssertEqual(model.silenceRangeCount, 0)
    }

    func testThresholdChangePersistsAlongsideRateAndSkipping() {
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        let model = makeModel(preferencesStore: store)
        model.setRate(1.5)
        model.setSilenceSkipping(enabled: true)
        model.setSilenceThreshold(dBFS: -120)
        XCTAssertEqual(
            FilePlaybackPreferencesStore(fileURL: preferencesURL).loadPreferences(),
            PlaybackPreferences(rate: 1.5, silenceSkippingEnabled: true, silenceThresholdDBFS: -120)
        )
        let restarted = makeModel(preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        XCTAssertEqual(restarted.rate.value, 1.5)
        XCTAssertTrue(restarted.isSilenceSkippingEnabled)
        XCTAssertEqual(restarted.silenceThresholdLabel, "-120 dB")
    }

    func testCustomThresholdMenuRendersAtNarrowAndWideWidthsWithWarnings() throws {
        try Data("{broken preferences".utf8).write(to: preferencesURL)
        let model = makeModel(preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        XCTAssertNotNil(model.preferencesRecoveryWarningText)
        model.setSilenceSkipping(enabled: true)
        model.setSilenceThreshold(dBFS: -120)
        XCTAssertEqual(model.silenceThresholdMenuOptions.first, -120)
        render(AudioPlayerRootView(model: model), width: 420, height: 360)
        render(PlayerControlBar(model: model), width: 420, height: 120)
        model.setSilenceThreshold(dBFS: -10)
        XCTAssertEqual(model.silenceThresholdMenuOptions.last, -10)
        render(AudioPlayerRootView(model: model), width: 1600, height: 900)
        render(PlayerControlBar(model: model), width: 1600, height: 120)
    }
}
