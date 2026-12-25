import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelTimeBudgetTests: XCTestCase {
    private var engine: StubAudioEngine!
    private var store: InMemoryLibraryStore!
    private var model: PlayerViewModel!
    private var shortEp: AudioTrack!
    private var mediumEp: AudioTrack!
    private var longEp: AudioTrack!
    private var clock = Date(timeIntervalSince1970: 1_700_000_000)

    override func setUp() async throws {
        engine = StubAudioEngine()
        shortEp = AudioTrack(url: URL(fileURLWithPath: "/lib/short.mp3"), title: "Short News", album: "Daily News", duration: 10 * 60, kind: .podcast)
        mediumEp = AudioTrack(url: URL(fileURLWithPath: "/lib/med.mp3"), title: "Mid Interview", album: "Dev Pod", duration: 20 * 60, kind: .podcast)
        longEp = AudioTrack(url: URL(fileURLWithPath: "/lib/long.mp3"), title: "Deep Dive", album: "Tech Deep", duration: 90 * 60, kind: .podcast)
        store = InMemoryLibraryStore(tracks: [shortEp!, mediumEp!, longEp!])
        model = makeModel()
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: engine)
        controller.analyzesSilenceOnLoad = false
        let vm = PlayerViewModel(library: [shortEp, mediumEp, longEp], controller: controller, libraryStore: store)
        vm.currentDate = { [unowned self] in self.clock }
        return vm
    }

    func testPlanFitsTracksRespectsHiddenTracksAndPlaybackSpeed() {
        model.activeTimeBudgetMinutes = 30
        model.activeTimeBudgetSource = .allLibrary
        model.activeTimeBudgetStrategy = .bestFit
        model.activeTimeBudgetUseEffectiveSpeed = false

        let plan = model.currentTimeBudgetPlan
        XCTAssertEqual(Set(plan.items.map(\.trackID)), Set([shortEp.id, mediumEp.id]))
        XCTAssertEqual(plan.skippedTooLongCount, 1)

        _ = model.hideTrack(shortEp.id)
        let afterHide = model.currentTimeBudgetPlan
        XCTAssertEqual(afterHide.items.map(\.trackID), [mediumEp.id])

        model.setRate(2.0)
        model.activeTimeBudgetMinutes = 45
        model.activeTimeBudgetUseEffectiveSpeed = true
        let withSpeed = model.currentTimeBudgetPlan
        XCTAssertEqual(withSpeed.items.map(\.trackID), [longEp.id])
    }

    func testPlaySessionAndAppendToUpNext() {
        model.activeTimeBudgetMinutes = 30
        model.activeTimeBudgetSource = .allLibrary
        model.activeTimeBudgetStrategy = .libraryOrder
        model.activeTimeBudgetUseEffectiveSpeed = false

        XCTAssertTrue(model.playTimeBudgetPlan())
        XCTAssertEqual(model.currentTrack?.id, shortEp.id)
        XCTAssertTrue(model.controller.queue.contains(where: { $0.id == mediumEp.id }))

        let readded = model.appendTimeBudgetPlanToQueue()
        XCTAssertEqual(readded, 0)
        XCTAssertEqual(model.timeBudgetStatusText, "All planned episodes are already in Up Next")
    }

    func testPlaySessionReportsErrorWhenNoTracksFit() {
        model.activeTimeBudgetMinutes = 5
        model.activeTimeBudgetSource = .allLibrary
        model.activeTimeBudgetUseEffectiveSpeed = false

        XCTAssertFalse(model.playTimeBudgetPlan())
        XCTAssertEqual(model.timeBudgetErrorText, TimeBudgetError.noTracksFit.message)
    }

    func testSaveApplyUpdateDeletePresetsAndPersistence() {
        model.activeTimeBudgetMinutes = 45
        model.activeTimeBudgetOverflowMinutes = 5
        model.activeTimeBudgetSource = .listenLater
        model.activeTimeBudgetStrategy = .libraryOrder

        let id = model.saveCurrentTimeBudgetAsPreset(name: "Train Ride")
        XCTAssertNotNil(id)
        XCTAssertEqual(model.timeBudgetsSidebarTitle, "Time Budgets (1)")

        model.activeTimeBudgetMinutes = 15
        model.activeTimeBudgetSource = .allLibrary
        XCTAssertTrue(model.applyTimeBudgetPreset(id: id!))
        XCTAssertEqual(model.activeTimeBudgetMinutes, 45)
        XCTAssertEqual(model.activeTimeBudgetOverflowMinutes, 5)
        XCTAssertEqual(model.activeTimeBudgetSource, .listenLater)

        XCTAssertTrue(model.updateTimeBudgetPreset(
            id: id!,
            name: "Express Train",
            budgetMinutes: 50,
            overflowMinutes: 0,
            source: .unplayedOnly,
            strategy: .bestFit,
            useEffectivePlaybackSpeed: true,
            maxTracks: 3
        ))
        XCTAssertEqual(model.timeBudgetPreset(id: id!)?.name, "Express Train")

        let reloaded = makeModel()
        XCTAssertEqual(reloaded.totalTimeBudgetPresetCount, 1)
        XCTAssertEqual(reloaded.timeBudgetPresets.first?.name, "Express Train")

        XCTAssertTrue(model.deleteTimeBudgetPreset(id: id!))
        XCTAssertEqual(model.totalTimeBudgetPresetCount, 0)
    }

    func testInstallStarterPresetsAndSidebarExclusivity() {
        XCTAssertEqual(model.installBuiltInTimeBudgetPresets(), 3)
        XCTAssertEqual(model.installBuiltInTimeBudgetPresets(), 0)

        XCTAssertTrue(model.selectTimeBudgets())
        XCTAssertTrue(model.isTimeBudgetsSelected)
        XCTAssertFalse(model.isListeningProfilesSelected)

        XCTAssertTrue(model.selectListeningProfiles())
        XCTAssertFalse(model.isTimeBudgetsSelected)
        XCTAssertTrue(model.isListeningProfilesSelected)
    }
}
