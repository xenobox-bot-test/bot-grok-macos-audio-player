import AppKit
import UniformTypeIdentifiers
import Combine
import SwiftUI
import AudioPlayerCore

public struct AudioPlayerRootView: View {
    @ObservedObject private var model: PlayerViewModel
    private let onRequestImportFolder: (() -> Void)?
    private let onRequestImportFiles: (() -> Void)?
    @State private var isShowingListeningStatistics = false
    @State private var showsDictationPractice = false
    @State private var showsDictationReview = false
    @State private var showsWeeklyStudyPlan = false
    @State private var showsClipStitcher = false
    @State private var showsPodcastMusicDiscoveries = false
    @State private var showsPodcastPredictions = false
    @State private var showsPodcastQuizzes = false
    @State private var showsPodcastDebates = false
    @State private var showsPodcastTimelines = false
    @State private var showsPodcastPlaceAtlas = false
    @State private var showsSpeakerMap = false
    @State private var showsSpeakerSearch = false
    @State private var showsPodcastQA = false
    @State private var showsSpeakerShadowing = false
    @State private var showsPodcastReadingList = false
    @State private var showsPodcastActions = false
    @State private var showsWeeklyActionReview = false
    @State private var showsMonthlyActionReview = false
    @State private var showsReviewReplay = false
    @State private var reviewReminderDestination = ReviewReminderDestination.playlist
    @State private var showsPodcastTravelPlanner = false
    @State private var showsPodcastCookbook = false
    @State private var showsPodcastRecommendations = false
    @State private var showsPodcastGlossary = false
    @State private var showsContentIntegrity = false
    @State private var showsPortableBundle = false

    public init(
        model: PlayerViewModel,
        onRequestImportFolder: (() -> Void)? = nil,
        onRequestImportFiles: (() -> Void)? = nil
    ) {
        self.model = model
        self.onRequestImportFolder = onRequestImportFolder
        self.onRequestImportFiles = onRequestImportFiles
    }

