import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelListeningProfileTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var store: InMemoryLibraryStore!
    private var model: PlayerViewModel!
    private var episode: AudioTrack!
    private var clock = Date(timeIntervalSince1970: 1_700_000_000)

    override func setUp() async throws {
        engine = StubAudioEngine()
        episode = AudioTrack(url: URL(fileURLWithPath: "/lib/ep.mp3"), title: "Tech Talk", album: "Daily Dev", duration: 1200, kind: .podcast)
        store = InMemoryLibraryStore(tracks: [episode!])
        model = makeModel()
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: engine)
        controller.analyzesSilenceOnLoad = false
        let vm = PlayerViewModel(library: [episode], controller: controller, libraryStore: store)
        vm.currentDate = { [unowned self] in self.clock }
        return vm
    }

    func testCaptureCurrentSettingsAndPersist() {
        model.setRate(1.5)
        model.setVolume(0.65)
        model.setStereoBalance(-0.25)
        model.setBackwardSkipSeconds(10)
        model.setForwardSkipSeconds(30)
        model.setSilenceSkipping(enabled: true)
        _ = model.setCrossfadeLength(.sixSeconds)
        model.setCrossfade(enabled: true)

        let id = model.saveCurrentSettingsAsListeningProfile(name: "Studio", icon: .headphones, isPinned: true)
        XCTAssertNotNil(id)
        XCTAssertNil(model.listeningProfileErrorText)
        XCTAssertEqual(model.listeningProfilesSidebarTitle, "Profiles (1)")

        let saved = model.listeningProfile(id: id!)
        XCTAssertEqual(saved?.settings.playbackRate ?? 0, 1.5, accuracy: 0.01)
        XCTAssertEqual(saved?.settings.volume ?? 0, 0.65, accuracy: 0.01)
        XCTAssertEqual(saved?.settings.stereoBalance ?? 0, -0.25, accuracy: 0.01)
        XCTAssertEqual(saved?.settings.backwardSkipSeconds, 10)
        XCTAssertEqual(saved?.settings.forwardSkipSeconds, 30)
        XCTAssertEqual(saved?.settings.silenceSkippingEnabled, true)
        XCTAssertEqual(saved?.settings.crossfadeEnabled, true)
        XCTAssertEqual(saved?.settings.crossfadeLength, .sixSeconds)

        let reloaded = makeModel()
        XCTAssertEqual(reloaded.totalListeningProfileCount, 1)
        XCTAssertEqual(reloaded.listeningProfiles.first?.name, "Studio")
    }

    func testApplyProfileUpdatesPlayerAndRevertRestoresPreviousSettings() {
        model.setRate(1.0)
        model.setVolume(0.8)
        model.setBackwardSkipSeconds(15)
        model.setForwardSkipSeconds(15)
        model.setSilenceSkipping(enabled: false)
        model.setCrossfade(enabled: false)

        let bedtimeSettings = ListeningProfileSettings(
            playbackRate: 0.85,
            volume: 0.45,
            stereoBalance: 0.1,
            backwardSkipSeconds: 10,
            forwardSkipSeconds: 30,
            silenceSkippingEnabled: true,
            crossfadeEnabled: true,
            crossfadeLength: .eightSeconds,
            sleepTimerMinutes: 25
        )
        let id = model.createListeningProfile(name: "Night", icon: .moon, settings: bedtimeSettings)!

        XCTAssertTrue(model.applyListeningProfile(id: id))
        XCTAssertEqual(model.activeListeningProfileID, id)
        XCTAssertTrue(model.canRevertListeningProfile)
        XCTAssertEqual(model.controller.rate.value, 0.85, accuracy: 0.01)
        XCTAssertEqual(model.volume, 0.45, accuracy: 0.01)
        XCTAssertEqual(model.stereoBalance, 0.1, accuracy: 0.01)
        XCTAssertEqual(model.backwardSkipSeconds, 10)
        XCTAssertEqual(model.forwardSkipSeconds, 30)
        XCTAssertTrue(model.isSilenceSkippingEnabled)
        XCTAssertTrue(model.isCrossfadeEnabled)
        XCTAssertEqual(model.crossfadeLength, .eightSeconds)
        XCTAssertTrue(model.sleepTimer.isActive)

        XCTAssertTrue(model.revertToSettingsBeforeProfile())
        XCTAssertNil(model.activeListeningProfileID)
        XCTAssertFalse(model.canRevertListeningProfile)
        XCTAssertEqual(model.controller.rate.value, 1.0, accuracy: 0.01)
        XCTAssertEqual(model.volume, 0.8, accuracy: 0.01)
        XCTAssertEqual(model.backwardSkipSeconds, 15)
        XCTAssertEqual(model.forwardSkipSeconds, 15)
        XCTAssertFalse(model.isSilenceSkippingEnabled)
        XCTAssertFalse(model.isCrossfadeEnabled)
        XCTAssertFalse(model.sleepTimer.isActive)

        XCTAssertFalse(model.revertToSettingsBeforeProfile())
        XCTAssertEqual(model.listeningProfileErrorText, ListeningProfileError.noPreviousSettings.message)
    }

    func testInstallBuiltInProfilesSkipsDuplicates() {
        let first = model.installBuiltInListeningProfiles()
        XCTAssertEqual(first, 4)
        let second = model.installBuiltInListeningProfiles()
        XCTAssertEqual(second, 0)
        XCTAssertEqual(model.totalListeningProfileCount, 4)
    }

    func testEditDuplicatePinAndDeleteClearsActiveState() {
        let id = model.createListeningProfile(name: "Base", icon: .car, settings: ListeningProfileSettings())!
        XCTAssertTrue(model.applyListeningProfile(id: id))
        let dupID = model.duplicateListeningProfile(id: id)
        XCTAssertNotNil(dupID)
        XCTAssertTrue(model.toggleListeningProfilePinned(id: dupID!))
        XCTAssertEqual(model.visibleListeningProfiles.first?.id, dupID)

        XCTAssertTrue(model.updateListeningProfile(
            id: id,
            name: "Renamed Base",
            icon: .bolt,
            settings: ListeningProfileSettings(playbackRate: 1.6),
            isPinned: false
        ))
        XCTAssertEqual(model.listeningProfile(id: id)?.name, "Renamed Base")

        XCTAssertTrue(model.deleteListeningProfile(id: id))
        XCTAssertNil(model.activeListeningProfileID)
        XCTAssertEqual(model.totalListeningProfileCount, 1)
    }

    func testSidebarSelectionExclusivity() {
        XCTAssertTrue(model.selectListeningProfiles())
        XCTAssertTrue(model.isListeningProfilesSelected)
        XCTAssertFalse(model.isEpisodeLinksSelected)

        XCTAssertTrue(model.selectEpisodeLinks())
        XCTAssertFalse(model.isListeningProfilesSelected)
        XCTAssertTrue(model.isEpisodeLinksSelected)
    }
}
