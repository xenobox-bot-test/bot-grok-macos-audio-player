import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelSleepTimerMemoryEdgeTests: XCTestCase {
    private var directory: URL!
    private var track: AudioTrack!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("sleep-memory-edge-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("one.wav")
        try SilentWAV.data(duration: 60).write(to: url)
        track = AudioTrack(url: url, title: "one", duration: 60)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private var preferencesURL: URL {
        directory.appendingPathComponent("preferences.json")
    }

    private func makeModel(store: (any PlaybackPreferencesStore)?) -> PlayerViewModel {
        PlayerViewModel(
            library: [track],
            controller: PlaybackController(engine: StubAudioEngine()),
            preferencesStore: store
        )
    }

    func testLaterSuccessfulCustomSleepTimerReplacesRememberedMinutes() {
        let store = InMemoryPlaybackPreferencesStore()
        let model = makeModel(store: store)
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "18"))
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "42"))
        XCTAssertEqual(model.lastCustomSleepMinutes, 42)
        XCTAssertEqual(model.lastCustomSleepMinutesText, "42")
        XCTAssertEqual(store.loadPreferences().lastCustomSleepMinutes, 42)
    }

    func testWhitespaceAroundCustomMinutesIsRemembered() {
        let model = makeModel(store: InMemoryPlaybackPreferencesStore())
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "  16  "))
        XCTAssertEqual(model.lastCustomSleepMinutes, 16)
        XCTAssertEqual(model.lastCustomSleepMinutesText, "16")
    }

    func testBoundaryCustomMinutesAreRememberedAsWholeText() {
        let model = makeModel(store: InMemoryPlaybackPreferencesStore())
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "1"))
        XCTAssertEqual(model.lastCustomSleepMinutesText, "1")
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "720"))
        XCTAssertEqual(model.lastCustomSleepMinutes, 720)
        XCTAssertEqual(model.lastCustomSleepMinutesText, "720")
    }

    func testCancelAndExtendKeepRememberedCustomMinutes() {
        let store = InMemoryPlaybackPreferencesStore()
        let model = makeModel(store: store)
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "22"))
        XCTAssertTrue(model.extendSleepTimer(byMinutes: 5))
        model.cancelSleepTimer()
        XCTAssertEqual(model.lastCustomSleepMinutes, 22)
        XCTAssertEqual(store.loadPreferences().lastCustomSleepMinutes, 22)
    }

    func testSilencePreferenceChangesKeepRememberedCustomMinutes() {
        let store = FilePlaybackPreferencesStore(fileURL: preferencesURL)
        let model = makeModel(store: store)
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "27"))
        model.setSilenceSkipping(enabled: true)
        model.setSilenceThreshold(dBFS: -30)
        let loaded = FilePlaybackPreferencesStore(fileURL: preferencesURL).loadPreferences()
        XCTAssertTrue(loaded.silenceSkippingEnabled)
        XCTAssertEqual(loaded.silenceThresholdDBFS, -30)
        XCTAssertEqual(loaded.lastCustomSleepMinutes, 27)
    }

    func testOutOfRangeStoredMinutesDoNotPrefillRememberedText() throws {
        try Data(#"{"rate": 1, "lastCustomSleepMinutes": 721}"#.utf8).write(to: preferencesURL)
        let model = makeModel(store: FilePlaybackPreferencesStore(fileURL: preferencesURL))
        XCTAssertNil(model.lastCustomSleepMinutes)
        XCTAssertEqual(model.lastCustomSleepMinutesText, "")
    }

    func testInvalidCustomInputAboveMaximumKeepsRememberedMinutes() {
        let store = InMemoryPlaybackPreferencesStore()
        let model = makeModel(store: store)
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "14"))
        XCTAssertFalse(model.startCustomSleepTimer(minutesText: "721"))
        XCTAssertEqual(model.lastCustomSleepMinutes, 14)
        XCTAssertEqual(store.loadPreferences().lastCustomSleepMinutes, 14)
    }
}