    public var body: some View {
        NavigationSplitView {
            LibrarySidebarView(model: model, onRequestAddFolder: onRequestImportFolder)
        } content: {
            LibraryTrackListView(model: model)
        } detail: {
            HSplitView {
                PlaybackQueueView(model: model)
                ChaptersAndBookmarksView(model: model)
                if model.isTranscriptPanelPresented {
                    TranscriptView(model: model)
                }
                if model.isLyricsPanelPresented {
                    LyricsView(model: model)
                }
            }
        }
        .safeAreaInset(edge: .top) {
            VStack(spacing: 0) {
                ToolLauncherQuickAccessBar(player: model, launcher: model.toolLauncher, open: openLaunchedTool)
                ChapterPlaylistBanner(player: model, playlists: model.chapterPlaylists)
                PendingChapterMainBanner(alerts: model.chapterPlaylists.pendingAlerts)
                ReviewReminderBanner(
                    replay: model.reviewReplay,
                    onStart: {
                        if model.reviewReplay.reminders.openReview() {
                            reviewReminderDestination = .recall
                            showsReviewReplay = true
                        }
                    },
                    onSettings: {
                        reviewReminderDestination = .settings
                        showsReviewReplay = true
                    }
                )
                if let warning = model.libraryRecoveryWarningText, !model.isLibraryRecoveryWarningDismissed {
                    LibraryRecoveryWarningBanner(model: model, warning: warning)
                }
                if let warning = model.resumeRecoveryWarningText, !model.isResumeRecoveryWarningDismissed {
                    ResumeRecoveryWarningBanner(model: model, warning: warning)
                }
                if let warning = model.preferencesRecoveryWarningText, !model.isPreferencesRecoveryWarningDismissed {
                    PreferencesRecoveryWarningBanner(model: model, warning: warning)
                }
                if let dropSummary = model.libraryDropSummaryText {
                    LibraryDropSummaryBanner(model: model, summary: dropSummary)
                } else if let summary = model.importSummaryText {
                    ImportSummaryBanner(model: model, summary: summary)
                }
            }
        }
        .modifier(ReviewReminderMonitoring(player: model, replay: model.reviewReplay))
        .modifier(PendingChapterAlertMonitoring(player: model, alerts: model.chapterPlaylists.pendingAlerts))
        .modifier(ChapterInsightsMonitoring(player: model))
        .modifier(ChapterAudioProfileMonitoring(player: model))
        .modifier(SmartChapterPlaylistMonitoring(player: model))
        .modifier(ChapterTimelineEditorMonitoring(player: model))
        .safeAreaInset(edge: .bottom) {
            PlayerControlBar(model: model)
        }
        .overlay {
            if model.isLibraryDropTargeted {
                LibraryDropTargetOverlay()
            }
        }
        .overlay {
            if model.isDrivingModeActive {
                DrivingModeView(model: model)
            }
        }
        .background {
            MiniPlayerPanelSync(model: model)
        }
        .task {
            await model.runSourceFolderWatchLoop()
        }
        .onDrop(of: [.fileURL], isTargeted: libraryDropTargetBinding) { providers in
            guard !providers.isEmpty else { return false }
            Task { @MainActor in
                let urls = await LibraryDropReader.fileURLs(from: providers)
                await model.importDroppedItems(urls)
            }
            return true
        }
        .sheet(isPresented: $model.isArtworkDetailPresented) {
            TrackArtworkDetailView(model: model)
        }
        .sheet(isPresented: $isShowingListeningStatistics) {
            ListeningStatisticsView(model: model) { isShowingListeningStatistics = false }
        }
        .sheet(isPresented: $model.isShortcutListPresented) {
            KeyboardShortcutListView(model: model) { model.isShortcutListPresented = false }
        }
        .sheet(isPresented: $model.isShowVolumeListPresented) {
            ShowVolumesView(model: model) { model.isShowVolumeListPresented = false }
        }
        .sheet(isPresented: $model.isDuplicateTracksPresented) {
            DuplicateTracksView(model: model) { model.isDuplicateTracksPresented = false }
        }
        .sheet(isPresented: $model.isListeningJournalPresented) {
            ListeningJournalView(model: model) { model.isListeningJournalPresented = false }
        }
        .sheet(isPresented: $model.isListeningCalendarPresented) {
            ListeningCalendarView(model: model) { model.isListeningCalendarPresented = false }
        }
        .sheet(isPresented: $model.isCatchUpPlannerPresented) {
            CatchUpPlannerView(model: model) { model.closeCatchUpPlanner() }
        }
        .sheet(isPresented: $model.isBingeBuilderPresented) {
            BingeBuilderView(model: model) { model.closeBingeBuilder() }
        }
        .sheet(isPresented: $model.isAllBookmarksPresented) {
            AllBookmarksView(model: model) { model.closeAllBookmarks() }
        }
        .sheet(isPresented: $model.isEpisodeSpeedOverridesPresented) {
            EpisodeSpeedOverridesView(model: model) { model.closeEpisodeSpeedOverrides() }
        }
        .sheet(isPresented: $model.isFollowedShowsPresented) {
            FollowedShowsView(model: model) { model.closeFollowedShows() }
        }
        .sheet(isPresented: $model.isFollowedShowInboxPresented) {
            FollowedShowInboxView(model: model) { model.closeFollowedShowInbox() }
        }
        .sheet(isPresented: $model.isShowAutoplayPresented) {
            ShowAutoplayView(model: model) { model.closeShowAutoplay() }
        }
        .sheet(isPresented: $model.isShowPriorityPresented) {
            ShowPriorityView(model: model) { model.closeShowPriority() }
        }
        .sheet(isPresented: $model.isLibraryFileHealthPresented) {
            LibraryFileHealthView(model: model) { model.closeLibraryFileHealth() }
        }
        .sheet(isPresented: $model.isListeningRecapPresented) {
            ListeningRecapView(model: model) { model.closeListeningRecap() }
        }
        .sheet(isPresented: $model.isStorageUsagePresented) {
            StorageUsageView(model: model) { model.closeStorageUsage() }
        }
        .sheet(isPresented: $model.isRetentionPolicyPresented) {
            RetentionPolicyView(model: model) { model.closeRetentionPolicy() }
        }
        .sheet(isPresented: $model.isSessionMixPresented) {
            SessionMixView(model: model) { model.closeSessionMix() }
        }
        .sheet(isPresented: $model.isShowCadencePresented) {
            ShowCadenceView(model: model) { model.closeShowCadence() }
        }
        .sheet(isPresented: $model.isSponsorSkipPresented) {
            SponsorSegmentView(model: model) { model.closeSponsorSkip() }
        }
        .sheet(isPresented: $model.isSeriesTrackerPresented) {
            SeriesTrackerView(model: model) { model.closeSeriesTracker() }
        }
        .sheet(isPresented: $model.isEpisodeDigestPresented) {
            EpisodeDigestView(model: model) { model.closeEpisodeDigest() }
        }
        .sheet(isPresented: $model.isAudioEQPresented) {
            AudioEQView(model: model) { model.closeAudioEQ() }
        }
        .sheet(isPresented: $model.isGuestDirectoryPresented) {
            GuestDirectoryView(model: model) { model.closeGuestDirectory() }
        }
        .sheet(isPresented: $model.isMediaRecoveryPresented) {
            MediaRecoveryVaultView(model: model) { model.closeMediaRecovery() }
        }
        .sheet(isPresented: $model.isHighlightReelPresented) {
            HighlightReelStudioView(model: model) { model.closeHighlightReelStudio() }
        }
        .sheet(isPresented: $model.isOPMLCatalogPresented) {
            OPMLCatalogView(model: model) { model.closeOPMLCatalog() }
        }
        .sheet(isPresented: $model.isEpisodeResearchPresented) {
            EpisodeResearchView(model: model) { model.closeEpisodeResearch() }
        }
        .sheet(isPresented: $model.isCommandPalettePresented) {
            CommandPaletteView(model: model) { model.closeCommandPalette() }
        }
        .sheet(isPresented: $model.isQueueSnapshotsPresented) {
            QueueSnapshotsView(model: model) { model.closeQueueSnapshots() }
        }
        .sheet(isPresented: $model.isQuietHoursPresented) {
            QuietHoursView(model: model) { model.closeQuietHours() }
        }
        .sheet(isPresented: $model.isWakeUpAlarmPresented) {
            WakeUpAlarmView(model: model) { model.closeWakeUpAlarm() }
        }
        .sheet(isPresented: $model.isPlayerAppearancePresented) {
            PlayerAppearanceView(model: model) { model.closePlayerAppearance() }
        }
        .sheet(isPresented: $model.isDrivingModeSettingsPresented) {
            DrivingModeSettingsView(model: model) { model.closeDrivingModeSettings() }
        }
        .sheet(isPresented: $model.isAmbientSoundPresented) {
            AmbientSoundView(model: model) { model.closeAmbientSound() }
        }
        .sheet(isPresented: $model.isPlaybackFadeInPresented) {
            PlaybackFadeInView(model: model) { model.closePlaybackFadeIn() }
        }
        .sheet(isPresented: $model.isPauseFadeOutPresented) {
            PauseFadeOutView(model: model) { model.closePauseFadeOut() }
        }
        .sheet(isPresented: $model.isPreviousTrackRestartPresented) {
            PreviousTrackRestartView(model: model) { model.closePreviousTrackRestart() }
        }
        .sheet(isPresented: $model.isTrackAudioInspectorPresented) {
            TrackAudioInspectorView(model: model) { model.closeTrackAudioInspector() }
        }
        .sheet(isPresented: $model.isDockBadgePresented) {
            DockBadgeView(model: model) { model.closeDockBadge() }
        }
        .sheet(isPresented: $model.isFinishNotificationsPresented) {
            FinishNotificationsView(model: model) { model.closeFinishNotifications() }
        }
        .sheet(isPresented: $model.isVolumeStepPresented) {
            VolumeStepView(model: model) { model.closeVolumeStep() }
        }
        .sheet(isPresented: $model.isLaunchVolumePresented) {
            LaunchVolumeView(model: model) { model.closeLaunchVolume() }
        }
        .sheet(isPresented: $model.isFollowCurrentTrackPresented) {
            FollowCurrentTrackView(model: model) { model.closeFollowCurrentTrack() }
        }
        .sheet(isPresented: $model.isContinuousPlayPresented) {
            ContinuousPlayView(model: model) { model.closeContinuousPlay() }
        }
        .sheet(isPresented: $model.isSpeedPresetsPresented) {
            SpeedPresetsView(model: model) { model.closeSpeedPresets() }
        }
        .sheet(isPresented: $model.isLaunchPlaybackPresented) {
            LaunchPlaybackView(model: model) { model.closeLaunchPlayback() }
        }
        .sheet(isPresented: $model.isRemovedTracksPresented) {
            RemovedTracksView(model: model) { model.closeRemovedTracks() }
        }
        .sheet(isPresented: $model.isTrackGapPresented) {
            TrackGapView(model: model) { model.closeTrackGap() }
        }
        .sheet(isPresented: $model.isKeepAwakePresented) {
            KeepAwakeView(model: model) { model.closeKeepAwake() }
        }
        .sheet(isPresented: $model.isSpeedTrainerPresented) {
            SpeedTrainerView(model: model) { model.closeSpeedTrainer() }
        }
        .sheet(isPresented: $model.isPlayedThresholdPresented) {
            PlayedThresholdView(model: model) { model.closePlayedThreshold() }
        }
        .sheet(isPresented: $model.isLibraryBulkSelectionPresented) {
            LibraryBulkSelectionView(model: model) { model.closeLibraryBulkSelection() }
        }
        .sheet(isPresented: $model.isFocusListeningPresented) {
            FocusListeningView(model: model) { model.closeFocusListening() }
        }
        .modifier(ToolLauncherPresenter(player: model, launcher: model.toolLauncher, open: openLaunchedTool))
        .toolbar {
            ToolbarItemGroup {
                Button { model.presentToolLauncher() } label: { Label("Find Tools", systemImage: "square.grid.2x2") }
                    .help("Search, pin, and open tools")
                    .accessibilityIdentifier("toolLauncherToolbarButton")
                Button { onRequestImportFolder?() } label: { Label("Import Folder", systemImage: "folder.badge.plus") }
                    .disabled(onRequestImportFolder == nil)
                Button { onRequestImportFiles?() } label: { Label("Import Files", systemImage: "doc.badge.plus") }
                    .disabled(onRequestImportFiles == nil)
                Button { model.pruneMissingLibraryTracks() } label: { Label("Remove Missing", systemImage: "trash") }
                    .disabled(model.missingLibraryTrackCount == 0)
                Button {
                    Task { await model.refreshLibrary() }
                } label: { Label("Refresh Library", systemImage: "arrow.clockwise") }
                Button {
                    showsPortableBundle = true
                } label: {
                    Label("Portable Audio Bundle", systemImage: "shippingbox")
                }
                .accessibilityIdentifier("showsPortableBundleButton")
                .sheet(isPresented: $showsPortableBundle) {
                    PortableBundleView(model: model) { showsPortableBundle = false }
                }
                Button {
                    showsContentIntegrity = true
                } label: {
                    Label("Content Integrity", systemImage: "checkmark.shield")
                }
                .accessibilityIdentifier("showsContentIntegrityButton")
                .sheet(isPresented: $showsContentIntegrity) {
                    ContentIntegrityView(model: model) { showsContentIntegrity = false }
                }
                Button {
                    showsDictationPractice = true
                } label: {
                    Label("Dictation Practice", systemImage: "ear")
                }
                .accessibilityIdentifier("showsDictationPracticeButton")
                .sheet(isPresented: $showsDictationPractice) {
                    DictationPracticeView(model: model) { showsDictationPractice = false }
                }
                Button {
                    showsDictationReview = true
                } label: {
                    Label("Dictation Mistake Review", systemImage: "text.badge.checkmark")
                }
                .accessibilityIdentifier("showsDictationReviewButton")
                .sheet(isPresented: $showsDictationReview) {
                    DictationReviewView(model: model) { showsDictationReview = false }
                }
                Button {
                    showsWeeklyStudyPlan = true
                } label: {
                    Label("Weekly Study Plan", systemImage: "calendar.badge.checkmark")
                }
                .accessibilityIdentifier("showsWeeklyStudyPlanButton")
                .sheet(isPresented: $showsWeeklyStudyPlan) {
                    WeeklyStudyPlanView(model: model) { showsWeeklyStudyPlan = false }
                }
                Button {
                    showsClipStitcher = true
                } label: {
                    Label("Clip Stitcher", systemImage: "waveform.badge.plus")
                }
                .accessibilityIdentifier("showsClipStitcherButton")
                .sheet(isPresented: $showsClipStitcher) {
                    ClipStitcherView(model: model) { showsClipStitcher = false }
                }
                Button {
                    showsPodcastQuizzes = true
                } label: {
                    Label("Podcast Quizzes", systemImage: "questionmark.circle")
                }
                .accessibilityIdentifier("showsPodcastQuizzesButton")
                .sheet(isPresented: $showsPodcastQuizzes) {
                    PodcastQuizView(model: model) { showsPodcastQuizzes = false }
                }
                Button {
                    showsPodcastDebates = true
                } label: {
                    Label("Podcast Debate Board", systemImage: "scale.3d")
                }
                .accessibilityIdentifier("showsPodcastDebatesButton")
                .sheet(isPresented: $showsPodcastDebates) {
                    PodcastDebateView(model: model) { showsPodcastDebates = false }
                }
                Button {
                    showsPodcastTimelines = true
                } label: {
                    Label("Podcast Timeline", systemImage: "clock.arrow.circlepath")
                }
                .accessibilityIdentifier("showsPodcastTimelinesButton")
                .sheet(isPresented: $showsPodcastTimelines) {
                    PodcastTimelineView(model: model) { showsPodcastTimelines = false }
                }
                Button {
                    showsPodcastPlaceAtlas = true
                } label: {
                    Label("Podcast Place Atlas", systemImage: "globe.asia.australia")
                }
                .accessibilityIdentifier("showsPodcastPlaceAtlasButton")
                .sheet(isPresented: $showsPodcastPlaceAtlas) {
                    PodcastPlaceAtlasView(model: model) { showsPodcastPlaceAtlas = false }
                }
                Button {
                    showsSpeakerMap = true
                } label: {
                    Label("Speaker Map", systemImage: "person.wave.2")
                }
                .accessibilityIdentifier("showsSpeakerMapButton")
                .sheet(isPresented: $showsSpeakerMap) {
                    SpeakerMapView(model: model) { showsSpeakerMap = false }
                }
                Button {
                    showsSpeakerSearch = true
                } label: {
                    Label("Speaker Search Across Episodes", systemImage: "person.2.wave.2")
                }
                .accessibilityIdentifier("showsSpeakerSearchButton")
                .sheet(isPresented: $showsSpeakerSearch) {
                    SpeakerSearchView(model: model) { showsSpeakerSearch = false }
                }
                Button {
                    showsPodcastQA = true
                } label: {
                    Label("Podcast Questions and Answers", systemImage: "questionmark.bubble")
                }
                .accessibilityIdentifier("showsPodcastQAButton")
                .sheet(isPresented: $showsPodcastQA) {
                    PodcastQAView(model: model) { showsPodcastQA = false }
                }
                Button {
                    showsSpeakerShadowing = true
                } label: {
                    Label("Speaker Shadowing Practice", systemImage: "mic")
                }
                .accessibilityIdentifier("showsSpeakerShadowingButton")
                .sheet(isPresented: $showsSpeakerShadowing) {
                    SpeakerShadowingView(model: model) { showsSpeakerShadowing = false }
                }
                Button {
                    showsPodcastReadingList = true
                } label: {
                    Label("Podcast Reading List", systemImage: "books.vertical")
                }
                .accessibilityIdentifier("showsPodcastReadingListButton")
                .sheet(isPresented: $showsPodcastReadingList) {
                    PodcastReadingListView(model: model) { showsPodcastReadingList = false }
                }
                Button {
                    showsPodcastActions = true
                } label: {
                    Label("Podcast Action Items", systemImage: "checklist")
                }
                .accessibilityIdentifier("showsPodcastActionsButton")
                .sheet(isPresented: $showsPodcastActions) {
                    PodcastActionView(model: model) { showsPodcastActions = false }
                }
                Button {
                    showsWeeklyActionReview = true
                } label: {
                    Label("Weekly Action Review", systemImage: "calendar.badge.checkmark")
                }
                .accessibilityIdentifier("showsWeeklyActionReviewButton")
                .sheet(isPresented: $showsWeeklyActionReview) {
                    WeeklyActionReviewView(model: model) { showsWeeklyActionReview = false }
                }
                Button {
                    showsMonthlyActionReview = true
                } label: {
                    Label("Monthly Action Review", systemImage: "calendar")
                }
                .accessibilityIdentifier("showsMonthlyActionReviewButton")
                .sheet(isPresented: $showsMonthlyActionReview) {
                    MonthlyActionReviewView(model: model) { showsMonthlyActionReview = false }
                }
                Button {
                    reviewReminderDestination = .playlist
                    showsReviewReplay = true
                } label: {
                    Label("Review Replay Playlist", systemImage: "play.square.stack")
                }
                .accessibilityIdentifier("showsReviewReplayButton")
                .sheet(isPresented: $showsReviewReplay, onDismiss: {
                    reviewReminderDestination = .playlist
                }) {
                    ReviewReplayView(
                        model: model,
                        startsInRecall: reviewReminderDestination == .recall,
                        startsInReminders: reviewReminderDestination == .settings
                    ) { showsReviewReplay = false }
                }
                Button {
                    showsPodcastGlossary = true
                } label: {
                    Label("Pronunciation & Glossary", systemImage: "character.book.closed")
                }
                .accessibilityIdentifier("showsPodcastGlossaryButton")
                .sheet(isPresented: $showsPodcastGlossary) {
                    PodcastGlossaryView(model: model) { showsPodcastGlossary = false }
                }
                Button {
                    showsPodcastRecommendations = true
                } label: {
                    Label("Podcast Recommendations", systemImage: "person.2")
                }
                .accessibilityIdentifier("showsPodcastRecommendationsButton")
                .sheet(isPresented: $showsPodcastRecommendations) {
                    PodcastRecommendationsView(model: model) { showsPodcastRecommendations = false }
                }
                Button {
                    showsPodcastMusicDiscoveries = true
                } label: {
                    Label("Music Discoveries", systemImage: "music.note.list")
                }
                .accessibilityIdentifier("showsPodcastMusicDiscoveriesButton")
                .sheet(isPresented: $showsPodcastMusicDiscoveries) {
                    PodcastMusicDiscoveriesView(model: model) { showsPodcastMusicDiscoveries = false }
                }
                Button {
                    showsPodcastCookbook = true
                } label: {
                    Label("Podcast Cookbook", systemImage: "fork.knife")
                }
                .accessibilityIdentifier("showsPodcastCookbookButton")
                .sheet(isPresented: $showsPodcastCookbook) {
                    PodcastCookbookView(model: model) { showsPodcastCookbook = false }
                }
                Button {
                    showsPodcastTravelPlanner = true
                } label: {
                    Label("Travel Planner", systemImage: "map")
                }
                .accessibilityIdentifier("showsPodcastTravelPlannerButton")
                .sheet(isPresented: $showsPodcastTravelPlanner) {
                    PodcastTravelPlannerView(model: model) { showsPodcastTravelPlanner = false }
                }
                Button {
                    showsPodcastPredictions = true
                } label: {
                    Label("Predictions", systemImage: "sparkles")
                }
                .accessibilityIdentifier("showsPodcastPredictionsButton")
                .sheet(isPresented: $showsPodcastPredictions) {
                    PodcastPredictionsView(model: model) { showsPodcastPredictions = false }
                }
                Button { isShowingListeningStatistics = true } label: { Label("Statistics", systemImage: "chart.bar.xaxis") }
                Button { model.isDuplicateTracksPresented = true } label: { Label(model.duplicateTracksButtonTitle, systemImage: "doc.on.doc") }
                    .help("Find duplicate tracks")
                    .accessibilityIdentifier("duplicateTracksButton")
                Button { model.isListeningJournalPresented = true } label: { Label(model.listeningJournalButtonTitle, systemImage: "book") }
                    .help("Listening Journal")
                    .accessibilityIdentifier("listeningJournalButton")
                Button { model.presentListeningCalendar() } label: { Label(model.listeningCalendarButtonTitle, systemImage: "calendar") }
                    .help("Listening Calendar")
                    .accessibilityIdentifier("listeningCalendarButton")
                Button { model.presentCatchUpPlanner() } label: { Label(model.catchUpPlannerButtonTitle, systemImage: "calendar.badge.clock") }
                    .help("Catch-Up Planner")
                    .accessibilityIdentifier("catchUpPlannerButton")
                Button { model.presentBingeBuilder() } label: { Label(model.bingeBuilderButtonTitle, systemImage: "play.rectangle.on.rectangle") }
                    .help("Show Binge Builder")
                    .accessibilityIdentifier("bingeBuilderButton")
                Button { model.presentAllBookmarks() } label: { Label(model.allBookmarksButtonTitle, systemImage: "bookmark.square") }
                    .help("All Bookmarks")
                    .accessibilityIdentifier("allBookmarksButton")
                Button { model.presentEpisodeSpeedOverrides() } label: { Label(model.episodeSpeedOverridesButtonTitle, systemImage: "speedometer") }
                    .help("Episode Speeds")
                    .accessibilityIdentifier("episodeSpeedOverridesButton")
                Button { model.presentFollowedShows() } label: { Label(model.followedShowsButtonTitle, systemImage: "heart") }
                    .help("Followed Shows")
                    .accessibilityIdentifier("followedShowsButton")
                Button { model.presentFollowedShowInbox() } label: { Label(model.followedShowInboxSidebarTitle, systemImage: "tray.and.arrow.down") }
                    .help("New Episodes from Followed Shows")
                    .accessibilityIdentifier("followedShowInboxButton")
                Button { model.presentShowAutoplay() } label: { Label(model.showAutoplayButtonTitle, systemImage: "play.circle") }
                    .help("Show Autoplay")
                    .accessibilityIdentifier("showAutoplayButton")
                Button { model.presentShowPriority() } label: { Label(model.showPriorityButtonTitle, systemImage: "line.3.horizontal.decrease.circle") }
                    .help("Show Priorities")
                    .accessibilityIdentifier("showPriorityButton")
                Button { model.presentLibraryFileHealth() } label: { Label(model.libraryFileHealthButtonTitle, systemImage: "stethoscope") }
                    .help("Library File Health")
                    .accessibilityIdentifier("libraryFileHealthButton")
                Button { model.presentListeningRecap() } label: { Label("Recap", systemImage: "chart.bar.doc.horizontal") }
                    .help("Listening Recap")
                    .accessibilityIdentifier("listeningRecapButton")
                Button { model.presentStorageUsage() } label: { Label(model.storageUsageButtonTitle, systemImage: "internaldrive") }
                    .help("Library Storage")
                    .accessibilityIdentifier("storageUsageButton")
                Button { model.presentRetentionPolicy() } label: { Label(model.retentionButtonTitle, systemImage: "archivebox") }
                    .help("Episode Retention Policy")
                    .accessibilityIdentifier("retentionPolicyButton")
                Button { model.presentSessionMix() } label: { Label(model.sessionMixButtonTitle, systemImage: "shuffle.circle") }
                    .help("Session Mix Generator")
                    .accessibilityIdentifier("sessionMixButton")
                Button { model.presentShowCadence() } label: { Label(model.showCadenceButtonTitle, systemImage: "waveform.path.ecg") }
                    .help("Show Cadence & Backlog Forecast")
                    .accessibilityIdentifier("showCadenceButton")
                Button { model.presentSponsorSkip() } label: { Label(model.sponsorSkipButtonTitle, systemImage: "scissors") }
                    .help("Sponsor & Ad Auto-Skipper")
                    .accessibilityIdentifier("sponsorSkipButton")
                Button { model.presentSeriesTracker() } label: { Label(model.seriesTrackerButtonTitle, systemImage: "books.vertical") }
                    .help("Episode Series & Arc Tracker")
                    .accessibilityIdentifier("seriesTrackerButton")
                Button { model.presentEpisodeDigest() } label: { Label(model.episodeDigestButtonTitle, systemImage: "doc.richtext") }
                    .help("Episode Show Notes & Digest Builder")
                    .accessibilityIdentifier("episodeDigestButton")
                Button { model.presentAudioEQ() } label: { Label(model.audioEQButtonTitle, systemImage: "slider.vertical.3") }
                    .help("Voice & Audio Equalizer")
                    .accessibilityIdentifier("audioEQButton")
                Button { model.presentGuestDirectory() } label: { Label(model.guestDirectoryButtonTitle, systemImage: "person.2.wave.2") }
                    .help("Podcast Guest & Host Directory")
                    .accessibilityIdentifier("guestDirectoryButton")
                Button { model.presentMediaRecovery() } label: { Label(model.mediaRecoveryButtonTitle, systemImage: "wrench.and.screwdriver") }
                    .help("Corrupt Media Quarantine & Recovery Vault")
                    .accessibilityIdentifier("mediaRecoveryButton")
                Button { model.presentHighlightReelStudio() } label: { Label(model.highlightReelButtonTitle, systemImage: "scissors") }
                    .help("Highlight Reel Studio")
                    .accessibilityIdentifier("highlightReelButton")
                Button { model.presentOPMLCatalog() } label: { Label(model.opmlCatalogButtonTitle, systemImage: "dot.radiowaves.left.and.right") }
                    .help("OPML & Podcast Subscription Catalog")
                    .accessibilityIdentifier("opmlCatalogButton")
                Button { model.presentEpisodeResearch() } label: { Label(model.episodeResearchButtonTitle, systemImage: "doc.text.magnifyingglass") }
                    .help("Episode Research & Fact-Check Workspace")
                    .accessibilityIdentifier("episodeResearchButton")
                Button { model.presentFocusListening() } label: { Label(model.focusListeningButtonTitle, systemImage: "timer") }
                    .help("Focus Listening Sessions")
                    .accessibilityIdentifier("focusListeningButton")
                Button { model.presentLibraryBulkSelection() } label: { Label(model.libraryBulkButtonTitle, systemImage: "checklist") }
                    .help("Library Bulk Selection")
                    .accessibilityIdentifier("libraryBulkSelectionButton")
                Button { model.presentPlayedThreshold() } label: { Label(model.playedThresholdButtonTitle, systemImage: "checkmark.circle") }
                    .help("Auto-Mark Played Threshold")
                    .accessibilityIdentifier("playedThresholdButton")
                Button { model.presentSpeedTrainer() } label: { Label(model.speedTrainerButtonTitle, systemImage: "gauge.with.dots.needle.67percent") }
                    .help("Gradual Speed Trainer")
                    .accessibilityIdentifier("speedTrainerButton")
                Button { model.presentQuietHours() } label: { Label(model.quietHoursButtonTitle, systemImage: "moon.zzz") }
                    .help("Quiet Hours Schedule")
                    .accessibilityIdentifier("quietHoursButton")
                Button { model.presentWakeUpAlarm() } label: { Label(model.wakeUpAlarmButtonTitle, systemImage: "alarm") }
                    .accessibilityIdentifier("wakeUpAlarmButton")
                Button { model.presentPlayerAppearance() } label: { Label(model.playerAppearanceButtonTitle, systemImage: "paintpalette") }
                    .accessibilityIdentifier("playerAppearanceButton")
                Button { model.presentDrivingModeSettings() } label: { Label(model.drivingModeButtonTitle, systemImage: "car.fill") }
                    .help("Driving Mode")
                    .accessibilityIdentifier("drivingModeButton")
                Button { _ = model.toggleMiniPlayer() } label: { Label(model.miniPlayerButtonTitle, systemImage: "pip") }
                    .help(model.miniPlayerToggleTitle)
                    .accessibilityIdentifier("miniPlayerButton")
                Button { model.presentAmbientSound() } label: { Label(model.ambientSoundButtonTitle, systemImage: model.ambientSoundButtonSymbolName) }
                    .help("Ambient Soundscapes")
                    .accessibilityIdentifier("ambientSoundButton")
                Button { model.presentPlaybackFadeIn() } label: { Label(model.playbackFadeInButtonTitle, systemImage: "speaker.wave.1") }
                    .help("Playback Fade-In")
                    .accessibilityIdentifier("playbackFadeInButton")
                Button { model.presentPauseFadeOut() } label: { Label(model.pauseFadeOutButtonTitle, systemImage: "speaker.wave.3") }
                    .help("Pause Fade-Out")
                    .accessibilityIdentifier("pauseFadeOutButton")
                Button { model.presentPreviousTrackRestart() } label: { Label(model.previousTrackRestartButtonTitle, systemImage: "backward.end.circle") }
                    .help("Previous Restart")
                    .accessibilityIdentifier("previousTrackRestartButton")
                Button { model.presentCurrentTrackAudioInspector() } label: { Label(model.trackAudioInspectorButtonTitle, systemImage: "info.circle") }
                    .help("Show audio format, sample rate, bitrate and file location of the current track")
                    .disabled(!model.canInspectCurrentTrackAudio)
                    .accessibilityIdentifier("trackAudioInspectorButton")
                Button { model.presentDockBadge() } label: { Label(model.dockBadgeButtonTitle, systemImage: "app.badge") }
                    .help("Dock Badge")
                    .accessibilityIdentifier("dockBadgeButton")
                Button { model.presentFinishNotifications() } label: { Label(model.finishNotificationButtonTitle, systemImage: "bell") }
                    .help("Finish Notifications")
                    .accessibilityIdentifier("finishNotificationButton")
                Button { model.presentVolumeStep() } label: { Label(model.volumeStepButtonTitle, systemImage: "speaker.plus") }
                    .help("Volume Step")
                    .accessibilityIdentifier("volumeStepButton")
                Button { model.presentLaunchVolume() } label: { Label("Launch Volume", systemImage: "speaker.wave.1") }
                    .help(model.launchVolumeButtonTitle)
                    .accessibilityIdentifier("launchVolumeButton")
                Button { model.presentFollowCurrentTrack() } label: { Label(model.followCurrentTrackButtonTitle, systemImage: "scope") }
                    .help("Follow Current Track")
                    .accessibilityIdentifier("followCurrentTrackButton")
                Button { model.presentContinuousPlay() } label: { Label(model.continuousPlayButtonTitle, systemImage: "infinity") }
                    .help("Continuous Play")
                    .accessibilityIdentifier("continuousPlayButton")
                Button { model.presentSpeedPresets() } label: { Label(model.speedPresetButtonTitle, systemImage: "speedometer") }
                    .help("Speed Presets")
                    .accessibilityIdentifier("speedPresetsButton")
                Button { model.presentLaunchPlayback() } label: { Label(model.launchPlaybackButtonTitle, systemImage: "arrow.counterclockwise.circle") }
                    .help("Launch Playback")
                    .accessibilityIdentifier("launchPlaybackButton")
                Button { model.presentRemovedTracks() } label: { Label(model.removedTracksButtonTitle, systemImage: "arrow.uturn.backward.circle") }
                    .help("Removed Tracks")
                    .accessibilityIdentifier("removedTracksButton")
                Button { model.presentTrackGap() } label: { Label(model.trackGapButtonTitle, systemImage: "pause.rectangle") }
                    .help("Track Gap")
                    .accessibilityIdentifier("trackGapButton")
                Button { model.presentKeepAwake() } label: { Label(model.keepAwakeButtonTitle, systemImage: "sun.max") }
                    .help("Keep Awake")
                    .accessibilityIdentifier("keepAwakeButton")
                Button { model.presentQueueSnapshots() } label: { Label(model.queueSnapshotsButtonTitle, systemImage: "tray.2") }
                    .help("Queue Snapshots")
                    .accessibilityIdentifier("queueSnapshotsButton")
                Button { model.presentCommandPalette() } label: { Label(model.commandPaletteButtonTitle, systemImage: "command") }
                    .keyboardShortcut("k", modifiers: .command)
                    .help("Workspace Command Palette")
                    .accessibilityIdentifier("commandPaletteButton")
                Button { model.presentEpisodeNoteEditorForCurrentTrack() } label: { Label("Note", systemImage: "note.text") }
                    .disabled(!model.canOpenEpisodeNoteForCurrentTrack)
                    .help("Episode Note")
                    .accessibilityIdentifier("episodeNoteButton")
                Button { model.toggleTranscriptPanel() } label: { Label("Transcript", systemImage: "text.quote") }
                    .help(model.isTranscriptPanelPresented ? "Hide Transcript" : "Show Transcript")
                    .accessibilityIdentifier("transcriptToggleButton")
                Button { model.toggleLyricsPanel() } label: { Label("Lyrics", systemImage: "music.mic") }
                    .help(model.lyricsToggleHelp)
                    .accessibilityIdentifier("lyricsToggleButton")
                Button { model.isShortcutListPresented = true } label: { Label("Shortcuts", systemImage: "keyboard") }
                    .help("Keyboard Shortcuts")
                    .accessibilityIdentifier("keyboardShortcutsButton")
                    .help(model.listeningStatisticsButtonHelp)
            }
        }
    }

