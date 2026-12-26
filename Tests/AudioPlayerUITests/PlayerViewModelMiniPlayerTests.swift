import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class MiniPlayerStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1
    var volume: Float = 1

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
    }

    func seek(to time: TimeInterval) {
        currentTime = min(max(time, 0), duration)
    }
}

@MainActor
final class PlayerViewModelMiniPlayerTests: XCTestCase {
    private func makeTracks() -> [AudioTrack] {
        (0..<4).map { index in
            AudioTrack(url: URL(fileURLWithPath: "/lib/episode\(index).mp3"), title: "Episode \(index)", album: "Daily Show", duration: 600, kind: .podcast)
        }
    }

    private func makeModel(store: InMemoryMiniPlayerStore = InMemoryMiniPlayerStore(), library: [AudioTrack] = []) -> PlayerViewModel {
        PlayerViewModel(
            library: library,
            controller: PlaybackController(engine: MiniPlayerStubEngine()),
            miniPlayerStore: store
        )
    }

    func testLoadsPersistedMiniPlayerSettingsAndRecoveryWarning() {
        let store = InMemoryMiniPlayerStore(
            settings: MiniPlayerSettings(isOpen: true, size: .large, skipInterval: .sixty),
            simulatedRecoveryWarning: "Mini Player settings were corrupted and reset."
        )
        let model = makeModel(store: store)
        XCTAssertTrue(model.isMiniPlayerOpen)
        XCTAssertEqual(model.miniPlayerSettings.size, .large)
        XCTAssertEqual(model.miniPlayerSettings.skipInterval, .sixty)
        XCTAssertEqual(model.miniPlayerRecoveryWarningText, "Mini Player settings were corrupted and reset.")
        model.dismissMiniPlayerRecoveryWarning()
        XCTAssertNil(model.miniPlayerRecoveryWarningText)
    }

    func testOpeningAndClosingMiniPlayerPersistsAndUpdatesTitles() {
        let store = InMemoryMiniPlayerStore()
        let model = makeModel(store: store)
        XCTAssertEqual(model.miniPlayerButtonTitle, "Mini Player")
        XCTAssertEqual(model.miniPlayerToggleTitle, "Open Mini Player")
        XCTAssertTrue(model.openMiniPlayer())
        XCTAssertFalse(model.openMiniPlayer())
        XCTAssertTrue(model.isMiniPlayerOpen)
        XCTAssertTrue(store.savedSettings.isOpen)
        XCTAssertEqual(model.miniPlayerButtonTitle, "Mini Player Open")
        XCTAssertEqual(model.miniPlayerToggleTitle, "Close Mini Player")
        XCTAssertEqual(model.miniPlayerStatusText, "Mini Player opened")
        model.presentMiniPlayerOptions()
        XCTAssertTrue(model.isMiniPlayerOptionsPresented)
        XCTAssertTrue(model.toggleMiniPlayer())
        XCTAssertFalse(model.isMiniPlayerOpen)
        XCTAssertFalse(model.isMiniPlayerOptionsPresented)
        XCTAssertFalse(store.savedSettings.isOpen)
        XCTAssertFalse(model.closeMiniPlayer())
    }

    func testOptionsAreClampedPersistedAndSummarized() {
        let store = InMemoryMiniPlayerStore()
        let model = makeModel(store: store)
        model.setMiniPlayerSize(.small)
        model.setMiniPlayerSkipInterval(.thirty)
        model.setMiniPlayerOpacity(0.2)
        model.setMiniPlayerShowsUpNext(true)
        model.setMiniPlayerUpNextLimit(12)
        model.setMiniPlayerShowsArtwork(false)
        XCTAssertEqual(model.miniPlayerWidth, 300)
        XCTAssertEqual(model.miniPlayerOpacity, 0.4)
        XCTAssertEqual(model.miniPlayerOpacityPercentText, "40%")
        XCTAssertEqual(model.miniPlayerSettings.upNextLimit, 6)
        XCTAssertFalse(model.miniPlayerShowsArtwork)
        XCTAssertEqual(model.miniPlayerBackwardSymbolName, "gobackward.30")
        XCTAssertEqual(model.miniPlayerForwardSymbolName, "goforward.30")
        XCTAssertEqual(store.savedSettings, model.miniPlayerSettings)
        XCTAssertEqual(model.miniPlayerSummaryText, "Closed, Small size, Always on top, Opacity 40%, Skip 30 sec, Artwork hidden, Up Next 6")
        let saves = store.saveCount
        model.setMiniPlayerSize(.small)
        XCTAssertEqual(store.saveCount, saves)
    }

    func testPinToggleAndResetKeepOpenState() {
        let store = InMemoryMiniPlayerStore()
        let model = makeModel(store: store)
        _ = model.openMiniPlayer()
        XCTAssertTrue(model.miniPlayerStaysOnTop)
        XCTAssertFalse(model.toggleMiniPlayerStaysOnTop())
        XCTAssertFalse(model.miniPlayerStaysOnTop)
        XCTAssertTrue(model.resetMiniPlayerPreferences())
        XCTAssertTrue(model.miniPlayerStaysOnTop)
        XCTAssertTrue(model.isMiniPlayerOpen)
        XCTAssertFalse(model.resetMiniPlayerPreferences())
        XCTAssertEqual(model.miniPlayerStatusText, "Mini Player options reset to defaults")
    }

