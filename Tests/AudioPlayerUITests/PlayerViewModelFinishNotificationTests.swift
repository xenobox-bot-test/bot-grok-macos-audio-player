import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class FinishNotificationStubEngine: AudioEngine {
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
private final class SpyFinishNotificationDelivery: FinishNotificationDelivering {
    var authorization: FinishNotificationAuthorization
    var delivered: [FinishNotificationContent] = []
    var authorizationRequests = 0

    init(authorization: FinishNotificationAuthorization = .granted) {
        self.authorization = authorization
    }

    func requestAuthorization() {
        authorizationRequests += 1
    }

    func deliver(_ content: FinishNotificationContent) {
        delivered.append(content)
    }
}

@MainActor
final class PlayerViewModelFinishNotificationTests: XCTestCase {
    private let episode = AudioTrack(url: URL(fileURLWithPath: "/lib/one.mp3"), title: "Episode One", album: "Daily Brief", duration: 600, kind: .podcast)
    private let nextEpisode = AudioTrack(url: URL(fileURLWithPath: "/lib/two.mp3"), title: "Episode Two", album: "Daily Brief", duration: 600, kind: .podcast)
    private let song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.m4a"), title: "Song", duration: 200, kind: .music)

    private func makeModel(
        store: InMemoryFinishNotificationStore = InMemoryFinishNotificationStore(),
        tracks: [AudioTrack]? = nil,
        appIsActive: Bool = false
    ) -> PlayerViewModel {
        makeModel(store: store, delivery: SpyFinishNotificationDelivery(), tracks: tracks, appIsActive: appIsActive)
    }

    private func makeModel(
        store: InMemoryFinishNotificationStore = InMemoryFinishNotificationStore(),
        delivery: SpyFinishNotificationDelivery?,
        tracks: [AudioTrack]? = nil,
        appIsActive: Bool = false
    ) -> PlayerViewModel {
        let list = tracks ?? [episode, nextEpisode]
        let model = PlayerViewModel(
            library: list,
            controller: PlaybackController(
                playlist: Playlist(tracks: list, currentTrackID: list.first?.id),
                engine: FinishNotificationStubEngine()
            ),
            finishNotificationStore: store,
            finishNotificationDelivery: delivery
        )
        model.finishNotificationAppIsActive = { appIsActive }
        model.currentDate = { Date(timeIntervalSince1970: 1_000) }
        return model
    }

    private func finishCurrentTrack(_ model: PlayerViewModel) {
        model.controller.loadCurrentTrack()
        _ = model.controller.play()
        model.controller.trackDidFinish()
        model.touch()
    }

    func testDefaultsAndPresentation() {
        let model = PlayerViewModel(controller: PlaybackController(engine: FinishNotificationStubEngine()))
        XCTAssertFalse(model.isFinishNotificationEnabled)
        XCTAssertEqual(model.finishNotificationButtonTitle, "Finish Alerts")
        XCTAssertEqual(model.finishNotificationToggleTitle, "Turn On Finish Notifications")
        XCTAssertEqual(model.finishNotificationAuthorizationText, "Notification permission: Not requested yet")
        XCTAssertTrue(model.finishNotificationHistory.isEmpty)
        model.presentFinishNotifications()
        XCTAssertTrue(model.isFinishNotificationsPresented)
        XCTAssertNotNil(FinishNotificationsView(model: model) { model.closeFinishNotifications() }.body)
        model.closeFinishNotifications()
        XCTAssertFalse(model.isFinishNotificationsPresented)
        XCTAssertNotNil(AudioPlayerRootView(model: model).body)
    }

    func testLoadsPersistedStateAndDismissesRecoveryWarning() {
        let record = FinishNotificationRecord(trackID: episode.id, title: "Episode finished", body: "Episode One", deliveredAt: Date(timeIntervalSince1970: 5), wasDelivered: true)
        let store = InMemoryFinishNotificationStore(
            state: FinishNotificationState(settings: FinishNotificationSettings(isEnabled: true), history: [record]),
            simulatedRecoveryWarning: "Finish Notifications settings were corrupted and reset."
        )
        let model = makeModel(store: store)
        XCTAssertTrue(model.isFinishNotificationEnabled)
        XCTAssertEqual(model.finishNotificationHistory, [record])
        XCTAssertEqual(model.finishNotificationButtonTitle, "Finish Alerts 1")
        XCTAssertEqual(model.finishNotificationRecoveryWarningText, "Finish Notifications settings were corrupted and reset.")
        model.dismissFinishNotificationRecoveryWarning()
        XCTAssertNil(model.finishNotificationRecoveryWarningText)
    }

    func testFinishedEpisodeInBackgroundDeliversNotificationAndRecordsHistory() {
        let store = InMemoryFinishNotificationStore(state: FinishNotificationState(settings: FinishNotificationSettings(isEnabled: true)))
        let delivery = SpyFinishNotificationDelivery()
        let model = makeModel(store: store, delivery: delivery)
        finishCurrentTrack(model)
        XCTAssertEqual(delivery.delivered.count, 1)
        XCTAssertEqual(delivery.delivered.first?.title, "Episode finished")
        XCTAssertEqual(delivery.delivered.first?.body, "Episode One - Daily Brief. Up Next: Episode Two")
        XCTAssertEqual(model.finishNotificationHistory.count, 1)
        XCTAssertEqual(model.finishNotificationHistory.first?.trackID, episode.id)
        XCTAssertEqual(model.finishNotificationHistory.first?.deliveredAt, Date(timeIntervalSince1970: 1_000))
        XCTAssertEqual(model.finishNotificationHistory.first?.wasDelivered, true)
        XCTAssertEqual(store.savedState.history.count, 1)
        model.touch()
        XCTAssertEqual(delivery.delivered.count, 1)
    }

    func testNoNotificationWhenDisabledInForegroundForMusicOrDenied() {
        let disabledDelivery = SpyFinishNotificationDelivery()
        let disabled = makeModel(delivery: disabledDelivery)
        finishCurrentTrack(disabled)
        XCTAssertTrue(disabledDelivery.delivered.isEmpty)

        let foregroundDelivery = SpyFinishNotificationDelivery()
        let foreground = makeModel(
            store: InMemoryFinishNotificationStore(state: FinishNotificationState(settings: FinishNotificationSettings(isEnabled: true))),
            delivery: foregroundDelivery,
            appIsActive: true
        )
        finishCurrentTrack(foreground)
        XCTAssertTrue(foregroundDelivery.delivered.isEmpty)
        XCTAssertTrue(foreground.finishNotificationHistory.isEmpty)

        let musicDelivery = SpyFinishNotificationDelivery()
        let music = makeModel(
            store: InMemoryFinishNotificationStore(state: FinishNotificationState(settings: FinishNotificationSettings(isEnabled: true))),
            delivery: musicDelivery,
            tracks: [song]
        )
        finishCurrentTrack(music)
        XCTAssertTrue(musicDelivery.delivered.isEmpty)

        let deniedDelivery = SpyFinishNotificationDelivery(authorization: .denied)
        let denied = makeModel(
            store: InMemoryFinishNotificationStore(state: FinishNotificationState(settings: FinishNotificationSettings(isEnabled: true))),
            delivery: deniedDelivery
        )
        finishCurrentTrack(denied)
        XCTAssertTrue(deniedDelivery.delivered.isEmpty)
        XCTAssertEqual(denied.finishNotificationErrorText, "Notifications are not allowed for this app. Allow them in System Settings.")
    }

    func testAlreadyPlayedEpisodeStillNotifiesWhenReplayedToTheEnd() {
        let delivery = SpyFinishNotificationDelivery()
        let model = makeModel(
            store: InMemoryFinishNotificationStore(state: FinishNotificationState(settings: FinishNotificationSettings(isEnabled: true, showsUpNext: false))),
            delivery: delivery
        )
        XCTAssertTrue(model.markPlayed(trackID: episode.id))
        finishCurrentTrack(model)
        XCTAssertEqual(delivery.delivered.count, 1)
        XCTAssertEqual(delivery.delivered.first?.body, "Episode One - Daily Brief")
    }

    func testMissingDeliveryRecordsUndeliveredHistoryWithError() {
        let store = InMemoryFinishNotificationStore(state: FinishNotificationState(settings: FinishNotificationSettings(isEnabled: true)))
        let model = makeModel(store: store, delivery: nil)
        finishCurrentTrack(model)
        XCTAssertEqual(model.finishNotificationHistory.count, 1)
        XCTAssertEqual(model.finishNotificationHistory.first?.wasDelivered, false)
        XCTAssertEqual(model.finishNotificationErrorText, "Notifications are not available in this environment")
    }

    func testSettingsChangesPersistAndEnablingRequestsPermissionWhenUnknown() {
        let store = InMemoryFinishNotificationStore()
        let delivery = SpyFinishNotificationDelivery(authorization: .unknown)
        let model = makeModel(store: store, delivery: delivery)
        XCTAssertTrue(model.setFinishNotificationsEnabled(true))
        XCTAssertFalse(model.setFinishNotificationsEnabled(true))
        XCTAssertEqual(delivery.authorizationRequests, 1)
        XCTAssertEqual(store.savedState.settings.isEnabled, true)

        XCTAssertTrue(model.setFinishNotificationScope(.allTracks))
        XCTAssertFalse(model.setFinishNotificationScope(.allTracks))
        XCTAssertTrue(model.setFinishNotificationOnlyInBackground(false))
        XCTAssertFalse(model.setFinishNotificationOnlyInBackground(false))
        XCTAssertTrue(model.setFinishNotificationPlaysSound(true))
        XCTAssertFalse(model.setFinishNotificationPlaysSound(true))
        XCTAssertTrue(model.setFinishNotificationShowsUpNext(false))
        XCTAssertFalse(model.setFinishNotificationShowsUpNext(false))
        XCTAssertEqual(store.savedState.settings, FinishNotificationSettings(isEnabled: true, scope: .allTracks, onlyWhenAppIsInBackground: false, playsSound: true, showsUpNext: false))
        XCTAssertEqual(store.saveCount, 5)

        XCTAssertTrue(model.sendFinishNotificationTest())
        XCTAssertEqual(delivery.delivered.last?.identifier, "finish-notification-test")
        XCTAssertEqual(delivery.delivered.last?.playsSound, true)
        XCTAssertEqual(delivery.authorizationRequests, 2)

        XCTAssertFalse(model.clearFinishNotificationHistory())
        XCTAssertEqual(model.finishNotificationErrorText, "There is no finish notification history to clear")

        XCTAssertTrue(model.toggleFinishNotifications())
        XCTAssertFalse(model.isFinishNotificationEnabled)
        XCTAssertTrue(model.resetFinishNotificationSettings())
        XCTAssertEqual(model.finishNotificationSettings, .standard)
        XCTAssertFalse(model.resetFinishNotificationSettings())
    }

    func testDeniedPermissionBlocksTestAndEnablingShowsError() {
        let delivery = SpyFinishNotificationDelivery(authorization: .denied)
        let model = makeModel(delivery: delivery)
        XCTAssertTrue(model.setFinishNotificationsEnabled(true))
        XCTAssertEqual(delivery.authorizationRequests, 0)
        XCTAssertEqual(model.finishNotificationErrorText, "Notifications are not allowed for this app. Allow them in System Settings.")
        XCTAssertFalse(model.sendFinishNotificationTest())
        XCTAssertTrue(delivery.delivered.isEmpty)
        XCTAssertEqual(model.finishNotificationAuthorizationText, "Notification permission: Not allowed in System Settings")
    }

    func testClearHistoryRemovesRecordsAndPersists() {
        let record = FinishNotificationRecord(trackID: episode.id, title: "Episode finished", body: "Episode One", deliveredAt: Date(timeIntervalSince1970: 5), wasDelivered: true)
        let store = InMemoryFinishNotificationStore(state: FinishNotificationState(settings: FinishNotificationSettings(isEnabled: true), history: [record]))
        let model = makeModel(store: store)
        XCTAssertTrue(model.clearFinishNotificationHistory())
        XCTAssertTrue(model.finishNotificationHistory.isEmpty)
        XCTAssertTrue(store.savedState.history.isEmpty)
        XCTAssertEqual(model.finishNotificationStatusText, "Finish notification history cleared")
        XCTAssertFalse(model.finishNotificationHistoryTimeText(for: record).isEmpty)
    }
}