    private func openLaunchedTool(_ tool: ToolLauncherTool) {
        switch tool {
        case .portableBundle: showsPortableBundle = true
        case .contentIntegrity: showsContentIntegrity = true
        case .dictationPractice: showsDictationPractice = true
        case .dictationReview: showsDictationReview = true
        case .weeklyStudyPlan: showsWeeklyStudyPlan = true
        case .clipStitcher: showsClipStitcher = true
        case .podcastGlossary: showsPodcastGlossary = true
        case .podcastRecommendations: showsPodcastRecommendations = true
        case .musicDiscoveries: showsPodcastMusicDiscoveries = true
        case .podcastCookbook: showsPodcastCookbook = true
        case .travelPlanner: showsPodcastTravelPlanner = true
        case .predictions: showsPodcastPredictions = true
        case .podcastQuizzes: showsPodcastQuizzes = true
        case .podcastDebates: showsPodcastDebates = true
        case .podcastTimelines: showsPodcastTimelines = true
        case .podcastPlaceAtlas: showsPodcastPlaceAtlas = true
        case .speakerMap: showsSpeakerMap = true
        case .speakerSearch: showsSpeakerSearch = true
        case .podcastQA: showsPodcastQA = true
        case .speakerShadowing: showsSpeakerShadowing = true
        case .podcastReadingList: showsPodcastReadingList = true
        case .podcastActions: showsPodcastActions = true
        case .weeklyActionReview: showsWeeklyActionReview = true
        case .monthlyActionReview: showsMonthlyActionReview = true
        case .reviewReplay:
            reviewReminderDestination = .playlist
            showsReviewReplay = true
        case .statistics: isShowingListeningStatistics = true
        default:
            _ = model.openPlayerTool(tool)
        }
    }