    func testEmptyPlayerShowsPlaceholdersAndIgnoresTransport() {
        let model = makeModel()
        XCTAssertEqual(model.miniPlayerTitleText, "Nothing Playing")
        XCTAssertEqual(model.miniPlayerSubtitleText, "Pick a track in the main window")
        XCTAssertEqual(model.miniPlayerElapsedText, "0:00")
        XCTAssertEqual(model.miniPlayerRemainingText, "-0:00")
        XCTAssertEqual(model.miniPlayerProgressFraction, 0)
        XCTAssertFalse(model.miniPlayerCanSeek)
        XCTAssertFalse(model.miniPlayerHasTrack)
        XCTAssertFalse(model.miniPlayerTogglePlayPause())
        XCTAssertFalse(model.miniPlayerSkipForward())
        XCTAssertFalse(model.miniPlayerSkipBackward())
        XCTAssertFalse(model.miniPlayerSeek(toProgress: 0.5))
    }

    func testTransportControlsPlayPauseSkipAndSeekCurrentTrack() {
        let tracks = makeTracks()
        let model = makeModel(library: tracks)
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
        for track in tracks.dropFirst() {
            XCTAssertTrue(model.playNext(track))
        }
        XCTAssertEqual(model.miniPlayerTitleText, "Episode 0")
        XCTAssertEqual(model.miniPlayerSubtitleText, "Daily Show")
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.miniPlayerPlayPauseSymbolName, "pause.fill")
        XCTAssertTrue(model.miniPlayerTogglePlayPause())
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.miniPlayerPlayPauseTitle, "Play")
        model.setMiniPlayerSkipInterval(.thirty)
        XCTAssertTrue(model.miniPlayerSkipForward())
        XCTAssertEqual(model.currentTime, 30, accuracy: 0.01)
        XCTAssertTrue(model.miniPlayerSkipBackward())
        XCTAssertEqual(model.currentTime, 0, accuracy: 0.01)
        XCTAssertTrue(model.miniPlayerSeek(toProgress: 0.5))
        XCTAssertEqual(model.currentTime, 300, accuracy: 0.01)
        XCTAssertEqual(model.miniPlayerProgressFraction, 0.5, accuracy: 0.001)
        XCTAssertEqual(model.miniPlayerElapsedText, "5:00")
        XCTAssertEqual(model.miniPlayerRemainingText, "-5:00")
        XCTAssertTrue(model.miniPlayerNextTrack())
        XCTAssertEqual(model.miniPlayerTitleText, "Episode 3")
        XCTAssertTrue(model.miniPlayerPreviousTrack())
        XCTAssertEqual(model.miniPlayerTitleText, "Episode 0")
    }

    func testVolumeSliderClampsAndUpdatesSymbol() {
        let model = makeModel()
        XCTAssertTrue(model.miniPlayerSetVolume(0.3))
        XCTAssertEqual(model.volume, 0.3, accuracy: 0.001)
        XCTAssertEqual(model.miniPlayerVolumeSymbolName, "speaker.wave.1.fill")
        XCTAssertTrue(model.miniPlayerSetVolume(4))
        XCTAssertEqual(model.volume, 1, accuracy: 0.001)
        XCTAssertEqual(model.miniPlayerVolumeSymbolName, "speaker.wave.2.fill")
        XCTAssertTrue(model.miniPlayerSetVolume(-1))
        XCTAssertEqual(model.volume, 0, accuracy: 0.001)
        XCTAssertEqual(model.miniPlayerVolumeSymbolName, "speaker.slash.fill")
        XCTAssertFalse(model.miniPlayerSetVolume(.nan))
        XCTAssertEqual(model.volume, 0, accuracy: 0.001)
    }

    func testUpNextListRespectsVisibilityAndLimitAndPlaysChosenTrack() {
        let tracks = makeTracks()
        let model = makeModel(library: tracks)
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
        for track in tracks.dropFirst() {
            XCTAssertTrue(model.playNext(track))
        }
        XCTAssertTrue(model.miniPlayerUpNextTracks.isEmpty)
        model.setMiniPlayerShowsUpNext(true)
        model.setMiniPlayerUpNextLimit(2)
        XCTAssertEqual(model.miniPlayerUpNextTracks.count, min(2, model.upNextCount))
        XCTAssertEqual(model.miniPlayerUpNextSummaryText, model.upNextCount == 1 ? "1 track Up Next" : "\(model.upNextCount) tracks Up Next")
        guard let target = model.miniPlayerUpNextTracks.last else {
            return XCTFail("Expected an Up Next track")
        }
        XCTAssertFalse(model.miniPlayerPlayUpNextTrack(UUID()))
        XCTAssertTrue(model.miniPlayerPlayUpNextTrack(target.id))
        XCTAssertEqual(model.currentTrack?.id, target.id)
        XCTAssertTrue(model.isPlaying)
    }

    func testViewsBuildForOpenMiniPlayerWithOptions() {
        let model = makeModel(store: InMemoryMiniPlayerStore(settings: MiniPlayerSettings(isOpen: true, showsUpNext: true)))
        _ = MiniPlayerView(model: model).body
        _ = MiniPlayerOptionsView(model: model).body
        XCTAssertTrue(model.isMiniPlayerOpen)
    }
}
