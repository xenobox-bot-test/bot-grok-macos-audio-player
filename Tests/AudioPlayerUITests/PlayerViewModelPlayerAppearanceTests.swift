import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class PlayerAppearanceStubEngine: AudioEngine {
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
final class PlayerViewModelPlayerAppearanceTests: XCTestCase {
    private func makeModel(store: InMemoryPlayerAppearanceStore = InMemoryPlayerAppearanceStore(), library: [AudioTrack] = []) -> PlayerViewModel {
        PlayerViewModel(
            library: library,
            controller: PlaybackController(engine: PlayerAppearanceStubEngine()),
            playerAppearanceStore: store
        )
    }

    func testLoadsPersistedAppearanceAndRecoveryWarning() {
        let store = InMemoryPlayerAppearanceStore(
            settings: PlayerAppearanceSettings(theme: .dark, accent: .green),
            simulatedRecoveryWarning: "Appearance settings were corrupted and reset."
        )
        let model = makeModel(store: store)
        XCTAssertEqual(model.playerAppearanceSettings.theme, .dark)
        XCTAssertEqual(model.playerAppearancePreferredColorScheme, .dark)
        XCTAssertEqual(model.playerAppearanceAccentColor, .green)
        XCTAssertEqual(model.playerAppearanceRecoveryWarningText, "Appearance settings were corrupted and reset.")
        XCTAssertEqual(model.playerAppearanceButtonTitle, "Appearance *")
        model.dismissPlayerAppearanceRecoveryWarning()
        XCTAssertNil(model.playerAppearanceRecoveryWarningText)
    }

    func testThemeChoiceMapsToColorSchemeAndPersists() {
        let store = InMemoryPlayerAppearanceStore()
        let model = makeModel(store: store)
        XCTAssertNil(model.playerAppearancePreferredColorScheme)
        model.setPlayerAppearanceTheme(.light)
        XCTAssertEqual(model.playerAppearancePreferredColorScheme, .light)
        XCTAssertEqual(store.loadPlayerAppearanceSettingsWithRecovery().settings.theme, .light)
        XCTAssertEqual(store.saveCount, 1)
        model.setPlayerAppearanceTheme(.light)
        XCTAssertEqual(store.saveCount, 1)
        model.setPlayerAppearanceTheme(.system)
        XCTAssertNil(model.playerAppearancePreferredColorScheme)
    }

    func testAccentChoiceMapsToColorAndSystemAccentUsesNoOverride() {
        let model = makeModel()
        XCTAssertNil(model.playerAppearanceAccentColor)
        model.setPlayerAppearanceAccent(.purple)
        XCTAssertEqual(model.playerAppearanceAccentColor, .purple)
        XCTAssertEqual(model.playerAppearanceSwatchColor(for: .graphite), .gray)
        model.setPlayerAppearanceAccent(.system)
        XCTAssertNil(model.playerAppearanceAccentColor)
    }

    func testDensityChangesControlSizeAndRowPadding() {
        let model = makeModel()
        XCTAssertEqual(model.playerAppearanceControlSize, .regular)
        XCTAssertEqual(model.playerAppearanceRowVerticalPadding, 2)
        model.setPlayerAppearanceDensity(.compact)
        XCTAssertEqual(model.playerAppearanceControlSize, .small)
        XCTAssertEqual(model.playerAppearanceRowVerticalPadding, 0)
        model.setPlayerAppearanceDensity(.spacious)
        XCTAssertEqual(model.playerAppearanceControlSize, .large)
        XCTAssertEqual(model.playerAppearanceRowVerticalPadding, 7)
    }

    func testTextSizeChangesDynamicTypeSize() {
        let model = makeModel()
        XCTAssertEqual(model.playerAppearanceDynamicTypeSize, .large)
        model.setPlayerAppearanceTextSize(.small)
        XCTAssertEqual(model.playerAppearanceDynamicTypeSize, .small)
        model.setPlayerAppearanceTextSize(.extraLarge)
        XCTAssertEqual(model.playerAppearanceDynamicTypeSize, .xxLarge)
        XCTAssertEqual(model.playerAppearanceStatusText, "Match System, System Accent, Regular density, Extra Large text")
    }

    func testAlternatingRowsShadeOnlyOddVisibleRowsWhenEnabled() {
        let tracks = (0..<3).map { index in
            AudioTrack(url: URL(fileURLWithPath: "/lib/track\(index).mp3"), title: "Track \(index)", duration: 60)
        }
        let model = makeModel(library: tracks)
        let visible = model.visibleTracks
        XCTAssertEqual(visible.count, 3)
        XCTAssertEqual(model.playerAppearanceRowBackground(for: visible[1]), .clear)
        model.setPlayerAppearanceAlternatingRows(true)
        XCTAssertEqual(model.playerAppearanceRowBackground(for: visible[0]), .clear)
        XCTAssertEqual(model.playerAppearanceRowBackground(for: visible[1]), Color.primary.opacity(0.05))
        XCTAssertEqual(model.playerAppearanceRowBackground(for: visible[2]), .clear)
    }

    func testAlternatingRowsFollowDisplayedOrderWhenLibraryIsGroupedByShow() {
        let first = AudioTrack(url: URL(fileURLWithPath: "/lib/alpha-1.mp3"), title: "Alpha One", album: "Alpha", duration: 60, kind: .podcast)
        let pinned = AudioTrack(url: URL(fileURLWithPath: "/lib/beta-1.mp3"), title: "Beta One", album: "Beta", duration: 60, kind: .podcast)
        let third = AudioTrack(url: URL(fileURLWithPath: "/lib/alpha-2.mp3"), title: "Alpha Two", album: "Alpha", duration: 60, kind: .podcast)
        let model = makeModel(library: [first, pinned, third])
        XCTAssertTrue(model.setPinned(true, trackID: pinned.id))
        XCTAssertTrue(model.setLibraryGroupingByShow(true))
        XCTAssertTrue(model.isLibraryGroupingActive)
        XCTAssertEqual(model.visibleTracks.map(\.id), [first.id, pinned.id, third.id])
        XCTAssertEqual(model.playerAppearanceDisplayedLibraryTracks.map(\.id), [pinned.id, first.id, third.id])
        model.setPlayerAppearanceAlternatingRows(true)
        XCTAssertEqual(model.playerAppearanceRowBackground(for: pinned), .clear)
        XCTAssertEqual(model.playerAppearanceRowBackground(for: first), Color.primary.opacity(0.05))
        XCTAssertEqual(model.playerAppearanceRowBackground(for: third), .clear)
    }

    func testAlternatingRowsSkipTracksInsideCollapsedShowGroups() {
        let first = AudioTrack(url: URL(fileURLWithPath: "/lib/alpha-1.mp3"), title: "Alpha One", album: "Alpha", duration: 60, kind: .podcast)
        let second = AudioTrack(url: URL(fileURLWithPath: "/lib/alpha-2.mp3"), title: "Alpha Two", album: "Alpha", duration: 60, kind: .podcast)
        let third = AudioTrack(url: URL(fileURLWithPath: "/lib/beta-1.mp3"), title: "Beta One", album: "Beta", duration: 60, kind: .podcast)
        let model = makeModel(library: [first, second, third])
        XCTAssertTrue(model.setLibraryGroupingByShow(true))
        let alphaGroup = model.visibleShowGroups[0]
        XCTAssertEqual(alphaGroup.tracks.map(\.id), [first.id, second.id])
        model.toggleShowGroupCollapsed(alphaGroup.id)
        XCTAssertEqual(model.playerAppearanceDisplayedLibraryTracks.map(\.id), [third.id])
        model.setPlayerAppearanceAlternatingRows(true)
        XCTAssertEqual(model.playerAppearanceRowBackground(for: third), .clear)
    }

    func testResetRestoresDefaultsAndClearsCustomMarker() {
        let store = InMemoryPlayerAppearanceStore()
        let model = makeModel(store: store)
        XCTAssertFalse(model.resetPlayerAppearance())
        model.setPlayerAppearanceTheme(.dark)
        model.setPlayerAppearanceDensity(.compact)
        XCTAssertEqual(model.playerAppearanceButtonTitle, "Appearance *")
        XCTAssertTrue(model.resetPlayerAppearance())
        XCTAssertEqual(model.playerAppearanceSettings, .standard)
        XCTAssertEqual(store.loadPlayerAppearanceSettingsWithRecovery().settings, .standard)
        XCTAssertEqual(model.playerAppearanceButtonTitle, "Appearance")
        XCTAssertEqual(model.playerAppearanceStatusText, "Appearance reset to defaults")
    }

    func testPresentationFlagsOpenAndCloseTheSheet() {
        let model = makeModel()
        XCTAssertFalse(model.isPlayerAppearancePresented)
        model.presentPlayerAppearance()
        XCTAssertTrue(model.isPlayerAppearancePresented)
        model.closePlayerAppearance()
        XCTAssertFalse(model.isPlayerAppearancePresented)
    }
}
