import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class ShortcutStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1

    func load(url: URL) throws {
        isLoaded = true
        isPlaying = false
        duration = 600
        currentTime = 0
    }

    func play() -> Bool {
        guard isLoaded else { return false }
        isPlaying = true
        return true
    }

    func pause() { isPlaying = false }

    func stop() {
        isPlaying = false
        currentTime = 0
    }
}

@MainActor
final class PlayerViewModelShortcutTests: XCTestCase {
    private var engine: ShortcutStubEngine!
    private var preferences: InMemoryPlaybackPreferencesStore!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = ShortcutStubEngine()
        first = AudioTrack(url: URL(fileURLWithPath: "/lib/one.m4a"), title: "Episode One", album: "Daily Tech", duration: 600, kind: .podcast)
        second = AudioTrack(url: URL(fileURLWithPath: "/lib/two.m4a"), title: "Episode Two", album: "Daily Tech", duration: 600, kind: .podcast)
        preferences = InMemoryPlaybackPreferencesStore()
        model = makeModel()
    }

    private func makeModel() -> PlayerViewModel {
        let tracks = [first!, second!]
        let controller = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: tracks.first?.id),
            engine: engine
        )
        return PlayerViewModel(library: tracks, controller: controller, preferencesStore: preferences)
    }

    func testDefaultsAreShownWhenNothingIsCustomized() {
        XCTAssertEqual(model.shortcutDisplayText(for: .togglePlayPause), "⌘K")
        XCTAssertEqual(model.shortcutDisplayText(for: .nextTrack), "⌘→")
        XCTAssertFalse(model.hasCustomizedShortcuts)
        XCTAssertEqual(model.visibleShortcutGroups, PlaybackShortcutGroup.allCases)
    }

    func testPlayPauseShortcutTogglesPlayback() {
        XCTAssertTrue(model.playFromLibrary(trackID: first.id))
        XCTAssertTrue(model.isPlaying)
        XCTAssertTrue(model.performShortcut(.togglePlayPause))
        XCTAssertFalse(model.isPlaying)
        XCTAssertTrue(model.performShortcut(.togglePlayPause))
        XCTAssertTrue(model.isPlaying)
    }

    func testSkipShortcutsMoveByTheConfiguredSkipIntervals() {
        model.playFromLibrary(trackID: first.id)
        model.seek(to: 100)
        model.setForwardSkipSeconds(30)
        model.setBackwardSkipSeconds(10)
        model.performShortcut(.skipForward)
        XCTAssertEqual(model.currentTime, 130, accuracy: 0.01)
        model.performShortcut(.skipBackward)
        XCTAssertEqual(model.currentTime, 120, accuracy: 0.01)
    }

    func testTrackShortcutsMoveToNextAndPreviousTrack() {
        model.playFromLibrary(trackID: first.id)
        model.performShortcut(.nextTrack)
        XCTAssertEqual(model.currentTrack?.id, second.id)
        model.performShortcut(.previousTrack)
        XCTAssertEqual(model.currentTrack?.id, first.id)
    }

    func testVolumeAndMuteShortcutsChangeVolume() {
        let start = model.volume
        model.performShortcut(.volumeDown)
        XCTAssertLessThan(model.volume, start)
        model.performShortcut(.volumeUp)
        XCTAssertEqual(model.volume, start, accuracy: 0.001)
        XCTAssertFalse(model.isMuted)
        model.performShortcut(.toggleMute)
        XCTAssertTrue(model.isMuted)
    }

    func testSpeedShortcutsStepThroughSpeedOptionsAndStopAtTheEnds() {
        XCTAssertEqual(model.rate.value, 1.0, accuracy: 0.001)
        XCTAssertTrue(model.performShortcut(.speedUp))
        XCTAssertEqual(model.rate.value, 1.25, accuracy: 0.001)
        XCTAssertTrue(model.performShortcut(.speedDown))
        XCTAssertTrue(model.performShortcut(.speedDown))
        XCTAssertEqual(model.rate.value, 0.75, accuracy: 0.001)
        while model.performShortcut(.speedDown) {}
        XCTAssertEqual(model.rate.value, 0.5, accuracy: 0.001)
        XCTAssertFalse(model.performShortcut(.speedDown))
        while model.performShortcut(.speedUp) {}
        XCTAssertEqual(model.rate.value, 2.0, accuracy: 0.001)
        XCTAssertFalse(model.performShortcut(.speedUp))
    }

    func testShuffleRepeatFavoriteAndBookmarkShortcutsChangeTheCurrentTrack() {
        model.playFromLibrary(trackID: first.id)
        model.seek(to: 42)
        let shuffle = model.isShuffleEnabled
        model.performShortcut(.toggleShuffle)
        XCTAssertNotEqual(model.isShuffleEnabled, shuffle)
        let repeatMode = model.repeatMode
        model.performShortcut(.cycleRepeat)
        XCTAssertNotEqual(model.repeatMode, repeatMode)
        XCTAssertTrue(model.performShortcut(.toggleFavorite))
        XCTAssertTrue(model.isFavorite(first.id))
        XCTAssertTrue(model.performShortcut(.addBookmark))
        XCTAssertEqual(model.currentTrackBookmarks.count, 1)
    }

    func testShowShortcutListShortcutOpensTheList() {
        XCTAssertFalse(model.isShortcutListPresented)
        XCTAssertTrue(model.performShortcut(.showShortcutList))
        XCTAssertTrue(model.isShortcutListPresented)
    }

    func testChapterShortcutsDoNothingWithoutChapters() {
        model.playFromLibrary(trackID: first.id)
        XCTAssertFalse(model.performShortcut(.nextChapter))
        XCTAssertFalse(model.performShortcut(.previousChapter))
    }

    func testCustomShortcutIsSavedAndReloadedByANewModel() {
        let custom = PlaybackShortcutBinding.character("j", .control)
        XCTAssertEqual(model.assignShortcut(custom, to: .togglePlayPause), .changed)
        XCTAssertEqual(model.shortcutDisplayText(for: .togglePlayPause), "⌃J")
        XCTAssertTrue(model.isShortcutCustomized(.togglePlayPause))
        let reloaded = makeModel()
        XCTAssertEqual(reloaded.shortcutBinding(for: .togglePlayPause), custom)
        XCTAssertEqual(reloaded.customizedShortcutCount, 1)
    }

    func testConflictingShortcutIsRejectedAndNotSaved() {
        let savesBefore = preferences.saveCount
        XCTAssertEqual(model.assignShortcut(.character("k", .command), to: .stop), .conflictsWith(.togglePlayPause))
        XCTAssertEqual(model.shortcutDisplayText(for: .stop), "⌘.")
        XCTAssertEqual(preferences.saveCount, savesBefore)
        XCTAssertEqual(model.shortcutChangeMessage(.conflictsWith(.togglePlayPause), for: .stop), "Already used by Play or Pause")
    }

    func testRejectedShortcutExplainsWhy() {
        XCTAssertEqual(model.assignShortcut(.character("j", .shift), to: .stop), .needsModifier)
        XCTAssertEqual(model.assignShortcut(.character("w", .command), to: .stop), .reservedBySystem)
        XCTAssertNotNil(model.shortcutChangeMessage(.needsModifier, for: .stop))
        XCTAssertEqual(model.shortcutChangeMessage(.reservedBySystem, for: .stop), "macOS already uses this shortcut")
        XCTAssertNil(model.shortcutChangeMessage(.changed, for: .stop))
    }

    func testClearedShortcutShowsNoneAndSurvivesReload() {
        XCTAssertEqual(model.clearShortcut(for: .toggleMute), .changed)
        XCTAssertEqual(model.shortcutDisplayText(for: .toggleMute), "None")
        XCTAssertNil(model.shortcutBinding(for: .toggleMute))
        XCTAssertEqual(model.clearShortcut(for: .toggleMute), .unchanged)
        XCTAssertNil(makeModel().shortcutBinding(for: .toggleMute))
    }

    func testResetRestoresOneShortcutAndResetAllRestoresEveryShortcut() {
        model.assignShortcut(.character("j", .control), to: .togglePlayPause)
        model.clearShortcut(for: .stop)
        XCTAssertEqual(model.customizedShortcutCount, 2)
        XCTAssertEqual(model.resetShortcut(for: .togglePlayPause), .changed)
        XCTAssertEqual(model.shortcutDisplayText(for: .togglePlayPause), "⌘K")
        XCTAssertTrue(model.resetAllShortcuts())
        XCTAssertFalse(model.hasCustomizedShortcuts)
        XCTAssertEqual(model.shortcutDisplayText(for: .stop), "⌘.")
        XCTAssertFalse(model.resetAllShortcuts())
        XCTAssertTrue(makeModel().shortcutAssignments.isEmpty)
    }

    func testSearchFiltersShortcutRowsByTitleAndShortcutText() {
        model.shortcutSearchText = "chapter"
        XCTAssertEqual(model.visibleShortcutGroups, [.navigation])
        XCTAssertEqual(model.shortcutActions(in: .navigation), [.previousChapter, .nextChapter])
        model.shortcutSearchText = "⌘K"
        XCTAssertEqual(model.shortcutActions(in: .playback), [.togglePlayPause])
        model.shortcutSearchText = "no such shortcut"
        XCTAssertTrue(model.hasNoShortcutSearchMatches)
        model.clearShortcutSearch()
        XCTAssertFalse(model.hasNoShortcutSearchMatches)
        XCTAssertEqual(model.visibleShortcutGroups, PlaybackShortcutGroup.allCases)
    }

    func testSavingOtherPreferencesKeepsCustomShortcuts() {
        model.assignShortcut(.character("j", .control), to: .togglePlayPause)
        model.setVolume(0.4)
        model.toggleMute()
        XCTAssertEqual(preferences.loadPreferences().shortcutAssignments["togglePlayPause"], .bound(.character("j", .control)))
        XCTAssertEqual(makeModel().shortcutBinding(for: .togglePlayPause), .character("j", .control))
    }
}