    var libraryDropTargetBinding: Binding<Bool> {
        Binding(
            get: { model.isLibraryDropTargeted },
            set: { model.setLibraryDropTargeted($0) }
        )
    }
}

public struct ImportSummaryBanner: View {
    @ObservedObject private var model: PlayerViewModel
    private let summary: String

    public init(model: PlayerViewModel, summary: String) {
        self.model = model
        self.summary = summary
    }

    public var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "tray.and.arrow.down")
            Text(summary)
                .font(.callout)
            if let rejected = model.lastImportResult?.rejections, !rejected.isEmpty {
                Text(rejected.map { $0.url.lastPathComponent }.joined(separator: ", "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            Button("Add to Queue") { model.enqueueImportedTracks() }
                .disabled(model.lastImportResult?.tracks.isEmpty ?? true)
            Button { model.clearImportSummary() } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }
}

public struct PlayerControlBar: View {
    @ObservedObject private var model: PlayerViewModel
    @State private var scrubProgress: Double?
    @State private var isShowingCustomSleepTimer = false
    @State private var isShowingErrorHistory = false
    @State private var customSleepMinutesText = ""
    @State private var isShowingClockSleepTimer = false
    @State private var clockSleepTimeText = ""
    @State private var isShowingGoToTime = false
    @State private var goToTimeText = ""
    @State private var audioClipEditorTarget: AudioClipEditorTarget?

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(spacing: 6) {
            if let message = model.errorBannerMessage {
                PlaybackErrorBanner(model: model, message: message)
            }
            SegmentLoopRangeIndicator(model: model)
            WaveformOverviewPanel(model: model)
            LiveTranscriptCaption(model: model)
            if let dueText = model.dueReminderBannerText {
                HStack {
                    Label(dueText, systemImage: "bell.badge")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .accessibilityIdentifier("dueReminderBannerText")
                    Button("Show Reminders") { model.selectListeningReminders() }
                        .font(.caption)
                    Button("Play First Due") { model.playFirstDueReminder() }
                        .font(.caption)
                }
            }
            if let clipStatus = model.activeAudioClipTitle ?? model.audioClipMarksText ?? model.audioClipStatusText {
                HStack {
                    Label(clipStatus, systemImage: "scissors")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("audioClipPlayerBarStatus")
                    if let error = model.audioClipErrorText {
                        Text(error)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
            } else if let error = model.audioClipErrorText {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("audioClipPlayerBarError")
            }
            HStack {
                Text(TimeFormatting.clock(model.currentTime))
                Slider(
                    value: Binding(
                        get: { scrubProgress ?? model.progress },
                        set: { scrubProgress = $0 }
                    ),
                    in: 0...1,
                    onEditingChanged: { editing in
                        if !editing, let scrubProgress {
                            model.seek(toProgress: scrubProgress)
                            self.scrubProgress = nil
                        }
                    }
                )
                .disabled(model.duration <= 0)
                Button {
                    model.cycleTrackTimeDisplayMode()
                } label: {
                    Text(model.trailingTimeText(scrubProgress: scrubProgress))
                        .monospacedDigit()
                }
                .buttonStyle(.plain)
                .help(model.trackTimeDisplayHelp)
                .accessibilityLabel(model.trackTimeDisplayAccessibilityLabel)
                .accessibilityIdentifier("trailingTimeLabel")
                .contextMenu {
                    ForEach(model.trackTimeDisplayModes, id: \.self) { mode in
                        Button {
                            model.setTrackTimeDisplayMode(mode)
                        } label: {
                            if model.isTrackTimeDisplayModeSelected(mode) {
                                Label(mode.title, systemImage: "checkmark")
                            } else {
                                Text(mode.title)
                            }
                        }
                    }
                }
                if let title = model.returnToPreviousSeekPositionTitle {
                    Button(title) { model.returnToPreviousSeekPosition() }
                        .buttonStyle(.borderless)
                        .help(model.returnToPreviousSeekPositionHelp)
                        .accessibilityIdentifier("returnToPreviousSeekPositionButton")
                        .contextMenu {
                            Button("Clear Earlier Positions") { model.clearPreviousSeekPositions() }
                        }
                }
            }
            .font(.caption.monospacedDigit())
            TimelineView(.periodic(from: .now, by: 1)) { context in
                if let finish = model.currentTrackFinishTimeText(at: context.date) {
                    HStack(spacing: 8) {
                        Spacer()
                        Text(finish)
                            .accessibilityIdentifier("currentTrackFinishTimeText")
                        if let queueFinish = model.queueFinishTimeText(at: context.date) {
                            Text(queueFinish)
                                .accessibilityIdentifier("queueFinishTimeText")
                        }
                    }
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .help(model.finishTimeDetailText(at: context.date) ?? finish)
                }
            }
            if let status = model.goToTimeStatus {
                HStack(spacing: 6) {
                    Spacer()
                    Text(status)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("goToTimeStatus")
                    Button { model.clearGoToTimeFeedback() } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.borderless)
                        .help("Dismiss")
                        .accessibilityIdentifier("dismissGoToTimeStatusButton")
                }
            }
            HStack(spacing: 16) {
                PlayerBarArtworkView(model: model)
                VStack(alignment: .leading) {
                    Text(model.currentTrackDisplayTitle)
                        .font(.headline)
                        .lineLimit(1)
                    Text(model.currentTrackDisplayArtist)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        if let remaining = model.chapterRemainingText(at: context.date) {
                            Text(remaining)
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .help(model.chapterRemainingDetailText(at: context.date) ?? remaining)
                                .accessibilityIdentifier("chapterRemainingText")
                        }
                    }
                }
                .frame(minWidth: 160, alignment: .leading)
                Spacer()
                Button { model.toggleShuffle() } label: {
                    Image(systemName: "shuffle")
                        .foregroundStyle(model.isShuffleEnabled ? Color.accentColor : Color.secondary)
                }
                .help(model.shuffleButtonHelp)
                .accessibilityIdentifier("shuffleButton")
                Button { model.previous() } label: { Image(systemName: "backward.end.fill") }
                    .help(model.previousButtonHelp)
                    .accessibilityIdentifier("previousButton")
                    .contextMenu { PreviousTrackRestartMenuContent(model: model) }
                Button { model.skipBackward() } label: {
                    SkipIntervalButtonLabel(symbolName: model.backwardSkipSymbolName, seconds: model.backwardSkipSeconds, showsOverlayNumber: model.backwardSkipSeconds == 5)
                }
                    .help(model.backwardSkipHelp)
                    .accessibilityIdentifier("skipBackwardButton")
                    .contextMenu { SkipIntervalMenuContent(model: model, direction: .backward) }
                Button { model.togglePlayPause() } label: {
                    Image(systemName: model.playPauseButtonSystemImage)
                        .font(.title)
                }
                .help(model.playPauseButtonHelp)
                Button { model.skipForward() } label: {
                    SkipIntervalButtonLabel(symbolName: model.forwardSkipSymbolName, seconds: model.forwardSkipSeconds, showsOverlayNumber: model.forwardSkipSeconds == 5)
                }
                    .help(model.forwardSkipHelp)
                    .accessibilityIdentifier("skipForwardButton")
                    .contextMenu { SkipIntervalMenuContent(model: model, direction: .forward) }
                Button { model.next() } label: { Image(systemName: "forward.end.fill") }
                Menu {
                    Button(model.segmentLoopStartButtonTitle) { model.markSegmentLoopStart() }
                        .disabled(!model.canMarkSegmentLoop)
                    Button(model.segmentLoopEndButtonTitle) { model.markSegmentLoopEnd() }
                        .disabled(!model.canMarkSegmentLoopEnd)
                    Divider()
                    Button("Clear A-B Loop") { model.clearSegmentLoop() }
                        .disabled(!model.hasSegmentLoopMarks)
                } label: {
                    Text(model.segmentLoopButtonTitle)
                        .font(.caption.weight(model.isSegmentLoopActive ? .bold : .regular))
                        .foregroundStyle(model.hasSegmentLoopMarks ? Color.accentColor : Color.secondary)
                }
                .frame(width: 58)
                .help(model.segmentLoopHelp)
                .accessibilityIdentifier("segmentLoopMenu")
                Menu {
                    AudioClipMenuContent(model: model, editorTarget: $audioClipEditorTarget)
                } label: {
                    Text(model.audioClipMenuTitle)
                        .font(.caption.weight(model.activeAudioClipTitle != nil ? .bold : .regular))
                        .foregroundStyle(model.hasAudioClipMarks || model.activeAudioClipTitle != nil ? Color.accentColor : Color.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: 120)
                .help("Save and play clips of the current track")
                .accessibilityIdentifier("audioClipMenu")
                Button { model.toggleChapterRepeat() } label: {
                    Image(systemName: model.isChapterRepeatActive ? "repeat.1.circle.fill" : "repeat.1.circle")
                        .foregroundStyle(model.isChapterRepeatActive ? Color.accentColor : Color.primary)
                }
                .disabled(!model.canToggleChapterRepeat)
                .help(model.chapterRepeatButtonHelp)
                .accessibilityLabel(model.chapterRepeatButtonTitle)
                .accessibilityIdentifier("chapterRepeatButton")
                Button { model.cycleRepeatMode() } label: {
                    Image(systemName: model.repeatButtonSymbolName)
                        .foregroundStyle(model.isRepeatActive ? Color.accentColor : Color.secondary)
                }
                .help(model.repeatButtonHelp)
                .accessibilityIdentifier("repeatButton")
                .contextMenu {
                    ForEach(RepeatMode.allCases, id: \.self) { mode in
                        Button {
                            model.setRepeatMode(mode)
                        } label: {
                            if mode == model.repeatMode {
                                Label(mode.title, systemImage: "checkmark")
                            } else {
                                Text(mode.title)
                            }
                        }
                    }
                }
                Spacer()
                Picker("Speed", selection: Binding(get: { model.rate.value }, set: { model.setRate($0) })) {
                    ForEach(model.speedMenuRates, id: \.self) { value in
                        Text(model.speedMenuLabel(for: value)).tag(value)
                    }
                }
                .frame(width: 90)
                SpeedBoostControl(model: model)
                ShowSpeedMenu(model: model)
                ShowTrimMenu(model: model)
                VolumeControl(model: model)
                StereoBalanceMenu(model: model)
                AudioOutputDeviceMenu(model: model)
                NowPlayingMenu(model: model)
                Menu {
                    Toggle("Crossfade between tracks", isOn: Binding(
                        get: { model.isCrossfadeEnabled },
                        set: { model.setCrossfade(enabled: $0) }
                    ))
                    .accessibilityIdentifier("crossfadeToggle")
                    Divider()
                    ForEach(model.crossfadeLengthOptions, id: \.self) { length in
                        Button {
                            model.setCrossfadeLength(length)
                        } label: {
                            if model.isCrossfadeLengthSelected(length) {
                                Label(length.title, systemImage: "checkmark")
                            } else {
                                Text(length.title)
                            }
                        }
                    }
                } label: {
                    Image(systemName: model.isCrossfadeEnabled ? "wave.3.right.circle.fill" : "wave.3.right.circle")
                        .foregroundStyle(model.isCrossfadeEnabled ? Color.accentColor : Color.secondary)
                }
                .frame(width: 36)
                .help(model.crossfadeMenuHelp)
                .accessibilityLabel(model.crossfadeMenuTitle)
                .accessibilityIdentifier("crossfadeMenu")
                if let status = model.crossfadeStatusText {
                    Text(status)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("crossfadeStatus")
                }
                Menu {
                    SkipIntervalMenuContent(model: model, direction: .backward)
                    Divider()
                    SkipIntervalMenuContent(model: model, direction: .forward)
                    Divider()
                    Menu("Set both") {
                        ForEach(model.skipIntervalPresets, id: \.self) { seconds in
                            Button(model.skipIntervalLabel(seconds)) { model.setBothSkipSeconds(seconds) }
                        }
                    }
                    Button("Reset to 15s") { model.resetSkipIntervals() }
                        .disabled(model.usesDefaultSkipIntervals)
                    Divider()
                    if model.currentShowName != nil {
                        Button(model.rememberSkipIntervalsForCurrentShowTitle) {
                            model.rememberCurrentSkipIntervalsForCurrentShow()
                        }
                        .disabled(!model.canRememberSkipIntervalsForCurrentShow)
                        Button(model.clearSkipIntervalsForCurrentShowTitle) {
                            model.clearSkipIntervalsForCurrentShow()
                        }
                        .disabled(!model.currentShowHasRememberedSkipIntervals)
                    } else {
                        Text("Play a track with an album or artist to remember its skip intervals")
                    }
                    if let status = model.showSkipIntervalStatusText {
                        Text(status)
                    }
                    Divider()
                    Text(model.defaultSkipIntervalsLabel)
                    if !model.showSkipIntervals.isEmpty {
                        Menu("Shows with their own skip intervals") {
                            ForEach(model.showSkipIntervals) { entry in
                                Button(model.showSkipIntervalSummary(for: entry)) {
                                    model.clearSkipIntervals(forShowKey: entry.showKey)
                                }
                            }
                            Divider()
                            Button("Forget all show skip intervals") {
                                model.clearAllShowSkipIntervals()
                            }
                        }
                    }
                } label: {
                    if let badge = model.showSkipIntervalBadgeText {
                        Label(badge, systemImage: "arrow.left.and.right.circle")
                    } else {
                        Image(systemName: "arrow.left.and.right.circle")
                    }
                }
                .frame(width: 44)
                .help("Skip intervals")
                .accessibilityIdentifier("skipIntervalMenu")
                Menu {
                    ForEach(model.resumeRewindPresets, id: \.self) { seconds in
                        Button {
                            model.setResumeRewind(seconds: seconds)
                        } label: {
                            if seconds == model.resumeRewindSeconds {
                                Label(model.resumeRewindLabel(seconds), systemImage: "checkmark")
                            } else {
                                Text(model.resumeRewindLabel(seconds))
                            }
                        }
                    }
                } label: {
                    Image(systemName: "gobackward.circle")
                        .foregroundStyle(model.isResumeRewindEnabled ? Color.accentColor : Color.secondary)
                }
                .frame(width: 44)
                .help(model.resumeRewindHelp)
                .accessibilityIdentifier("resumeRewindMenu")
                Button { isShowingGoToTime = true } label: { Image(systemName: "clock.arrow.2.circlepath") }
                    .disabled(!model.canGoToTime)
                    .help(model.goToTimeButtonHelp)
                    .accessibilityIdentifier("goToTimeButton")
                Button { model.addBookmarkAtCurrentTime() } label: { Image(systemName: "bookmark") }
                    .disabled(model.currentTrack == nil)
                Button { model.toggleCurrentTrackFavorite() } label: {
                    Image(systemName: model.isCurrentTrackFavorite ? "star.fill" : "star")
                        .foregroundStyle(model.isCurrentTrackFavorite ? Color.yellow : Color.primary)
                }
                .disabled(model.currentTrack == nil)
                .help(model.currentTrackFavoriteHelp)
                .accessibilityIdentifier("currentTrackFavoriteButton")
                Toggle(isOn: Binding(get: { model.isSilenceSkippingEnabled }, set: { model.setSilenceSkipping(enabled: $0) })) {
                    Image(systemName: "waveform.badge.minus")
                }
                .toggleStyle(.button)
                .help("Skip silence")
                Menu {
                    ForEach(model.silenceThresholdMenuOptions, id: \.self) { value in
                        Button {
                            model.setSilenceThreshold(dBFS: value)
                        } label: {
                            if value == model.silenceThresholdDBFS {
                                Label(SilenceThresholdOption.label(for: value), systemImage: "checkmark")
                            } else {
                                Text(SilenceThresholdOption.label(for: value))
                            }
                        }
                    }
                } label: {
                    Text(model.silenceThresholdLabel)
                        .font(.caption.monospacedDigit())
                }
                .frame(width: 64)
                .disabled(!model.isSilenceSkippingEnabled)
                .help("Silence threshold")
                .accessibilityIdentifier("silenceThresholdMenu")
                ShowSilenceSkippingMenu(model: model)
                Menu {
                    Button {
                        model.setAutomaticallySkipsFailedTracks(true)
                    } label: {
                        if model.automaticallySkipsFailedTracks {
                            Label("Skip failed tracks", systemImage: "checkmark")
                        } else {
                            Text("Skip failed tracks")
                        }
                    }
                    Button {
                        model.setAutomaticallySkipsFailedTracks(false)
                    } label: {
                        if !model.automaticallySkipsFailedTracks {
                            Label("Stop on failed track", systemImage: "checkmark")
                        } else {
                            Text("Stop on failed track")
                        }
                    }
                    Divider()
                    ForEach(model.consecutiveFailureLimitMenuOptions, id: \.self) { limit in
                        Button {
                            model.setConsecutiveFailureLimit(limit)
                        } label: {
                            if limit == model.consecutiveFailureLimit {
                                Label("Stop after \(limit) failures", systemImage: "checkmark")
                            } else {
                                Text("Stop after \(limit) failures")
                            }
                        }
                    }
                } label: {
                    Text(model.errorRecoveryPolicyMenuTitle)
                        .font(.caption)
                }
                .help("Failed track recovery")
                .accessibilityIdentifier("errorRecoveryPolicyMenu")
                Button(model.errorHistoryButtonTitle) { isShowingErrorHistory = true }
                    .disabled(!model.hasErrorHistory)
                    .help("Playback error history")
                    .accessibilityIdentifier("errorHistoryButton")
                Menu {
                    Button("15 minutes") { model.startSleepTimer(minutes: 15) }
                    Button("30 minutes") { model.startSleepTimer(minutes: 30) }
                    Button("Custom minutes...") {
                        if customSleepMinutesText.isEmpty {
                            customSleepMinutesText = model.lastCustomSleepMinutesText
                        }
                        isShowingCustomSleepTimer = true
                    }
                    Button(model.lastCustomSleepTimerMenuTitle) {
                        model.startLastCustomSleepTimer()
                    }
                    .disabled(!model.canStartLastCustomSleepTimer)
                    Button("Stop at time...") {
                        if clockSleepTimeText.isEmpty {
                            clockSleepTimeText = model.lastSleepClockTimeText
                        }
                        model.clearSleepClockTimeInputError()
                        isShowingClockSleepTimer = true
                    }
                    .accessibilityIdentifier("clockSleepTimerButton")
                    Button("End of track") { model.startSleepTimerAtEndOfTrack() }
                    Button("End of chapter") { model.startSleepTimerAtEndOfChapter() }
                        .disabled(!model.canStartSleepTimerAtEndOfChapter)
                        .accessibilityIdentifier("endOfChapterSleepButton")
                    Button("End of queue") { model.startSleepTimerAtEndOfQueue() }
                        .accessibilityIdentifier("endOfQueueSleepButton")
                    Menu("Stop after episodes") {
                        ForEach(model.episodeSleepPresetCounts, id: \.self) { count in
                            Button(model.episodeSleepMenuTitle(for: count)) { model.startSleepTimerAfterEpisodes(count) }
                        }
                    }
                    .accessibilityIdentifier("episodeSleepMenu")
                    Divider()
                    ForEach(SleepTimerInput.extensionMinutes, id: \.self) { minutes in
                        Button("Add \(Int(minutes)) minutes") { model.extendSleepTimer(byMinutes: minutes) }
                            .disabled(!model.canExtendSleepTimer)
                    }
                    Button("Add 1 episode") { model.addEpisodeToSleepTimer() }
                        .disabled(!model.canAddEpisodeToSleepTimer)
                        .accessibilityIdentifier("addEpisodeToSleepButton")
                    Button("Cancel timer") { model.cancelSleepTimer() }
                        .disabled(!model.sleepTimer.isActive)
                    Divider()
                    Toggle("Fade out before stopping", isOn: Binding(
                        get: { model.isSleepFadeOutEnabled },
                        set: { model.setSleepFadeOut(enabled: $0) }
                    ))
                    .accessibilityIdentifier("sleepFadeOutToggle")
                } label: {
                    Image(systemName: model.sleepTimer.isActive ? "moon.fill" : "moon")
                }
                .frame(width: 60)
                if let remaining = model.sleepTimerRemainingText {
                    Text(remaining)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                if model.isSleepFadingOut {
                    Text("Fading out \(model.sleepFadeOutPercentText)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("sleepFadeOutStatus")
                }
                if let autoplay = model.showAutoplayPlayerBarText {
                    Text(autoplay)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .accessibilityIdentifier("showAutoplayPlayerBarStatus")
                }
                Menu {
                    Button(model.currentShowAutoplayToggleTitle) { model.toggleCurrentShowAutoplay() }
                        .disabled(!model.canToggleCurrentShowAutoplay)
                    Button("Show Autoplay Settings...") { model.presentShowAutoplay() }
                } label: {
                    Image(systemName: "play.circle")
                }
                .frame(width: 44)
                .help("Show Autoplay")
                .accessibilityIdentifier("showAutoplayPlayerBarMenu")
            }
            .buttonStyle(.borderless)
            .popover(isPresented: $isShowingErrorHistory) {
                PlaybackErrorHistoryList(model: model)
            }
            .popover(isPresented: $isShowingGoToTime) {
                GoToTimeForm(
                    model: model,
                    timeText: $goToTimeText,
                    onJumped: { isShowingGoToTime = false }
                )
            }
            .popover(isPresented: $isShowingClockSleepTimer) {
                ClockSleepTimerForm(
                    model: model,
                    timeText: $clockSleepTimeText,
                    onStarted: { isShowingClockSleepTimer = false }
                )
            }
            .popover(isPresented: $isShowingCustomSleepTimer) {
                CustomSleepTimerForm(
                    model: model,
                    minutesText: $customSleepMinutesText,
                    onStarted: { isShowingCustomSleepTimer = false }
                )
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
        .sheet(item: $audioClipEditorTarget) { target in
            AudioClipEditorView(model: model, target: target) { audioClipEditorTarget = nil }
        }
        .onAppear {
            model.mainPlayerProgressDriverDidAppear()
        }
        .onDisappear {
            model.mainPlayerProgressDriverDidDisappear()
        }
        .onReceive(Timer.publish(every: 0.25, on: .main, in: .common).autoconnect()) { _ in
            model.refreshPlaybackProgress(elapsed: 0.25)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            model.flushListeningStatistics()
            model.reviewReplay.close()
        }
    }

    static let rateOptions: [Float] = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0]
}

public struct SegmentLoopRangeIndicator: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        if model.hasSegmentLoopMarks {
            HStack(spacing: 8) {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.secondary.opacity(0.18))
                        if let start = model.segmentLoopStartProgress {
                            let end = model.segmentLoopEndProgress ?? start
                            Capsule()
                                .fill(Color.accentColor.opacity(model.isSegmentLoopActive ? 0.7 : 0.4))
                                .frame(width: max(3, geometry.size.width * (end - start)))
                                .offset(x: geometry.size.width * start)
                        }
                    }
                }
                .frame(height: 4)
                if let status = model.segmentLoopStatusText {
                    Text(status)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("segmentLoopStatus")
                }
                Button { model.clearSegmentLoop() } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless)
                    .help("Clear A-B loop")
                    .accessibilityIdentifier("clearSegmentLoopButton")
            }
            .padding(.horizontal, 4)
        }
        if model.isChapterRepeatActive {
            HStack(spacing: 8) {
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.secondary.opacity(0.18))
                        if let start = model.chapterRepeatStartProgress, let end = model.chapterRepeatEndProgress {
                            Capsule()
                                .fill(Color.accentColor.opacity(0.7))
                                .frame(width: max(3, geometry.size.width * (end - start)))
                                .offset(x: geometry.size.width * start)
                        }
                    }
                }
                .frame(height: 4)
                if let status = model.chapterRepeatStatusText {
                    Text(status)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .accessibilityIdentifier("chapterRepeatStatus")
                }
                Button { model.stopChapterRepeat() } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.borderless)
                    .help("Stop repeating this chapter")
                    .accessibilityIdentifier("stopChapterRepeatButton")
            }
            .padding(.horizontal, 4)
        }
    }
}

