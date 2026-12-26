import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelSpeedPresetsTests: XCTestCase {
    private let episode = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.mp3"), title: "Episode", album: "Daily Brief", duration: 600, kind: .podcast)

    private func makeModel(store: InMemorySpeedPresetStore = InMemorySpeedPresetStore()) -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: [episode], currentTrackID: episode.id), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(library: [episode], controller: controller, speedPresetStore: store)
    }

    func testDefaultsHaveNoPresetsAndBuiltInMenu() {
        let model = PlayerViewModel(controller: PlaybackController(engine: StubAudioEngine()))
        XCTAssertTrue(model.speedPresets.isEmpty)
        XCTAssertEqual(model.speedPresetButtonTitle, "Speed Presets")
        XCTAssertEqual(model.speedPresetSummaryText, "No saved speeds")
        XCTAssertEqual(model.speedMenuRates, PlayerControlBarRates.builtIn)
        XCTAssertFalse(model.currentRateIsSavedSpeedPreset)
        XCTAssertEqual(model.speedPresetShortcutStepsText, "Speed shortcuts use the built-in steps 0.5x, 0.75x, 1.0x, 1.25x, 1.5x, 1.75x, 2.0x")
    }

    func testLoadsPersistedPresetsAndRecoveryWarning() {
        let store = InMemorySpeedPresetStore(
            library: SpeedPresetLibrary(presets: [SpeedPreset(name: "Night", rate: 1.15)]),
            simulatedRecoveryWarning: "Speed Presets were corrupted and reset."
        )
        let model = makeModel(store: store)
        XCTAssertEqual(model.speedPresets.map(\.name), ["Night"])
        XCTAssertEqual(model.speedPresetButtonTitle, "Speed Presets (1)")
        XCTAssertEqual(model.speedPresetRecoveryWarningText, "Speed Presets were corrupted and reset.")
        model.dismissSpeedPresetRecoveryWarning()
        XCTAssertNil(model.speedPresetRecoveryWarningText)
    }

    func testAddingPresetsPersistsAndReportsErrors() {
        let store = InMemorySpeedPresetStore()
        let model = makeModel(store: store)
        XCTAssertTrue(model.addSpeedPreset(rateText: "1.35x", name: " Night "))
        XCTAssertEqual(model.speedPresets.map(\.rate), [1.35])
        XCTAssertEqual(model.speedPresets.first?.name, "Night")
        XCTAssertEqual(model.speedPresetStatusText, "Saved Night at 1.35x")
        XCTAssertEqual(store.savedLibrary.presets.count, 1)
        XCTAssertEqual(store.saveCount, 1)

        XCTAssertFalse(model.addSpeedPreset(rateText: "1.35", name: "Again"))
        XCTAssertEqual(model.speedPresetErrorText, "1.35x is already saved as Night")
        XCTAssertFalse(model.addSpeedPreset(rateText: "1.6", name: "night"))
        XCTAssertEqual(model.speedPresetErrorText, "Another saved speed already uses that name")
        XCTAssertFalse(model.addSpeedPreset(rateText: "soon", name: ""))
        XCTAssertEqual(model.speedPresetErrorText, "Enter a speed from 0.5x to 2.0x")
        XCTAssertEqual(store.saveCount, 1)

        model.setRate(1.2)
        XCTAssertTrue(model.saveCurrentRateAsSpeedPreset())
        XCTAssertEqual(model.speedPresets.map(\.rate), [1.35, 1.2])
        XCTAssertTrue(model.currentRateIsSavedSpeedPreset)
        XCTAssertEqual(model.speedPresetButtonTitle, "Speed Presets (2)")
    }

    func testApplyingPresetChangesRateAndMenuShowsPresetNames() {
        let model = makeModel()
        model.addSpeedPreset(rateText: "1.35", name: "Night")
        model.addSpeedPreset(rateText: "1.1", name: "")
        let night = model.speedPresets[0]
        XCTAssertEqual(model.speedPresetRowTitle(night), "Night  1.35x")
        XCTAssertEqual(model.speedPresetRowTitle(model.speedPresets[1]), "1.1x")
        XCTAssertTrue(model.applySpeedPreset(night.id))
        XCTAssertEqual(model.rate.value, 1.35, accuracy: 0.001)
        XCTAssertTrue(model.isSpeedPresetApplied(night))
        XCTAssertEqual(model.speedPresetStatusText, "Speed set to 1.35x")
        XCTAssertEqual(model.speedPresetAppliedCount, 1)
        XCTAssertFalse(model.applySpeedPreset(night.id))
        XCTAssertEqual(model.speedPresetStatusText, "Already playing at 1.35x")
        XCTAssertFalse(model.applySpeedPreset(UUID()))
        XCTAssertEqual(model.speedPresetErrorText, "That saved speed no longer exists")

        XCTAssertEqual(model.speedMenuRates, [0.5, 0.75, 1.0, 1.1, 1.25, 1.35, 1.5, 1.75, 2.0])
        XCTAssertEqual(model.speedMenuLabel(for: 1.35), "1.35x  Night")
        XCTAssertEqual(model.speedMenuLabel(for: 1.1), "1.1x")
        XCTAssertEqual(model.speedMenuLabel(for: 1.5), "1.5x")
        XCTAssertTrue(model.setSpeedPresetsShownInSpeedMenu(false))
        XCTAssertFalse(model.setSpeedPresetsShownInSpeedMenu(false))
        XCTAssertEqual(model.speedMenuRates, [0.5, 0.75, 1.0, 1.25, 1.35, 1.5, 1.75, 2.0])
        XCTAssertEqual(model.speedMenuLabel(for: 1.35), "1.35x")
    }

    func testEditingMovingAndRemovingPresets() {
        let store = InMemorySpeedPresetStore()
        let model = makeModel(store: store)
        model.addSpeedPreset(rateText: "1.8", name: "Fast")
        model.addSpeedPreset(rateText: "0.9", name: "Slow")
        model.addSpeedPreset(rateText: "1.35", name: "Medium")
        let fast = model.speedPresets[0]
        let slow = model.speedPresets[1]
        let medium = model.speedPresets[2]

        XCTAssertFalse(model.canMoveSpeedPreset(fast.id, by: -1))
        XCTAssertTrue(model.canMoveSpeedPreset(fast.id, by: 1))
        XCTAssertTrue(model.moveSpeedPreset(fast.id, by: 1))
        XCTAssertEqual(model.speedPresets.map(\.id), [slow.id, fast.id, medium.id])
        XCTAssertFalse(model.moveSpeedPreset(fast.id, by: 0))

        XCTAssertTrue(model.canSortSpeedPresetsByRate)
        XCTAssertTrue(model.sortSpeedPresetsByRate())
        XCTAssertEqual(model.speedPresets.map(\.id), [slow.id, medium.id, fast.id])
        XCTAssertFalse(model.canSortSpeedPresetsByRate)

        XCTAssertTrue(model.updateSpeedPreset(medium.id, rateText: "1.4x", name: "Commute"))
        XCTAssertEqual(model.speedPresetLibrary.preset(id: medium.id)?.name, "Commute")
        XCTAssertFalse(model.updateSpeedPreset(medium.id, rateText: "0.9", name: "Commute"))
        XCTAssertEqual(model.speedPresetErrorText, "0.9x is already saved as Slow")
        XCTAssertFalse(model.updateSpeedPreset(medium.id, rateText: "1.4", name: "Commute"))

        XCTAssertTrue(model.removeSpeedPreset(slow.id))
        XCTAssertEqual(model.speedPresetStatusText, "Removed Slow")
        XCTAssertFalse(model.removeSpeedPreset(slow.id))
        XCTAssertEqual(store.savedLibrary.presets.map(\.name), ["Commute", "Fast"])
        XCTAssertTrue(model.removeAllSpeedPresets())
        XCTAssertEqual(model.speedPresetStatusText, "Removed 2 saved speeds")
        XCTAssertFalse(model.removeAllSpeedPresets())
    }

    func testSpeedShortcutsStepThroughPresetsWhenEnabled() {
        let model = makeModel()
        model.addSpeedPreset(rateText: "1.1", name: "")
        model.addSpeedPreset(rateText: "1.8", name: "")
        model.setRate(1.0)
        XCTAssertTrue(model.changeSpeedByShortcut(faster: true))
        XCTAssertEqual(model.rate.value, 1.25, accuracy: 0.001)

        XCTAssertTrue(model.setSpeedPresetsUsedForShortcuts(true))
        XCTAssertFalse(model.setSpeedPresetsUsedForShortcuts(true))
        XCTAssertEqual(model.speedPresetShortcutStepsText, "Speed shortcuts step through 1.0x, 1.1x, 1.8x")
        model.setRate(1.0)
        XCTAssertTrue(model.changeSpeedByShortcut(faster: true))
        XCTAssertEqual(model.rate.value, 1.1, accuracy: 0.001)
        XCTAssertTrue(model.changeSpeedByShortcut(faster: true))
        XCTAssertEqual(model.rate.value, 1.8, accuracy: 0.001)
        XCTAssertFalse(model.changeSpeedByShortcut(faster: true))
        XCTAssertTrue(model.changeSpeedByShortcut(faster: false))
        XCTAssertEqual(model.rate.value, 1.1, accuracy: 0.001)
    }

    func testPresentationAndReset() {
        let store = InMemorySpeedPresetStore()
        let model = makeModel(store: store)
        model.presentSpeedPresets()
        XCTAssertTrue(model.isSpeedPresetsPresented)
        model.closeSpeedPresets()
        XCTAssertFalse(model.isSpeedPresetsPresented)
        XCTAssertFalse(model.resetSpeedPresets())
        model.addSpeedPreset(rateText: "1.35", name: "Night")
        model.setSpeedPresetsShownInSpeedMenu(false)
        XCTAssertTrue(model.resetSpeedPresets())
        XCTAssertEqual(model.speedPresetLibrary, .standard)
        XCTAssertEqual(store.savedLibrary, .standard)
        XCTAssertEqual(model.speedPresetStatusText, "Speed Presets reset to defaults")
    }
}

private enum PlayerControlBarRates {
    static let builtIn: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0]
}
