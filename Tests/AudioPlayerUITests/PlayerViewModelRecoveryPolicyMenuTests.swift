import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelRecoveryPolicyMenuTests: XCTestCase {
    private var directory: URL!
    private var track: AudioTrack!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("recovery-policy-menu-\(UUID().uuidString)")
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

    func testRecoveryPolicyMenuStartsOnAutomaticSkip() {
        let model = makeModel(store: InMemoryPlaybackPreferencesStore())
        XCTAssertTrue(model.automaticallySkipsFailedTracks)
        XCTAssertEqual(model.errorRecoveryPolicyMenuTitle, "Skip failed tracks")
    }

    func testChoosingStopOnFailedTrackPersistsManualRecovery() {
        let store = InMemoryPlaybackPreferencesStore()
        let model = makeModel(store: store)
        model.setAutomaticallySkipsFailedTracks(false)
        XCTAssertFalse(model.automaticallySkipsFailedTracks)
        XCTAssertEqual(model.errorRecoveryPolicyMenuTitle, "Stop on failed track")
        XCTAssertFalse(store.loadPreferences().automaticallySkipsFailedTracks)
    }

    func testRestoredManualRecoveryChoiceStopsAutomaticSkip() {
        let url = directory.appendingPathComponent("preferences.json")
        let store = FilePlaybackPreferencesStore(fileURL: url)
        let model = makeModel(store: store)
        model.setAutomaticallySkipsFailedTracks(false)
        let restored = makeModel(store: FilePlaybackPreferencesStore(fileURL: url))
        XCTAssertFalse(restored.automaticallySkipsFailedTracks)
        XCTAssertEqual(restored.controller.errorRecoveryPolicy, .manual)
        XCTAssertEqual(restored.errorRecoveryPolicyMenuTitle, "Stop on failed track")
    }

    func testChoosingSkipFailedTracksRestoresAutomaticRecovery() {
        let store = InMemoryPlaybackPreferencesStore()
        let model = makeModel(store: store)
        model.setAutomaticallySkipsFailedTracks(false)
        model.setAutomaticallySkipsFailedTracks(true)
        XCTAssertTrue(model.automaticallySkipsFailedTracks)
        XCTAssertEqual(model.controller.errorRecoveryPolicy, .automatic)
        XCTAssertTrue(store.loadPreferences().automaticallySkipsFailedTracks)
    }

    func testSettingRecoveryPolicyPersistsAutomaticSkipFlag() {
        let store = InMemoryPlaybackPreferencesStore()
        let model = makeModel(store: store)
        model.setErrorRecoveryPolicy(.manual)
        XCTAssertFalse(store.loadPreferences().automaticallySkipsFailedTracks)
        model.setErrorRecoveryPolicy(ErrorRecoveryPolicy(consecutiveFailureLimit: 2))
        XCTAssertTrue(model.automaticallySkipsFailedTracks)
        XCTAssertEqual(model.controller.errorRecoveryPolicy.consecutiveFailureLimit, 2)
        XCTAssertTrue(store.loadPreferences().automaticallySkipsFailedTracks)
    }

    func testChangingRecoveryChoiceKeepsCustomFailureLimit() {
        let model = makeModel(store: InMemoryPlaybackPreferencesStore())
        model.setErrorRecoveryPolicy(ErrorRecoveryPolicy(consecutiveFailureLimit: 3))
        model.setAutomaticallySkipsFailedTracks(false)
        XCTAssertEqual(model.controller.errorRecoveryPolicy.consecutiveFailureLimit, 3)
        XCTAssertFalse(model.automaticallySkipsFailedTracks)
    }

    func testSavingRateKeepsManualRecoveryChoice() {
        let store = InMemoryPlaybackPreferencesStore()
        let model = makeModel(store: store)
        model.setAutomaticallySkipsFailedTracks(false)
        model.setRate(1.5)
        XCTAssertFalse(store.loadPreferences().automaticallySkipsFailedTracks)
        XCTAssertEqual(store.loadPreferences().rate, 1.5)
    }

    func testRecoveryPolicyMenuRendersForBothChoices() {
        let model = makeModel(store: InMemoryPlaybackPreferencesStore())
        render(PlayerControlBar(model: model))
        model.setAutomaticallySkipsFailedTracks(false)
        render(PlayerControlBar(model: model))
        render(AudioPlayerRootView(model: model), width: 420, height: 360)
    }
}
