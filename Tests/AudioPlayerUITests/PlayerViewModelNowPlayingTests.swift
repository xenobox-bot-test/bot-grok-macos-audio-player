import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class NowPlayingTestEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1

    func load(url: URL) throws {
        isLoaded = true
        duration = 600
        currentTime = 0
    }

    func play() -> Bool {
        isPlaying = true
        return true
    }

    func pause() {
        isPlaying = false
    }

    func stop() {
        isPlaying = false
        currentTime = 0
    }
}

@MainActor
final class RecordingNowPlayingCenter: NowPlayingPublishing {
    private(set) var published: [NowPlayingInfo?] = []
    private(set) var remoteStates: [(enabled: Bool, forward: Int, backward: Int)] = []
    private var handler: (@MainActor (RemotePlaybackCommand) -> Bool)?

    var last: NowPlayingInfo?? { published.last }

    func publish(_ info: NowPlayingInfo?) {
        published.append(info)
    }

    func setRemoteCommandsEnabled(_ enabled: Bool, skipForwardSeconds: Int, skipBackwardSeconds: Int) {
        remoteStates.append((enabled, skipForwardSeconds, skipBackwardSeconds))
    }

    func setRemoteCommandHandler(_ handler: @escaping @MainActor (RemotePlaybackCommand) -> Bool) {
        self.handler = handler
    }

    func send(_ command: RemotePlaybackCommand) -> Bool {
        handler?(command) ?? false
    }
}

@MainActor
final class PlayerViewModelNowPlayingTests: XCTestCase {
    private var center: RecordingNowPlayingCenter!
    private var store: InMemoryNowPlayingPreferencesStore!
    private var engine: NowPlayingTestEngine!
    private var first: AudioTrack!
    private var second: AudioTrack!

    override func setUp() async throws {
        center = RecordingNowPlayingCenter()
        store = InMemoryNowPlayingPreferencesStore()
        engine = NowPlayingTestEngine()
        first = AudioTrack(url: URL(fileURLWithPath: "/lib/one.m4a"), title: "Episode One", artist: "Daily Show", album: "Season 1", duration: 600, kind: .podcast)
        second = AudioTrack(url: URL(fileURLWithPath: "/lib/two.m4a"), title: "Episode Two", artist: "Daily Show", album: "Season 1", duration: 600, kind: .podcast)
    }

