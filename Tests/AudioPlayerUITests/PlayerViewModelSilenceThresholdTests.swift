import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelSilenceThresholdTests: XCTestCase {
    private var directory: URL!
    private var quietMiddleTrack: AudioTrack!
    private var silentMiddleTrack: AudioTrack!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("silence-threshold-ui-\(UUID().uuidString)")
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

    func testDefaultThresholdLabelShowsMinusFortyDecibels() {
        let model = makeModel()
        XCTAssertEqual(model.silenceThresholdDBFS, -40)
        XCTAssertEqual(model.silenceThresholdLabel, "-40 dB")
        XCTAssertEqual(model.silenceThresholdMenuOptions, SilenceThresholdOption.presets)
    }

    func testThresholdLabelsFormatWholeAndFractionalDecibels() {
        XCTAssertEqual(SilenceThresholdOption.label(for: -35), "-35 dB")
        XCTAssertEqual(SilenceThresholdOption.label(for: 0), "0 dB")
        XCTAssertEqual(SilenceThresholdOption.label(for: -32.5), "-32.5 dB")
    }

    func testMenuOptionsIncludeStoredCustomThresholdInOrder() {
        let options = SilenceThresholdOption.options(including: -32.5)
        XCTAssertEqual(options, [-60, -50, -45, -40, -35, -32.5, -30, -25, -20])
        XCTAssertEqual(SilenceThresholdOption.options(including: -45), SilenceThresholdOption.presets)
    }

    func testSelectingThresholdPresetUpdatesLabelAndPersists() {
        let model = makeModel(preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        model.setSilenceThreshold(dBFS: -30)
        XCTAssertEqual(model.silenceThresholdDBFS, -30)
        XCTAssertEqual(model.silenceThresholdLabel, "-30 dB")
        XCTAssertEqual(FilePlaybackPreferencesStore(fileURL: preferencesURL).loadPreferences().silenceThresholdDBFS, -30)
    }

    func testNewModelRestoresThresholdChosenFromMenu() {
        let first = makeModel(preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        first.setSilenceSkipping(enabled: true)
        first.setSilenceThreshold(dBFS: -50)
        let restarted = makeModel(preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        XCTAssertEqual(restarted.silenceThresholdDBFS, -50)
        XCTAssertEqual(restarted.silenceThresholdLabel, "-50 dB")
        XCTAssertTrue(restarted.isSilenceSkippingEnabled)
    }

    func testPositiveThresholdIsClampedToZeroDecibels() {
        let model = makeModel(preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        model.setSilenceThreshold(dBFS: 6)
        XCTAssertEqual(model.silenceThresholdDBFS, 0)
        XCTAssertEqual(model.silenceThresholdLabel, "0 dB")
        XCTAssertTrue(model.silenceThresholdMenuOptions.contains(0))
    }

    func testQuietMiddleSectionCountsAsSilenceOnlyAboveItsLevel() {
        let model = makeModel()
        XCTAssertTrue(model.playFromLibrary(trackID: quietMiddleTrack.id))
        XCTAssertEqual(model.silenceRangeCount, 1)
        model.setSilenceThreshold(dBFS: -50)
        XCTAssertEqual(model.silenceRangeCount, 0)
        model.setSilenceThreshold(dBFS: -40)
        XCTAssertEqual(model.silenceRangeCount, 1)
    }

    func testSilentMiddleSectionStaysDetectedAtLowerThreshold() {
        let model = makeModel()
        XCTAssertTrue(model.playFromLibrary(trackID: silentMiddleTrack.id))
        XCTAssertEqual(model.silenceRangeCount, 1)
        model.setSilenceThreshold(dBFS: -60)
        XCTAssertEqual(model.silenceRangeCount, 1)
    }

    func testThresholdChangeBeforeAnyTrackLoadsIsAppliedOnNextLoad() {
        let model = makeModel()
        model.setSilenceThreshold(dBFS: -50)
        XCTAssertEqual(model.silenceRangeCount, 0)
        XCTAssertTrue(model.playFromLibrary(trackID: quietMiddleTrack.id))
        XCTAssertEqual(model.silenceRangeCount, 0)
    }

    func testRestoredThresholdIsUsedWhenAnalyzingLoadedTrack() {
        FilePlaybackPreferencesStore(fileURL: preferencesURL).savePreferences(PlaybackPreferences(silenceThresholdDBFS: -50))
        let model = makeModel(preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        XCTAssertTrue(model.playFromLibrary(trackID: quietMiddleTrack.id))
        XCTAssertEqual(model.silenceThresholdDBFS, -50)
        XCTAssertEqual(model.silenceRangeCount, 0)
    }

    func testNonFiniteThresholdKeepsCurrentValueAndDoesNotSave() {
        let store = InMemoryPlaybackPreferencesStore(preferences: PlaybackPreferences(silenceThresholdDBFS: -35))
        let model = makeModel(preferencesStore: store)
        model.setSilenceThreshold(dBFS: .infinity)
        XCTAssertEqual(model.silenceThresholdDBFS, -35)
        XCTAssertEqual(store.saveCount, 0)
    }

    func testThresholdChangeKeepsManuallyProvidedSilenceRanges() {
        let model = makeModel()
        model.controller.analyzesSilenceOnLoad = false
        XCTAssertTrue(model.playFromLibrary(trackID: quietMiddleTrack.id))
        model.controller.setSilenceRanges([SilenceRange(start: 1, end: 3)])
        model.setSilenceThreshold(dBFS: -25)
        XCTAssertEqual(model.controller.silenceRanges, [SilenceRange(start: 1, end: 3)])
    }

    func testThresholdMenuControlBarRendersWhenSkippingIsOffAndOn() {
        let model = makeModel()
        XCTAssertFalse(model.isSilenceSkippingEnabled)
        render(PlayerControlBar(model: model))
        render(AudioPlayerRootView(model: model), width: 420, height: 360)
        model.setSilenceSkipping(enabled: true)
        model.setSilenceThreshold(dBFS: -32.5)
        XCTAssertEqual(model.silenceThresholdLabel, "-32.5 dB")
        render(PlayerControlBar(model: model))
        render(AudioPlayerRootView(model: model), width: 1600, height: 900)
    }
}