public struct VolumeControl: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        HStack(spacing: 4) {
            Button { model.toggleMute() } label: {
                Image(systemName: model.volumeSymbolName)
            }
            .help(model.muteButtonHelp)
            .accessibilityIdentifier("muteButton")
            .contextMenu {
                Button("Volume Up") { model.increaseVolume() }
                    .disabled(model.volume >= 1 && !model.isMuted)
                Button("Volume Down") { model.decreaseVolume() }
                    .disabled(model.volume <= 0 && !model.isMuted)
                Divider()
                Button(model.muteButtonHelp) { model.toggleMute() }
            }
            Slider(
                value: Binding(
                    get: { Double(model.displayedVolume) },
                    set: { model.setVolumeFromSlider(Float($0)) }
                ),
                in: 0...1
            )
            .frame(width: 80)
            .help("Volume")
            .accessibilityIdentifier("volumeSlider")
            Text(model.volumePercentLabel)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 36, alignment: .trailing)
            ShowVolumeMenu(model: model)
        }
    }
}

public struct CustomSleepTimerForm: View {
    @ObservedObject private var model: PlayerViewModel
    @Binding private var minutesText: String
    private let onStarted: () -> Void

    public init(model: PlayerViewModel, minutesText: Binding<String>, onStarted: @escaping () -> Void) {
        self.model = model
        self._minutesText = minutesText
        self.onStarted = onStarted
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Sleep timer")
                .font(.headline)
            HStack {
                TextField("Minutes", text: $minutesText)
                    .frame(width: 90)
                    .onSubmit(start)
                    .accessibilityIdentifier("customSleepMinutesField")
                Text("minutes")
                    .foregroundStyle(.secondary)
            }
            if let error = model.sleepTimerInputError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("Start", action: start)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(12)
        .frame(width: 220)
    }

