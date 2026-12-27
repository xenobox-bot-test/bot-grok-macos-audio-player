import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ToolLauncherModelTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("tool-launcher-ui-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        player = makeEmptyPlayer()
        player.toolLauncher.attach(store())
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> StudyFileStore<ToolLauncherState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("tool-launcher.json"))
    }

    private func makeEmptyPlayer() -> PlayerViewModel {
        PlayerViewModel(
            library: [],
            controller: PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine())
        )
    }

    func testKeyboardSelectionAndFilteredLaunch() throws {
        player.presentToolLauncher()
        let launcher = player.toolLauncher
        XCTAssertTrue(launcher.isPresented)
        XCTAssertEqual(launcher.selectedTool, launcher.visibleEntries.first?.tool)
        launcher.moveSelection(by: -1)
        XCTAssertEqual(launcher.selectedTool, launcher.visibleEntries.first?.tool)
        launcher.moveSelection(by: 1)
        XCTAssertEqual(launcher.selectedTool, launcher.visibleEntries[1].tool)
        launcher.moveSelection(by: 1_000)
        XCTAssertEqual(launcher.selectedTool, launcher.visibleEntries.last?.tool)

        launcher.category = .notebooks
        launcher.query = "recipes"
        XCTAssertEqual(launcher.selectedTool, .podcastCookbook)
        XCTAssertTrue(launcher.togglePinSelected())
        XCTAssertTrue(launcher.launchSelected())
        XCTAssertFalse(launcher.isPresented)
        XCTAssertEqual(launcher.saved.recentTools, [.podcastCookbook])
        XCTAssertFalse(launcher.launchSelected())
        XCTAssertEqual(launcher.takePendingLaunch(), .podcastCookbook)
        XCTAssertNil(launcher.takePendingLaunch())

        player.presentToolLauncher()
        XCTAssertEqual(launcher.query, "")
        XCTAssertNil(launcher.category)
        XCTAssertFalse(launcher.pinnedOnly)
        XCTAssertEqual(launcher.selectedTool, .podcastCookbook)
    }

    func testEmptyResultsAndCancellationDoNotLaunch() {
        player.presentToolLauncher()
        let launcher = player.toolLauncher
        launcher.query = "zzzzqqqq"
        XCTAssertNil(launcher.selectedTool)
        XCTAssertFalse(launcher.launchSelected())
        XCTAssertFalse(launcher.launchVisible(at: 0))
        XCTAssertFalse(launcher.togglePinSelected())
        launcher.moveSelection(by: 1)
        XCTAssertNil(launcher.selectedTool)
        launcher.resetFilters()
        XCTAssertEqual(launcher.visibleEntries.count, ToolLauncher.entries.count)
        launcher.cancel()
        XCTAssertFalse(launcher.isPresented)
        XCTAssertNil(launcher.takePendingLaunch())
        XCTAssertTrue(launcher.saved.recent.isEmpty)
        XCTAssertFalse(launcher.requestLaunch(.journal))
    }

    func testPinsAndRecentLaunchesSurvivePlayerRecreation() {
        player.presentToolLauncher()
        let launcher = player.toolLauncher
        XCTAssertTrue(launcher.togglePin(.journal))
        XCTAssertTrue(launcher.togglePin(.bookmarks))
        XCTAssertTrue(launcher.togglePin(.journal))
        XCTAssertTrue(launcher.requestLaunch(.journal))
        _ = launcher.takePendingLaunch()
        XCTAssertTrue(launcher.prepareDirectLaunch(.bookmarks))
        XCTAssertTrue(launcher.prepareDirectLaunch(.journal))

        let restored = makeEmptyPlayer()
        restored.toolLauncher.attach(store())
        XCTAssertEqual(restored.toolLauncher.saved.pinnedTools, [.bookmarks])
        XCTAssertEqual(restored.toolLauncher.saved.recentTools, [.journal, .bookmarks])

        restored.presentToolLauncher()
        restored.toolLauncher.pinnedOnly = true
        XCTAssertEqual(restored.toolLauncher.selectedTool, .bookmarks)
        XCTAssertTrue(restored.toolLauncher.togglePin(.bookmarks))
        XCTAssertTrue(restored.toolLauncher.visibleEntries.isEmpty)
        XCTAssertNil(restored.toolLauncher.selectedTool)
        XCTAssertTrue(restored.toolLauncher.clearRecent())
        XCTAssertEqual(try? store().load()?.recentTools, [])
    }

    func testCorruptedPersistenceRecoversAutomaticallyAndKeepsBackup() throws {
        let damaged = Data("not json".utf8)
        try damaged.write(to: store().fileURL)
        let launcher = ToolLauncherModel()
        launcher.attach(store())
        XCTAssertFalse(launcher.loadFailed)
        XCTAssertNotNil(launcher.errorText)
        XCTAssertEqual(launcher.saved, ToolLauncherState())
        XCTAssertEqual(try Data(contentsOf: store().backupURL), damaged)
        XCTAssertEqual(try store().load(), ToolLauncherState())
        XCTAssertTrue(launcher.togglePin(.equalizer))
        XCTAssertNil(launcher.errorText)
        XCTAssertEqual(try store().load()?.pinnedTools, [.equalizer])
    }

    func testFailedRecoveryBlocksWritesUntilRetrySucceeds() throws {
        let damaged = Data("broken".utf8)
        try damaged.write(to: store().fileURL)
        try FileManager.default.createDirectory(at: store().backupURL, withIntermediateDirectories: true)
        let launcher = ToolLauncherModel()
        launcher.attach(store())
        XCTAssertTrue(launcher.loadFailed)
        XCTAssertFalse(launcher.togglePin(.journal))
        XCTAssertEqual(try Data(contentsOf: store().fileURL), damaged)

        launcher.present()
        XCTAssertTrue(launcher.requestLaunch(.journal))
        XCTAssertEqual(launcher.takePendingLaunch(), .journal)
        XCTAssertTrue(launcher.saved.recent.isEmpty)

        try FileManager.default.removeItem(at: store().backupURL)
        launcher.reload()
        XCTAssertFalse(launcher.loadFailed)
        XCTAssertEqual(try Data(contentsOf: store().backupURL), damaged)
        XCTAssertTrue(launcher.togglePin(.journal))
    }

    func testSaveFailureKeepsPreviousPreferences() throws {
        let launcher = player.toolLauncher
        XCTAssertTrue(launcher.togglePin(.journal))
        try FileManager.default.removeItem(at: store().fileURL)
        try FileManager.default.createDirectory(at: store().fileURL, withIntermediateDirectories: true)
        XCTAssertFalse(launcher.togglePin(.bookmarks))
        XCTAssertEqual(launcher.saved.pinnedTools, [.journal])
        XCTAssertNotNil(launcher.errorText)
    }

    func testToolsRequiringCurrentEpisodeBecomeAvailableAfterSelection() throws {
        player.presentToolLauncher()
        let launcher = player.toolLauncher
        XCTAssertNotNil(launcher.availabilityMessage(for: .audioInfo))
        XCTAssertFalse(launcher.requestLaunch(.audioInfo))
        XCTAssertFalse(launcher.requestLaunch(.episodeNote))
        XCTAssertTrue(launcher.isPresented)
        XCTAssertTrue(launcher.saved.recent.isEmpty)
        launcher.cancel()

        let episode = AudioTrack(url: directory.appendingPathComponent("episode.mp3"), title: "Morning Show", album: "Daily", duration: 1_200, kind: .podcast)
        let loaded = PlayerViewModel(
            library: [episode],
            controller: PlaybackController(playlist: Playlist(tracks: [episode], currentTrackID: episode.id), engine: StubAudioEngine())
        )
        XCTAssertTrue(loaded.selectQueueTrack(id: episode.id))
        loaded.presentToolLauncher()
        XCTAssertNil(loaded.toolLauncher.availabilityMessage(for: .audioInfo))
        XCTAssertTrue(loaded.toolLauncher.requestLaunch(.audioInfo))
        let tool = try XCTUnwrap(loaded.toolLauncher.takePendingLaunch())
        XCTAssertTrue(loaded.openPlayerTool(tool))
        XCTAssertTrue(loaded.isTrackAudioInspectorPresented)
        XCTAssertTrue(loaded.openPlayerTool(.episodeNote))
        XCTAssertNotNil(loaded.episodeNoteEditorTrack)
    }

    func testEveryPlayerToolOpensItsDestination() {
        let destinations: [(ToolLauncherTool, (PlayerViewModel) -> Bool)] = [
            (.duplicates, { $0.isDuplicateTracksPresented }),
            (.journal, { $0.isListeningJournalPresented }),
            (.calendar, { $0.isListeningCalendarPresented }),
            (.catchUp, { $0.isCatchUpPlannerPresented }),
            (.binge, { $0.isBingeBuilderPresented }),
            (.bookmarks, { $0.isAllBookmarksPresented }),
            (.episodeSpeeds, { $0.isEpisodeSpeedOverridesPresented }),
            (.followedShows, { $0.isFollowedShowsPresented }),
            (.inbox, { $0.isFollowedShowInboxPresented }),
            (.autoplay, { $0.isShowAutoplayPresented }),
            (.priorities, { $0.isShowPriorityPresented }),
            (.fileHealth, { $0.isLibraryFileHealthPresented }),
            (.recap, { $0.isListeningRecapPresented }),
            (.storage, { $0.isStorageUsagePresented }),
            (.retention, { $0.isRetentionPolicyPresented }),
            (.sessionMix, { $0.isSessionMixPresented }),
            (.cadence, { $0.isShowCadencePresented }),
            (.sponsorSkip, { $0.isSponsorSkipPresented }),
            (.series, { $0.isSeriesTrackerPresented }),
            (.digest, { $0.isEpisodeDigestPresented }),
            (.equalizer, { $0.isAudioEQPresented }),
            (.guests, { $0.isGuestDirectoryPresented }),
            (.mediaRecovery, { $0.isMediaRecoveryPresented }),
            (.highlights, { $0.isHighlightReelPresented }),
            (.opml, { $0.isOPMLCatalogPresented }),
            (.research, { $0.isEpisodeResearchPresented }),
            (.focus, { $0.isFocusListeningPresented }),
            (.bulk, { $0.isLibraryBulkSelectionPresented }),
            (.playedThreshold, { $0.isPlayedThresholdPresented }),
            (.speedTrainer, { $0.isSpeedTrainerPresented }),
            (.quietHours, { $0.isQuietHoursPresented }),
            (.alarm, { $0.isWakeUpAlarmPresented }),
            (.appearance, { $0.isPlayerAppearancePresented }),
            (.driving, { $0.isDrivingModeSettingsPresented }),
            (.miniPlayer, { $0.miniPlayerSettings.isOpen }),
            (.ambient, { $0.isAmbientSoundPresented }),
            (.fadeIn, { $0.isPlaybackFadeInPresented }),
            (.fadeOut, { $0.isPauseFadeOutPresented }),
            (.previousRestart, { $0.isPreviousTrackRestartPresented }),
            (.dockBadge, { $0.isDockBadgePresented }),
            (.notifications, { $0.isFinishNotificationsPresented }),
            (.volumeStep, { $0.isVolumeStepPresented }),
            (.launchVolume, { $0.isLaunchVolumePresented }),
            (.followCurrent, { $0.isFollowCurrentTrackPresented }),
            (.continuousPlay, { $0.isContinuousPlayPresented }),
            (.speedPresets, { $0.isSpeedPresetsPresented }),
            (.launchPlayback, { $0.isLaunchPlaybackPresented }),
            (.removedTracks, { $0.isRemovedTracksPresented }),
            (.trackGap, { $0.isTrackGapPresented }),
            (.keepAwake, { $0.isKeepAwakePresented }),
            (.queueSnapshots, { $0.isQueueSnapshotsPresented }),
            (.commands, { $0.isCommandPalettePresented }),
            (.transcript, { $0.isTranscriptPanelPresented }),
            (.lyrics, { $0.isLyricsPanelPresented }),
            (.shortcuts, { $0.isShortcutListPresented }),
            (.showVolumes, { $0.isShowVolumeListPresented })
        ]
        let local: Set<ToolLauncherTool> = [
            .portableBundle,
            .contentIntegrity,
            .dictationPractice,
            .dictationReview,
            .weeklyStudyPlan,
            .clipStitcher,
            .podcastGlossary,
            .podcastRecommendations,
            .musicDiscoveries,
            .podcastCookbook,
            .travelPlanner,
            .predictions,
            .podcastQuizzes,
            .podcastDebates,
            .podcastTimelines,
            .podcastPlaceAtlas,
            .speakerMap,
            .speakerSearch,
            .podcastQA,
            .speakerShadowing,
            .podcastReadingList,
            .podcastActions,
            .weeklyActionReview,
            .monthlyActionReview,
            .reviewReplay,
            .statistics
        ]
        let covered = Set(destinations.map { $0.0 }).union(local).union([.audioInfo, .episodeNote])
        XCTAssertEqual(covered, Set(ToolLauncherTool.allCases))
        for (tool, isOpen) in destinations {
            let target = makeEmptyPlayer()
            target.presentToolLauncher()
            XCTAssertTrue(target.toolLauncher.requestLaunch(tool), tool.rawValue)
            XCTAssertEqual(target.toolLauncher.takePendingLaunch(), tool)
            XCTAssertTrue(target.openPlayerTool(tool), tool.rawValue)
            XCTAssertTrue(isOpen(target), tool.rawValue)
            XCTAssertEqual(target.toolLauncher.saved.recentTools, [tool])
        }
        for tool in local {
            XCTAssertFalse(player.openPlayerTool(tool))
        }
    }

    func testLauncherAndMainPlayerViewsBuild() {
        player.presentToolLauncher()
        let launcher = player.toolLauncher
        launcher.togglePin(.podcastCookbook)
        let views: [AnyView] = [
            AnyView(ToolLauncherSheetView(model: player)),
            AnyView(ToolLauncherQuickAccessBar(player: player, launcher: launcher, open: { _ in })),
            AnyView(AudioPlayerRootView(model: player))
        ]
        for view in views {
            let host = NSHostingView(rootView: view)
            host.frame = NSRect(x: 0, y: 0, width: 900, height: 650)
            host.layoutSubtreeIfNeeded()
            XCTAssertEqual(host.frame.width, 900)
        }
        launcher.query = "zzzzqqqq"
        let empty = NSHostingView(rootView: ToolLauncherSheetView(model: player))
        empty.frame = NSRect(x: 0, y: 0, width: 680, height: 560)
        empty.layoutSubtreeIfNeeded()
        XCTAssertEqual(empty.frame.height, 560)
    }
}
