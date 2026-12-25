import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelShowVolumeTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var store: InMemoryLibraryStore!
    private var preferences: InMemoryPlaybackPreferencesStore!
    private var daily: AudioTrack!
    private var dailySecond: AudioTrack!
    private var tech: AudioTrack!
    private var loose: AudioTrack!

    override func setUp() async throws {
        engine = StubAudioEngine()
        daily = AudioTrack(url: URL(fileURLWithPath: "/lib/daily-1.mp3"), title: "Daily 1", album: "Daily News", duration: 600, kind: .podcast)
        dailySecond = AudioTrack(url: URL(fileURLWithPath: "/lib/daily-2.mp3"), title: "Daily 2", album: "Daily News", duration: 600, kind: .podcast)
        tech = AudioTrack(url: URL(fileURLWithPath: "/lib/tech.mp3"), title: "Tech 1", album: "Tech Talk", duration: 900, kind: .podcast)
        loose = AudioTrack(url: URL(fileURLWithPath: "/lib/loose.mp3"), title: "Loose", duration: 120, kind: .music)
        store = InMemoryLibraryStore(tracks: [daily, dailySecond, tech, loose])
        preferences = InMemoryPlaybackPreferencesStore()
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: engine)
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(
            library: [daily, dailySecond, tech, loose],
            controller: controller,
            libraryStore: store,
            preferencesStore: preferences
        )
    }

    func testRememberingVolumeAppliesWhenReturningToTheShow() {
        let model = makeModel()
        XCTAssertTrue(model.playFromLibrary(trackID: daily.id))
        model.setVolume(0.4)
        XCTAssertTrue(model.rememberCurrentVolumeForCurrentShow())
        XCTAssertEqual(store.loadShowPlaybackVolumes().map(\.showName), ["Daily News"])
        XCTAssertFalse(model.rememberCurrentVolumeForCurrentShow())

        XCTAssertTrue(model.playFromLibrary(trackID: tech.id))
        model.setVolume(0.9)
        XCTAssertEqual(model.volume, 0.9, accuracy: 0.001)

        XCTAssertTrue(model.playFromLibrary(trackID: dailySecond.id))
        XCTAssertEqual(model.volume, 0.4, accuracy: 0.001)
        XCTAssertEqual(model.showVolumeBadgeText, "Show 40%")
    }

    func testChangingVolumeOnRememberedShowUpdatesOnlyThatShow() {
        let model = makeModel()
        model.playFromLibrary(trackID: daily.id)
        model.setVolume(0.5)
        model.rememberCurrentVolumeForCurrentShow()
        let savedDefault = preferences.loadPreferences().volume

        model.setVolumeFromSlider(0.25)
        XCTAssertEqual(store.loadShowPlaybackVolumes().first?.volume ?? -1, 0.25, accuracy: 0.001)
        XCTAssertEqual(model.defaultPlaybackVolume, savedDefault, accuracy: 0.001)
        XCTAssertEqual(preferences.loadPreferences().volume, savedDefault, accuracy: 0.001)

        model.playFromLibrary(trackID: tech.id)
        XCTAssertEqual(model.volume, savedDefault, accuracy: 0.001)
        model.increaseVolume()
        XCTAssertEqual(preferences.loadPreferences().volume, model.defaultPlaybackVolume, accuracy: 0.001)
    }

    func testForgettingRestoresDefaultAndReportsMissingShow() {
        let model = makeModel()
        model.playFromLibrary(trackID: tech.id)
        model.setVolume(0.8)
        model.playFromLibrary(trackID: daily.id)
        model.setVolume(0.3)
        XCTAssertTrue(model.rememberCurrentVolumeForCurrentShow())
        XCTAssertTrue(model.forgetVolumeForCurrentShow())
        XCTAssertEqual(model.volume, 0.8, accuracy: 0.001)
        XCTAssertFalse(model.forgetVolumeForCurrentShow())
        XCTAssertEqual(model.showVolumeErrorText, ShowPlaybackVolumeError.showNotRemembered.message)
        XCTAssertTrue(store.loadShowPlaybackVolumes().isEmpty)
    }

    func testTrackWithoutShowCannotRememberVolume() {
        let model = makeModel()
        XCTAssertFalse(model.rememberCurrentVolumeForCurrentShow())
        XCTAssertEqual(model.showVolumeErrorText, ShowPlaybackVolumeError.noCurrentShow.message)
        model.playFromLibrary(trackID: loose.id)
        XCTAssertFalse(model.canRememberVolumeForCurrentShow)
        XCTAssertFalse(model.rememberCurrentVolumeForCurrentShow())
        XCTAssertNil(model.showVolumeBadgeText)
    }

    func testEditingRememberedPercentValidatesInputAndAppliesToCurrentShow() throws {
        let model = makeModel()
        model.playFromLibrary(trackID: daily.id)
        model.setVolume(0.5)
        model.rememberCurrentVolumeForCurrentShow()
        let key = try XCTUnwrap(model.showPlaybackVolumes.first?.showKey)

        XCTAssertFalse(model.setRememberedVolume(percentText: "150", forShowKey: key))
        XCTAssertEqual(model.showVolumeErrorText, ShowPlaybackVolumeError.invalidVolume.message)
        XCTAssertEqual(model.volume, 0.5, accuracy: 0.001)

        XCTAssertTrue(model.setRememberedVolume(percentText: "20%", forShowKey: key))
        XCTAssertNil(model.showVolumeErrorText)
        XCTAssertEqual(model.volume, 0.2, accuracy: 0.001)

        XCTAssertFalse(model.setRememberedVolume(percentText: "30", forShowKey: "album:missing"))
        XCTAssertEqual(model.showVolumeErrorText, ShowPlaybackVolumeError.showNotRemembered.message)
    }

    func testRememberedVolumesReloadFromStoreAndForgetAll() {
        store.saveShowPlaybackVolumes([
            ShowPlaybackVolume(showKey: "album:tech talk", showName: "Tech Talk", volume: 0.15),
            ShowPlaybackVolume(showKey: "album:daily news", showName: "Daily News", volume: 0.65)
        ])
        let model = makeModel()
        XCTAssertEqual(model.rememberedShowVolumeCount, 2)
        XCTAssertEqual(model.visibleRememberedShowVolumes.map(\.showName), ["Daily News", "Tech Talk"])
        model.showVolumeSearchText = "tech"
        XCTAssertEqual(model.visibleRememberedShowVolumes.map(\.showName), ["Tech Talk"])
        model.showVolumeSearchText = "zzz"
        XCTAssertEqual(model.rememberedShowVolumesEmptyText, "No remembered show volumes match the search")

        let relaunched = makeModel()
        relaunched.playFromLibrary(trackID: tech.id)
        XCTAssertEqual(relaunched.volume, 0.15, accuracy: 0.001)

        XCTAssertTrue(relaunched.forgetAllShowVolumes())
        XCTAssertEqual(relaunched.volume, relaunched.defaultPlaybackVolume, accuracy: 0.001)
        XCTAssertFalse(relaunched.forgetAllShowVolumes())
        XCTAssertTrue(store.loadShowPlaybackVolumes().isEmpty)
        XCTAssertEqual(makeModel().rememberedShowVolumeCount, 0)
    }

    func testUseCurrentVolumeAsDefault() {
        let model = makeModel()
        model.playFromLibrary(trackID: daily.id)
        model.setVolume(0.45)
        model.rememberCurrentVolumeForCurrentShow()
        model.setVolume(0.7)
        XCTAssertTrue(model.useCurrentVolumeAsDefault())
        XCTAssertEqual(model.defaultPlaybackVolume, 0.7, accuracy: 0.001)
        XCTAssertEqual(preferences.loadPreferences().volume, 0.7, accuracy: 0.001)
        XCTAssertFalse(model.useCurrentVolumeAsDefault())
    }
}