    private func start() {
        if model.startCustomSleepTimer(minutesText: minutesText) {
            minutesText = ""
            onStarted()
        }
    }
}

public struct ClockSleepTimerForm: View {
    @ObservedObject private var model: PlayerViewModel
    @Binding private var timeText: String
    private let onStarted: () -> Void

    public init(model: PlayerViewModel, timeText: Binding<String>, onStarted: @escaping () -> Void) {
        self.model = model
        self._timeText = timeText
        self.onStarted = onStarted
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Stop at time")
                .font(.headline)
            TextField("23:30 or 11:30 PM", text: $timeText)
                .frame(width: 150)
                .onSubmit(start)
                .accessibilityIdentifier("clockSleepTimeField")
            Text("A time that already passed today stops playback tomorrow")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let error = model.sleepClockTimeInputError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("clockSleepTimeError")
            }
            HStack {
                Spacer()
                Button("Start", action: start)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("clockSleepTimeStartButton")
            }
        }
        .padding(12)
        .frame(width: 280)
    }

    private func start() {
        if model.startSleepTimerAtClockTime(text: timeText) {
            timeText = ""
            onStarted()
        }
    }
}

public struct PlaybackErrorBanner: View {
    @ObservedObject private var model: PlayerViewModel
    private let message: String

    public init(model: PlayerViewModel, message: String) {
        self.model = model
        self.message = message
    }

