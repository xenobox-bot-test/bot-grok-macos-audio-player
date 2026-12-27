import AppKit
import SwiftUI
import AudioPlayerCore
import AudioPlayerUI

@main
struct AudioPlayerApp: App {
    @StateObject private var model: PlayerViewModel

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let directory = support.appendingPathComponent("AudioPlayer", isDirectory: true)
        let storeURL = directory.appendingPathComponent("library.json")
        let resumeURL = directory.appendingPathComponent("resume.json")
        let preferencesURL = directory.appendingPathComponent("preferences.json")
        let artworkPreferencesURL = directory.appendingPathComponent("artwork-preferences.json")
        let menuBarPlayerPreferencesURL = directory.appendingPathComponent("menu-bar-player-preferences.json")
        let waveformPreferencesURL = directory.appendingPathComponent("waveform-preferences.json")
        let audioOutputPreferencesURL = directory.appendingPathComponent("audio-output-preferences.json")
        let nowPlayingPreferencesURL = directory.appendingPathComponent("now-playing-preferences.json")
        let folderWatchPreferencesURL = directory.appendingPathComponent("folder-watch-preferences.json")
        let lyricsPreferencesURL = directory.appendingPathComponent("lyrics-preferences.json")
        let outputDisconnectPausePreferencesURL = directory.appendingPathComponent("output-disconnect-pause-preferences.json")
        let speedBoostPreferencesURL = directory.appendingPathComponent("speed-boost-preferences.json")
        let queueSnapshotsURL = directory.appendingPathComponent("queue-snapshots.json")
        let quietHoursURL = directory.appendingPathComponent("quiet-hours.json")
        let speedTrainerURL = directory.appendingPathComponent("speed-trainer.json")
        let playedThresholdURL = directory.appendingPathComponent("played-threshold.json")
        let libraryBulkSelectionURL = directory.appendingPathComponent("library-bulk-selection.json")
        let focusListeningURL = directory.appendingPathComponent("focus-listening.json")
        let wakeUpAlarmURL = directory.appendingPathComponent("wake-up-alarm.json")
        let playerAppearanceURL = directory.appendingPathComponent("player-appearance.json")
        let drivingModeURL = directory.appendingPathComponent("driving-mode.json")
        let miniPlayerURL = directory.appendingPathComponent("mini-player.json")
        let ambientSoundURL = directory.appendingPathComponent("ambient-sound.json")
        let playbackFadeInURL = directory.appendingPathComponent("playback-fade-in.json")
        let dockBadgeURL = directory.appendingPathComponent("dock-badge.json")
        let finishNotificationURL = directory.appendingPathComponent("finish-notifications.json")
        let volumeStepURL = directory.appendingPathComponent("volume-step.json")
        let launchVolumeURL = directory.appendingPathComponent("launch-volume.json")
        let followCurrentTrackURL = directory.appendingPathComponent("follow-current-track.json")
        let continuousPlayURL = directory.appendingPathComponent("continuous-play.json")
        let speedPresetsURL = directory.appendingPathComponent("speed-presets.json")
        let launchPlaybackURL = directory.appendingPathComponent("launch-playback.json")
        let removedTracksURL = directory.appendingPathComponent("removed-tracks.json")
        let trackGapURL = directory.appendingPathComponent("track-gap.json")
        let keepAwakeURL = directory.appendingPathComponent("keep-awake.json")
        let transcriptTimingOffsetURL = directory.appendingPathComponent("transcript-timing-offset.json")
        let trackColorLabelURL = directory.appendingPathComponent("track-color-labels.json")
        let pauseFadeOutURL = directory.appendingPathComponent("pause-fade-out.json")
        let previousTrackRestartURL = directory.appendingPathComponent("previous-track-restart.json")
        let audioOutputDeviceLister = CoreAudioOutputDeviceLister()
        let viewModel = PlayerViewModel(
            controller: PlaybackController(
                engine: AVFoundationAudioEngine(),
                resumeStore: FileResumePositionStore(fileURL: resumeURL)
            ),
            libraryStore: FileLibraryStore(fileURL: storeURL),
            preferencesStore: FilePlaybackPreferencesStore(fileURL: preferencesURL),
            artworkPreferencesStore: FileTrackArtworkPreferencesStore(fileURL: artworkPreferencesURL),
            menuBarPlayerPreferencesStore: FileMenuBarPlayerPreferencesStore(fileURL: menuBarPlayerPreferencesURL),
            waveformPreferencesStore: FileWaveformPreferencesStore(fileURL: waveformPreferencesURL),
            audioOutputPreferencesStore: FileAudioOutputPreferencesStore(fileURL: audioOutputPreferencesURL),
            audioOutputDeviceLister: audioOutputDeviceLister,
            audioOutputDeviceObserver: audioOutputDeviceLister,
            nowPlayingPreferencesStore: FileNowPlayingPreferencesStore(fileURL: nowPlayingPreferencesURL),
            nowPlayingCenter: SystemNowPlayingCenter(),
            sourceFolderWatchPreferencesStore: FileLibraryFolderWatchPreferencesStore(fileURL: folderWatchPreferencesURL),
            lyricsPreferencesStore: FileLyricsPreferencesStore(fileURL: lyricsPreferencesURL),
            outputDisconnectPausePreferencesStore: FileOutputDisconnectPausePreferencesStore(fileURL: outputDisconnectPausePreferencesURL),
            speedBoostPreferencesStore: FileSpeedBoostPreferencesStore(fileURL: speedBoostPreferencesURL),
            queueSnapshotStore: FileQueueSnapshotStore(fileURL: queueSnapshotsURL),
            quietHoursStore: FileQuietHoursStore(fileURL: quietHoursURL),
            speedTrainerStore: FileSpeedTrainerStore(fileURL: speedTrainerURL),
            playedThresholdStore: FilePlayedThresholdStore(fileURL: playedThresholdURL),
            libraryBulkSelectionStore: FileLibraryBulkSelectionStore(fileURL: libraryBulkSelectionURL),
            focusListeningStore: FileFocusListeningStore(fileURL: focusListeningURL),
            wakeUpAlarmStore: FileWakeUpAlarmStore(fileURL: wakeUpAlarmURL),
            playerAppearanceStore: FilePlayerAppearanceStore(fileURL: playerAppearanceURL),
            drivingModeStore: FileDrivingModeStore(fileURL: drivingModeURL),
            miniPlayerStore: FileMiniPlayerStore(fileURL: miniPlayerURL),
            ambientSoundStore: FileAmbientSoundStore(fileURL: ambientSoundURL),
            ambientSoundDriver: AVFoundationAmbientSoundDriver(),
            playbackFadeInStore: FilePlaybackFadeInStore(fileURL: playbackFadeInURL),
            dockBadgeStore: FileDockBadgeStore(fileURL: dockBadgeURL),
            dockBadgeDisplay: SystemDockBadgeDisplay(),
            finishNotificationStore: FileFinishNotificationStore(fileURL: finishNotificationURL),
            finishNotificationDelivery: Bundle.main.bundleIdentifier == nil ? UnavailableFinishNotificationDelivery() : SystemFinishNotificationDelivery(),
            volumeStepStore: FileVolumeStepStore(fileURL: volumeStepURL),
            launchVolumeStore: FileLaunchVolumeStore(fileURL: launchVolumeURL),
            followCurrentTrackStore: FileFollowCurrentTrackStore(fileURL: followCurrentTrackURL),
            continuousPlayStore: FileContinuousPlayStore(fileURL: continuousPlayURL),
            speedPresetStore: FileSpeedPresetStore(fileURL: speedPresetsURL),
            launchPlaybackStore: FileLaunchPlaybackStore(fileURL: launchPlaybackURL),
            removedTracksStore: FileRemovedTracksStore(fileURL: removedTracksURL),
            trackGapStore: FileTrackGapStore(fileURL: trackGapURL),
            keepAwakeStore: FileKeepAwakeStore(fileURL: keepAwakeURL),
            keepAwakeActivityManager: SystemKeepAwakeActivityManager(),
            transcriptTimingOffsetStore: FileTranscriptTimingOffsetStore(fileURL: transcriptTimingOffsetURL),
            trackColorLabelStore: FileTrackColorLabelStore(fileURL: trackColorLabelURL),
            pauseFadeOutStore: FilePauseFadeOutStore(fileURL: pauseFadeOutURL),
            previousTrackRestartStore: FilePreviousTrackRestartStore(fileURL: previousTrackRestartURL)
        )
        viewModel.attachMiniPlayerTranscriptExportStore(
            MiniPlayerJSONFileStore(fileURL: directory.appendingPathComponent("mini-player-transcript-export.json"))
        )
        viewModel.attachMiniPlayerFlashcardStore(
            MiniPlayerJSONFileStore(fileURL: directory.appendingPathComponent("mini-player-flashcards.json"))
        )
        viewModel.attachMiniPlayerLibraryTranscriptStore(
            MiniPlayerJSONFileStore(fileURL: directory.appendingPathComponent("mini-player-library-transcript-search.json"))
        )
        viewModel.portableBundles.attach(
            MiniPlayerJSONFileStore<PortableBundleSavedState>(fileURL: directory.appendingPathComponent("portable-audio-bundles.json"))
        )
        viewModel.bookmarkTours.attach(
            MiniPlayerJSONFileStore<BookmarkTourState>(fileURL: directory.appendingPathComponent("bookmark-tours.json"))
        )
        viewModel.contentIntegrity.attach(
            MiniPlayerJSONFileStore<ContentIntegritySavedState>(fileURL: directory.appendingPathComponent("content-integrity.json"))
        )
        viewModel.dictationPractice.attach(
            MiniPlayerJSONFileStore<DictationPracticeSavedState>(fileURL: directory.appendingPathComponent("dictation-practice.json"))
        )
        viewModel.dictationReview.attach(
            StudyFileStore<DictationReviewState>(fileURL: directory.appendingPathComponent("dictation-review.json"))
        )
        viewModel.weeklyStudyPlan.attach(
            StudyFileStore<WeeklyStudyState>(fileURL: directory.appendingPathComponent("weekly-study-plan.json"))
        )
        viewModel.clipStitcher.attach(
            StudyFileStore<ClipStitchState>(fileURL: directory.appendingPathComponent("clip-stitcher.json"))
        )
        viewModel.podcastGlossary.attach(
            StudyFileStore<PodcastGlossaryState>(fileURL: directory.appendingPathComponent("podcast-glossary.json"))
        )
        viewModel.podcastRecommendations.attach(
            StudyFileStore<PodcastRecommendationState>(fileURL: directory.appendingPathComponent("podcast-recommendations.json"))
        )
        viewModel.podcastMusicDiscoveries.attach(
            StudyFileStore<PodcastMusicState>(fileURL: directory.appendingPathComponent("podcast-music-discoveries.json"))
        )
        viewModel.podcastCookbook.attach(
            StudyFileStore<PodcastCookbookState>(fileURL: directory.appendingPathComponent("podcast-cookbook.json"))
        )
        viewModel.podcastTravelPlanner.attach(
            StudyFileStore<PodcastTravelState>(fileURL: directory.appendingPathComponent("podcast-travel-planner.json"))
        )
        viewModel.podcastPredictions.attach(
            StudyFileStore<PodcastPredictionState>(fileURL: directory.appendingPathComponent("podcast-predictions.json"))
        )
        viewModel.podcastQuizzes.attach(
            StudyFileStore<PodcastQuizState>(fileURL: directory.appendingPathComponent("podcast-quizzes.json"))
        )
        viewModel.podcastDebates.attach(
            StudyFileStore<PodcastDebateState>(fileURL: directory.appendingPathComponent("podcast-debates.json"))
        )
        viewModel.podcastTimelines.attach(
            StudyFileStore<PodcastTimelineState>(fileURL: directory.appendingPathComponent("podcast-timelines.json"))
        )
        viewModel.podcastPlaceAtlas.attach(
            StudyFileStore<PodcastAtlasState>(fileURL: directory.appendingPathComponent("podcast-place-atlas.json"))
        )
        viewModel.speakerMap.attach(
            StudyFileStore<SpeakerMapState>(fileURL: directory.appendingPathComponent("speaker-map.json"))
        )
        viewModel.speakerSearch.attach(
            StudyFileStore<SpeakerSearchState>(fileURL: directory.appendingPathComponent("speaker-search.json"))
        )
        viewModel.podcastQA.attach(
            StudyFileStore<PodcastQAState>(fileURL: directory.appendingPathComponent("podcast-qa.json"))
        )
        viewModel.speakerShadowing.attach(
            StudyFileStore<SpeakerShadowingState>(fileURL: directory.appendingPathComponent("speaker-shadowing.json"))
        )
        viewModel.podcastReadingList.attach(
            StudyFileStore<ReadingListState>(fileURL: directory.appendingPathComponent("podcast-reading-list.json"))
        )
        viewModel.podcastActions.attach(
            StudyFileStore<PodcastActionState>(fileURL: directory.appendingPathComponent("podcast-action-items.json"))
        )
        viewModel.weeklyActionReview.attach(
            StudyFileStore<WeeklyReviewState>(fileURL: directory.appendingPathComponent("weekly-action-review.json"))
        )
        viewModel.monthlyActionReview.attach(
            StudyFileStore<MonthlyReviewState>(fileURL: directory.appendingPathComponent("monthly-action-review.json"))
        )
        viewModel.reviewReplay.attach(
            StudyFileStore<ReviewReplayState>(fileURL: directory.appendingPathComponent("review-replay-playlists.json"))
        )
        viewModel.chapterPlaylists.attach(
            StudyFileStore<ChapterPlaylistState>(fileURL: directory.appendingPathComponent("chapter-playlists.json"))
        )
        viewModel.chapterPlaylists.timelineEditor.connect(player: viewModel)
        viewModel.chapterPlaylists.libraryBackup.connect(player: viewModel)
        viewModel.toolLauncher.attach(
            StudyFileStore<ToolLauncherState>(fileURL: directory.appendingPathComponent("tool-launcher.json"))
        )
        _model = StateObject(wrappedValue: viewModel)
    }

    var body: some Scene {
        WindowGroup {
            AudioPlayerRootView(
                model: model,
                onRequestImportFolder: { presentFolderPanel() },
                onRequestImportFiles: { presentFilePanel() }
            )
            .preferredColorScheme(model.playerAppearancePreferredColorScheme)
            .playerAppearanceAccent(model.playerAppearanceAccentColor)
            .controlSize(model.playerAppearanceControlSize)
            .dynamicTypeSize(model.playerAppearanceDynamicTypeSize)
        }
        .commands {
            PlaybackShortcutCommands(model: model)
            MenuBarPlayerCommands(model: model)
            MiniPlayerCommands(model: model)
            AmbientSoundCommands(model: model)
        }

        MenuBarExtra(isInserted: Binding(
            get: { model.showsMenuBarPlayer },
            set: { model.setShowsMenuBarPlayer($0) }
        )) {
            MenuBarPlayerView(model: model)
        } label: {
            MenuBarPlayerLabel(model: model)
        }
        .menuBarExtraStyle(.window)
    }

    @MainActor
    private func presentFolderPanel() {
        let panel = AudioImportPanel.configureFolderPanel()
        guard panel.runModal() == .OK else { return }
        let urls = panel.urls
        Task { @MainActor in
            for url in urls {
                await model.importFolder(url)
            }
        }
    }

    @MainActor
    private func presentFilePanel() {
        let panel = AudioImportPanel.configureFilePanel()
        guard panel.runModal() == .OK else { return }
        let urls = panel.urls
        Task { @MainActor in
            await model.importAudio(from: urls)
        }
    }
}
