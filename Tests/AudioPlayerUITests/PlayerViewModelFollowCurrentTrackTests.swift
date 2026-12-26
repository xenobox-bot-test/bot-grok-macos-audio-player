import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class FollowCurrentTrackStubEngine: AudioEngine {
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
final class PlayerViewModelFollowCurrentTrackTests: XCTestCase {
    private let first = AudioTrack(url: URL(fileURLWithPath: "/lib/one.mp3"), title: "Episode One", album: "Daily Brief", duration: 600, kind: .podcast)
    private let second = AudioTrack(url: URL(fileURLWithPath: "/lib/two.mp3"), title: "Episode Two", album: "Daily Brief", duration: 600, kind: .podcast)
    private let third = AudioTrack(url: URL(fileURLWithPath: "/lib/three.mp3"), title: "Night Notes", album: "Evening Show", duration: 600, kind: .podcast)

    private func makeModel(
        store: InMemoryFollowCurrentTrackStore = InMemoryFollowCurrentTrackStore(),
        current: AudioTrack? = nil
    ) -> PlayerViewModel {
        let list = [first, second, third]
        let currentID = (current ?? second).id
        return PlayerViewModel(
            library: list,
            controller: PlaybackController(
                playlist: Playlist(tracks: list, currentTrackID: currentID),
                engine: FollowCurrentTrackStubEngine()
            ),
            followCurrentTrackStore: store
        )
    }

    func testDefaultsDoNotScrollAutomatically() {
        let model = PlayerViewModel(controller: PlaybackController(engine: FollowCurrentTrackStubEngine()))
        XCTAssertEqual(model.followCurrentTrackSettings, .standard)
        XCTAssertFalse(model.isFollowCurrentTrackEnabled)
        XCTAssertEqual(model.followCurrentTrackButtonTitle, "Follow Track")
        XCTAssertEqual(model.followCurrentTrackToggleTitle, "Follow Current Track")
        XCTAssertEqual(model.followCurrentTrackOutcome(for: .library), .disabled)
        XCTAssertNil(model.followCurrentTrackScrollTarget(for: .library))
        XCTAssertEqual(model.followCurrentTrackLibraryStatusText, "Follow Current Track is off")
    }

    func testLoadsPersistedSettingsAndDismissesRecoveryWarning() {
        let store = InMemoryFollowCurrentTrackStore(
            settings: FollowCurrentTrackSettings(isEnabled: true, anchor: .top),
            simulatedRecoveryWarning: "Follow Current Track settings were corrupted and reset."
        )
        let model = makeModel(store: store)
        XCTAssertTrue(model.isFollowCurrentTrackEnabled)
        XCTAssertEqual(model.followCurrentTrackSettings.anchor, .top)
        XCTAssertEqual(model.followCurrentTrackButtonTitle, "Following Track")
        XCTAssertEqual(model.followCurrentTrackScrollTarget(for: .library), second.id)
        XCTAssertEqual(model.followCurrentTrackScrollTarget(for: .queue), second.id)
        XCTAssertEqual(model.followCurrentTrackRecoveryWarningText, "Follow Current Track settings were corrupted and reset.")
        model.dismissFollowCurrentTrackRecoveryWarning()
        XCTAssertNil(model.followCurrentTrackRecoveryWarningText)
    }

    func testSettingsChangesPersistAndAffectOutcomes() {
        let store = InMemoryFollowCurrentTrackStore()
        let model = makeModel(store: store)
        XCTAssertTrue(model.setFollowCurrentTrackEnabled(true))
        XCTAssertFalse(model.setFollowCurrentTrackEnabled(true))
        XCTAssertEqual(store.savedSettings.isEnabled, true)
        XCTAssertEqual(model.followCurrentTrackToggleTitle, "Stop Following Current Track")

        XCTAssertTrue(model.setFollowCurrentTrackFollowsQueue(false))
        XCTAssertFalse(model.setFollowCurrentTrackFollowsQueue(false))
        XCTAssertEqual(model.followCurrentTrackOutcome(for: .queue), .listNotFollowed)
        XCTAssertEqual(model.followCurrentTrackQueueStatusText, "The queue does not follow the current track")
        XCTAssertTrue(model.setFollowCurrentTrackFollowsLibrary(false))
        XCTAssertFalse(model.setFollowCurrentTrackFollowsLibrary(false))
        XCTAssertEqual(model.followCurrentTrackOutcome(for: .library), .listNotFollowed)
        XCTAssertTrue(model.setFollowCurrentTrackFollowsLibrary(true))

        XCTAssertTrue(model.setFollowCurrentTrackOnlyWhilePlaying(true))
        XCTAssertFalse(model.setFollowCurrentTrackOnlyWhilePlaying(true))
        XCTAssertEqual(model.followCurrentTrackOutcome(for: .library), .waitingForPlayback)
        XCTAssertTrue(model.togglePlayPause())
        XCTAssertEqual(model.followCurrentTrackScrollTarget(for: .library), second.id)

        XCTAssertTrue(model.setFollowCurrentTrackAnimatesScrolling(false))
        XCTAssertFalse(model.setFollowCurrentTrackAnimatesScrolling(false))
        XCTAssertTrue(model.setFollowCurrentTrackAnchor(.bottom))
        XCTAssertFalse(model.setFollowCurrentTrackAnchor(.bottom))
        XCTAssertEqual(store.savedSettings, FollowCurrentTrackSettings(isEnabled: true, followsLibrary: true, followsQueue: false, onlyWhilePlaying: true, animatesScrolling: false, anchor: .bottom))
        XCTAssertEqual(model.followCurrentTrackSummaryText, "Library, Bottom, Only while playing, No animation")

        XCTAssertTrue(model.toggleFollowCurrentTrack())
        XCTAssertFalse(model.isFollowCurrentTrackEnabled)
    }

    func testSearchFilterAndCollapsedShowHideTheCurrentTrack() {
        let model = makeModel(store: InMemoryFollowCurrentTrackStore(settings: FollowCurrentTrackSettings(isEnabled: true)))
        model.searchText = "Night"
        XCTAssertEqual(model.followCurrentTrackOutcome(for: .library), .hiddenByFilter)
        XCTAssertEqual(model.followCurrentTrackLibraryStatusText, "The current track is hidden by the library search or filters")
        XCTAssertEqual(model.followCurrentTrackScrollTarget(for: .queue), second.id)
        model.searchText = ""

        model.setLibraryGroupingByShow(true)
        guard let group = model.visibleShowGroups.first(where: { $0.tracks.contains(where: { $0.id == second.id }) }) else {
            return XCTFail("Expected a show group containing the current track")
        }
        model.toggleShowGroupCollapsed(group.id)
        XCTAssertEqual(model.followCurrentTrackOutcome(for: .library), .hiddenInCollapsedGroup)
        XCTAssertEqual(model.followCurrentTrackLibraryStatusText, "The current track is inside a collapsed show")
    }

    func testManualRequestScrollsEvenWhenFollowingIsOffAndReportsFailures() {
        let model = makeModel()
        let before = model.followCurrentTrackManualRequestCount
        XCTAssertTrue(model.requestFollowCurrentTrackNow())
        XCTAssertEqual(model.followCurrentTrackManualRequestCount, before + 1)
        XCTAssertEqual(model.followCurrentTrackStatusText, "Scrolled the library to the current track")
        XCTAssertNil(model.followCurrentTrackErrorText)

        model.searchText = "Night"
        XCTAssertFalse(model.requestFollowCurrentTrackNow())
        XCTAssertEqual(model.followCurrentTrackManualRequestCount, before + 2)
        XCTAssertEqual(model.followCurrentTrackErrorText, "The current track is hidden by the library search or filters")
        XCTAssertNil(model.followCurrentTrackStatusText)

        let empty = PlayerViewModel(controller: PlaybackController(engine: FollowCurrentTrackStubEngine()))
        XCTAssertFalse(empty.requestFollowCurrentTrackNow())
        XCTAssertEqual(empty.followCurrentTrackErrorText, "No track is selected to follow")
    }

    func testTokenChangesWithCurrentTrackAndResetAndViewsRender() {
        let model = makeModel(store: InMemoryFollowCurrentTrackStore(settings: FollowCurrentTrackSettings(isEnabled: true)))
        let token = model.followCurrentTrackLibraryToken
        XCTAssertTrue(model.playFromLibrary(trackID: third.id))
        XCTAssertNotEqual(model.followCurrentTrackLibraryToken, token)
        XCTAssertEqual(model.followCurrentTrackScrollTarget(for: .library), third.id)
        XCTAssertEqual(model.followCurrentTrackQueueToken, model.followCurrentTrackLibraryToken)

        XCTAssertTrue(model.resetFollowCurrentTrackSettings())
        XCTAssertEqual(model.followCurrentTrackSettings, .standard)
        XCTAssertFalse(model.resetFollowCurrentTrackSettings())

        model.presentFollowCurrentTrack()
        XCTAssertTrue(model.isFollowCurrentTrackPresented)
        XCTAssertNotNil(FollowCurrentTrackView(model: model) { model.closeFollowCurrentTrack() }.body)
        model.closeFollowCurrentTrack()
        XCTAssertFalse(model.isFollowCurrentTrackPresented)
        XCTAssertNotNil(LibraryTrackListView(model: model).body)
        XCTAssertNotNil(PlaybackQueueView(model: model).body)
        XCTAssertNotNil(AudioPlayerRootView(model: model).body)
    }
}