    private func makeModel(withCenter: Bool = true) -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: [first, second], currentTrackID: first.id), engine: engine)
        return PlayerViewModel(
            library: [first, second],
            controller: controller,
            nowPlayingPreferencesStore: store,
            nowPlayingCenter: withCenter ? center : nil
        )
    }

    func testOpeningThePlayerRegistersMediaKeysAndPublishesTheLoadedTrackAsPaused() {
        let model = makeModel()
        XCTAssertTrue(model.isNowPlayingAvailable)
        XCTAssertEqual(center.published.count, 1)
        XCTAssertEqual(center.published.last??.title, "Episode One")
        XCTAssertEqual(center.published.last??.artist, "Daily Show")
        XCTAssertEqual(center.published.last??.album, "Season 1")
        XCTAssertEqual(center.published.last??.isPlaying, false)
        XCTAssertEqual(center.remoteStates.last?.enabled, true)
        XCTAssertEqual(center.remoteStates.last?.forward, model.forwardSkipSeconds)
        XCTAssertEqual(center.remoteStates.last?.backward, model.backwardSkipSeconds)
    }

    func testPlayPauseAndTrackChangeArePublishedToNowPlaying() {
        let model = makeModel()
        model.togglePlayPause()
        XCTAssertEqual(center.published.last??.isPlaying, true)
        XCTAssertEqual(center.published.last??.playbackRate, 1)
        model.togglePlayPause()
        XCTAssertEqual(center.published.last??.isPlaying, false)
        XCTAssertEqual(center.published.last??.playbackRate, 0)
        model.next()
        XCTAssertEqual(center.published.last??.title, "Episode Two")
    }

    func testSeekingBackwardIsPublishedButSteadyTicksAreNot() {
        let model = makeModel()
        model.togglePlayPause()
        model.seek(to: 120)
        XCTAssertEqual(center.published.last??.elapsed, 120)
        let count = center.published.count
        engine.currentTime = 120.5
        model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(center.published.count, count)
        model.seek(to: 40)
        XCTAssertEqual(center.published.count, count + 1)
        XCTAssertEqual(center.published.last??.elapsed, 40)
    }

    func testMediaKeysPlayPauseSkipAndSeekControlPlayback() {
        let model = makeModel()
        XCTAssertTrue(center.send(.play))
        XCTAssertTrue(model.isPlaying)
        XCTAssertTrue(center.send(.play))
        XCTAssertTrue(model.isPlaying)
        XCTAssertTrue(center.send(.skipForward))
        XCTAssertEqual(model.currentTime, TimeInterval(model.forwardSkipSeconds), accuracy: 0.01)
        XCTAssertTrue(center.send(.seek(300)))
        XCTAssertEqual(model.currentTime, 300, accuracy: 0.01)
        XCTAssertEqual(center.published.last??.elapsed, 300)
        XCTAssertTrue(center.send(.skipBackward))
        XCTAssertEqual(model.currentTime, 300 - TimeInterval(model.backwardSkipSeconds), accuracy: 0.01)
        XCTAssertTrue(center.send(.pause))
        XCTAssertFalse(model.isPlaying)
        XCTAssertTrue(center.send(.togglePlayPause))
        XCTAssertTrue(model.isPlaying)
        XCTAssertTrue(center.send(.nextTrack))
        XCTAssertEqual(model.currentTrack?.id, second.id)
        XCTAssertTrue(center.send(.previousTrack))
    }

    func testTurningOffMediaKeysRejectsRemoteCommandsAndIsSaved() {
        let model = makeModel()
        model.setAcceptsRemoteCommands(false)
        XCTAssertEqual(center.remoteStates.last?.enabled, false)
        XCTAssertFalse(center.send(.play))
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(store.loadNowPlayingPreferences().acceptsRemoteCommands, false)
        XCTAssertEqual(model.nowPlayingButtonTitle, "Now Playing: No Media Keys")
        model.setAcceptsRemoteCommands(true)
        XCTAssertTrue(center.send(.play))
        XCTAssertTrue(model.isPlaying)
    }

    func testHidingFromNowPlayingClearsItAndSavedChoiceIsRestored() {
        let model = makeModel()
        model.togglePlayPause()
        model.setShowsInNowPlaying(false)
        XCTAssertNil(center.published.last!)
        model.next()
        XCTAssertNil(center.published.last!)
        XCTAssertEqual(store.loadNowPlayingPreferences().showsInNowPlaying, false)
        let reopened = makeModel()
        XCTAssertFalse(reopened.showsInNowPlaying)
        XCTAssertNil(center.published.last!)
        reopened.setShowsInNowPlaying(true)
        XCTAssertEqual(center.published.last??.title, "Episode One")
    }

    func testSkipIntervalChangeUpdatesMediaKeySkipIntervals() {
        let model = makeModel()
        let before = center.remoteStates.count
        let newForward = model.forwardSkipSeconds == 30 ? 15 : 30
        model.setForwardSkipSeconds(newForward)
        XCTAssertGreaterThan(center.remoteStates.count, before)
        XCTAssertEqual(center.remoteStates.last?.forward, newForward)
    }

    func testPlayerWithoutANowPlayingCenterReportsUnavailable() {
        let model = makeModel(withCenter: false)
        XCTAssertFalse(model.isNowPlayingAvailable)
        XCTAssertEqual(model.nowPlayingStatusText, "Now Playing is unavailable in this player")
        model.togglePlayPause()
        XCTAssertTrue(center.published.isEmpty)
    }

    func testNowPlayingMenuRenders() {
        let model = makeModel()
        let view = NowPlayingMenu(model: model)
        XCTAssertNotNil(view.body)
    }
}