    public var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(message)
                .font(.callout)
                .lineLimit(2)
            Spacer()
            Button("Retry") { model.retryCurrentTrack() }
                .disabled(!model.canRetryCurrentTrack)
            Button("Skip") { model.skipFailedTrack() }
                .disabled(!model.canSkipFailedTrack)
            Button("Show Failed") { model.showFailedTracksFromBanner() }
                .disabled(!model.canShowFailedTracksFromBanner)
            Button("Clear Failure") { model.clearBannerFailedMark() }
                .disabled(!model.canClearBannerFailedMark)
            Button("Clear All Failures") { model.clearAllFailedMarksFromBanner() }
                .disabled(!model.canClearAllFailedMarksFromBanner)
            Button("Retry All Failed") { model.retryAllFailedTracksFromBanner() }
                .disabled(!model.canRetryAllFailedTracksFromBanner)
            Button("Remove All Failed", role: .destructive) { model.removeAllFailedTracksFromBanner() }
                .disabled(!model.canRemoveAllFailedTracksFromBanner)
            Button("Remove", role: .destructive) { model.removeBannerFailedTrack() }
                .disabled(!model.canRemoveBannerFailedTrack)
            Button { model.dismissErrorBanner() } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }
}

public struct LibraryRecoveryWarningBanner: View {
    @ObservedObject private var model: PlayerViewModel
    private let warning: String

    public init(model: PlayerViewModel, warning: String) {
        self.model = model
        self.warning = warning
    }

    public var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
            Text(warning)
                .font(.callout)
                .lineLimit(2)
            Spacer()
            Button { model.dismissLibraryRecoveryWarning() } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }
}

public struct ResumeRecoveryWarningBanner: View {
    @ObservedObject private var model: PlayerViewModel
    private let warning: String

    public init(model: PlayerViewModel, warning: String) {
        self.model = model
        self.warning = warning
    }

    public var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
            Text(warning)
                .font(.callout)
                .lineLimit(2)
            Spacer()
            Button { model.dismissResumeRecoveryWarning() } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }
}

public struct PreferencesRecoveryWarningBanner: View {
    @ObservedObject private var model: PlayerViewModel
    private let warning: String

    public init(model: PlayerViewModel, warning: String) {
        self.model = model
        self.warning = warning
    }

    public var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.yellow)
            Text(warning)
                .font(.callout)
                .lineLimit(2)
            Spacer()
            Button { model.dismissPreferencesRecoveryWarning() } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }
}

public struct PlaybackErrorHistoryList: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Playback errors")
                .font(.headline)
            Text(model.errorHistoryVisibleCountText)
                .font(.caption)
                .foregroundStyle(.secondary)
            if let failure = model.errorHistorySaveFailureText {
                Text(failure)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("errorHistorySaveFailureText")
            }
            if let status = model.errorHistoryCopyStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("errorHistoryCopyStatusText")
            }
            if let status = model.errorHistorySaveStatusText {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("errorHistorySaveStatusText")
            }
            Picker("Failure", selection: $model.errorHistoryFilter) {
                ForEach(FailedTrackFilter.allCases) { filter in
                    Text(model.errorHistoryFilterTitle(filter)).tag(filter)
                }
            }
            .pickerStyle(.menu)
            .frame(maxWidth: 180)
            TextField("Search title, reason, or result", text: $model.errorHistorySearchText)
                .textFieldStyle(.roundedBorder)
                .frame(maxWidth: 220)
            Picker("Result", selection: $model.errorHistoryResultFilter) {
                ForEach(ErrorHistoryResultFilter.allCases) { filter in
                    Text(model.errorHistoryResultFilterTitle(filter)).tag(filter)
                }
            }
            .pickerStyle(.menu)
            .frame(maxWidth: 180)
            if model.errorHistory.isEmpty {
                Text("No playback errors")
                    .foregroundStyle(.secondary)
            } else if model.visibleErrorHistory.isEmpty {
                Text("No matches")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(model.visibleErrorHistory) { record in
                    HStack(spacing: 8) {
                        Text(model.errorHistoryLine(for: record))
                            .font(.callout)
                            .lineLimit(2)
                        Spacer()
                        if model.isFailedTrack(record.trackID) {
                            Button("Retry") { model.retryFailedTrack(id: record.trackID) }
                            Button("Clear Failure") { model.clearFailedMark(id: record.trackID) }
                            Button("Remove", role: .destructive) { model.removeFailedTrack(id: record.trackID) }
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button(model.errorHistoryOrderButtonTitle) { model.toggleErrorHistoryOrder() }
                    .disabled(!model.canToggleErrorHistoryOrder)
                    .accessibilityIdentifier("errorHistoryOrderButton")
                Button("Copy Visible CSV") { model.copyVisibleErrorHistoryCSV() }
                    .disabled(!model.canCopyVisibleErrorHistoryCSV)
                    .accessibilityIdentifier("copyVisibleErrorHistoryCSVButton")
                Button("Copy Visible") { model.copyVisibleErrorHistory() }
                    .disabled(!model.canCopyVisibleErrorHistory)
                    .accessibilityIdentifier("copyVisibleErrorHistoryButton")
                Button("Copy All") { model.copyAllErrorHistory() }
                    .disabled(!model.canCopyAllErrorHistory)
                    .accessibilityIdentifier("copyAllErrorHistoryButton")
                Button("Copy All CSV") { model.copyAllErrorHistoryCSV() }
                    .disabled(!model.canCopyAllErrorHistoryCSV)
                    .accessibilityIdentifier("copyAllErrorHistoryCSVButton")
            }
            HStack {
                Button("Save Visible") { saveVisibleErrorHistory() }
                    .disabled(!model.canSaveVisibleErrorHistory)
                    .accessibilityIdentifier("saveVisibleErrorHistoryButton")
                Button("Save Visible CSV") { saveVisibleErrorHistoryCSV() }
                    .disabled(!model.canSaveVisibleErrorHistoryCSV)
                    .accessibilityIdentifier("saveVisibleErrorHistoryCSVButton")
                Button("Save All") { saveAllErrorHistory() }
                    .disabled(!model.canSaveAllErrorHistory)
                    .accessibilityIdentifier("saveAllErrorHistoryButton")
                Button("Save All CSV") { saveAllErrorHistoryCSV() }
                    .disabled(!model.canSaveAllErrorHistoryCSV)
                    .accessibilityIdentifier("saveAllErrorHistoryCSVButton")
            }
            HStack {
                Button("Clear") { model.clearErrorHistory() }
                    .disabled(!model.hasErrorHistory)
                Button("Clear All Failures") { model.clearAllFailedMarks() }
                    .disabled(!model.canClearAllFailedMarks)
                Button("Show Failed") { model.showFailedTracksFromErrorHistory() }
                    .disabled(!model.canShowFailedTracksFromErrorHistory)
                Button("Retry All Failed") { model.retryAllFailedTracks() }
                    .disabled(model.failedTrackCount == 0)
                Button("Remove All Failed", role: .destructive) { model.removeAllFailedTracks() }
                    .disabled(model.failedTrackCount == 0)
            }
            HStack {
                Button("Show All Failures") { model.resetErrorHistoryFilter() }
                    .disabled(!model.canResetErrorHistoryFilter)
                Button("Show All Results") { model.resetErrorHistoryResultFilter() }
                    .disabled(!model.canResetErrorHistoryResultFilter)
                Button("Clear Search") { model.clearErrorHistorySearch() }
                    .disabled(!model.canClearErrorHistorySearch)
                Button("Show All History") { model.resetErrorHistoryView() }
                    .disabled(!model.canResetErrorHistoryView)
            }
            HStack {
                Button("Retry Filtered") { model.retryFilteredErrorHistoryTracks() }
                    .disabled(!model.canRetryFilteredErrorHistoryTracks)
                Button("Remove Filtered", role: .destructive) { model.removeFilteredErrorHistoryTracks() }
                    .disabled(!model.canRemoveFilteredErrorHistoryTracks)
                Button("Clear Filtered") { model.clearFilteredErrorHistoryMarks() }
                    .disabled(!model.canClearFilteredErrorHistoryMarks)
            }
            }
        }
        .padding(12)
        .frame(minWidth: 320, alignment: .leading)
        .accessibilityIdentifier("errorHistoryList")
    }

    private func saveVisibleErrorHistoryCSV() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "playback-errors-visible.csv"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.saveVisibleErrorHistoryCSV(to: url)
    }

    private func saveVisibleErrorHistory() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "playback-errors-visible.txt"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.saveVisibleErrorHistory(to: url)
    }

    private func saveAllErrorHistoryCSV() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "playback-errors.csv"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.saveAllErrorHistoryCSV(to: url)
    }

    private func saveAllErrorHistory() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "playback-errors.txt"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.saveAllErrorHistory(to: url)
    }
}

public enum SkipIntervalDirection {
    case backward
    case forward
}

public struct SkipIntervalMenuContent: View {
    @ObservedObject private var model: PlayerViewModel
    private let direction: SkipIntervalDirection

    public init(model: PlayerViewModel, direction: SkipIntervalDirection) {
        self.model = model
        self.direction = direction
    }

    private var selectedSeconds: Int {
        direction == .backward ? model.backwardSkipSeconds : model.forwardSkipSeconds
    }

    public var body: some View {
        Section(direction == .backward ? "Skip back" : "Skip forward") {
            ForEach(model.skipIntervalPresets, id: \.self) { seconds in
                Button {
                    if direction == .backward {
                        model.setBackwardSkipSeconds(seconds)
                    } else {
                        model.setForwardSkipSeconds(seconds)
                    }
                } label: {
                    if seconds == selectedSeconds {
                        Label(model.skipIntervalLabel(seconds), systemImage: "checkmark")
                    } else {
                        Text(model.skipIntervalLabel(seconds))
                    }
                }
            }
        }
    }
}

