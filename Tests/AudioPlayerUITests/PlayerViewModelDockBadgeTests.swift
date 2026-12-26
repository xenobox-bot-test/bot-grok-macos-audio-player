import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class DockBadgeStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1
    var volume: Float = 1

    func load(url: URL) throws {
        isLoaded = true
        duration = 600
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
}

@MainActor
private final class SpyDockBadgeDisplay: DockBadgeDisplaying {
    var labels: [String?] = []

    func setDockBadgeLabel(_ label: String?) {
        labels.append(label)
    }
}

@MainActor
final class PlayerViewModelDockBadgeTests: XCTestCase {
    private let unplayed = AudioTrack(url: URL(fileURLWithPath: "/lib/one.mp3"), title: "Episode One", album: "Daily Brief", duration: 600, kind: .podcast)
    private let second = AudioTrack(url: URL(fileURLWithPath: "/lib/two.mp3"), title: "Episode Two", album: "Daily Brief", duration: 600, kind: .podcast)
    private let song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.m4a"), title: "Song", duration: 200, kind: .music)

    private func makeModel(
        store: InMemoryDockBadgeStore = InMemoryDockBadgeStore(),
        display: SpyDockBadgeDisplay? = nil,
        library: [AudioTrack]? = nil
    ) -> PlayerViewModel {
        PlayerViewModel(
            library: library ?? [unplayed, second, song],
            controller: PlaybackController(engine: DockBadgeStubEngine()),
            dockBadgeStore: store,
            dockBadgeDisplay: display ?? SpyDockBadgeDisplay()
        )
    }

    func testDisabledByDefaultAndClearsBadgeOnceAtLaunch() {
        let display = SpyDockBadgeDisplay()
        let model = makeModel(display: display)
        XCTAssertFalse(model.isDockBadgeEnabled)
        XCTAssertNil(model.dockBadgeLabel)
        XCTAssertEqual(model.dockBadgeButtonTitle, "Dock Badge")
        XCTAssertEqual(model.dockBadgePreviewText, "No badge")
        XCTAssertEqual(model.dockBadgeDescriptionText, "Dock badge is off")
        XCTAssertEqual(display.labels.count, 1)
        XCTAssertNil(display.labels.first ?? "missing")
        model.touch()
        XCTAssertEqual(display.labels.count, 1)
    }

    func testLoadsPersistedSettingsShowsCountAndDismissesRecoveryWarning() {
        let store = InMemoryDockBadgeStore(
            settings: DockBadgeSettings(isEnabled: true),
            simulatedRecoveryWarning: "Dock Badge settings were corrupted and reset."
        )
        let display = SpyDockBadgeDisplay()
        let model = makeModel(store: store, display: display)
        XCTAssertTrue(model.isDockBadgeEnabled)
        XCTAssertEqual(model.dockBadgeLabel, "3")
        XCTAssertEqual(model.dockBadgeButtonTitle, "Dock Badge 3")
        XCTAssertEqual(display.labels.last ?? nil, "3")
        XCTAssertEqual(model.dockBadgeRecoveryWarningText, "Dock Badge settings were corrupted and reset.")
        model.dismissDockBadgeRecoveryWarning()
        XCTAssertNil(model.dockBadgeRecoveryWarningText)
    }

    func testChangingCountModeScopeAndPlayedStatusUpdatesBadgeAndPersists() {
        let store = InMemoryDockBadgeStore()
        let display = SpyDockBadgeDisplay()
        let model = makeModel(store: store, display: display)
        XCTAssertTrue(model.setDockBadgeEnabled(true))
        XCTAssertFalse(model.setDockBadgeEnabled(true))
        XCTAssertEqual(store.savedSettings.isEnabled, true)
        XCTAssertEqual(display.labels.last ?? nil, "3")

        XCTAssertTrue(model.setDockBadgeScope(.podcastsOnly))
        XCTAssertFalse(model.setDockBadgeScope(.podcastsOnly))
        XCTAssertEqual(model.dockBadgeLabel, "2")
        XCTAssertEqual(store.savedSettings.scope, .podcastsOnly)

        XCTAssertTrue(model.markPlayed(trackID: unplayed.id))
        model.touch()
        XCTAssertEqual(model.dockBadgeLabel, "1")
        XCTAssertEqual(display.labels.last ?? nil, "1")

        model.applyListeningStatusKeepingResumePosition(.inProgress, for: second.id)
        model.touch()
        XCTAssertNil(model.dockBadgeLabel)
        XCTAssertTrue(model.setDockBadgeCountMode(.unplayedAndInProgress))
        XCTAssertFalse(model.setDockBadgeCountMode(.unplayedAndInProgress))
        XCTAssertEqual(model.dockBadgeLabel, "1")
        XCTAssertEqual(model.dockBadgeDescriptionText, "0 unplayed, 1 in progress")
        XCTAssertEqual(store.savedSettings.countMode, .unplayedAndInProgress)

        XCTAssertTrue(model.setDockBadgeExcludesHiddenTracks(false))
        XCTAssertFalse(model.setDockBadgeExcludesHiddenTracks(false))
        XCTAssertEqual(store.savedSettings.excludesHiddenTracks, false)

        XCTAssertTrue(model.setDockBadgeEnabled(false))
        XCTAssertNil(display.labels.last ?? nil)
        XCTAssertEqual(model.dockBadgeStatusText, "Dock badge turned off")
    }

    func testHiddenTracksAreExcludedUntilOptionIsTurnedOff() {
        let store = InMemoryDockBadgeStore(settings: DockBadgeSettings(isEnabled: true))
        let model = makeModel(store: store)
        let before = model.dockBadgeCount.total
        model.hideTrack(second.id)
        model.touch()
        XCTAssertEqual(model.dockBadgeCount.total, before - 1)
        XCTAssertTrue(model.setDockBadgeExcludesHiddenTracks(false))
        XCTAssertEqual(model.dockBadgeCount.total, before)
    }

    func testResetRestoresDefaultsAndSheetRenders() {
        let store = InMemoryDockBadgeStore(settings: DockBadgeSettings(isEnabled: true, scope: .podcastsOnly))
        let display = SpyDockBadgeDisplay()
        let model = makeModel(store: store, display: display)
        XCTAssertTrue(model.resetDockBadgeSettings())
        XCTAssertEqual(model.dockBadgeSettings, .standard)
        XCTAssertEqual(store.savedSettings, .standard)
        XCTAssertNil(display.labels.last ?? nil)
        XCTAssertFalse(model.resetDockBadgeSettings())

        XCTAssertFalse(model.isDockBadgePresented)
        model.presentDockBadge()
        XCTAssertTrue(model.isDockBadgePresented)
        let view = DockBadgeView(model: model) { model.closeDockBadge() }
        XCTAssertNotNil(view.body)
        model.closeDockBadge()
        XCTAssertFalse(model.isDockBadgePresented)
        XCTAssertNotNil(AudioPlayerRootView(model: model).body)
    }
}
