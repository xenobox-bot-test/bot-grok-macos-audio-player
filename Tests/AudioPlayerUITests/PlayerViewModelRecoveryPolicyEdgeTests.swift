import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelRecoveryPolicyEdgeTests: XCTestCase {
    private var directory: URL!
    private var track: AudioTrack!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("recovery-policy-edge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("one.wav")
        try SilentWAV.data(duration: 60).write(to: url)
        track = AudioTrack(url: url, title: "one", duration: 60)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeModel(store: (any PlaybackPreferencesStore)?) -> PlayerViewModel {
        PlayerViewModel(
            library: [track],
            controller: PlaybackController(engine: StubAudioEngine()),
            preferencesStore: store
        )
    }

    private func render<V: View>(_ view: V, width: CGFloat = 1100, height: CGFloat = 720) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, width)
    }

    func testModelWithoutPreferencesStoreCanChooseManualRecovery() {
        let model = makeModel(store: nil)
        model.setAutomaticallySkipsFailedTracks(false)
        XCTAssertFalse(model.automaticallySkipsFailedTracks)
        XCTAssertEqual(model.errorRecoveryPolicyMenuTitle, "Stop on failed track")
    }

    func testSilencePreferenceSaveKeepsManualRecoveryChoice() {
        let store = InMemoryPlaybackPreferencesStore()
        let model = makeModel(store: store)
        model.setAutomaticallySkipsFailedTracks(false)
        model.setSilenceSkipping(enabled: true)
        model.setSilenceThreshold(dBFS: -30)
        XCTAssertFalse(store.loadPreferences().automaticallySkipsFailedTracks)
        XCTAssertTrue(store.loadPreferences().silenceSkippingEnabled)
        XCTAssertEqual(store.loadPreferences().silenceThresholdDBFS, -30)
    }

    func testCustomSleepStartKeepsManualRecoveryChoice() {
        let store = InMemoryPlaybackPreferencesStore()
        let model = makeModel(store: store)
        model.setAutomaticallySkipsFailedTracks(false)
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "18"))
        XCTAssertFalse(store.loadPreferences().automaticallySkipsFailedTracks)
        XCTAssertEqual(store.loadPreferences().lastCustomSleepMinutes, 18)
    }

    func testRestoredAutomaticChoiceAfterReturningFromManual() {
        let url = directory.appendingPathComponent("preferences.json")
        let model = makeModel(store: FilePlaybackPreferencesStore(fileURL: url))
        model.setAutomaticallySkipsFailedTracks(false)
        model.setAutomaticallySkipsFailedTracks(true)
        let restored = makeModel(store: FilePlaybackPreferencesStore(fileURL: url))
        XCTAssertTrue(restored.automaticallySkipsFailedTracks)
        XCTAssertEqual(restored.controller.errorRecoveryPolicy, .automatic)
        XCTAssertEqual(restored.errorRecoveryPolicyMenuTitle, "Skip failed tracks")
    }

    func testCorruptedPreferencesRestoreAutomaticRecoveryAndWarning() throws {
        let url = directory.appendingPathComponent("preferences.json")
        try Data("{broken".utf8).write(to: url)
        let model = makeModel(store: FilePlaybackPreferencesStore(fileURL: url))
        XCTAssertTrue(model.automaticallySkipsFailedTracks)
        XCTAssertEqual(model.errorRecoveryPolicyMenuTitle, "Skip failed tracks")
        XCTAssertNotNil(model.preferencesRecoveryWarningText)
    }

    func testManualRecoveryMenuRendersInNarrowWindow() {
        let model = makeModel(store: InMemoryPlaybackPreferencesStore())
        model.setAutomaticallySkipsFailedTracks(false)
        render(PlayerControlBar(model: model), width: 420, height: 80)
        render(AudioPlayerRootView(model: model), width: 420, height: 360)
    }
}