public struct SkipIntervalButtonLabel: View {
    private let symbolName: String
    private let seconds: Int
    private let showsOverlayNumber: Bool

    public init(symbolName: String, seconds: Int, showsOverlayNumber: Bool) {
        self.symbolName = symbolName
        self.seconds = seconds
        self.showsOverlayNumber = showsOverlayNumber
    }

    public var body: some View {
        ZStack {
            Image(systemName: symbolName)
            if showsOverlayNumber {
                Text("\(seconds)")
                    .font(.system(size: 7, weight: .bold))
                    .offset(y: 1)
            }
        }
    }
}

public struct ShowSpeedMenu: View {
    @ObservedObject var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        Menu {
            if model.currentShowName != nil {
                Button(model.rememberSpeedForCurrentShowTitle) {
                    model.rememberCurrentSpeedForCurrentShow()
                }
                .disabled(!model.canRememberSpeedForCurrentShow)
                Button(model.clearSpeedForCurrentShowTitle) {
                    model.clearSpeedForCurrentShow()
                }
                .disabled(!model.currentShowHasRememberedSpeed)
            } else {
                Text("Play a track with an album or artist to remember its speed")
            }
            Divider()
            Button(model.saveSpeedForCurrentEpisodeTitle) {
                model.saveCurrentSpeedForCurrentEpisode()
            }
            .disabled(!model.canSaveCurrentSpeedForCurrentEpisode)
            Button(model.clearSpeedForCurrentEpisodeTitle) {
                model.clearSpeedForCurrentEpisode()
            }
            .disabled(!model.currentTrackHasEpisodeSpeedOverride)
            if let episodeStatus = model.episodeSpeedStatusText {
                Text(episodeStatus)
            }
            if let status = model.showSpeedStatusText {
                Divider()
                Text(status)
            }
            Divider()
            Text(model.defaultPlaybackRateLabel)
            if !model.showPlaybackSpeeds.isEmpty {
                Divider()
                Menu("Remembered shows") {
                    ForEach(model.showPlaybackSpeeds) { entry in
                        Button("Forget \(entry.showName) (\(TimeFormatting.rateLabel(PlaybackRate(entry.rate))))") {
                            model.clearSpeed(forShowKey: entry.showKey)
                        }
                    }
                    Divider()
                    Button("Forget all show speeds") {
                        model.clearAllShowSpeeds()
                    }
                }
            }
        } label: {
            if let badge = model.episodeSpeedOverrideBadgeText ?? model.showSpeedBadgeText {
                Label(badge, systemImage: "speedometer")
            } else {
                Image(systemName: "speedometer")
            }
        }
        .menuIndicator(model.showSpeedBadgeText == nil ? .hidden : .visible)
        .fixedSize()
        .help("Remember playback speed for this show")
        .accessibilityIdentifier("showSpeedMenu")
    }
}

public struct ShowSilenceSkippingMenu: View {
    @ObservedObject var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        Menu {
            if model.currentShowName != nil {
                Button(model.rememberSilenceSkippingForCurrentShowTitle) {
                    model.rememberCurrentSilenceSkippingForCurrentShow()
                }
                .disabled(!model.canRememberSilenceSkippingForCurrentShow)
                Button(model.clearSilenceSkippingForCurrentShowTitle) {
                    model.clearSilenceSkippingForCurrentShow()
                }
                .disabled(!model.currentShowHasRememberedSilenceSkipping)
            } else {
                Text("Play a track with an album or artist to remember its skip silence")
            }
            if let status = model.showSilenceSkippingStatusText {
                Divider()
                Text(status)
            }
            Divider()
            Text(model.defaultSilenceSkippingLabel)
            if !model.showSilenceSettings.isEmpty {
                Divider()
                Menu("Remembered shows") {
                    ForEach(model.showSilenceSettings) { entry in
                        Button(model.showSilenceSkippingSummary(for: entry)) {
                            model.clearSilenceSkipping(forShowKey: entry.showKey)
                        }
                    }
                    Divider()
                    Button("Forget all show skip silence settings") {
                        model.clearAllShowSilenceSettings()
                    }
                }
            }
        } label: {
            if let badge = model.showSilenceSkippingBadgeText {
                Label(badge, systemImage: "waveform.badge.minus")
            } else {
                Image(systemName: "waveform.circle")
            }
        }
        .menuIndicator(model.showSilenceSkippingBadgeText == nil ? .hidden : .visible)
        .fixedSize()
        .help("Remember skip silence for this show")
        .accessibilityIdentifier("showSilenceSkippingMenu")
    }
}

public struct ShowTrimMenu: View {
    @ObservedObject var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        Menu {
            if model.canEditTrimForCurrentShow {
                Menu("Intro skip") {
                    ForEach(model.showTrimPresets, id: \.self) { seconds in
                        Button {
                            model.setIntroSkipForCurrentShow(seconds)
                        } label: {
                            if model.currentShowIntroSeconds == seconds {
                                Label(model.showTrimPresetTitle(seconds), systemImage: "checkmark")
                            } else {
                                Text(model.showTrimPresetTitle(seconds))
                            }
                        }
                    }
                    Divider()
                    Button(model.setIntroFromCurrentTimeTitle) {
                        model.setIntroSkipForCurrentShowFromCurrentTime()
                    }
                    .disabled(!model.canUseCurrentTimeForIntro)
                    Button("No intro skip") {
                        model.clearIntroSkipForCurrentShow()
                    }
                    .disabled(model.currentShowIntroSeconds <= 0)
                }
                Menu("Outro skip") {
                    ForEach(model.showTrimPresets, id: \.self) { seconds in
                        Button {
                            model.setOutroSkipForCurrentShow(seconds)
                        } label: {
                            if model.currentShowOutroSeconds == seconds {
                                Label(model.showTrimPresetTitle(seconds), systemImage: "checkmark")
                            } else {
                                Text(model.showTrimPresetTitle(seconds))
                            }
                        }
                    }
                    Divider()
                    Button(model.setOutroFromCurrentTimeTitle) {
                        model.setOutroSkipForCurrentShowFromCurrentTime()
                    }
                    .disabled(!model.canUseCurrentTimeForOutro)
                    Button("No outro skip") {
                        model.clearOutroSkipForCurrentShow()
                    }
                    .disabled(model.currentShowOutroSeconds <= 0)
                }
                Divider()
                Button(model.clearTrimForCurrentShowTitle) {
                    model.clearTrimForCurrentShow()
                }
                .disabled(!model.currentShowHasTrim)
            } else {
                Text("Play a track with an album or artist to skip its intro and outro")
            }
            if let status = model.showTrimStatusText {
                Divider()
                Text(status)
            }
            if !model.showTrims.isEmpty {
                Divider()
                Menu("Shows with intro or outro skip") {
                    ForEach(model.showTrims) { entry in
                        Button("Clear \(entry.showName) (\(model.showTrimSummary(for: entry)))") {
                            model.clearTrim(forShowKey: entry.showKey)
                        }
                    }
                    Divider()
                    Button("Clear intro and outro skip for all shows") {
                        model.clearAllShowTrims()
                    }
                }
            }
        } label: {
            if let badge = model.showTrimBadgeText {
                Label(badge, systemImage: "scissors")
            } else {
                Image(systemName: "scissors")
            }
        }
        .menuIndicator(model.showTrimBadgeText == nil ? .hidden : .visible)
        .fixedSize()
        .help("Skip intro and outro for this show")
        .accessibilityIdentifier("showTrimMenu")
    }
}

public struct GoToTimeForm: View {
    @ObservedObject private var model: PlayerViewModel
    @Binding private var timeText: String
    private let onJumped: () -> Void

    public init(model: PlayerViewModel, timeText: Binding<String>, onJumped: @escaping () -> Void) {
        self.model = model
        self._timeText = timeText
        self.onJumped = onJumped
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Go to Time")
                .font(.headline)
            TextField("12:34 or 1:02:03", text: $timeText)
                .frame(width: 140)
                .onSubmit(jump)
                .onChange(of: timeText) { _ in model.clearGoToTimeFeedback() }
                .accessibilityIdentifier("goToTimeField")
            Text(model.goToTimeRangeText)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("goToTimeRange")
            if let error = model.goToTimeError ?? model.goToTimeValidationMessage(for: timeText) {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .accessibilityIdentifier("goToTimeError")
            } else if let preview = model.goToTimePreview(for: timeText) {
                Text(preview)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("goToTimePreview")
            }
            HStack {
                Spacer()
                Button("Go", action: jump)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityIdentifier("goToTimeSubmitButton")
            }
        }
        .padding(12)
        .frame(width: 240)
    }

    private func jump() {
        if model.goToTime(timeText) {
            timeText = ""
            onJumped()
        }
    }
}

public struct StereoBalanceMenu: View {
    @ObservedObject private var model: PlayerViewModel

    public init(model: PlayerViewModel) {
        self.model = model
    }

    public var body: some View {
        HStack(spacing: 4) {
            Menu {
                ForEach(model.stereoBalancePresets, id: \.self) { preset in
                    Button {
                        model.applyStereoBalancePreset(preset)
                    } label: {
                        if model.isStereoBalancePresetSelected(preset) {
                            Label(preset.title, systemImage: "checkmark")
                        } else {
                            Text(preset.title)
                        }
                    }
                }
                Divider()
                Button("Move Left") { model.moveStereoBalanceLeft() }
                    .disabled(!model.canMoveStereoBalanceLeft)
                Button("Move Right") { model.moveStereoBalanceRight() }
                    .disabled(!model.canMoveStereoBalanceRight)
                Button("Center Balance") { model.centerStereoBalance() }
                    .disabled(model.isStereoBalanceCentered)
            } label: {
                Image(systemName: model.stereoBalanceSymbolName)
                    .foregroundStyle(model.isStereoBalanceCentered ? Color.secondary : Color.accentColor)
            }
            .frame(width: 36)
            .help(model.stereoBalanceMenuHelp)
            .accessibilityLabel(model.stereoBalanceMenuTitle)
            .accessibilityIdentifier("stereoBalanceMenu")
            Slider(
                value: Binding(
                    get: { Double(model.stereoBalance) },
                    set: { model.setStereoBalanceFromSlider($0) }
                ),
                in: Double(StereoBalance.minimum)...Double(StereoBalance.maximum)
            )
            .frame(width: 72)
            .help(model.stereoBalanceMenuHelp)
            .accessibilityLabel("Stereo balance")
            .accessibilityValue(model.stereoBalanceLabel)
            .accessibilityIdentifier("stereoBalanceSlider")
            if let status = model.stereoBalanceStatusText {
                Text(status)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("stereoBalanceStatus")
            }
        }
    }
}
