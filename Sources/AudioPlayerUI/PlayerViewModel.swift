import AppKit
import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class PlayerViewModel: ObservableObject {
    @Published public var selectedSection: LibrarySection = .allTracks
    @Published public var searchText = ""
    @Published public private(set) var librarySortOrder: LibrarySortOrder = .libraryOrder
    @Published public internal(set) var groupsLibraryByShow = false
    @Published public internal(set) var collapsedShowGroupIDs: Set<String> = []
    @Published public private(set) var library: [AudioTrack]
    @Published public private(set) var chapters: [Chapter]
    @Published public internal(set) var userChapters: [Chapter] = []
    @Published public internal(set) var transcriptChapterUndo: TranscriptChapterUndo?
    @Published public internal(set) var batchTranscriptChapterSaves: [BatchTranscriptChapterSave] = []
    @Published public internal(set) var chapterEditStatus: String?
    @Published public internal(set) var skippedChapters: [SkippedChapterMark] = []
    @Published public internal(set) var chapterSkipStatus: String?
    @Published public internal(set) var chapterSkipCount = 0
    var heldSkippedChapterRun: HeldSkippedChapterRun?
    var observedChapterSkipSeekCount = 0
    var embeddedChaptersByTrackID: [UUID: [Chapter]] = [:]
    @Published var chapterTimelineOverrides: [UUID: [Chapter]] = [:]
    var embeddedChapterLoadsInFlight: Set<UUID> = []
    var transcriptsByTrackID: [UUID: TranscriptDocument] = [:]
    var sleepChapterStop: SleepChapterStop?
    var observedSleepSeekCount = 0
    var observedChapterRepeatSeekCount = 0
    @Published public internal(set) var chapterRepeatChangeStatus: String?
    @Published public var isTranscriptPanelPresented = false
    @Published public var transcriptSearchText = ""
    @Published public var showsBookmarkedTranscriptLinesOnly = false
    @Published public var showsTranscriptChapterHeaders = true
    @Published var transcriptReveal: (trackID: UUID, cueID: Int)?
    @Published public internal(set) var transcriptRevealRequest = 0
    @Published public internal(set) var transcriptMatchCursor: Int?
    @Published var transcriptCopyRecord: (trackID: UUID, text: String)?
    var seekReturnHistory = SeekReturnHistory()
    var seekReturnStopCount = 0
    @Published public private(set) var bookmarkStore: BookmarkStore
    @Published public private(set) var revision = 0

    public let controller: PlaybackController
    public let libraryStore: (any LibraryStore)?
    public let preferencesStore: (any PlaybackPreferencesStore)?
    public let artworkPreferencesStore: (any TrackArtworkPreferencesStore)?
    public let artworkReader: any TrackArtworkReading
    @Published public internal(set) var showsTrackArtwork = true
    @Published public internal(set) var currentTrackArtwork: TrackArtwork?
    @Published public internal(set) var currentTrackArtworkTrackID: UUID?
    @Published public internal(set) var isCurrentTrackArtworkLoading = false
    @Published public var isArtworkDetailPresented = false
    @Published public internal(set) var artworkExportStatus: String?
    @Published public internal(set) var artworkCacheRevision = 0
    var artworkCache: [String: TrackArtwork?] = [:]
    var artworkLoadGeneration = 0
    public let menuBarPlayerPreferencesStore: (any MenuBarPlayerPreferencesStore)?
    public let waveformPreferencesStore: (any WaveformPreferencesStore)?
    public let waveformReader: any WaveformReading
    @Published public internal(set) var audioOutputDevices: [AudioOutputDevice] = []
    @Published public internal(set) var audioOutputDefaultUID: String?
    @Published public internal(set) var audioOutputSelection: AudioOutputSelection = .systemDefault
    @Published public internal(set) var audioOutputSelectionStatus: String?
    public let audioOutputPreferencesStore: (any AudioOutputPreferencesStore)?
    public let audioOutputDeviceLister: (any AudioOutputDeviceListing)?
    public let audioOutputDeviceObserver: (any AudioOutputDeviceChangeObserving)?
    public let outputDisconnectPausePreferencesStore: (any OutputDisconnectPausePreferencesStore)?
    @Published public internal(set) var outputDisconnectPausePreferences = OutputDisconnectPausePreferences()
    @Published public internal(set) var outputDisconnectPauseStatus: String?
    var lastKnownActiveOutputDevice: AudioOutputDevice?
    var outputDisconnectPauseArm: OutputDisconnectPauseArm?
    var hasObservedActiveOutputDevice = false
    public let speedBoostPreferencesStore: (any SpeedBoostPreferencesStore)?
    @Published public internal(set) var speedBoostPreferences = SpeedBoostPreferences()
    public let queueSnapshotStore: (any QueueSnapshotStore)?
    @Published public internal(set) var queueSnapshots: [QueueSnapshot] = []
    @Published public var isQueueSnapshotsPresented = false
    @Published public var queueSnapshotSearchText = ""
    @Published public internal(set) var queueSnapshotStatusText: String?
    @Published public internal(set) var queueSnapshotErrorText: String?
    @Published public internal(set) var queueSnapshotRecoveryWarningText: String?
    public let quietHoursStore: (any QuietHoursStore)?
    @Published public internal(set) var quietHoursPolicy = QuietHoursPolicy.standard
    @Published public var isQuietHoursPresented = false
    @Published public internal(set) var quietHoursStatusText: String?
    @Published public internal(set) var quietHoursErrorText: String?
    @Published public internal(set) var quietHoursRecoveryWarningText: String?
    public let speedTrainerStore: (any SpeedTrainerStore)?
    @Published public internal(set) var speedTrainerState = SpeedTrainerState.standard
    @Published public var isSpeedTrainerPresented = false
    @Published public internal(set) var speedTrainerStatusText: String?
    @Published public internal(set) var speedTrainerErrorText: String?
    @Published public internal(set) var speedTrainerRecoveryWarningText: String?
    var isApplyingSpeedTrainerRate = false
    public let playedThresholdStore: (any PlayedThresholdStore)?
    @Published public internal(set) var playedThresholdSettings = PlayedThresholdSettings.standard
    @Published public var isPlayedThresholdPresented = false
    @Published public internal(set) var playedThresholdStatusText: String?
    @Published public internal(set) var playedThresholdErrorText: String?
    @Published public internal(set) var playedThresholdRecoveryWarningText: String?
    var playedThresholdSuppressedTrackID: UUID?
    public let libraryBulkSelectionStore: (any LibraryBulkSelectionStore)?
    @Published public internal(set) var libraryBulkSelection = LibraryBulkSelectionState.standard
    @Published public var isLibraryBulkSelectionPresented = false
    @Published public internal(set) var libraryBulkSelectionStatusText: String?
    @Published public internal(set) var libraryBulkSelectionErrorText: String?
    @Published public internal(set) var libraryBulkSelectionRecoveryWarningText: String?
    public let focusListeningStore: (any FocusListeningStore)?
    @Published public internal(set) var focusListeningState = FocusListeningState.standard
    @Published public var isFocusListeningPresented = false
    @Published public internal(set) var focusListeningStatusText: String?
    @Published public internal(set) var focusListeningErrorText: String?
    @Published public internal(set) var focusListeningRecoveryWarningText: String?
    public let wakeUpAlarmStore: (any WakeUpAlarmStore)?
    @Published public internal(set) var wakeUpAlarmSettings = WakeUpAlarmSettings.standard
    @Published public var isWakeUpAlarmPresented = false
    @Published public internal(set) var wakeUpAlarmStatusText: String?
    @Published public internal(set) var wakeUpAlarmErrorText: String?
    @Published public internal(set) var wakeUpAlarmRecoveryWarningText: String?
    @Published public internal(set) var wakeUpAlarmRingingOccurrenceID: String?
    var wakeUpAlarmRingingStartedAt: Date?
    var wakeUpAlarmVolumeBeforeRinging: Float?
    public let playerAppearanceStore: (any PlayerAppearanceStore)?
    @Published public internal(set) var playerAppearanceSettings = PlayerAppearanceSettings.standard
    @Published public var isPlayerAppearancePresented = false
    @Published public internal(set) var playerAppearanceStatusText: String?
    @Published public internal(set) var playerAppearanceRecoveryWarningText: String?
    public let drivingModeStore: (any DrivingModeStore)?
    @Published public internal(set) var drivingModeSettings = DrivingModeSettings.standard
    @Published public var isDrivingModeSettingsPresented = false
    @Published public internal(set) var drivingModeStatusText: String?
    @Published public internal(set) var drivingModeRecoveryWarningText: String?
    var drivingModeScreenAwakeActivity: (any NSObjectProtocol)?
    public let miniPlayerStore: (any MiniPlayerStore)?
    @Published public internal(set) var miniPlayerSettings = MiniPlayerSettings.standard
    @Published public var isMiniPlayerOptionsPresented = false
    @Published public internal(set) var miniPlayerStatusText: String?
    @Published public internal(set) var miniPlayerRecoveryWarningText: String?
    @Published public internal(set) var miniPlayerSleepStatusText: String?
    @Published public internal(set) var miniPlayerChapterStatusText: String?
    @Published var storedMiniPlayerBookmarkStatus: (trackID: UUID?, text: String)?
    @Published var storedMiniPlayerBookmarkEdit: MiniPlayerBookmarkEditSession?
    @Published var storedMiniPlayerPlaybackSettingsStatus: (rate: Float, silenceSkipping: Bool, trackID: UUID?, text: String)?
    @Published var storedMiniPlayerEqualizerStatus: (preferences: AudioEQPreferences, trackID: UUID?, text: String)?
    @Published var storedMiniPlayerSegmentLoopStatus: (snapshot: MiniPlayerSegmentLoopSnapshot, text: String)?
    @Published var pausedMiniPlayerSegmentLoop: MiniPlayerPausedSegmentLoop?
    @Published var miniPlayerShowNotesStoredDraft = ""
    @Published var miniPlayerShowNotesDraftTrackID: UUID?
    @Published public var miniPlayerShowNotesFilter = ""
    @Published public var miniPlayerShowNotesCurrentSectionOnly = false
    @Published var storedMiniPlayerShowNotesStatus: (trackID: UUID?, noteText: String, text: String)?
    @Published var storedMiniPlayerSkipTrimStatus: (trackID: UUID?, signature: String, text: String)?
    @Published var storedMiniPlayerAudioOutputBalanceStatus: (signature: String, text: String)?
    @Published public internal(set) var miniPlayerClipWindow: MiniPlayerClipWindow = .last30Seconds
    @Published public internal(set) var miniPlayerClipShareStyle: MiniPlayerClipShareStyle = .plain
    @Published var storedMiniPlayerClipShareStatus: (signature: String, text: String)?
    @Published public internal(set) var miniPlayerHistoryFilter: MiniPlayerHistoryFilter = .all
    @Published public var miniPlayerHistoryQuery = ""
    @Published var storedMiniPlayerHistoryStatus: (signature: String, text: String)?
    var miniPlayerSavingsTracker = MiniPlayerSavingsTracker()
    @Published var storedMiniPlayerGoalsStatus: (signature: String, text: String)?
    @Published var miniPlayerReviewStoredTagDraft = ""
    @Published var miniPlayerReviewTagDraftTrackID: UUID?
    @Published var storedMiniPlayerReviewStatus: (signature: String, text: String)?
    @Published public internal(set) var miniPlayerSavedFilter: MiniPlayerSavedFilter = .listenLater
    @Published public var miniPlayerSavedQuery = ""
    @Published var storedMiniPlayerSavedStatus: (signature: String, text: String)?
    @Published var storedMiniPlayerShowPreferencesStatus: (signature: String, text: String)?
    @Published public internal(set) var miniPlayerQuickPickSource: MiniPlayerQuickPickSource = .unplayed
    @Published public var miniPlayerQuickPickQuery = ""
    @Published var storedMiniPlayerQuickPickStatus: (signature: String, text: String)?
    var miniPlayerQuickPickQueueBeforeReplace: PlaybackController.QueueArrangement?
    var miniPlayerQuickPickQueueAfterReplace: PlaybackController.QueueArrangement?
    var miniPlayerQuickPickStateBeforeReplace: PlaybackState?
    var miniPlayerQuickPickReplacePickName: String?
    var miniPlayerBookmarkEditSeenTrackID: UUID?
    var hasSeenMiniPlayerBookmarkEditTrack = false
    @Published var storedMiniPlayerUpNextEditStatusText: String?
    var miniPlayerUpNextEditBefore: PlaybackController.QueueArrangement?
    var miniPlayerUpNextEditAfter: PlaybackController.QueueArrangement?
    var miniPlayerRemovedTracksLogBeforeEdit: RemovedTracksLog?
    var miniPlayerRemovedTracksLogAfterEdit: RemovedTracksLog?
    public let ambientSoundStore: (any AmbientSoundStore)?
    public let ambientSoundDriver: (any AmbientSoundAudioDriver)?
    @Published public internal(set) var ambientSoundSettings = AmbientSoundSettings.standard
    @Published public var isAmbientSoundPresented = false
    @Published public internal(set) var ambientSoundStatusText: String?
    @Published public internal(set) var ambientSoundErrorText: String?
    @Published public internal(set) var ambientSoundRecoveryWarningText: String?
    public let playbackFadeInStore: (any PlaybackFadeInStore)?
    @Published public internal(set) var playbackFadeInSettings = PlaybackFadeInSettings.standard
    @Published public var isPlaybackFadeInPresented = false
    @Published public internal(set) var playbackFadeInStatusText: String?
    @Published public internal(set) var playbackFadeInRecoveryWarningText: String?
    public let dockBadgeStore: (any DockBadgeStore)?
    public let dockBadgeDisplay: (any DockBadgeDisplaying)?
    @Published public internal(set) var dockBadgeSettings = DockBadgeSettings.standard
    @Published public var isDockBadgePresented = false
    @Published public internal(set) var dockBadgeStatusText: String?
    @Published public internal(set) var dockBadgeRecoveryWarningText: String?
    var lastAppliedDockBadgeLabel: String?
    var hasAppliedDockBadge = false
    public let finishNotificationStore: (any FinishNotificationStore)?
    public let finishNotificationDelivery: (any FinishNotificationDelivering)?
    public var finishNotificationAppIsActive: () -> Bool = { NSApplication.shared.isActive }
    @Published public internal(set) var finishNotificationState = FinishNotificationState.empty
    @Published public var isFinishNotificationsPresented = false
    @Published public internal(set) var finishNotificationStatusText: String?
    @Published public internal(set) var finishNotificationErrorText: String?
    @Published public internal(set) var finishNotificationRecoveryWarningText: String?
    var observedFinishNotificationCount = 0
    public let volumeStepStore: (any VolumeStepStore)?
    @Published public internal(set) var volumeStepSettings = VolumeStepSettings.standard
    @Published public var isVolumeStepPresented = false
    @Published public internal(set) var volumeStepStatusText: String?
    @Published public internal(set) var volumeStepErrorText: String?
    @Published public internal(set) var volumeStepRecoveryWarningText: String?
    public let launchVolumeStore: (any LaunchVolumeStore)?
    @Published public internal(set) var launchVolumeSettings = LaunchVolumeSettings.standard
    @Published public var isLaunchVolumePresented = false
    @Published public internal(set) var launchVolumeStatusText: String?
    @Published public internal(set) var launchVolumeErrorText: String?
    @Published public internal(set) var launchVolumeAppliedText: String?
    @Published public internal(set) var launchVolumeRecoveryWarningText: String?
    public let followCurrentTrackStore: (any FollowCurrentTrackStore)?
    @Published public internal(set) var followCurrentTrackSettings = FollowCurrentTrackSettings.standard
    @Published public var isFollowCurrentTrackPresented = false
    @Published public internal(set) var followCurrentTrackStatusText: String?
    @Published public internal(set) var followCurrentTrackErrorText: String?
    @Published public internal(set) var followCurrentTrackRecoveryWarningText: String?
    @Published public internal(set) var followCurrentTrackManualRequestCount = 0
    public let continuousPlayStore: (any ContinuousPlayStore)?
    @Published public internal(set) var continuousPlaySettings = ContinuousPlaySettings.standard
    @Published public var isContinuousPlayPresented = false
    @Published public internal(set) var continuousPlayStatusText: String?
    @Published public internal(set) var continuousPlayErrorText: String?
    @Published public internal(set) var continuousPlayLastEventText: String?
    @Published public internal(set) var continuousPlayRecoveryWarningText: String?
    @Published public internal(set) var continuousPlayStopAfterCurrentArmed = false
    @Published public internal(set) var continuousPlayContinuedCount = 0
    var observedContinuousPlayFinishedCount = 0
    var observedContinuousPlaySleepStopCount = 0
    public let speedPresetStore: (any SpeedPresetStore)?
    @Published public internal(set) var speedPresetLibrary = SpeedPresetLibrary.standard
    @Published public var isSpeedPresetsPresented = false
    @Published public internal(set) var speedPresetStatusText: String?
    @Published public internal(set) var speedPresetErrorText: String?
    @Published public internal(set) var speedPresetRecoveryWarningText: String?
    @Published public internal(set) var speedPresetAppliedCount = 0
    public let launchPlaybackStore: (any LaunchPlaybackStore)?
    @Published public internal(set) var launchPlaybackSettings = LaunchPlaybackSettings.standard
    @Published public var isLaunchPlaybackPresented = false
    @Published public internal(set) var launchPlaybackStatusText: String?
    @Published public internal(set) var launchPlaybackErrorText: String?
    @Published public internal(set) var launchPlaybackAppliedText: String?
    @Published public internal(set) var launchPlaybackRecoveryWarningText: String?
    public let removedTracksStore: (any RemovedTracksStore)?
    @Published public internal(set) var removedTracksLog = RemovedTracksLog.standard
    @Published public var isRemovedTracksPresented = false
    @Published public var removedTracksSearchText = ""
    @Published public var removedTracksSourceFilter: RemovedTrackSource?
    @Published public internal(set) var removedTracksStatusText: String?
    @Published public internal(set) var removedTracksErrorText: String?
    @Published public internal(set) var removedTracksRecoveryWarningText: String?
    public let trackGapStore: (any TrackGapStore)?
    @Published public internal(set) var trackGapSettings = TrackGapSettings.standard
    @Published public var isTrackGapPresented = false
    @Published public internal(set) var trackGapStatusText: String?
    @Published public internal(set) var trackGapErrorText: String?
    @Published public internal(set) var trackGapRecoveryWarningText: String?
    @Published public internal(set) var trackGapRemainingSeconds: Double?
    @Published public internal(set) var trackGapHeldCount = 0
    var trackGapHeldTrackID: UUID?
    var observedTrackGapFinishedCount = 0
    var observedTrackGapSleepStopCount = 0
    public let keepAwakeStore: (any KeepAwakeStore)?
    public let keepAwakeActivityManager: (any KeepAwakeActivityManaging)?
    @Published public internal(set) var keepAwakeSettings = KeepAwakeSettings.standard
    @Published public var isKeepAwakePresented = false
    @Published public internal(set) var keepAwakeStatusText: String?
    @Published public internal(set) var keepAwakeErrorText: String?
    @Published public internal(set) var keepAwakeRecoveryWarningText: String?
    @Published public internal(set) var keepAwakeGraceRemainingSeconds: Double?
    var keepAwakeActivityToken: Any?
    var keepAwakeHeldTarget: KeepAwakeTarget?
    var keepAwakeReleasedUntilIdle = false
    public let transcriptTimingOffsetStore: (any TranscriptTimingOffsetStore)?
    @Published public internal(set) var transcriptTimingOffsetSettings = TranscriptTimingOffsetSettings.standard
    @Published public internal(set) var transcriptTimingStatusText: String?
    @Published public internal(set) var transcriptTimingErrorText: String?
    @Published public internal(set) var transcriptTimingRecoveryWarningText: String?
    public let trackColorLabelStore: (any TrackColorLabelStore)?
    @Published public internal(set) var trackColorLabelSettings = TrackColorLabelSettings.standard
    @Published public internal(set) var trackColorLabelStatusText: String?
    @Published public internal(set) var trackColorLabelErrorText: String?
    @Published public internal(set) var trackColorLabelRecoveryWarningText: String?
    @Published public var isTrackColorLabelNamesEditorPresented = false
    public let pauseFadeOutStore: (any PauseFadeOutStore)?
    @Published public internal(set) var pauseFadeOutSettings = PauseFadeOutSettings.standard
    @Published public internal(set) var pauseFadeOutStatusText: String?
    @Published public internal(set) var pauseFadeOutRecoveryWarningText: String?
    @Published public var isPauseFadeOutPresented = false
    public let previousTrackRestartStore: (any PreviousTrackRestartStore)?
    @Published public internal(set) var previousTrackRestartSettings = PreviousTrackRestartSettings.standard
    @Published public internal(set) var previousTrackRestartStatusText: String?
    @Published public internal(set) var previousTrackRestartRecoveryWarningText: String?
    @Published public var isPreviousTrackRestartPresented = false
    @Published public var isTrackAudioInspectorPresented = false
    @Published public internal(set) var trackAudioInspectorTrackID: UUID?
    @Published public internal(set) var trackAudioInspectorStatusText: String?
    @Published public internal(set) var speedBoostStatus: String?
    var speedBoostSession: SpeedBoostSession?
    public let nowPlayingPreferencesStore: (any NowPlayingPreferencesStore)?
    public let nowPlayingCenter: (any NowPlayingPublishing)?
    @Published public internal(set) var showsInNowPlaying = true
    @Published public internal(set) var acceptsRemoteCommands = true
    var lastPublishedNowPlaying: NowPlayingInfo?
    var hasPublishedNowPlaying = false
    var lastRemoteCommandsEnabled: Bool?
    public let sourceFolderWatchPreferencesStore: (any LibraryFolderWatchPreferencesStore)?
    @Published public internal(set) var isSourceFolderWatchEnabled = true
    var sourceFolderWatchTracker = LibraryFolderWatchTracker()
    var isCheckingSourceFolders = false
    @Published public internal(set) var lastSourceFolderWatchAddedCount: Int?
    @Published public internal(set) var lastSourceFolderWatchRejectedCount = 0
    @Published public internal(set) var lastSourceFolderWatchAddedTracks: [AudioTrack] = []
    public let lyricsPreferencesStore: (any LyricsPreferencesStore)?
    public let lyricsReader: any LyricsReading
    @Published public internal(set) var isLyricsPanelPresented = false
    @Published public internal(set) var followsLyricsPlayback = true
    @Published public var lyricsSearchText = ""
    @Published public internal(set) var lyricsCopyStatus: String?
    @Published var loadedLyrics: LyricsDocument?
    @Published var lyricsTrackID: UUID?
    var lyricsOffsetsByTrackPath: [String: TimeInterval] = [:]
    var lyricsLoadGeneration = 0
    var lastRemoteSkipForwardSeconds: Int?
    var lastRemoteSkipBackwardSeconds: Int?
    @Published public internal(set) var showsWaveformOverview = true
    @Published public internal(set) var showsWaveformMarkers = true
    @Published public internal(set) var waveformZoom: WaveformZoom = .entireTrack
    @Published public internal(set) var currentWaveform: WaveformOverview?
    @Published public internal(set) var currentWaveformTrackID: UUID?
    @Published public internal(set) var isWaveformLoading = false
    @Published public internal(set) var waveformErrorText: String?
    @Published public internal(set) var waveformSeekStatus: String?
    @Published public internal(set) var waveformHoverFraction: Double?
    var waveformCache: [String: WaveformOverview] = [:]
    var waveformLoadGeneration = 0
    @Published public internal(set) var showsMenuBarPlayer = true
    @Published public internal(set) var showsTitleInMenuBar = false
    @Published public internal(set) var showsMenuBarUpNext = true
    @Published public internal(set) var menuBarBookmarkStatus: String?
    public internal(set) var mainPlayerProgressDriverCount = 0
    public private(set) var librarySourceFolders: [URL] = []
    public private(set) var lastRefreshResult: LibraryRefreshResult?
    @Published public private(set) var isLibraryRecoveryWarningDismissed = false
    @Published public private(set) var isResumeRecoveryWarningDismissed = false
    @Published public private(set) var isPreferencesRecoveryWarningDismissed = false
    @Published public private(set) var lastCustomSleepMinutes: Double?
    @Published public internal(set) var storedLastSleepClockTimeText = ""
    @Published public internal(set) var sleepClockTimeInputError: String?
    @Published public private(set) var favoriteTrackIDs: [UUID] = []
    @Published public private(set) var pinnedTrackIDs: [UUID] = []
    @Published public private(set) var listeningHistory: [ListeningHistoryEntry] = []
    @Published public private(set) var listeningStatuses: [ListeningStatusRecord] = []
    @Published public var listeningStatusFilter: ListeningStatusFilter = .all
    @Published public internal(set) var backwardSkipSeconds = SkipInterval.defaultSeconds
    @Published public internal(set) var shortcutAssignments: [PlaybackShortcutAction: PlaybackShortcutAssignment] = [:]
    @Published public var isShortcutListPresented = false
    @Published public var shortcutSearchText = ""
    @Published public internal(set) var forwardSkipSeconds = SkipInterval.defaultSeconds
    public var currentDate: () -> Date = { Date() }
    private var activeListeningTrackID: UUID?
    private var listeningSessionStopCount = 0
    private var observedFinishedPlaybackCount = 0
    private var trackIDsWithDiscardedResumePosition: Set<UUID> = []
    @Published public private(set) var showPlaybackSpeeds: [ShowPlaybackSpeed] = []
    @Published public internal(set) var showPlaybackVolumes: [ShowPlaybackVolume] = []
    @Published public internal(set) var defaultPlaybackVolume = PlaybackVolume.default
    @Published public internal(set) var showVolumeErrorText: String?
    @Published public var showVolumeSearchText = ""
    @Published public var isShowVolumeListPresented = false
    @Published public internal(set) var ignoredDuplicateGroupIDs: [String] = []
    @Published public var isDuplicateTracksPresented = false
    @Published public var duplicateTrackSearchText = ""
    @Published public var showsIgnoredDuplicateGroups = false
    @Published public internal(set) var duplicateTrackErrorText: String?
    @Published public internal(set) var duplicateTrackStatusText: String?
    @Published public internal(set) var listeningJournal: [ListeningJournalEntry] = []
    @Published public var isListeningJournalPresented = false {
        didSet {
            if oldValue, !isListeningJournalPresented {
                clearListeningJournalDayFilterLeftByCalendar()
            }
        }
    }
    @Published public var listeningJournalSearchText = ""
    @Published public var listeningJournalShowsTodayOnly = false
    var listeningJournalCalendarDayFilter: String?
    @Published public internal(set) var listeningJournalErrorText: String?
    @Published public internal(set) var listeningJournalStatusText: String?
    @Published public var miniPlayerListeningJournalScope: MiniPlayerListeningJournalScope = .currentEpisode
    @Published public var miniPlayerListeningJournalSearchText = ""
    @Published public var miniPlayerListeningJournalDraft = ""
    @Published public internal(set) var miniPlayerListeningJournalEditingID: UUID?
    @Published public var miniPlayerListeningJournalEditDraft = ""
    @Published public internal(set) var miniPlayerListeningJournalStatusText: String?
    @Published public internal(set) var miniPlayerListeningJournalDeletion: MiniPlayerListeningJournalDeletion?
    @Published public var miniPlayerTranscriptSearchText = ""
    @Published public internal(set) var miniPlayerTranscriptStatusText: String?
    @Published public var miniPlayerTranscriptSavedFilter: MiniPlayerTranscriptSavedFilter = .all
    @Published var storedMiniPlayerTranscriptSave: MiniPlayerTranscriptSaveRecord?
    var miniPlayerTranscriptSaveSeenTrackID: UUID?
    var hasSeenMiniPlayerTranscriptSaveTrack = false
    var miniPlayerTranscriptEpisodeSession = MiniPlayerTranscriptEpisodeSession()
    var miniPlayerTranscriptEpisodeGeneration = 0
    var miniPlayerTranscriptExportStore: MiniPlayerJSONFileStore<MiniPlayerTranscriptExportPreferences>?
    @Published public internal(set) var miniPlayerTranscriptExportPreferences = MiniPlayerTranscriptExportPreferences()
    @Published public internal(set) var miniPlayerTranscriptExportPreferencesWarning: String?
    @Published public internal(set) var miniPlayerTranscriptExportErrorText: String?
    @Published var miniPlayerTranscriptFailedExport: MiniPlayerTranscriptFailedExport?
    var miniPlayerFlashcardStore: MiniPlayerJSONFileStore<MiniPlayerFlashcardDeck>?
    @Published public internal(set) var miniPlayerFlashcardDeck = MiniPlayerFlashcardDeck()
    @Published public var miniPlayerFlashcardDraft: MiniPlayerFlashcardDraft?
    @Published public var miniPlayerFlashcardSearchText = ""
    @Published public internal(set) var miniPlayerFlashcardRevealedID: UUID?
    @Published var miniPlayerFlashcardSkippedID: UUID?
    @Published var miniPlayerFlashcardUndoDeck: MiniPlayerFlashcardDeck?
    @Published public internal(set) var miniPlayerFlashcardLoadFailed = false
    @Published public internal(set) var miniPlayerFlashcardErrorText: String?
    @Published public internal(set) var miniPlayerFlashcardStatusText: String?
    var miniPlayerLibraryTranscriptStore: MiniPlayerJSONFileStore<MiniPlayerLibraryTranscriptPreferences>?
    @Published public internal(set) var miniPlayerLibraryTranscriptPreferences = MiniPlayerLibraryTranscriptPreferences()
    @Published public var miniPlayerLibraryTranscriptQuery = ""
    @Published public internal(set) var miniPlayerLibraryTranscriptResult: MiniPlayerLibraryTranscriptResult?
    @Published public internal(set) var miniPlayerLibraryTranscriptIsSearching = false
    @Published public internal(set) var miniPlayerLibraryTranscriptError: String?
    @Published public internal(set) var miniPlayerLibraryTranscriptWarning: String?
    @Published public internal(set) var miniPlayerLibraryTranscriptStatus: String?
    @Published var miniPlayerLibraryTranscriptReturnPoint: MiniPlayerLibraryTranscriptReturnPoint?
    var miniPlayerLibraryTranscriptGeneration = 0
    var miniPlayerLibraryTranscriptTask: Task<Void, Never>?
    var miniPlayerLibraryTranscriptWorkerCancel: (() -> Void)?
    public private(set) lazy var portableBundles = PortableBundleModel()
    public private(set) lazy var contentIntegrity = ContentIntegrityModel()
    public private(set) lazy var bookmarkTours = BookmarkTourModel()
    public private(set) lazy var dictationPractice = DictationPracticeModel()
    public private(set) lazy var toolLauncher = ToolLauncherModel()
    public private(set) lazy var dictationReview = DictationReviewModel()
    public private(set) lazy var weeklyStudyPlan = WeeklyStudyPlanModel()
    public private(set) lazy var clipStitcher = ClipStitcherModel()
    public private(set) lazy var podcastMusicDiscoveries = PodcastMusicDiscoveriesModel()
    public private(set) lazy var podcastPredictions = PodcastPredictionsModel()
    public private(set) lazy var podcastQuizzes = PodcastQuizModel()
    public private(set) lazy var podcastDebates = PodcastDebateModel()
    public private(set) lazy var podcastTimelines = PodcastTimelineModel()
    public private(set) lazy var podcastPlaceAtlas = PodcastPlaceAtlasModel()
    public private(set) lazy var speakerMap = SpeakerMapModel()
    public private(set) lazy var speakerSearch = SpeakerSearchModel()
    public private(set) lazy var podcastQA = PodcastQAModel()
    public private(set) lazy var speakerShadowing = SpeakerShadowingModel()
    public private(set) lazy var podcastReadingList = PodcastReadingListModel()
    public private(set) lazy var podcastActions = PodcastActionModel()
    public private(set) lazy var weeklyActionReview = WeeklyActionReviewModel()
    public private(set) lazy var monthlyActionReview = MonthlyActionReviewModel()
    public private(set) lazy var reviewReplay = ReviewReplayModel()
    public private(set) lazy var chapterPlaylists = ChapterPlaylistModel()
    var chapterAudioProfileSyncEnabled = false
    var cueAlbumMonitoringEnabled = false
    var plsPlaylistMonitoringEnabled = false
    var recordingComparisonMonitoringEnabled = false
    weak var activeAudioToolDriver: AudioToolPlaybackDriver?
    var registeredAudioTools: [WeakRegisteredAudioTool] = []
    public var podcastErrata: PodcastErrataModel { chapterPlaylists.podcastErrata }
    public var contentWarnings: ContentWarningsModel { chapterPlaylists.contentWarnings }
    public var bilingualSubtitles: BilingualSubtitlesModel { chapterPlaylists.bilingualSubtitles }
    public var listeningMoodMaps: ListeningMoodMapModel { chapterPlaylists.listeningMoodMaps }
    public var listeningCoverage: ListeningCoverageModel { chapterPlaylists.listeningCoverage }
    public var guidedBreathing: GuidedBreathingModel { chapterPlaylists.guidedBreathing }
    public var episodePreviewSampler: EpisodePreviewSamplerModel { chapterPlaylists.episodePreviewSampler }
    public var dramaGuides: DramaGuideModel { chapterPlaylists.dramaGuides }
    public var podcastDecisions: PodcastDecisionModel { chapterPlaylists.podcastDecisions }
    public var podcastExperiments: PodcastExperimentModel { chapterPlaylists.podcastExperiments }
    public var expiringAudio: ExpiringAudioModel { chapterPlaylists.expiringAudio }
    public var audioPresentations: AudioPresentationModel { chapterPlaylists.audioPresentations }
    public var podcastLectureOutlines: PodcastLectureOutlineModel { chapterPlaylists.podcastLectureOutlines }
    public var episodeSittingPlans: EpisodeSittingPlannerModel { chapterPlaylists.episodeSittingPlans }
    public var podcastOpinionSurveys: PodcastOpinionSurveyModel { chapterPlaylists.podcastOpinionSurveys }
    public var audioPrivacyReviews: AudioPrivacyReviewModel { chapterPlaylists.audioPrivacyReviews }
    public var audioMeetingMinutes: AudioMeetingMinutesModel { chapterPlaylists.audioMeetingMinutes }
    public var podcastTutorials: PodcastTutorialModel { chapterPlaylists.podcastTutorials }
    public var audioQualityReports: AudioQualityReportModel { chapterPlaylists.audioQualityReports }
    public var podcastDubbingProjects: PodcastDubbingModel { chapterPlaylists.podcastDubbingProjects }
    public var fieldRecordingJournals: FieldRecordingModel { chapterPlaylists.fieldRecordingJournals }
    public var audioAuctions: AudioAuctionModel { chapterPlaylists.audioAuctions }
    public var audioFamilyTrees: AudioFamilyTreeModel { chapterPlaylists.audioFamilyTrees }
    public var podcastInterviewPreps: PodcastInterviewPrepModel { chapterPlaylists.podcastInterviewPreps }
    public var podcastListenerMailbags: PodcastListenerMailbagModel { chapterPlaylists.podcastListenerMailbags }
    public var podcastAdBreaks: PodcastAdBreaksModel { chapterPlaylists.podcastAdBreaks }
    public var podcastAudioJigsaws: PodcastAudioJigsawModel { chapterPlaylists.podcastAudioJigsaws }
    public var podcastWordSearches: PodcastWordSearchModel { chapterPlaylists.podcastWordSearches }
    public var podcastRecordingSchedules: PodcastRecordingScheduleModel { chapterPlaylists.podcastRecordingSchedules }
    public var podcastCrowdfundings: PodcastCrowdfundingModel { chapterPlaylists.podcastCrowdfundings }
    public var podcastTeleprompters: PodcastTeleprompterModel { chapterPlaylists.podcastTeleprompters }
    public var podcastRankedVotings: PodcastRankedVotingModel { chapterPlaylists.podcastRankedVotings }
    public var podcastVersionAlignments: PodcastVersionAlignmentModel { chapterPlaylists.podcastVersionAlignments }
    public var podcastVideoShots: PodcastVideoShotsModel { chapterPlaylists.podcastVideoShots }
    public var podcastListeningBingos: PodcastListeningBingoModel { chapterPlaylists.podcastListeningBingos }
    public var podcastStudioEquipment: PodcastStudioEquipmentModel { chapterPlaylists.podcastStudioEquipment }
    public var podcastAudioDescriptions: PodcastAudioDescriptionModel { chapterPlaylists.podcastAudioDescriptions }
    public var podcastProductionBudgets: PodcastProductionBudgetModel { chapterPlaylists.podcastProductionBudgets }
    public var podcastCutPlans: PodcastCutPlanModel { chapterPlaylists.podcastCutPlans }
    public var podcastSponsorships: PodcastSponsorshipModel { chapterPlaylists.podcastSponsorships }
    public var podcastLiveShows: PodcastLiveShowModel { chapterPlaylists.podcastLiveShows }
    public var audioMuseumExhibitions: AudioMuseumModel { chapterPlaylists.audioMuseumExhibitions }
    public var audioEscapeRooms: AudioEscapeRoomModel { chapterPlaylists.audioEscapeRooms }
    public var sportsMatchLogs: SportsMatchModel { chapterPlaylists.sportsMatchLogs }
    public var foleyCueSheets: FoleyModel { chapterPlaylists.foleyCueSheets }
    public var podcastRightsClearances: PodcastRightsModel { chapterPlaylists.podcastRightsClearances }
    public var audioMysteryCases: AudioMysteryModel { chapterPlaylists.audioMysteryCases }
    public var oralHistoryArchives: OralHistoryArchiveModel { chapterPlaylists.oralHistoryArchives }
    public var listeningScavengerHunts: ListeningScavengerHuntModel { chapterPlaylists.listeningScavengerHunts }
    public var podcastDataNotebooks: PodcastDataNotebookModel { chapterPlaylists.podcastDataNotebooks }
    public var productWishlists: ProductWishlistModel { chapterPlaylists.productWishlists }
    public var rhythmMaps: RhythmMapModel { chapterPlaylists.rhythmMaps }
    public var audioIntervals: AudioIntervalModel { chapterPlaylists.audioIntervals }
    public var audacityLabels: AudacityLabelsModel { chapterPlaylists.audacityLabels }
    public private(set) lazy var podcastTravelPlanner = PodcastTravelPlannerModel()
    public private(set) lazy var podcastCookbook = PodcastCookbookModel()
    public private(set) lazy var podcastRecommendations = PodcastRecommendationsModel()
    public private(set) lazy var podcastGlossary = PodcastGlossaryModel()
    @Published public var isListeningCalendarPresented = false
    @Published public internal(set) var listeningCalendarPreferences = ListeningCalendarPreferences.standard
    @Published public internal(set) var listeningCalendarViewedMonth: ListeningCalendarMonth?
    @Published public internal(set) var listeningCalendarSelectedDayKey: String?
    @Published public internal(set) var listeningCalendarErrorText: String?
    @Published public internal(set) var listeningCalendarStatusText: String?
    @Published public var isCatchUpPlannerPresented = false
    @Published public internal(set) var catchUpPlannerPreferences = CatchUpPlannerPreferences.standard
    @Published public internal(set) var catchUpPlannerSelectedShowKey: String?
    @Published public internal(set) var catchUpPlannerErrorText: String?
    @Published public internal(set) var catchUpPlannerStatusText: String?
    @Published public var isBingeBuilderPresented = false
    @Published public internal(set) var bingeBuilderPreferences = BingeBuilderPreferences.standard
    @Published public internal(set) var bingeStartFromTrackID: UUID?
    @Published public internal(set) var bingeBuilderErrorText: String?
    @Published public internal(set) var bingeBuilderStatusText: String?
    @Published public internal(set) var weeklyListeningTargetPreferences = WeeklyListeningTargetPreferences.standard
    @Published public internal(set) var weeklyListeningTargetErrorText: String?
    @Published public internal(set) var weeklyListeningTargetStatusMessage: String?
    @Published public var isAllBookmarksPresented = false
    @Published public var isAllBookmarksDeleteConfirmationPresented = false
    @Published public var allBookmarksSearchText = ""
    @Published public internal(set) var allBookmarksShowKey: String?
    @Published public internal(set) var allBookmarksPreferences = AllBookmarksPreferences.standard
    @Published public internal(set) var allBookmarksErrorText: String?
    @Published public internal(set) var allBookmarksStatusText: String?
    @Published public var isEpisodeSpeedOverridesPresented = false
    @Published public var episodeSpeedOverrideSearchText = ""
    @Published public internal(set) var episodeSpeedOverrides: [EpisodeSpeedOverride] = []
    @Published public internal(set) var episodeSpeedOverrideErrorText: String?
    @Published public internal(set) var episodeSpeedOverrideStatusText: String?
    @Published public var isFollowedShowsPresented = false
    @Published public var followedShowsSearchText = ""
    @Published public internal(set) var followedShows: [FollowedShow] = []
    @Published public internal(set) var followedShowsPreferences = FollowedShowsPreferences.standard
    @Published public internal(set) var followedShowErrorText: String?
    @Published public internal(set) var followedShowStatusText: String?
    @Published public var isFollowedShowInboxPresented = false
    @Published public var followedShowInboxSearchText = ""
    @Published public internal(set) var followedShowInbox = FollowedShowInboxState.empty
    @Published public internal(set) var followedShowInboxErrorText: String?
    @Published public internal(set) var followedShowInboxStatusText: String?
    @Published public var isShowAutoplayPresented = false
    @Published public var showAutoplaySearchText = ""
    @Published public internal(set) var showAutoplay = ShowAutoplaySettings.empty
    @Published public internal(set) var showAutoplayErrorText: String?
    @Published public internal(set) var showAutoplayStatusText: String?
    @Published public internal(set) var showAutoplayStartedCount = 0
    @Published public var isShowPriorityPresented = false
    @Published public var showPrioritySearchText = ""
    @Published public var showPriorityTierFilter: ShowPriorityTierFilter = .all
    @Published public internal(set) var showPriorities = ShowPrioritySettings.empty
    @Published public internal(set) var showPriorityErrorText: String?
    @Published public internal(set) var showPriorityStatusText: String?
    @Published public var isLibraryFileHealthPresented = false
    @Published public var libraryFileHealthFilter: LibraryFileHealthFilter = .allIssues
    @Published public var libraryFileHealthSearchText = ""
    @Published public internal(set) var libraryFileHealthReport = LibraryFileHealthReport.empty
    @Published public internal(set) var libraryFileHealthSettings = LibraryFileHealthSettings.empty
    @Published public internal(set) var libraryFileHealthErrorText: String?
    @Published public internal(set) var libraryFileHealthStatusText: String?
    @Published public var isListeningRecapPresented = false
    @Published public internal(set) var listeningRecapPreferences = ListeningRecapPreferences.standard
    @Published public internal(set) var listeningRecapErrorText: String?
    @Published public internal(set) var listeningRecapStatusText: String?
    @Published public var isStorageUsagePresented = false
    @Published public var storageUsageSection: LibraryStorageSection = .byShow
    @Published public var storageUsageSearchText = ""
    @Published public var storageUsageLargeOnly = false
    @Published public internal(set) var storageUsagePreferences = LibraryStoragePreferences.standard
    @Published public internal(set) var storageUsageReport = LibraryStorageReport.empty
    @Published public internal(set) var storageUsageErrorText: String?
    @Published public internal(set) var storageUsageStatusText: String?
    @Published public var isRetentionPolicyPresented = false
    @Published public var retentionSection: RetentionSection = .preview
    @Published public var retentionSearchText = ""
    @Published public var retentionSelectedShowKey: String?
    @Published public internal(set) var retentionPreferences = EpisodeRetentionPreferences.standard
    @Published public internal(set) var retentionReport = EpisodeRetentionReport.empty
    @Published public internal(set) var retentionErrorText: String?
    @Published public internal(set) var retentionStatusText: String?
    @Published public internal(set) var retentionLastAppliedHiddenTrackIDs: [UUID] = []
    @Published public var isSessionMixPresented = false
    @Published public internal(set) var sessionMixPreferences = SessionMixPreferences.standard
    @Published public internal(set) var sessionMixLockedTrackIDs: [UUID] = []
    @Published public internal(set) var sessionMixExcludedTrackIDs: [UUID] = []
    @Published public internal(set) var sessionMixPlan = SessionMixPlan.empty
    @Published public internal(set) var sessionMixErrorText: String?
    @Published public internal(set) var sessionMixStatusText: String?
    @Published public var isShowCadencePresented = false
    @Published public var showCadenceFilter: ShowCadenceFilter = .all
    @Published public var showCadenceSearchText = ""
    @Published public internal(set) var showCadencePreferences = ShowCadencePreferences.standard
    @Published public internal(set) var showCadenceReport = ShowCadenceReport.empty
    @Published public internal(set) var showCadenceErrorText: String?
    @Published public internal(set) var showCadenceStatusText: String?
    @Published public var isSponsorSkipPresented = false
    @Published public internal(set) var sponsorSkipPreferences = SponsorSkipPreferences.standard
    @Published public internal(set) var lastAutoSkippedSponsorSegment: SponsorSegment?
    @Published public internal(set) var sponsorSkipErrorText: String?
    @Published public internal(set) var sponsorSkipStatusText: String?
    @Published public var isSeriesTrackerPresented = false
    @Published public var seriesTrackerSearchText = ""
    @Published public internal(set) var seriesTrackerPreferences = SeriesTrackerPreferences.standard
    @Published public internal(set) var seriesAutoSuggestions: [SeriesAutoSuggestion] = []
    @Published public internal(set) var seriesTrackerErrorText: String?
    @Published public internal(set) var seriesTrackerStatusText: String?
    @Published public var isEpisodeDigestPresented = false
    @Published public internal(set) var episodeDigestPreferences = EpisodeDigestPreferences.standard
    @Published public internal(set) var episodeDigestCustomTrackIDs: Set<UUID> = []
    @Published public internal(set) var episodeDigestOutput = EpisodeDigestOutput.empty
    @Published public internal(set) var episodeDigestErrorText: String?
    @Published public internal(set) var episodeDigestStatusText: String?
    @Published public var isAudioEQPresented = false
    @Published public internal(set) var audioEQPreferences = AudioEQPreferences.standard
    @Published public internal(set) var audioEQErrorText: String?
    @Published public internal(set) var audioEQStatusText: String?
    @Published public var isGuestDirectoryPresented = false
    @Published public internal(set) var guestDirectoryPreferences = GuestDirectoryPreferences.standard
    @Published public var guestDirectorySearchText = ""
    @Published public internal(set) var guestDirectorySuggestions: [GuestAutoSuggestion] = []
    @Published public internal(set) var guestDirectoryErrorText: String?
    @Published public internal(set) var guestDirectoryStatusText: String?
    @Published public var isMediaRecoveryPresented = false
    @Published public internal(set) var mediaRecoveryPreferences = MediaRecoveryPreferences.standard
    @Published public internal(set) var mediaRecoveryFindings: [MediaScanFinding] = []
    @Published public internal(set) var mediaRecoveryCandidates: [RelinkCandidate] = []
    @Published public internal(set) var mediaRecoveryErrorText: String?
    @Published public internal(set) var mediaRecoveryStatusText: String?
    @Published public var isHighlightReelPresented = false
    @Published public internal(set) var highlightReelPreferences = HighlightReelPreferences.standard
    @Published public internal(set) var highlightReelErrorText: String?
    @Published public internal(set) var highlightReelStatusText: String?
    @Published public var isOPMLCatalogPresented = false
    @Published public var opmlCatalogSearchText = ""
    @Published public internal(set) var opmlCatalogPreferences = OPMLCatalogPreferences.standard
    @Published public internal(set) var opmlCatalogAuditIssues: [OPMLAuditIssue] = []
    @Published public internal(set) var opmlCatalogErrorText: String?
    @Published public internal(set) var opmlCatalogStatusText: String?
    @Published public var isEpisodeResearchPresented = false
    @Published public var episodeResearchSearchText = ""
    @Published public internal(set) var episodeResearchPreferences = EpisodeResearchPreferences.standard
    @Published public internal(set) var episodeResearchErrorText: String?
    @Published public internal(set) var episodeResearchStatusText: String?
    @Published public var isCommandPalettePresented = false
    @Published public var commandPaletteQuery = ""
    @Published public var selectedCommandPaletteEntryID: String?
    @Published public internal(set) var commandPalettePreferences = CommandPalettePreferences.standard
    @Published public internal(set) var commandPaletteErrorText: String?
    @Published public internal(set) var commandPaletteStatusText: String?
    @Published public internal(set) var commandPaletteAuditionReturnPoint: CommandPaletteAuditionReturnPoint?
    @Published public internal(set) var activeCommandPaletteAuditionWindow: CommandPaletteAuditionWindow?
    var showAutoplayLastEventText: String?
    var showAutoplayLastStartedTrackID: UUID?
    var observedShowAutoplayFinishedCount = 0
    var observedShowAutoplaySleepStopCount = 0
    var volumeAppliedForTrackID: UUID?
    var hasAppliedVolumeForCurrentTrack = false
    var defaultPlaybackVolumeBeforeLastManualChange = PlaybackVolume.default
    var currentTrackHasManualVolumeChange = false
    @Published public internal(set) var defaultPlaybackRate = PlaybackRate.normal
    private var speedAppliedForTrackID: UUID?
    private var hasAppliedSpeedForCurrentTrack = false
    private var defaultPlaybackRateBeforeLastManualChange = PlaybackRate.normal
    @Published public internal(set) var showSilenceSettings: [ShowSilenceSkipping] = []
    @Published public internal(set) var defaultSilenceSkippingEnabled = false
    @Published public internal(set) var defaultSilenceThresholdDBFS: Double = -40
    var silenceAppliedForTrackID: UUID?
    var hasAppliedSilenceForCurrentTrack = false
    var defaultSilenceSkippingBeforeCurrentTrackChanges = false
    var defaultSilenceThresholdBeforeCurrentTrackChanges: Double = -40
    @Published public internal(set) var showSkipIntervals: [ShowSkipInterval] = []
    @Published public internal(set) var defaultBackwardSkipSeconds = SkipInterval.defaultSeconds
    @Published public internal(set) var defaultForwardSkipSeconds = SkipInterval.defaultSeconds
    var skipIntervalsAppliedForTrackID: UUID?
    var hasAppliedSkipIntervalsForCurrentTrack = false
    var hasAppliedSkipIntervalsOnce = false
    var defaultBackwardSkipBeforeCurrentTrackChanges = SkipInterval.defaultSeconds
    var defaultForwardSkipBeforeCurrentTrackChanges = SkipInterval.defaultSeconds
    private var currentTrackHasManualRateChange = false
    @Published public private(set) var showTrims: [ShowTrim] = []
    @Published public private(set) var listeningStatistics: ListeningStatistics = .empty
    @Published public internal(set) var dailyListeningGoalMinutes = DailyListeningGoal.off
    @Published public internal(set) var userPlaylists: [UserPlaylist] = []
    @Published public internal(set) var selectedPlaylistID: UUID?
    @Published public internal(set) var playlistTransferStatusText: String?
    @Published public internal(set) var episodeNotes: [EpisodeNote] = []
    @Published public var showsOnlyTracksWithNotes = false
    @Published public internal(set) var libraryDurationFilter: LibraryDurationFilter = .anyLength
    @Published public internal(set) var libraryRatingFilter: LibraryRatingFilter = .anyRating
    @Published public internal(set) var trackRatings: [TrackRating] = []
    @Published public internal(set) var trackRatingErrorText: String?
    @Published public internal(set) var trackTags: [TrackTagAssignment] = []
    @Published public internal(set) var selectedTrackTagKey: String?
    @Published public var trackTagEditorTrackID: UUID?
    @Published public var trackTagDraft = ""
    @Published public internal(set) var trackTagErrorText: String?
    @Published public internal(set) var smartPlaylists: [SmartPlaylist] = []
    @Published public internal(set) var selectedSmartPlaylistID: UUID?
    @Published public internal(set) var smartPlaylistErrorText: String?
    @Published public internal(set) var podcastSubscriptions: [PodcastSubscription] = []
    @Published public internal(set) var podcastFeedSelection: PodcastFeedSelection?
    @Published public var podcastEpisodeFilter: PodcastEpisodeFilter = .inbox
    @Published public var podcastEpisodeSearchText = ""
    @Published public internal(set) var podcastFeedErrorText: String?
    @Published public internal(set) var podcastFeedStatusText: String?
    @Published public internal(set) var savedLibrarySearches: [SavedLibrarySearch] = []
    @Published public internal(set) var selectedSavedLibrarySearchID: UUID?
    @Published public internal(set) var savedLibrarySearchErrorText: String?
    @Published public internal(set) var savedLibrarySearchStatusText: String?
    @Published public internal(set) var audioClips: [AudioClip] = []
    @Published public internal(set) var isAudioClipLibrarySelected = false
    @Published public internal(set) var activeAudioClipID: UUID?
    @Published public internal(set) var repeatsAudioClips = false
    @Published public internal(set) var audioClipErrorText: String?
    @Published public internal(set) var audioClipStatusText: String?
    @Published public var audioClipSearchText = ""
    @Published public var audioClipShowsCurrentTrackOnly = false
    @Published public internal(set) var audioClipSortOrder: AudioClipSortOrder = .trackOrder
    var audioClipMarkTrackID: UUID?
    var storedAudioClipMarkStart: TimeInterval?
    var storedAudioClipMarkEnd: TimeInterval?
    @Published public internal(set) var hiddenTracks: [HiddenTrackRecord] = []
    @Published public internal(set) var isHiddenTracksSelected = false
    @Published public internal(set) var hiddenTrackStatusText: String?
    @Published public internal(set) var hiddenTrackSortOrder: HiddenTrackSortOrder = .recentlyHidden
    @Published public internal(set) var listenLater: [ListenLaterEntry] = []
    @Published public internal(set) var isListenLaterSelected = false
    @Published public internal(set) var listenLaterStatusText: String?
    @Published public internal(set) var listenLaterErrorText: String?
    @Published public internal(set) var customTrackNames: [CustomTrackName] = []
    @Published public internal(set) var isRenamedTracksSelected = false
    @Published public internal(set) var customTrackNameSortOrder: CustomTrackNameSortOrder = .recentlyRenamed
    @Published public var customTrackNameEditorTrackID: UUID?
    @Published public var customTrackNameTitleDraft = ""
    @Published public var customTrackNameArtistDraft = ""
    @Published public internal(set) var customTrackNameErrorText: String?
    @Published public internal(set) var customTrackNameStatusText: String?
    @Published public internal(set) var listeningReminders: [ListeningReminder] = []
    @Published public internal(set) var isListeningRemindersSelected = false
    @Published public var listeningReminderFilter: ListeningReminderFilter = .open
    @Published public var listeningReminderSearchText = ""
    @Published public internal(set) var listeningReminderErrorText: String?
    @Published public internal(set) var listeningReminderStatusText: String?
    @Published public var listeningReminderEditorTarget: ListeningReminderEditorTarget?
    @Published public internal(set) var episodeLinks: [EpisodeLink] = []
    @Published public internal(set) var isEpisodeLinksSelected = false
    @Published public var episodeLinkFilter: EpisodeLinkFilter = .all
    @Published public var episodeLinkSortOrder: EpisodeLinkSortOrder = .newestFirst
    @Published public var episodeLinkSearchText = ""
    @Published public internal(set) var episodeLinkStatusText: String?
    @Published public internal(set) var episodeLinkErrorText: String?
    @Published public var episodeLinkEditorTarget: EpisodeLinkEditorTarget?
    @Published public var episodeLinkImportTargetTrackID: UUID?
    @Published public internal(set) var listeningProfiles: [ListeningProfile] = []
    @Published public internal(set) var isListeningProfilesSelected = false
    @Published public internal(set) var activeListeningProfileID: UUID?
    @Published public internal(set) var previousSettingsBeforeProfile: ListeningProfileSettings?
    @Published public var listeningProfileSearchText = ""
    @Published public internal(set) var listeningProfileStatusText: String?
    @Published public internal(set) var listeningProfileErrorText: String?
    @Published public var listeningProfileEditorTarget: ListeningProfileEditorTarget?
    @Published public internal(set) var timeBudgetPresets: [TimeBudgetPreset] = []
    @Published public internal(set) var isTimeBudgetsSelected = false
    @Published public var activeTimeBudgetMinutes = 30
    @Published public var activeTimeBudgetOverflowMinutes = 0
    @Published public var activeTimeBudgetSource: TimeBudgetSource = .unplayedAndInProgress
    @Published public var activeTimeBudgetStrategy: TimeBudgetStrategy = .bestFit
    @Published public var activeTimeBudgetUseEffectiveSpeed = true
    @Published public var activeTimeBudgetMaxTracks: Int?
    @Published public internal(set) var timeBudgetStatusText: String?
    @Published public internal(set) var timeBudgetErrorText: String?
    @Published public var timeBudgetEditorTarget: TimeBudgetEditorTarget?
    @Published public internal(set) var trackTimeDisplayMode: TrackTimeDisplayMode = .default
    @Published public var episodeNoteEditorTrackID: UUID?
    @Published public var episodeNoteDraft = ""
    @Published public internal(set) var episodeNoteCopyStatus: String?
    var clearedUpNextSnapshot: PlaybackController.QueueArrangement?
    var queueBeforePlaylistLoad: PlaybackController.QueueArrangement?
    var queueAfterPlaylistLoad: PlaybackController.QueueArrangement?
    @Published public internal(set) var queuePlaylistStatusText: String? {
        didSet {
            guard queuePlaylistStatusText != nil else { return }
            queuePlayedRemovalStatusText = nil
            upNextSortStatusText = nil
            upNextShuffleStatusText = nil
        }
    }
    var queueAfterClearingUpNext: PlaybackController.QueueArrangement?
    var queueBeforePlayedRemoval: PlaybackController.QueueArrangement?
    var queueAfterPlayedRemoval: PlaybackController.QueueArrangement?
    var removedPlayedQueueCount = 0
    @Published public internal(set) var queuePlayedRemovalStatusText: String? {
        didSet {
            guard queuePlayedRemovalStatusText != nil else { return }
            queuePlaylistStatusText = nil
            upNextSortStatusText = nil
            upNextShuffleStatusText = nil
        }
    }
    var upNextOrderBeforeLastSort: PlaybackController.QueueArrangement?
    var upNextOrderAfterLastSort: PlaybackController.QueueArrangement?
    @Published public internal(set) var upNextSortStatusText: String? {
        didSet {
            guard upNextSortStatusText != nil else { return }
            queuePlaylistStatusText = nil
            queuePlayedRemovalStatusText = nil
            upNextShuffleStatusText = nil
        }
    }
    var upNextOrderBeforeLastShuffle: PlaybackController.QueueArrangement?
    var upNextOrderAfterLastShuffle: PlaybackController.QueueArrangement?
    @Published public internal(set) var upNextShuffleStatusText: String? {
        didSet {
            guard upNextShuffleStatusText != nil else { return }
            queuePlaylistStatusText = nil
            queuePlayedRemovalStatusText = nil
            upNextSortStatusText = nil
        }
    }
    var upNextOrderBeforeLastMove: PlaybackController.QueueArrangement?
    var upNextOrderAfterLastMove: PlaybackController.QueueArrangement?
    public var statisticsCalendar: Calendar = .current
    private var observedStatisticsFinishedCount = 0
    private var unsavedListeningSeconds: TimeInterval = 0
    private static let statisticsSaveInterval: TimeInterval = 10

    public init(
        library: [AudioTrack] = [],
        controller: PlaybackController,
        chapters: [Chapter] = [],
        bookmarks: [Bookmark] = [],
        libraryStore: (any LibraryStore)? = nil,
        preferencesStore: (any PlaybackPreferencesStore)? = nil,
        artworkPreferencesStore: (any TrackArtworkPreferencesStore)? = nil,
        artworkReader: any TrackArtworkReading = FileTrackArtworkReader(),
        menuBarPlayerPreferencesStore: (any MenuBarPlayerPreferencesStore)? = nil,
        waveformPreferencesStore: (any WaveformPreferencesStore)? = nil,
        waveformReader: any WaveformReading = FileWaveformReader(),
        audioOutputPreferencesStore: (any AudioOutputPreferencesStore)? = nil,
        audioOutputDeviceLister: (any AudioOutputDeviceListing)? = nil,
        audioOutputDeviceObserver: (any AudioOutputDeviceChangeObserving)? = nil,
        nowPlayingPreferencesStore: (any NowPlayingPreferencesStore)? = nil,
        nowPlayingCenter: (any NowPlayingPublishing)? = nil,
        sourceFolderWatchPreferencesStore: (any LibraryFolderWatchPreferencesStore)? = nil,
        lyricsPreferencesStore: (any LyricsPreferencesStore)? = nil,
        lyricsReader: any LyricsReading = FileLyricsReader(),
        outputDisconnectPausePreferencesStore: (any OutputDisconnectPausePreferencesStore)? = nil,
        speedBoostPreferencesStore: (any SpeedBoostPreferencesStore)? = nil,
        queueSnapshotStore: (any QueueSnapshotStore)? = nil,
        quietHoursStore: (any QuietHoursStore)? = nil,
        speedTrainerStore: (any SpeedTrainerStore)? = nil,
        playedThresholdStore: (any PlayedThresholdStore)? = nil,
        libraryBulkSelectionStore: (any LibraryBulkSelectionStore)? = nil,
        focusListeningStore: (any FocusListeningStore)? = nil,
        wakeUpAlarmStore: (any WakeUpAlarmStore)? = nil,
        playerAppearanceStore: (any PlayerAppearanceStore)? = nil,
        drivingModeStore: (any DrivingModeStore)? = nil,
        miniPlayerStore: (any MiniPlayerStore)? = nil,
        ambientSoundStore: (any AmbientSoundStore)? = nil,
        ambientSoundDriver: (any AmbientSoundAudioDriver)? = nil,
        playbackFadeInStore: (any PlaybackFadeInStore)? = nil,
        dockBadgeStore: (any DockBadgeStore)? = nil,
        dockBadgeDisplay: (any DockBadgeDisplaying)? = nil,
        finishNotificationStore: (any FinishNotificationStore)? = nil,
        finishNotificationDelivery: (any FinishNotificationDelivering)? = nil,
        volumeStepStore: (any VolumeStepStore)? = nil,
        launchVolumeStore: (any LaunchVolumeStore)? = nil,
        followCurrentTrackStore: (any FollowCurrentTrackStore)? = nil,
        continuousPlayStore: (any ContinuousPlayStore)? = nil,
        speedPresetStore: (any SpeedPresetStore)? = nil,
        launchPlaybackStore: (any LaunchPlaybackStore)? = nil,
        removedTracksStore: (any RemovedTracksStore)? = nil,
        trackGapStore: (any TrackGapStore)? = nil,
        keepAwakeStore: (any KeepAwakeStore)? = nil,
        keepAwakeActivityManager: (any KeepAwakeActivityManaging)? = nil,
        transcriptTimingOffsetStore: (any TranscriptTimingOffsetStore)? = nil,
        trackColorLabelStore: (any TrackColorLabelStore)? = nil,
        pauseFadeOutStore: (any PauseFadeOutStore)? = nil,
        previousTrackRestartStore: (any PreviousTrackRestartStore)? = nil
    ) {
        self.libraryStore = libraryStore
        self.preferencesStore = preferencesStore
        self.artworkPreferencesStore = artworkPreferencesStore
        self.artworkReader = artworkReader
        self.menuBarPlayerPreferencesStore = menuBarPlayerPreferencesStore
        self.waveformPreferencesStore = waveformPreferencesStore
        self.waveformReader = waveformReader
        self.audioOutputPreferencesStore = audioOutputPreferencesStore
        self.audioOutputDeviceLister = audioOutputDeviceLister
        self.audioOutputDeviceObserver = audioOutputDeviceObserver
        self.nowPlayingPreferencesStore = nowPlayingPreferencesStore
        self.nowPlayingCenter = nowPlayingCenter
        self.sourceFolderWatchPreferencesStore = sourceFolderWatchPreferencesStore
        self.lyricsPreferencesStore = lyricsPreferencesStore
        self.lyricsReader = lyricsReader
        self.outputDisconnectPausePreferencesStore = outputDisconnectPausePreferencesStore
        self.speedBoostPreferencesStore = speedBoostPreferencesStore
        self.queueSnapshotStore = queueSnapshotStore
        self.quietHoursStore = quietHoursStore
        self.speedTrainerStore = speedTrainerStore
        self.playedThresholdStore = playedThresholdStore
        self.libraryBulkSelectionStore = libraryBulkSelectionStore
        self.focusListeningStore = focusListeningStore
        self.wakeUpAlarmStore = wakeUpAlarmStore
        self.playerAppearanceStore = playerAppearanceStore
        self.drivingModeStore = drivingModeStore
        self.miniPlayerStore = miniPlayerStore
        self.ambientSoundStore = ambientSoundStore
        self.ambientSoundDriver = ambientSoundDriver
        self.playbackFadeInStore = playbackFadeInStore
        self.dockBadgeStore = dockBadgeStore
        self.dockBadgeDisplay = dockBadgeDisplay
        self.finishNotificationStore = finishNotificationStore
        self.finishNotificationDelivery = finishNotificationDelivery
        self.volumeStepStore = volumeStepStore
        self.launchVolumeStore = launchVolumeStore
        self.followCurrentTrackStore = followCurrentTrackStore
        self.continuousPlayStore = continuousPlayStore
        self.speedPresetStore = speedPresetStore
        self.launchPlaybackStore = launchPlaybackStore
        self.removedTracksStore = removedTracksStore
        self.trackGapStore = trackGapStore
        self.keepAwakeStore = keepAwakeStore
        self.keepAwakeActivityManager = keepAwakeActivityManager
        self.transcriptTimingOffsetStore = transcriptTimingOffsetStore
        self.trackColorLabelStore = trackColorLabelStore
        self.pauseFadeOutStore = pauseFadeOutStore
        self.previousTrackRestartStore = previousTrackRestartStore
        if let speedBoostPreferencesStore {
            self.speedBoostPreferences = speedBoostPreferencesStore.loadSpeedBoostPreferences()
        }
        if let queueSnapshotStore {
            let loaded = queueSnapshotStore.loadQueueSnapshotsWithRecovery()
            self.queueSnapshots = loaded.snapshots
            self.queueSnapshotRecoveryWarningText = loaded.recoveryWarning
        }
        if let quietHoursStore {
            let loaded = quietHoursStore.loadQuietHoursPolicyWithRecovery()
            self.quietHoursPolicy = loaded.policy
            self.quietHoursRecoveryWarningText = loaded.recoveryWarning
        }
        if let speedTrainerStore {
            let loaded = speedTrainerStore.loadSpeedTrainerStateWithRecovery()
            self.speedTrainerState = loaded.state
            self.speedTrainerRecoveryWarningText = loaded.recoveryWarning
        }
        if let playedThresholdStore {
            let loaded = playedThresholdStore.loadPlayedThresholdSettingsWithRecovery()
            self.playedThresholdSettings = loaded.settings
            self.playedThresholdRecoveryWarningText = loaded.recoveryWarning
        }
        if let libraryBulkSelectionStore {
            let loaded = libraryBulkSelectionStore.loadLibraryBulkSelectionWithRecovery()
            self.libraryBulkSelection = loaded.state
            self.libraryBulkSelectionRecoveryWarningText = loaded.recoveryWarning
        }
        if let focusListeningStore {
            let loaded = focusListeningStore.loadFocusListeningStateWithRecovery()
            self.focusListeningState = loaded.state
            self.focusListeningRecoveryWarningText = loaded.recoveryWarning
        }
        if let wakeUpAlarmStore {
            let loaded = wakeUpAlarmStore.loadWakeUpAlarmSettingsWithRecovery()
            self.wakeUpAlarmSettings = loaded.settings
            self.wakeUpAlarmRecoveryWarningText = loaded.recoveryWarning
        }
        if let playerAppearanceStore {
            let loaded = playerAppearanceStore.loadPlayerAppearanceSettingsWithRecovery()
            self.playerAppearanceSettings = loaded.settings
            self.playerAppearanceRecoveryWarningText = loaded.recoveryWarning
        }
        if let drivingModeStore {
            let loaded = drivingModeStore.loadDrivingModeSettingsWithRecovery()
            self.drivingModeSettings = loaded.settings
            self.drivingModeRecoveryWarningText = loaded.recoveryWarning
        }
        if let miniPlayerStore {
            let loaded = miniPlayerStore.loadMiniPlayerSettingsWithRecovery()
            self.miniPlayerSettings = loaded.settings
            self.miniPlayerRecoveryWarningText = loaded.recoveryWarning
        }
        if let ambientSoundStore {
            let loaded = ambientSoundStore.loadAmbientSoundSettingsWithRecovery()
            self.ambientSoundSettings = loaded.settings
            self.ambientSoundRecoveryWarningText = loaded.recoveryWarning
        }
        if let playbackFadeInStore {
            let loaded = playbackFadeInStore.loadPlaybackFadeInSettingsWithRecovery()
            self.playbackFadeInSettings = loaded.settings
            self.playbackFadeInRecoveryWarningText = loaded.recoveryWarning
        }
        if let dockBadgeStore {
            let loaded = dockBadgeStore.loadDockBadgeSettingsWithRecovery()
            self.dockBadgeSettings = loaded.settings
            self.dockBadgeRecoveryWarningText = loaded.recoveryWarning
        }
        if let finishNotificationStore {
            let loaded = finishNotificationStore.loadFinishNotificationStateWithRecovery()
            self.finishNotificationState = loaded.state
            self.finishNotificationRecoveryWarningText = loaded.recoveryWarning
        }
        if let volumeStepStore {
            let loaded = volumeStepStore.loadVolumeStepSettingsWithRecovery()
            self.volumeStepSettings = loaded.settings
            self.volumeStepRecoveryWarningText = loaded.recoveryWarning
        }
        if let launchVolumeStore {
            let loaded = launchVolumeStore.loadLaunchVolumeSettingsWithRecovery()
            self.launchVolumeSettings = loaded.settings
            self.launchVolumeRecoveryWarningText = loaded.recoveryWarning
        }
        if let followCurrentTrackStore {
            let loaded = followCurrentTrackStore.loadFollowCurrentTrackSettingsWithRecovery()
            self.followCurrentTrackSettings = loaded.settings
            self.followCurrentTrackRecoveryWarningText = loaded.recoveryWarning
        }
        if let continuousPlayStore {
            let loaded = continuousPlayStore.loadContinuousPlaySettingsWithRecovery()
            self.continuousPlaySettings = loaded.settings
            self.continuousPlayRecoveryWarningText = loaded.recoveryWarning
        }
        if let speedPresetStore {
            let loaded = speedPresetStore.loadSpeedPresetLibraryWithRecovery()
            self.speedPresetLibrary = loaded.library
            self.speedPresetRecoveryWarningText = loaded.recoveryWarning
        }
        if let launchPlaybackStore {
            let loaded = launchPlaybackStore.loadLaunchPlaybackSettingsWithRecovery()
            self.launchPlaybackSettings = loaded.settings
            self.launchPlaybackRecoveryWarningText = loaded.recoveryWarning
        }
        if let removedTracksStore {
            let loaded = removedTracksStore.loadRemovedTracksWithRecovery()
            self.removedTracksLog = loaded.log
            self.removedTracksRecoveryWarningText = loaded.recoveryWarning
        }
        if let trackGapStore {
            let loaded = trackGapStore.loadTrackGapSettingsWithRecovery()
            self.trackGapSettings = loaded.settings
            self.trackGapRecoveryWarningText = loaded.recoveryWarning
        }
        observedTrackGapFinishedCount = controller.finishedPlaybackCount
        if let keepAwakeStore {
            let loaded = keepAwakeStore.loadKeepAwakeSettingsWithRecovery()
            self.keepAwakeSettings = loaded.settings
            self.keepAwakeRecoveryWarningText = loaded.recoveryWarning
        }
        if let transcriptTimingOffsetStore {
            let loaded = transcriptTimingOffsetStore.loadTranscriptTimingOffsetSettingsWithRecovery()
            self.transcriptTimingOffsetSettings = loaded.settings
            self.transcriptTimingRecoveryWarningText = loaded.recoveryWarning
        }
        if let trackColorLabelStore {
            let loaded = trackColorLabelStore.loadTrackColorLabelSettingsWithRecovery()
            self.trackColorLabelSettings = loaded.settings
            self.trackColorLabelRecoveryWarningText = loaded.recoveryWarning
        }
        if let pauseFadeOutStore {
            let loaded = pauseFadeOutStore.loadPauseFadeOutSettingsWithRecovery()
            self.pauseFadeOutSettings = loaded.settings
            self.pauseFadeOutRecoveryWarningText = loaded.recoveryWarning
        }
        if let previousTrackRestartStore {
            let loaded = previousTrackRestartStore.loadPreviousTrackRestartSettingsWithRecovery()
            self.previousTrackRestartSettings = loaded.settings
            self.previousTrackRestartRecoveryWarningText = loaded.recoveryWarning
        }
        if let outputDisconnectPausePreferencesStore {
            self.outputDisconnectPausePreferences = outputDisconnectPausePreferencesStore.loadOutputDisconnectPausePreferences()
        }
        if let lyricsPreferencesStore {
            let lyricsPreferences = lyricsPreferencesStore.loadLyricsPreferences()
            self.isLyricsPanelPresented = lyricsPreferences.isPanelPresented
            self.followsLyricsPlayback = lyricsPreferences.followsPlayback
            self.lyricsOffsetsByTrackPath = lyricsPreferences.offsetsByTrackPath
        }
        if let sourceFolderWatchPreferencesStore {
            let folderWatchPreferences = sourceFolderWatchPreferencesStore.loadLibraryFolderWatchPreferences()
            self.isSourceFolderWatchEnabled = folderWatchPreferences.isEnabled
            self.sourceFolderWatchTracker = LibraryFolderWatchTracker(baseline: folderWatchPreferences.baseline)
        }
        if let nowPlayingPreferencesStore {
            let nowPlayingPreferences = nowPlayingPreferencesStore.loadNowPlayingPreferences()
            self.showsInNowPlaying = nowPlayingPreferences.showsInNowPlaying
            self.acceptsRemoteCommands = nowPlayingPreferences.acceptsRemoteCommands
        }
        if let audioOutputPreferencesStore {
            self.audioOutputSelection = audioOutputPreferencesStore.loadAudioOutputPreferences().selection
        }
        if let waveformPreferencesStore {
            let waveformPreferences = waveformPreferencesStore.loadWaveformPreferences()
            self.showsWaveformOverview = waveformPreferences.showsWaveform
            self.showsWaveformMarkers = waveformPreferences.showsMarkers
            self.waveformZoom = waveformPreferences.zoom
        }
        if let menuBarPlayerPreferencesStore {
            let menuBarPreferences = menuBarPlayerPreferencesStore.loadMenuBarPlayerPreferences()
            self.showsMenuBarPlayer = menuBarPreferences.showsMenuBarPlayer
            self.showsTitleInMenuBar = menuBarPreferences.showsTitleInMenuBar
            self.showsMenuBarUpNext = menuBarPreferences.showsUpNext
        }
        if let artworkPreferencesStore {
            self.showsTrackArtwork = artworkPreferencesStore.loadArtworkPreferences().showsArtwork
        }
        if library.isEmpty, let stored = libraryStore?.loadLibrary(), !stored.isEmpty {
            self.library = stored
        } else {
            self.library = library
        }
        self.controller = controller
        self.chapters = chapters
        self.bookmarkStore = BookmarkStore(bookmarks: bookmarks)
        if let storedFolders = libraryStore?.loadSourceFolders() {
            self.librarySourceFolders = LibrarySourceFolders.deduplicated(storedFolders)
        }
        if let storedFavorites = libraryStore?.loadFavoriteTrackIDs() {
            self.favoriteTrackIDs = FavoriteTrackIDs.deduplicated(storedFavorites)
        }
        if let storedRatings = libraryStore?.loadTrackRatings() {
            self.trackRatings = TrackRatingLog.normalized(storedRatings)
        }
        if let libraryStore {
            self.trackTags = TrackTagLog.normalized(libraryStore.loadTrackTags())
            self.smartPlaylists = SmartPlaylistCollection.normalized(libraryStore.loadSmartPlaylists())
            self.podcastSubscriptions = PodcastSubscriptionCollection.normalized(libraryStore.loadPodcastSubscriptions())
            self.savedLibrarySearches = SavedLibrarySearchCollection.normalized(libraryStore.loadSavedLibrarySearches())
            self.audioClips = AudioClipLog.normalized(libraryStore.loadAudioClips())
            self.hiddenTracks = HiddenTrackLog.normalized(libraryStore.loadHiddenTracks())
            self.listenLater = ListenLaterLog.normalized(libraryStore.loadListenLater())
            self.customTrackNames = CustomTrackNameLog.normalized(libraryStore.loadCustomTrackNames())
            self.listeningReminders = ListeningReminderLog.normalized(libraryStore.loadListeningReminders())
            self.episodeLinks = EpisodeLinkLog.normalized(libraryStore.loadEpisodeLinks())
            self.listeningProfiles = ListeningProfileLog.normalized(libraryStore.loadListeningProfiles())
            self.timeBudgetPresets = TimeBudgetPresetLog.normalized(libraryStore.loadTimeBudgetPresets())
            self.showPlaybackVolumes = ShowPlaybackVolumeLog.normalized(libraryStore.loadShowPlaybackVolumes())
            self.ignoredDuplicateGroupIDs = DuplicateTrackLog.normalizedIgnored(libraryStore.loadIgnoredDuplicateGroupIDs())
            self.listeningJournal = ListeningJournalLog.normalized(libraryStore.loadListeningJournal())
            self.listeningCalendarPreferences = libraryStore.loadListeningCalendarPreferences()
            self.catchUpPlannerPreferences = libraryStore.loadCatchUpPlannerPreferences()
            self.bingeBuilderPreferences = libraryStore.loadBingeBuilderPreferences()
            self.weeklyListeningTargetPreferences = libraryStore.loadWeeklyListeningTargetPreferences()
            self.allBookmarksPreferences = libraryStore.loadAllBookmarksPreferences()
            self.episodeSpeedOverrides = EpisodeSpeedOverrideLog.normalized(libraryStore.loadEpisodeSpeedOverrides())
            self.followedShows = FollowedShowLog.normalized(libraryStore.loadFollowedShows())
            self.followedShowsPreferences = libraryStore.loadFollowedShowsPreferences()
            self.followedShowInbox = libraryStore.loadFollowedShowInbox()
            self.showAutoplay = libraryStore.loadShowAutoplay()
            self.showPriorities = libraryStore.loadShowPriorities()
            self.libraryFileHealthSettings = libraryStore.loadFileHealthSettings()
            self.listeningRecapPreferences = libraryStore.loadListeningRecapPreferences()
            self.storageUsagePreferences = libraryStore.loadStorageUsagePreferences()
            self.retentionPreferences = libraryStore.loadRetentionPreferences()
            self.sessionMixPreferences = libraryStore.loadSessionMixPreferences()
            self.showCadencePreferences = libraryStore.loadShowCadencePreferences()
            self.sponsorSkipPreferences = libraryStore.loadSponsorSkipPreferences()
            self.seriesTrackerPreferences = libraryStore.loadSeriesTrackerPreferences()
            self.episodeDigestPreferences = libraryStore.loadEpisodeDigestPreferences()
            self.audioEQPreferences = libraryStore.loadAudioEQPreferences()
            self.guestDirectoryPreferences = libraryStore.loadGuestDirectoryPreferences()
            self.mediaRecoveryPreferences = libraryStore.loadMediaRecoveryPreferences()
            self.highlightReelPreferences = libraryStore.loadHighlightReelPreferences()
            self.opmlCatalogPreferences = libraryStore.loadOPMLCatalogPreferences()
            self.episodeResearchPreferences = libraryStore.loadEpisodeResearchPreferences()
            self.commandPalettePreferences = CommandPaletteEngine.sanitized(libraryStore.loadCommandPalettePreferences())
        }
        if let storedPins = libraryStore?.loadPinnedTrackIDs() {
            self.pinnedTrackIDs = PinnedTrackIDs.deduplicated(storedPins)
        }
        if let storedHistory = libraryStore?.loadListeningHistory() {
            self.listeningHistory = ListeningHistory.normalized(storedHistory)
        }
        if let storedStatuses = libraryStore?.loadListeningStatuses() {
            self.listeningStatuses = ListeningStatusLog.normalized(storedStatuses)
        }
        if let storedShowSpeeds = libraryStore?.loadShowPlaybackSpeeds() {
            self.showPlaybackSpeeds = ShowPlaybackSpeedLog.normalized(storedShowSpeeds)
        }
        if let storedShowTrims = libraryStore?.loadShowTrims() {
            self.showTrims = ShowTrimLog.normalized(storedShowTrims)
        }
        if let libraryStore {
            self.showSilenceSettings = ShowSilenceSkippingLog.normalized(libraryStore.loadShowSilenceSettings())
        }
        if let libraryStore {
            self.showSkipIntervals = ShowSkipIntervalLog.normalized(libraryStore.loadShowSkipIntervals())
        }
        if let storedStatistics = libraryStore?.loadListeningStatistics() {
            self.listeningStatistics = storedStatistics
        }
        if let storedPlaylists = libraryStore?.loadUserPlaylists() {
            self.userPlaylists = UserPlaylistCollection.normalized(storedPlaylists)
        }
        if let storedNotes = libraryStore?.loadEpisodeNotes() {
            self.episodeNotes = EpisodeNoteLog.normalized(storedNotes)
        }
        if let storedChapters = libraryStore?.loadUserChapters() {
            self.userChapters = UserChapterLog.normalized(storedChapters)
        }
        if let libraryStore {
            self.skippedChapters = SkippedChapterLog.normalized(libraryStore.loadSkippedChapters())
        }
        self.observedChapterSkipSeekCount = controller.userSeekCount
        self.observedStatisticsFinishedCount = controller.finishedPlaybackCount
        if let storedPreferences = preferencesStore?.loadPreferences() {
            controller.setRate(storedPreferences.rate)
            defaultPlaybackRate = PlaybackRate(storedPreferences.rate)
            controller.setSilenceSkipping(enabled: storedPreferences.silenceSkippingEnabled)
            controller.silenceSettings.thresholdDBFS = storedPreferences.silenceThresholdDBFS
            lastCustomSleepMinutes = storedPreferences.lastCustomSleepMinutes
            controller.errorRecoveryPolicy = ErrorRecoveryPolicy(
                automaticallySkipsToNextPlayableTrack: storedPreferences.automaticallySkipsFailedTracks,
                consecutiveFailureLimit: storedPreferences.consecutiveFailureLimit
            )
            backwardSkipSeconds = storedPreferences.backwardSkipSeconds
            forwardSkipSeconds = storedPreferences.forwardSkipSeconds
            defaultBackwardSkipSeconds = storedPreferences.backwardSkipSeconds
            defaultForwardSkipSeconds = storedPreferences.forwardSkipSeconds
            controller.setVolume(storedPreferences.volume)
            defaultPlaybackVolume = controller.volume
            controller.setMuted(storedPreferences.isMuted)
            controller.setRepeatMode(storedPreferences.repeatMode)
            controller.setShuffleEnabled(storedPreferences.shuffleEnabled)
            controller.setResumeRewind(seconds: storedPreferences.resumeRewindSeconds)
            controller.setSleepFadeOut(enabled: storedPreferences.sleepFadeOutEnabled)
            controller.setCrossfadeLength(TrackCrossfadeLength.stored(storedPreferences.crossfadeSeconds))
            controller.setCrossfade(enabled: storedPreferences.crossfadeEnabled)
            controller.setStereoBalance(storedPreferences.stereoBalance)
            dailyListeningGoalMinutes = DailyListeningGoal.normalized(storedPreferences.dailyListeningGoalMinutes)
            shortcutAssignments = PlaybackShortcutMap.normalized(storedPreferences.shortcutAssignments)
            librarySortOrder = LibrarySortOrder.stored(storedPreferences.librarySortOrder)
            groupsLibraryByShow = storedPreferences.groupsLibraryByShow
            libraryDurationFilter = LibraryDurationFilter.stored(storedPreferences.libraryDurationFilter)
            libraryRatingFilter = LibraryRatingFilter.stored(storedPreferences.libraryRatingFilter)
            trackTimeDisplayMode = TrackTimeDisplayMode.stored(storedPreferences.trackTimeDisplayMode)
        } else {
            defaultPlaybackRate = controller.rate
        }
        defaultSilenceSkippingEnabled = controller.isSilenceSkippingEnabled
        defaultSilenceThresholdDBFS = controller.silenceSettings.thresholdDBFS
        applyRememberedShowSpeedIfTrackChanged()
        applyRememberedShowSilenceIfTrackChanged()
        defaultBackwardSkipSeconds = backwardSkipSeconds
        defaultForwardSkipSeconds = forwardSkipSeconds
        applyRememberedShowSkipIntervalsIfTrackChanged()
        applyRememberedShowVolumeIfTrackChanged()
        controller.showTrimProvider = { [weak self] track in
            guard let self, let key = ShowIdentity.key(for: track) else { return nil }
            return ShowTrimLog.entry(forShowKey: key, in: self.showTrims)
        }
        applyShowTrimForCurrentTrack()
        reconcileFollowedShowInbox()
        startObservingAudioOutputDevices()
        startNowPlaying()
        refreshDrivingModeScreenAwake()
        syncDockBadge()
        observedFinishNotificationCount = controller.finishedPlaybackCount
        controller.setPlaybackFadeInSettings(playbackFadeInSettings)
        controller.setPauseFadeOutSettings(pauseFadeOutSettings)
        applyLaunchVolumeAtStartup()
        applyLaunchPlaybackAtStartup()
        refreshKeepAwake(elapsed: 0)
        reconcileMiniPlayerTranscriptEpisode()
    }

    public var lastCustomSleepMinutesText: String {
        guard let minutes = lastCustomSleepMinutes else { return "" }
        if minutes.rounded() == minutes {
            return String(Int(minutes))
        }
        return String(minutes)
    }

    public var canStartLastCustomSleepTimer: Bool {
        lastCustomSleepMinutes != nil
    }

    public var lastCustomSleepTimerMenuTitle: String {
        guard lastCustomSleepMinutes != nil else { return "Last custom" }
        return "Last custom: \(lastCustomSleepMinutesText) minutes"
    }

    @discardableResult
    public func startLastCustomSleepTimer() -> Bool {
        guard let minutes = lastCustomSleepMinutes else { return false }
        sleepTimerInputError = nil
        controller.startSleepTimer(minutes: minutes)
        touch()
        return true
    }

    @Published public var failedTrackFilter: FailedTrackFilter = .all

    @Published public var errorHistoryFilter: FailedTrackFilter = .all
    @Published public var errorHistoryResultFilter: ErrorHistoryResultFilter = .all
    @Published public var errorHistorySearchText = ""
    @Published public var showsNewestErrorHistoryFirst = false

    public var isFailedTrackFilterActive: Bool {
        selectedSection == .failed && failedTrackFilter != .all
    }

    public var queue: [AudioTrack] { controller.queue }

    public var visibleTracks: [AudioTrack] {
        if isRenamedTracksSelected {
            return renamedTracksForVisibleList()
                .filter { listeningStatusFilter.includes(listeningStatus(for: $0.id)) }
                .filter { libraryDurationFilter.includes(duration: $0.duration) }
                .filter { libraryRatingFilter.includes(stars: ratingStars(for: $0.id)) }
                .filter { libraryColorLabelFilter.includes(trackColorLabel(for: $0.id)) }
        }
        if isListenLaterSelected {
            return listenLaterForVisibleList()
                .filter { listeningStatusFilter.includes(listeningStatus(for: $0.id)) }
                .filter { libraryDurationFilter.includes(duration: $0.duration) }
                .filter { libraryRatingFilter.includes(stars: ratingStars(for: $0.id)) }
                .filter { libraryColorLabelFilter.includes(trackColorLabel(for: $0.id)) }
        }
        if isHiddenTracksSelected {
            let hiddenShown = hiddenTracksForVisibleList()
                .filter { listeningStatusFilter.includes(listeningStatus(for: $0.id)) }
                .filter { libraryDurationFilter.includes(duration: $0.duration) }
                .filter { libraryRatingFilter.includes(stars: ratingStars(for: $0.id)) }
                .filter { libraryColorLabelFilter.includes(trackColorLabel(for: $0.id)) }
            return hiddenShown
        }
        let filtered = tracksMatchingFiltersExceptDuration
            .filter { !isTrackHidden($0.id) || isQueueSectionShowingHiddenTracks }
            .filter { libraryDurationFilter.includes(duration: $0.duration) }
            .filter { libraryRatingFilter.includes(stars: ratingStars(for: $0.id)) }
            .filter { libraryColorLabelFilter.includes(trackColorLabel(for: $0.id)) }
        var ordered = filtered
        if isLibrarySortAvailable {
            var lastPlayed: [UUID: Date] = [:]
            for entry in listeningHistory where lastPlayed[entry.trackID] == nil {
                lastPlayed[entry.trackID] = entry.lastPlayedAt
            }
            let starsByTrack = TrackRatingLog.starsByTrack(trackRatings)
            ordered = librarySortOrder.sorted(filtered, lastPlayedAt: { lastPlayed[$0] }, stars: { starsByTrack[$0] })
            if !customTrackNames.isEmpty, librarySortOrder == .titleAscending || librarySortOrder == .titleDescending {
                ordered = CustomTrackNameLog.sortedByDisplayTitle(filtered, ascending: librarySortOrder == .titleAscending, names: customTrackNames)
            }
        }
        guard isPinningAvailable else { return ordered }
        return PinnedTrackIDs.pinnedFirst(ordered, pinnedIDs: pinnedTrackIDs)
    }

    var isQueueSectionShowingHiddenTracks: Bool {
        selectedPlaylistID == nil && selectedSmartPlaylistID == nil && selectedTrackTagKey == nil && selectedSection == .queue
    }

    public var isPinningAvailable: Bool {
        guard !isListenLaterSelected else { return false }
        guard selectedPlaylistID == nil, selectedSmartPlaylistID == nil else { return false }
        return selectedSection != .queue
    }

    public var isLibrarySortAvailable: Bool {
        guard !isListenLaterSelected else { return false }
        guard selectedPlaylistID == nil else { return false }
        return selectedSection != .queue && selectedSection != .recentlyPlayed
    }

    public var librarySortMenuTitle: String {
        guard isLibrarySortAvailable, librarySortOrder != .libraryOrder else { return "Sort" }
        return "Sort: \(librarySortOrder.title)"
    }

    public var librarySortHelp: String {
        if isListenLaterSelected { return "Listen Later keeps the order you arranged" }
        if selectedPlaylistID != nil { return "Playlists keep the order you arranged" }
        if selectedSmartPlaylistID != nil { return "Smart playlists follow the current sort" }
        if selectedSection == .queue { return "Up Next keeps its playback order" }
        if selectedSection == .recentlyPlayed { return "Recently Played keeps the latest play first" }
        return "Sorts the tracks shown in this list"
    }

    @discardableResult
    public func setLibrarySortOrder(_ order: LibrarySortOrder) -> Bool {
        guard order != librarySortOrder else { return false }
        librarySortOrder = order
        persistPlaybackPreferences()
        touch()
        return true
    }

    var tracksMatchingFiltersExceptDuration: [AudioTrack] {
        tracksBeforeListeningStatusFilter
            .filter { isHiddenTracksSelected || isQueueSectionShowingHiddenTracks || !isTrackHidden($0.id) }
            .filter { listeningStatusFilter.includes(listeningStatus(for: $0.id)) }
    }

    private var tracksBeforeListeningStatusFilter: [AudioTrack] {
        tracksInSelectedSection(search: "")
            .filter { matchesSearchIncludingEpisodeNote($0) }
            .filter { !showsOnlyTracksWithNotes || hasEpisodeNote(for: $0.id) }
    }

    private func tracksInSelectedSection(search: String) -> [AudioTrack] {
        if let playlist = selectedUserPlaylist {
            return LibrarySection.filter(userPlaylistTracks(playlist), search: search)
        }
        if let smartPlaylist = selectedSmartPlaylist {
            return LibrarySection.filter(smartPlaylistTracks(smartPlaylist), search: search)
        }
        if let tagKey = selectedTrackTagKey {
            let tagged = TrackTagLog.trackIDs(tagged: tagKey, in: trackTags)
            return LibrarySection.filter(libraryAndQueueOnlyTracks.filter { tagged.contains($0.id) }, search: search)
        }
        if selectedSection == .recentlyPlayed {
            return LibrarySection.filter(recentlyPlayedTracks, search: search)
        }
        if selectedSection == .unplayed || selectedSection == .inProgress {
            let status: ListeningStatus = selectedSection == .unplayed ? .unplayed : .inProgress
            return LibrarySection.filter(libraryAndQueueOnlyTracks, search: search)
                .filter { listeningStatus(for: $0.id) == status }
        }
        guard selectedSection == .failed else {
            return selectedSection.tracks(
                library: library,
                queue: controller.queue,
                search: search,
                favoriteIDs: Set(favoriteTrackIDs)
            )
        }
        let failed = LibrarySection.filter(libraryAndQueueOnlyTracks, search: search)
        return failed.filter { isFailedTrack($0.id) && matchesFailedTrackFilter($0.id) }
    }

    private func matchesSearchIncludingEpisodeNote(_ track: AudioTrack) -> Bool {
        if !LibrarySection.filter([track], search: searchText).isEmpty { return true }
        if TrackTagLog.matchesSearch(searchText, trackID: track.id, in: trackTags) { return true }
        if CustomTrackNameLog.matchesSearch(searchText, track: track, in: customTrackNames) { return true }
        guard let note = episodeNote(for: track.id) else { return false }
        return note.matches(search: searchText)
    }

    private var libraryAndQueueOnlyTracks: [AudioTrack] {
        var seen = Set(library.map(\.id))
        let queueOnly = controller.queue.filter { seen.insert($0.id).inserted }
        return library + queueOnly
    }

    public var currentTrack: AudioTrack? { controller.currentTrack }

    public var state: PlaybackState { controller.state }

    public var isPlaying: Bool { controller.isPlaying }

    public var currentTime: TimeInterval { controller.currentTime }

    public var duration: TimeInterval { controller.duration }

    public var rate: PlaybackRate { controller.rate }

    public var progress: Double {
        guard controller.duration > 0 else { return 0 }
        return min(max(controller.currentTime / controller.duration, 0), 1)
    }

    public var currentTrackChapters: [Chapter] {
        guard let track = currentTrack else { return [] }
        if let edited = chapterTimelineOverrides[track.id] { return edited }
        return UserChapterLog.merged(base: baseChaptersForCurrentTrack, user: userChapters, trackID: track.id)
    }

    public var activeChapter: Chapter? {
        guard let track = currentTrack else { return nil }
        return ChapterIndex.activeChapter(in: allKnownChapters, trackID: track.id, at: controller.currentTime)
    }

    public var currentTrackBookmarks: [Bookmark] {
        guard let track = currentTrack else { return [] }
        return bookmarkStore.bookmarks(for: track.id)
    }

    @Published public var chapterBookmarkSearchText = ""

    private var normalizedChapterBookmarkSearch: String {
        chapterBookmarkSearchText
            .replacingOccurrences(of: "\u{200B}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .precomposedStringWithCanonicalMapping
            .lowercased()
    }

    public var isChapterBookmarkSearchActive: Bool {
        !normalizedChapterBookmarkSearch.isEmpty
    }

    public var canClearChapterBookmarkSearch: Bool {
        !chapterBookmarkSearchText.isEmpty
    }

    @discardableResult
    public func clearChapterBookmarkSearch() -> Bool {
        guard canClearChapterBookmarkSearch else { return false }
        chapterBookmarkSearchText = ""
        return true
    }

    private func matchesChapterBookmarkSearch(title: String, time: TimeInterval, note: String? = nil) -> Bool {
        let query = normalizedChapterBookmarkSearch
        guard !query.isEmpty else { return true }
        var fields = [title, TimeFormatting.clock(time)]
        if let note {
            fields.append(note)
        }
        return fields.contains { field in
            field.precomposedStringWithCanonicalMapping.lowercased().contains(query)
        }
    }

    public var visibleCurrentTrackChapters: [Chapter] {
        currentTrackChapters.filter { matchesChapterBookmarkSearch(title: $0.title, time: $0.startTime) }
    }

    public var visibleCurrentTrackBookmarks: [Bookmark] {
        currentTrackBookmarks.filter { matchesChapterBookmarkSearch(title: $0.title, time: $0.time, note: $0.note) }
    }

    public var hasNoChapterBookmarkSearchMatches: Bool {
        isChapterBookmarkSearchActive
            && visibleCurrentTrackChapters.isEmpty
            && visibleCurrentTrackBookmarks.isEmpty
    }

    public var chapterBookmarkSearchSummaryText: String? {
        guard isChapterBookmarkSearchActive else { return nil }
        let shown = visibleCurrentTrackChapters.count + visibleCurrentTrackBookmarks.count
        let total = currentTrackChapters.count + currentTrackBookmarks.count
        return "\(shown) of \(total) shown"
    }

    public var chaptersSectionEmptyText: String? {
        if !visibleCurrentTrackChapters.isEmpty { return nil }
        if isChapterBookmarkSearchActive, !currentTrackChapters.isEmpty { return "No matching chapters" }
        return "No chapters"
    }

    public var bookmarksSectionEmptyText: String? {
        if !visibleCurrentTrackBookmarks.isEmpty { return nil }
        if isChapterBookmarkSearchActive, !currentTrackBookmarks.isEmpty { return "No matching bookmarks" }
        return "No bookmarks"
    }

    public func select(section: LibrarySection) {
        selectedSection = section
        selectedPlaylistID = nil
        selectedTrackTagKey = nil
        selectedSmartPlaylistID = nil
        podcastFeedSelection = nil
        selectedSavedLibrarySearchID = nil
        isAudioClipLibrarySelected = false
        isHiddenTracksSelected = false
        isListenLaterSelected = false
        isRenamedTracksSelected = false
        isListeningRemindersSelected = false
        isEpisodeLinksSelected = false
        isListeningProfilesSelected = false
        isTimeBudgetsSelected = false
        touch()
    }

    public func addToLibrary(_ track: AudioTrack) {
        guard !library.contains(where: { $0.id == track.id }) else { return }
        library.append(track)
        persistLibrary()
        touch()
    }

    @discardableResult
    func replaceLibraryTrack(_ track: AudioTrack) -> Bool {
        guard let index = library.firstIndex(where: { $0.id == track.id }) else { return false }
        library[index] = track
        return true
    }

    @discardableResult
    public func removeFromLibrary(trackID: UUID) -> Bool {
        guard let index = library.firstIndex(where: { $0.id == trackID }) else { return false }
        let removedTrackSnapshot = library[index]
        library.remove(at: index)
        recordRemovedTrack(removedTrackSnapshot, source: .library, index: index)
        persistLibrary()
        dropFavoritesForTracksNoLongerPresent()
        dropPinnedTracksNoLongerPresent()
        dropTrackRatingsNoLongerPresent()
            dropTrackTagsNoLongerPresent()
        dropListeningHistoryForTracksNoLongerPresent()
        dropListeningStatusesForTracksNoLongerPresent()
        dropPlaylistTracksNoLongerPresent()
        dropEpisodeNotesForTracksNoLongerPresent()
        dropUserChaptersForTracksNoLongerPresent()
        dropSkippedChaptersForTracksNoLongerPresent()
        dropAudioClipsForTracksNoLongerPresent()
        dropHiddenTracksNoLongerPresent()
        dropListenLaterTracksNoLongerPresent()
        dropCustomTrackNamesNoLongerPresent()
        dropListeningRemindersForTracksNoLongerPresent()
        dropListeningJournalTracksNoLongerPresent()
        dropEpisodeLinksForTracksNoLongerPresent()
        dropEpisodeSpeedOverridesForTracksNoLongerPresent()
        dropFileHealthIgnoredTracksNoLongerPresent()
        dropCommandPaletteEntriesForTracksNoLongerPresent()
        touch()
        return true
    }

    func appendTracksToLibrary(_ tracks: [AudioTrack]) {
        library.append(contentsOf: tracks)
    }

    func insertLibraryTrack(_ track: AudioTrack, at index: Int) {
        library.insert(track, at: min(max(0, index), library.count))
    }

    public func persistLibrary() {
        libraryStore?.saveLibrary(library)
    }

    @discardableResult
    public func reloadLibraryFromStore() -> Bool {
        guard let libraryStore else { return false }
        library = libraryStore.loadLibrary()
        favoriteTrackIDs = FavoriteTrackIDs.deduplicated(libraryStore.loadFavoriteTrackIDs())
        pinnedTrackIDs = PinnedTrackIDs.deduplicated(libraryStore.loadPinnedTrackIDs())
        trackRatings = TrackRatingLog.normalized(libraryStore.loadTrackRatings())
        listeningHistory = ListeningHistory.normalized(libraryStore.loadListeningHistory())
        listeningStatuses = ListeningStatusLog.normalized(libraryStore.loadListeningStatuses())
        showPlaybackSpeeds = ShowPlaybackSpeedLog.normalized(libraryStore.loadShowPlaybackSpeeds())
        showTrims = ShowTrimLog.normalized(libraryStore.loadShowTrims())
        showSilenceSettings = ShowSilenceSkippingLog.normalized(libraryStore.loadShowSilenceSettings())
        showSkipIntervals = ShowSkipIntervalLog.normalized(libraryStore.loadShowSkipIntervals())
        showPlaybackVolumes = ShowPlaybackVolumeLog.normalized(libraryStore.loadShowPlaybackVolumes())
        ignoredDuplicateGroupIDs = DuplicateTrackLog.normalizedIgnored(libraryStore.loadIgnoredDuplicateGroupIDs())
        listeningJournal = ListeningJournalLog.normalized(libraryStore.loadListeningJournal())
        listeningCalendarPreferences = libraryStore.loadListeningCalendarPreferences()
        catchUpPlannerPreferences = libraryStore.loadCatchUpPlannerPreferences()
        bingeBuilderPreferences = libraryStore.loadBingeBuilderPreferences()
        weeklyListeningTargetPreferences = libraryStore.loadWeeklyListeningTargetPreferences()
        allBookmarksPreferences = libraryStore.loadAllBookmarksPreferences()
        episodeSpeedOverrides = EpisodeSpeedOverrideLog.normalized(libraryStore.loadEpisodeSpeedOverrides())
        dropListeningJournalTracksNoLongerPresent()
        userPlaylists = UserPlaylistCollection.normalized(libraryStore.loadUserPlaylists())
        episodeNotes = EpisodeNoteLog.normalized(libraryStore.loadEpisodeNotes())
        userChapters = UserChapterLog.normalized(libraryStore.loadUserChapters())
        skippedChapters = SkippedChapterLog.normalized(libraryStore.loadSkippedChapters())
        if let selectedPlaylistID, !userPlaylists.contains(where: { $0.id == selectedPlaylistID }) {
            self.selectedPlaylistID = nil
        }
        trackTags = TrackTagLog.normalized(libraryStore.loadTrackTags())
        clearSelectedTrackTagIfMissing()
        smartPlaylists = SmartPlaylistCollection.normalized(libraryStore.loadSmartPlaylists())
        clearSelectedSmartPlaylistIfMissing()
        podcastSubscriptions = PodcastSubscriptionCollection.normalized(libraryStore.loadPodcastSubscriptions())
        clearPodcastFeedSelectionIfMissing()
        savedLibrarySearches = SavedLibrarySearchCollection.normalized(libraryStore.loadSavedLibrarySearches())
        clearSelectedSavedLibrarySearchIfMissing()
        audioClips = AudioClipLog.normalized(libraryStore.loadAudioClips())
        hiddenTracks = HiddenTrackLog.normalized(libraryStore.loadHiddenTracks())
        listenLater = ListenLaterLog.normalized(libraryStore.loadListenLater())
        customTrackNames = CustomTrackNameLog.normalized(libraryStore.loadCustomTrackNames())
        listeningReminders = ListeningReminderLog.normalized(libraryStore.loadListeningReminders())
        episodeLinks = EpisodeLinkLog.normalized(libraryStore.loadEpisodeLinks())
        listeningProfiles = ListeningProfileLog.normalized(libraryStore.loadListeningProfiles())
        timeBudgetPresets = TimeBudgetPresetLog.normalized(libraryStore.loadTimeBudgetPresets())
        dropTrackTagsNoLongerPresent()
        dropAudioClipsForTracksNoLongerPresent()
        dropHiddenTracksNoLongerPresent()
        dropListenLaterTracksNoLongerPresent()
        dropCustomTrackNamesNoLongerPresent()
        dropListeningRemindersForTracksNoLongerPresent()
        dropListeningJournalTracksNoLongerPresent()
        dropEpisodeLinksForTracksNoLongerPresent()
        dropEpisodeSpeedOverridesForTracksNoLongerPresent()
        dropFileHealthIgnoredTracksNoLongerPresent()
        dropCommandPaletteEntriesForTracksNoLongerPresent()
        hasAppliedSpeedForCurrentTrack = false
        hasAppliedSilenceForCurrentTrack = false
        hasAppliedSkipIntervalsForCurrentTrack = false
        touch()
        return true
    }

    @discardableResult
    public func enqueue(_ track: AudioTrack) -> Bool {
        let added = controller.enqueue(track)
        touch()
        return added
    }

    @discardableResult
    public func enqueueFromLibrary(trackID: UUID) -> Bool {
        guard let track = library.first(where: { $0.id == trackID }) else { return false }
        return enqueue(track)
    }

    @discardableResult
    public func playNext(_ track: AudioTrack) -> Bool {
        let placed = controller.playNext(track)
        touch()
        return placed
    }

    @discardableResult
    public func playNextFromLibrary(trackID: UUID) -> Bool {
        guard let track = library.first(where: { $0.id == trackID }) ?? controller.queue.first(where: { $0.id == trackID }) else {
            return false
        }
        return playNext(track)
    }

    public func canPlayNext(trackID: UUID) -> Bool {
        guard controller.currentTrack?.id != trackID else { return false }
        guard !controller.isNextInPlaybackOrder(trackID) else { return false }
        return library.contains(where: { $0.id == trackID }) || controller.queue.contains(where: { $0.id == trackID })
    }

    public func isNextUp(trackID: UUID) -> Bool {
        controller.isNextInPlaybackOrder(trackID)
    }

    public func playNextMenuTitle(for trackID: UUID) -> String {
        isNextUp(trackID: trackID) ? "Plays Next" : "Play Next"
    }

    @discardableResult
    public func removeFromQueue(trackID: UUID) -> Bool {
        let removedTrackSnapshot = controller.queue.first(where: { $0.id == trackID })
        let removedTrackIndex = controller.queue.firstIndex(where: { $0.id == trackID })
        let removed = controller.removeFromQueue(id: trackID)
        if removed, let removedTrackSnapshot {
            recordRemovedTrack(removedTrackSnapshot, source: .queue, index: removedTrackIndex ?? 0)
        }
        if removed {
            dropFavoritesForTracksNoLongerPresent()
            dropPinnedTracksNoLongerPresent()
            dropTrackRatingsNoLongerPresent()
            dropTrackTagsNoLongerPresent()
            dropListeningHistoryForTracksNoLongerPresent()
            dropListeningStatusesForTracksNoLongerPresent()
            dropPlaylistTracksNoLongerPresent()
        dropEpisodeNotesForTracksNoLongerPresent()
        dropUserChaptersForTracksNoLongerPresent()
        dropSkippedChaptersForTracksNoLongerPresent()
        dropAudioClipsForTracksNoLongerPresent()
        dropHiddenTracksNoLongerPresent()
        dropListenLaterTracksNoLongerPresent()
        dropCustomTrackNamesNoLongerPresent()
        dropListeningRemindersForTracksNoLongerPresent()
        dropListeningJournalTracksNoLongerPresent()
        dropEpisodeLinksForTracksNoLongerPresent()
        dropEpisodeSpeedOverridesForTracksNoLongerPresent()
        dropFileHealthIgnoredTracksNoLongerPresent()
        dropCommandPaletteEntriesForTracksNoLongerPresent()
        }
        touch()
        return removed
    }

    @discardableResult
    public func moveInQueue(fromOffsets offsets: IndexSet, toOffset destination: Int) -> Bool {
        guard offsets.count == 1, let source = offsets.first else { return false }
        let target = destination > source ? destination - 1 : destination
        let moved = controller.moveInQueue(from: source, to: target)
        touch()
        return moved
    }

    @discardableResult
    public func moveInQueue(from source: Int, to destination: Int) -> Bool {
        let moved = controller.moveInQueue(from: source, to: destination)
        touch()
        return moved
    }

    @discardableResult
    public func selectQueueTrack(id: UUID) -> Bool {
        let loaded = controller.load(trackID: id)
        touch()
        return loaded
    }

    @discardableResult
    public func playFromLibrary(trackID: UUID) -> Bool {
        guard let track = library.first(where: { $0.id == trackID }) ?? controller.queue.first(where: { $0.id == trackID }) else {
            return false
        }
        if !controller.queue.contains(where: { $0.id == track.id }) {
            controller.enqueue(track)
        }
        if chapterPlaylists.isActive { chapterPlaylists.stop() }
        if chapterPlaylists.loopPractice.isActive { chapterPlaylists.loopPractice.stop() }
        relinquishRegisteredAudioTools()
        if let activeAudioToolDriver {
            activeAudioToolDriver.interrupt("Playback ended because other audio was opened", pause: false, failed: false)
        }
        guard controller.load(trackID: track.id) else {
            touch()
            return false
        }
        controller.play()
        if controller.isPlaying {
            recordListeningPlay(trackID: track.id)
        }
        touch()
        return controller.isPlaying
    }

    @discardableResult
    public func togglePlayPause() -> Bool {
        let result = controller.togglePlayPause()
        if result, controller.isPlaying {
            _ = applyQuietHoursGuardsIfNeeded()
        }
        touch()
        return result
    }

    @discardableResult
    public func stop() -> Bool {
        let result = controller.stop()
        if result {
            activeListeningTrackID = nil
        }
        touch()
        return result
    }

    @discardableResult
    public func seek(to time: TimeInterval) -> Bool {
        defer { rebaseMiniPlayerSavings() }
        let origin = controller.currentTime
        let originTrackID = currentTrack?.id
        let result = controller.seek(to: time)
        rememberPositionBeforeJump(trackID: originTrackID, from: origin, succeeded: result)
        touch()
        return result
    }

    @discardableResult
    public func seek(toProgress fraction: Double) -> Bool {
        guard fraction.isFinite, controller.duration > 0 else { return false }
        return seek(to: min(max(fraction, 0), 1) * controller.duration)
    }

    @discardableResult
    public func skip(by offset: TimeInterval) -> Bool {
        defer { rebaseMiniPlayerSavings() }
        let origin = controller.currentTime
        let originTrackID = currentTrack?.id
        let result = controller.skip(by: offset)
        rememberPositionBeforeJump(trackID: originTrackID, from: origin, succeeded: result)
        touch()
        return result
    }

    public var skipIntervalPresets: [Int] { SkipInterval.presets }

    public var backwardSkipSymbolName: String { SkipInterval.symbolName(backward: true, seconds: backwardSkipSeconds) }

    public var forwardSkipSymbolName: String { SkipInterval.symbolName(backward: false, seconds: forwardSkipSeconds) }

    public var backwardSkipHelp: String { "Skip back \(backwardSkipSeconds) seconds" }

    public var forwardSkipHelp: String { "Skip forward \(forwardSkipSeconds) seconds" }

    public var usesDefaultSkipIntervals: Bool {
        backwardSkipSeconds == SkipInterval.defaultSeconds && forwardSkipSeconds == SkipInterval.defaultSeconds
    }

    public func skipIntervalLabel(_ seconds: Int) -> String {
        SkipInterval.label(for: seconds)
    }

    public func setBackwardSkipSeconds(_ seconds: Int) {
        let normalized = SkipInterval.normalized(seconds)
        guard normalized == seconds, normalized != backwardSkipSeconds else { return }
        backwardSkipSeconds = normalized
        recordSkipIntervalChangeForDefaults()
        persistPlaybackPreferences()
        touch()
    }

    public func setForwardSkipSeconds(_ seconds: Int) {
        let normalized = SkipInterval.normalized(seconds)
        guard normalized == seconds, normalized != forwardSkipSeconds else { return }
        forwardSkipSeconds = normalized
        recordSkipIntervalChangeForDefaults()
        persistPlaybackPreferences()
        touch()
    }

    public func setBothSkipSeconds(_ seconds: Int) {
        let normalized = SkipInterval.normalized(seconds)
        guard normalized == seconds, !usesDefaultSkipIntervals || normalized != SkipInterval.defaultSeconds else { return }
        guard backwardSkipSeconds != normalized || forwardSkipSeconds != normalized else { return }
        backwardSkipSeconds = normalized
        forwardSkipSeconds = normalized
        recordSkipIntervalChangeForDefaults()
        persistPlaybackPreferences()
        touch()
    }

    public func resetSkipIntervals() {
        guard !usesDefaultSkipIntervals else { return }
        backwardSkipSeconds = SkipInterval.defaultSeconds
        forwardSkipSeconds = SkipInterval.defaultSeconds
        recordSkipIntervalChangeForDefaults()
        persistPlaybackPreferences()
        touch()
    }

    @discardableResult
    public func skipBackward() -> Bool {
        skip(by: -TimeInterval(backwardSkipSeconds))
    }

    @discardableResult
    public func skipForward() -> Bool {
        skip(by: TimeInterval(forwardSkipSeconds))
    }

    public func setRate(_ value: Float) {
        controller.setRate(value)
        noteSpeedBoostListenerRateChange()
        noteManualRateChangeForEpisodeSpeedOverride()
        noteManualRateChangeForSpeedTrainer()
        if rememberedShowSpeedForCurrentTrack == nil, currentTrackEpisodeSpeedOverride == nil {
            defaultPlaybackRateBeforeLastManualChange = defaultPlaybackRate
            currentTrackHasManualRateChange = true
            defaultPlaybackRate = controller.rate
        }
        persistPlaybackPreferences()
        touch()
    }

    public var currentShowName: String? {
        currentTrack.flatMap(ShowIdentity.name(for:))
    }

    public var currentShowKey: String? {
        currentTrack.flatMap(ShowIdentity.key(for:))
    }

    public var rememberedShowSpeedForCurrentTrack: PlaybackRate? {
        guard let key = currentShowKey else { return nil }
        return ShowPlaybackSpeedLog.rate(forShowKey: key, in: showPlaybackSpeeds)
    }

    public var currentShowHasRememberedSpeed: Bool {
        rememberedShowSpeedForCurrentTrack != nil
    }

    public var canRememberSpeedForCurrentShow: Bool {
        guard currentShowKey != nil else { return false }
        return rememberedShowSpeedForCurrentTrack != controller.rate
    }

    public var rememberSpeedForCurrentShowTitle: String {
        guard let name = currentShowName else { return "Remember speed for this show" }
        return "Remember \(TimeFormatting.rateLabel(controller.rate)) for \(name)"
    }

    public var clearSpeedForCurrentShowTitle: String {
        guard let name = currentShowName else { return "Use default speed for this show" }
        return "Use default speed for \(name)"
    }

    public var showSpeedBadgeText: String? {
        guard let remembered = rememberedShowSpeedForCurrentTrack else { return nil }
        return "Show \(TimeFormatting.rateLabel(remembered))"
    }

    public var showSpeedStatusText: String? {
        guard let name = currentShowName, let remembered = rememberedShowSpeedForCurrentTrack else { return nil }
        if remembered == controller.rate {
            return "\(name) plays at \(TimeFormatting.rateLabel(remembered))"
        }
        return "\(name) remembers \(TimeFormatting.rateLabel(remembered))"
    }

    public var defaultPlaybackRateLabel: String {
        "Default speed \(TimeFormatting.rateLabel(defaultPlaybackRate))"
    }

    public func rememberedSpeed(for track: AudioTrack) -> PlaybackRate? {
        guard let key = ShowIdentity.key(for: track) else { return nil }
        return ShowPlaybackSpeedLog.rate(forShowKey: key, in: showPlaybackSpeeds)
    }

    @discardableResult
    public func rememberCurrentSpeedForCurrentShow() -> Bool {
        guard let track = currentTrack,
              let key = ShowIdentity.key(for: track),
              let name = ShowIdentity.name(for: track) else { return false }
        let hadRememberedSpeed = currentShowHasRememberedSpeed
        let updated = ShowPlaybackSpeedLog.setting(controller.rate, showKey: key, showName: name, in: showPlaybackSpeeds)
        guard updated != showPlaybackSpeeds else { return false }
        showPlaybackSpeeds = updated
        persistShowPlaybackSpeeds()
        if !hadRememberedSpeed, currentTrackHasManualRateChange, defaultPlaybackRate != defaultPlaybackRateBeforeLastManualChange {
            defaultPlaybackRate = defaultPlaybackRateBeforeLastManualChange
            currentTrackHasManualRateChange = false
            persistPlaybackPreferences()
        }
        touch()
        return true
    }

    @discardableResult
    public func clearSpeedForCurrentShow() -> Bool {
        guard let key = currentShowKey, currentShowHasRememberedSpeed else { return false }
        showPlaybackSpeeds = ShowPlaybackSpeedLog.removing(showKey: key, in: showPlaybackSpeeds)
        persistShowPlaybackSpeeds()
        applySpeedForCurrentTrack()
        touch()
        return true
    }

    @discardableResult
    public func clearSpeed(forShowKey key: String) -> Bool {
        let updated = ShowPlaybackSpeedLog.removing(showKey: key, in: showPlaybackSpeeds)
        guard updated != showPlaybackSpeeds else { return false }
        showPlaybackSpeeds = updated
        persistShowPlaybackSpeeds()
        applySpeedForCurrentTrack()
        touch()
        return true
    }

    @discardableResult
    public func clearAllShowSpeeds() -> Bool {
        guard !showPlaybackSpeeds.isEmpty else { return false }
        showPlaybackSpeeds = []
        persistShowPlaybackSpeeds()
        applySpeedForCurrentTrack()
        touch()
        return true
    }

    private func persistShowPlaybackSpeeds() {
        libraryStore?.saveShowPlaybackSpeeds(showPlaybackSpeeds)
    }

    public var showTrimPresets: [TimeInterval] { ShowTrimLog.presets }

    public var currentShowTrim: ShowTrim? {
        guard let key = currentShowKey else { return nil }
        return ShowTrimLog.entry(forShowKey: key, in: showTrims)
    }

    public var currentShowIntroSeconds: TimeInterval {
        currentShowTrim?.introSeconds ?? 0
    }

    public var currentShowOutroSeconds: TimeInterval {
        currentShowTrim?.outroSeconds ?? 0
    }

    public var currentShowHasTrim: Bool {
        currentShowTrim != nil
    }

    public var canEditTrimForCurrentShow: Bool {
        currentShowKey != nil
    }

    public var canUseCurrentTimeForIntro: Bool {
        guard currentShowKey != nil, controller.duration > 0 else { return false }
        let time = controller.currentTime
        return time > ShowTrimTiming.startTolerance && time < controller.duration && time != currentShowIntroSeconds
    }

    public var canUseCurrentTimeForOutro: Bool {
        guard currentShowKey != nil, controller.duration > 0 else { return false }
        let remaining = controller.duration - controller.currentTime
        return controller.currentTime > 0 && remaining > ShowTrimTiming.startTolerance && abs(remaining - currentShowOutroSeconds) > ShowTrimTiming.startTolerance
    }

    public var setIntroFromCurrentTimeTitle: String {
        guard canUseCurrentTimeForIntro else { return "Skip intro up to current position" }
        return "Skip intro up to \(TimeFormatting.clock(controller.currentTime))"
    }

    public var setOutroFromCurrentTimeTitle: String {
        guard canUseCurrentTimeForOutro else { return "Skip outro from current position" }
        return "Skip outro from \(TimeFormatting.clock(controller.currentTime)) (\(TimeFormatting.clock(controller.duration - controller.currentTime)) before the end)"
    }

    public func showTrimPresetTitle(_ seconds: TimeInterval) -> String {
        "\(TimeFormatting.clock(seconds))"
    }

    public func showTrimSummary(for entry: ShowTrim) -> String {
        var parts: [String] = []
        if entry.introSeconds > 0 {
            parts.append("intro \(TimeFormatting.clock(entry.introSeconds))")
        }
        if entry.outroSeconds > 0 {
            parts.append("outro \(TimeFormatting.clock(entry.outroSeconds))")
        }
        return parts.joined(separator: ", ")
    }

    public var showTrimBadgeText: String? {
        guard let trim = currentShowTrim else { return nil }
        var parts: [String] = []
        if trim.introSeconds > 0 {
            parts.append("Intro \(TimeFormatting.clock(trim.introSeconds))")
        }
        if trim.outroSeconds > 0 {
            parts.append("Outro \(TimeFormatting.clock(trim.outroSeconds))")
        }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }

    public var showTrimStatusText: String? {
        guard let name = currentShowName else { return nil }
        guard let trim = currentShowTrim else { return "\(name) plays without intro or outro skip" }
        return "\(name) skips \(showTrimSummary(for: trim))"
    }

    public var clearTrimForCurrentShowTitle: String {
        guard let name = currentShowName else { return "Clear intro and outro skip for this show" }
        return "Clear intro and outro skip for \(name)"
    }

    @discardableResult
    public func setIntroSkipForCurrentShow(_ seconds: TimeInterval) -> Bool {
        guard let track = currentTrack,
              let key = ShowIdentity.key(for: track),
              let name = ShowIdentity.name(for: track),
              seconds.isFinite else { return false }
        let updated = ShowTrimLog.settingIntro(seconds, showKey: key, showName: name, in: showTrims)
        return storeShowTrims(updated)
    }

    @discardableResult
    public func setOutroSkipForCurrentShow(_ seconds: TimeInterval) -> Bool {
        guard let track = currentTrack,
              let key = ShowIdentity.key(for: track),
              let name = ShowIdentity.name(for: track),
              seconds.isFinite else { return false }
        let updated = ShowTrimLog.settingOutro(seconds, showKey: key, showName: name, in: showTrims)
        return storeShowTrims(updated)
    }

    @discardableResult
    public func setIntroSkipForCurrentShowFromCurrentTime() -> Bool {
        guard canUseCurrentTimeForIntro else { return false }
        return setIntroSkipForCurrentShow(controller.currentTime.rounded())
    }

    @discardableResult
    public func setOutroSkipForCurrentShowFromCurrentTime() -> Bool {
        guard canUseCurrentTimeForOutro else { return false }
        return setOutroSkipForCurrentShow((controller.duration - controller.currentTime).rounded())
    }

    @discardableResult
    public func clearIntroSkipForCurrentShow() -> Bool {
        setIntroSkipForCurrentShow(0)
    }

    @discardableResult
    public func clearOutroSkipForCurrentShow() -> Bool {
        setOutroSkipForCurrentShow(0)
    }

    @discardableResult
    public func clearTrimForCurrentShow() -> Bool {
        guard let key = currentShowKey, currentShowHasTrim else { return false }
        return clearTrim(forShowKey: key)
    }

    @discardableResult
    public func clearTrim(forShowKey key: String) -> Bool {
        storeShowTrims(ShowTrimLog.removing(showKey: key, in: showTrims))
    }

    @discardableResult
    public func clearAllShowTrims() -> Bool {
        guard !showTrims.isEmpty else { return false }
        return storeShowTrims([])
    }

    private func storeShowTrims(_ updated: [ShowTrim]) -> Bool {
        guard updated != showTrims else { return false }
        showTrims = updated
        libraryStore?.saveShowTrims(showTrims)
        applyShowTrimForCurrentTrack()
        touch()
        return true
    }

    private func applyShowTrimForCurrentTrack() {
        let trim = currentShowTrim
        let intro = trim?.introSeconds ?? 0
        let outro = trim?.outroSeconds ?? 0
        guard controller.introSkipSeconds != intro || controller.outroSkipSeconds != outro else { return }
        controller.setShowTrim(introSeconds: intro, outroSeconds: outro)
    }

    private func applyRememberedShowSpeedIfTrackChanged() {
        let id = controller.currentTrack?.id
        guard !hasAppliedSpeedForCurrentTrack || id != speedAppliedForTrackID else { return }
        hasAppliedSpeedForCurrentTrack = true
        speedAppliedForTrackID = id
        defaultPlaybackRateBeforeLastManualChange = defaultPlaybackRate
        currentTrackHasManualRateChange = false
        applySpeedForCurrentTrack()
    }

    func restoreDefaultSpeedAfterSavingEpisodeSpeed() {
        guard currentTrackHasManualRateChange,
              rememberedShowSpeedForCurrentTrack == nil,
              defaultPlaybackRate != defaultPlaybackRateBeforeLastManualChange else { return }
        defaultPlaybackRate = defaultPlaybackRateBeforeLastManualChange
        currentTrackHasManualRateChange = false
        persistPlaybackPreferences()
    }

    private func applySpeedForCurrentTrack() {
        let target = currentTrack.flatMap { effectiveRememberedSpeed(for: $0) } ?? defaultPlaybackRate
        guard controller.rate != target else { return }
        controller.setRate(target.value)
    }

    public var volume: Float { controller.volume }

    public var isMuted: Bool { controller.isMuted }

    public var displayedVolume: Float { controller.effectiveVolume }

    public var volumePercentLabel: String {
        PlaybackVolume.percentLabel(controller.effectiveVolume)
    }

    public var volumeSymbolName: String {
        PlaybackVolume.symbolName(volume: controller.volume, isMuted: controller.isMuted)
    }

    public var muteButtonHelp: String {
        controller.isMuted ? "Unmute" : "Mute"
    }

    public func setVolume(_ value: Float) {
        controller.setVolume(value)
        if !noteManualVolumeChange() {
            persistPlaybackPreferences()
        }
        touch()
    }

    public func setVolumeFromSlider(_ value: Float) {
        let clamped = VolumeStepCalculator.sliderValue(value, settings: volumeStepSettings)
        if controller.isMuted {
            guard clamped > 0 else { return }
            controller.setMuted(false)
        }
        controller.setVolume(clamped)
        if !noteManualVolumeChange() {
            persistPlaybackPreferences()
        }
        touch()
    }

    @discardableResult
    public func increaseVolume() -> Bool {
        applyVolumeStep(.up)
    }

    @discardableResult
    public func decreaseVolume() -> Bool {
        applyVolumeStep(.down)
    }

    @discardableResult
    private func adjustVolume(by delta: Float) -> Bool {
        guard controller.adjustVolume(by: delta) else { return false }
        if !noteManualVolumeChange() {
            persistPlaybackPreferences()
        }
        touch()
        return true
    }

    public func toggleMute() {
        controller.toggleMute()
        persistPlaybackPreferences()
        touch()
    }

    public var repeatMode: RepeatMode { controller.repeatMode }

    public var isShuffleEnabled: Bool { controller.isShuffleEnabled }

    public var repeatButtonSymbolName: String { controller.repeatMode.symbolName }

    public var repeatButtonHelp: String { controller.repeatMode.title }

    public var isRepeatActive: Bool { controller.repeatMode != .off }

    public var shuffleButtonHelp: String {
        controller.isShuffleEnabled ? "Shuffle On" : "Shuffle Off"
    }

    public func cycleRepeatMode() {
        controller.cycleRepeatMode()
        persistPlaybackPreferences()
        touch()
    }

    public func setRepeatMode(_ mode: RepeatMode) {
        controller.setRepeatMode(mode)
        persistPlaybackPreferences()
        touch()
    }

    public func toggleShuffle() {
        controller.toggleShuffle()
        persistPlaybackPreferences()
        touch()
    }

    @discardableResult
    public func next() -> TrackNavigationResult {
        let result = controller.next()
        touch()
        return result
    }


    @discardableResult
    public func jump(toChapter chapter: Chapter) -> Bool {
        guard chapter.trackID == currentTrack?.id else { return false }
        return seek(to: chapter.startTime)
    }

    public var canJumpToNextChapter: Bool {
        guard let track = currentTrack else { return false }
        return ChapterIndex.nextChapter(in: allKnownChapters, trackID: track.id, after: controller.currentTime) != nil
    }

    public var canJumpToPreviousChapter: Bool {
        guard let track = currentTrack else { return false }
        return ChapterIndex.previousChapter(in: allKnownChapters, trackID: track.id, before: controller.currentTime) != nil
    }

    @discardableResult
    public func jumpToNextChapter() -> Bool {
        guard let track = currentTrack,
              let chapter = ChapterIndex.nextChapter(in: allKnownChapters, trackID: track.id, after: controller.currentTime) else {
            return false
        }
        return seek(to: chapter.startTime)
    }

    @discardableResult
    public func jumpToPreviousChapter() -> Bool {
        guard let track = currentTrack,
              let chapter = ChapterIndex.previousChapter(in: allKnownChapters, trackID: track.id, before: controller.currentTime) else {
            return false
        }
        return seek(to: chapter.startTime)
    }

    @Published private var bookmarkCopyStatus: (trackID: UUID, text: String)?

    public var currentTrackBookmarkCopyStatusText: String? {
        guard let track = currentTrack, let status = bookmarkCopyStatus, status.trackID == track.id else {
            return nil
        }
        return status.text
    }

    public var currentTrackBookmarksExportText: String {
        currentTrackBookmarks
            .map { bookmark in
                let line = "\(TimeFormatting.clock(bookmark.time)) \(bookmark.title)"
                guard let note = bookmark.note else { return line }
                return "\(line) - \(note)"
            }
            .joined(separator: "\n")
    }

    public var canCopyCurrentTrackBookmarks: Bool {
        !currentTrackBookmarks.isEmpty
    }

    @discardableResult
    public func copyCurrentTrackBookmarks(to pasteboard: NSPasteboard = .general) -> Bool {
        guard let track = currentTrack, canCopyCurrentTrackBookmarks else { return false }
        let count = currentTrackBookmarks.count
        pasteboard.clearContents()
        let copied = pasteboard.setString(currentTrackBookmarksExportText, forType: .string)
        let noun = count == 1 ? "bookmark" : "bookmarks"
        bookmarkCopyStatus = (track.id, copied ? "Copied \(count) \(noun)" : "Could not copy bookmarks")
        touch()
        return copied
    }

    @discardableResult
    public func addBookmarkAtCurrentTime(title: String? = nil, note: String? = nil) -> Bookmark? {
        guard let track = currentTrack else { return nil }
        return addBookmark(forTrackID: track.id, at: controller.currentTime, title: title, note: note)
    }

    @discardableResult
    public func addBookmark(forTrackID trackID: UUID, at time: TimeInterval, title: String? = nil, note: String? = nil) -> Bookmark? {
        guard trackID == currentTrack?.id else { return nil }
        if let existing = bookmarkStore.bookmark(for: trackID, at: time) {
            guard hasEnteredBookmarkDetails(title: title, note: note, at: existing.time) else { return nil }
            return applyEnteredDetails(title: title, note: note, toExisting: existing)
        }
        let bookmark = bookmarkStore.addBookmark(trackID: trackID, at: time, title: title, note: note)
        if bookmark != nil {
            bookmarkCopyStatus = nil
        }
        touch()
        return bookmark
    }

    private func hasEnteredBookmarkDetails(title: String?, note: String?, at time: TimeInterval) -> Bool {
        let enteredTitle = Bookmark.normalizedTitle(title, for: time)
        let hasTitle = title != nil && enteredTitle != Bookmark.defaultTitle(for: time)
        return hasTitle || Bookmark.normalizedNote(note) != nil
    }

    private func applyEnteredDetails(title: String?, note: String?, toExisting existing: Bookmark) -> Bookmark {
        let enteredTitle = Bookmark.normalizedTitle(title, for: existing.time)
        let enteredNote = Bookmark.normalizedNote(note)
        let keepsExistingTitle = title == nil || enteredTitle == Bookmark.defaultTitle(for: existing.time)
        let mergedTitle = keepsExistingTitle ? existing.title : enteredTitle
        let mergedNote = enteredNote ?? existing.note
        guard mergedTitle != existing.title || mergedNote != existing.note else { return existing }
        _ = bookmarkStore.rename(id: existing.id, title: mergedTitle)
        let updated = bookmarkStore.updateNote(id: existing.id, note: mergedNote) ?? existing
        bookmarkCopyStatus = nil
        return updated
    }

    func addRecreatedTourBookmark(_ bookmark: Bookmark) -> Bool {
        guard bookmarkStore.bookmark(for: bookmark.trackID, at: bookmark.time) == nil,
              bookmarkStore.add(bookmark) else { return false }
        bookmarkCopyStatus = nil
        touch()
        return true
    }

    @discardableResult
    public func updateBookmarkNote(id: UUID, note: String?) -> Bookmark? {
        guard let updated = bookmarkStore.updateNote(id: id, note: note) else { return nil }
        bookmarkCopyStatus = nil
        bookmarkTours.saveCheckpointForBookmarkChange()
        touch()
        return updated
    }

    @discardableResult
    public func updateBookmark(id: UUID, title: String, note: String?) -> Bookmark? {
        guard bookmarkStore.bookmark(id: id) != nil else { return nil }
        _ = bookmarkStore.rename(id: id, title: title)
        let updated = bookmarkStore.updateNote(id: id, note: note)
        bookmarkCopyStatus = nil
        bookmarkTours.saveCheckpointForBookmarkChange()
        touch()
        return updated
    }

    public func bookmarkNote(id: UUID) -> String {
        bookmarkStore.bookmark(id: id)?.note ?? ""
    }

    @discardableResult
    public func renameBookmark(id: UUID, title: String) -> Bookmark? {
        guard let updated = bookmarkStore.rename(id: id, title: title) else { return nil }
        bookmarkCopyStatus = nil
        touch()
        return updated
    }

    @discardableResult
    public func removeBookmark(id: UUID) -> Bool {
        let removed = bookmarkStore.remove(id: id) != nil
        if removed {
            bookmarkCopyStatus = nil
        }
        touch()
        return removed
    }

    @discardableResult
    public func clearCurrentTrackBookmarks() -> Int {
        guard let track = currentTrack else { return 0 }
        let count = bookmarkStore.bookmarks(for: track.id).count
        guard count > 0 else { return 0 }
        bookmarkStore.removeAll(for: track.id)
        bookmarkCopyStatus = nil
        touch()
        return count
    }

    public var canPresentClearCurrentTrackBookmarksConfirmation: Bool {
        !currentTrackBookmarks.isEmpty
    }

    @discardableResult
    public func clearBookmarksConfirmed(forTrackID trackID: UUID?) -> Int {
        guard let trackID, trackID == currentTrack?.id else { return 0 }
        return clearCurrentTrackBookmarks()
    }

    @discardableResult
    public func jump(toBookmark bookmark: Bookmark) -> Bool {
        guard bookmark.trackID == currentTrack?.id else { return false }
        return seek(to: bookmark.time)
    }

    public var isSilenceSkippingEnabled: Bool { controller.isSilenceSkippingEnabled }

    public var sleepTimer: SleepTimer { controller.sleepTimer }

    public var sleepTimerRemainingText: String? {
        guard controller.sleepTimer.isActive else { return nil }
        if controller.sleepTimer.mode == .endOfTrack { return "End of track" }
        if controller.sleepTimer.mode == .endOfChapter { return sleepChapterStopText ?? "End of chapter" }
        if controller.sleepTimer.mode == .endOfQueue { return endOfQueueSleepText }
        if controller.sleepTimer.mode == .episodeCount { return episodeSleepStatusText }
        if let clockText = sleepClockTimeStatusText { return clockText }
        return TimeFormatting.clock(controller.sleepTimer.remaining.rounded(.up))
    }

    public func setSilenceSkipping(enabled: Bool) {
        controller.setSilenceSkipping(enabled: enabled)
        if !updateRememberedShowSilenceFromCurrentSettings() {
            defaultSilenceSkippingEnabled = controller.isSilenceSkippingEnabled
        }
        persistPlaybackPreferences()
        touch()
    }

    public var silenceThresholdDBFS: Double { controller.silenceSettings.thresholdDBFS }

    public var silenceThresholdLabel: String { SilenceThresholdOption.label(for: controller.silenceSettings.thresholdDBFS) }

    public var silenceRangeCount: Int { controller.silenceRanges.count }

    public var silenceThresholdMenuOptions: [Double] {
        SilenceThresholdOption.options(including: controller.silenceSettings.thresholdDBFS)
    }

    public func setSilenceThreshold(dBFS: Double) {
        guard controller.setSilenceThreshold(dBFS: dBFS) else { return }
        if !updateRememberedShowSilenceFromCurrentSettings() {
            defaultSilenceThresholdDBFS = controller.silenceSettings.thresholdDBFS
        }
        persistPlaybackPreferences()
        touch()
    }

    public var playbackPreferences: PlaybackPreferences {
        PlaybackPreferences(
            rate: defaultPlaybackRate.value,
            silenceSkippingEnabled: defaultSilenceSkippingEnabled,
            silenceThresholdDBFS: defaultSilenceThresholdDBFS,
            lastCustomSleepMinutes: lastCustomSleepMinutes,
            automaticallySkipsFailedTracks: controller.errorRecoveryPolicy.automaticallySkipsToNextPlayableTrack,
            consecutiveFailureLimit: controller.errorRecoveryPolicy.consecutiveFailureLimit,
            backwardSkipSeconds: defaultBackwardSkipSeconds,
            forwardSkipSeconds: defaultForwardSkipSeconds,
            volume: defaultPlaybackVolume,
            isMuted: controller.isMuted,
            repeatMode: controller.repeatMode,
            shuffleEnabled: controller.isShuffleEnabled,
            resumeRewindSeconds: controller.resumeRewindSeconds,
            shortcutAssignments: PlaybackShortcutMap.storage(shortcutAssignments),
            librarySortOrder: librarySortOrder.rawValue,
            groupsLibraryByShow: groupsLibraryByShow,
            libraryDurationFilter: libraryDurationFilter.rawValue,
            sleepFadeOutEnabled: controller.isSleepFadeOutEnabled,
            crossfadeEnabled: controller.crossfade.isEnabled,
            crossfadeSeconds: controller.crossfade.length.rawValue,
            trackTimeDisplayMode: trackTimeDisplayMode.rawValue,
            stereoBalance: controller.stereoBalance,
            dailyListeningGoalMinutes: dailyListeningGoalMinutes,
            libraryRatingFilter: libraryRatingFilter.rawValue
        )
    }

    public var resumeRewindSeconds: Int { controller.resumeRewindSeconds }

    public var resumeRewindPresets: [Int] { ResumeRewind.presets }

    public var isResumeRewindEnabled: Bool { controller.resumeRewindSeconds > ResumeRewind.off }

    public func resumeRewindLabel(_ seconds: Int) -> String {
        ResumeRewind.label(for: seconds)
    }

    public var resumeRewindMenuTitle: String {
        isResumeRewindEnabled ? "Resume rewind \(ResumeRewind.label(for: controller.resumeRewindSeconds))" : "Resume rewind off"
    }

    public var resumeRewindHelp: String {
        guard isResumeRewindEnabled else { return "Resume rewind is off" }
        return "Steps back \(controller.resumeRewindSeconds) seconds when playback resumes after a pause"
    }

    @discardableResult
    public func setResumeRewind(seconds: Int) -> Bool {
        let normalized = ResumeRewind.normalized(seconds)
        guard normalized != controller.resumeRewindSeconds else { return false }
        controller.setResumeRewind(seconds: normalized)
        persistPlaybackPreferences()
        touch()
        return true
    }

    public func persistPlaybackPreferences() {
        preferencesStore?.savePreferences(playbackPreferences)
    }

    public func startSleepTimer(minutes: Double) {
        controller.startSleepTimer(minutes: minutes)
        touch()
    }

    @Published public private(set) var sleepTimerInputError: String?
    @Published public internal(set) var goToTimeError: String?
    @Published public internal(set) var goToTimeStatus: String?

    public var canExtendSleepTimer: Bool {
        controller.sleepTimer.isActive && controller.sleepTimer.countsDown
    }

    @discardableResult
    public func startCustomSleepTimer(minutesText: String) -> Bool {
        switch SleepTimerInput.validate(minutesText) {
        case .valid(let minutes):
            sleepTimerInputError = nil
            controller.startSleepTimer(minutes: minutes)
            lastCustomSleepMinutes = minutes
            persistPlaybackPreferences()
            touch()
            return true
        case .invalid(let message):
            sleepTimerInputError = message
            touch()
            return false
        }
    }

    public func clearSleepTimerInputError() {
        guard sleepTimerInputError != nil else { return }
        sleepTimerInputError = nil
        touch()
    }

    public func startSleepTimerAtEndOfTrack() {
        controller.startSleepTimerAtEndOfTrack()
        touch()
    }

    public func startSleepTimerAtEndOfQueue() {
        controller.startSleepTimerAtEndOfQueue()
        touch()
    }

    public var endOfQueueSleepText: String {
        let left = controller.tracksLeftAfterCurrentInQueue
        switch left {
        case 0: return "End of queue"
        case 1: return "End of queue, 1 track after this"
        default: return "End of queue, \(left) tracks after this"
        }
    }

    @discardableResult
    public func extendSleepTimer(byMinutes minutes: Double) -> Bool {
        let extended = controller.extendSleepTimer(by: minutes * 60)
        touch()
        return extended
    }

    public func cancelSleepTimer() {
        controller.cancelSleepTimer()
        touch()
    }

    public var isSleepFadeOutEnabled: Bool { controller.isSleepFadeOutEnabled }

    public var isSleepFadingOut: Bool { controller.isSleepFadingOut }

    public var sleepFadeOutPercentText: String {
        "\(Int((controller.sleepFadeGain * 100).rounded()))%"
    }

    public func setSleepFadeOut(enabled: Bool) {
        guard enabled != controller.isSleepFadeOutEnabled else { return }
        controller.setSleepFadeOut(enabled: enabled)
        persistPlaybackPreferences()
        touch()
    }

    public func toggleSleepFadeOut() {
        setSleepFadeOut(enabled: !controller.isSleepFadeOutEnabled)
    }

    @discardableResult
    public func synchronizePlayback(elapsed: TimeInterval) -> Bool {
        let savingsBefore = miniPlayerSavingsSample
        defer { observeMiniPlayerSavingsTick(elapsed: elapsed, before: savingsBefore) }
        let wasPlaying = controller.isPlaying
        let ticked = controller.tick(elapsed: elapsed)
        skipMarkedChapterIfNeeded()
        let chapterEnded = enforceSleepAtChapterEnd()
        chapterPlaylists.check()
        repeatChapterIfNeeded()
        _ = evaluateCommandPaletteAuditionBoundary()
        let expired = ticked || chapterEnded
        recordListeningTimeIfPlaying(elapsed, wasPlaying: wasPlaying)
        advanceSpeedTrainerIfPlaying(elapsed: elapsed, wasPlaying: wasPlaying)
        evaluatePlayedThresholdForCurrentTrack()
        advanceFocusListening(elapsed: elapsed, wasPlaying: wasPlaying)
        _ = evaluateWakeUpAlarm()
        touch()
        return expired
    }

    @discardableResult
    public func refreshPlaybackProgress(elapsed: TimeInterval) -> Bool {
        let savingsBefore = miniPlayerSavingsSample
        defer { observeMiniPlayerSavingsTick(elapsed: elapsed, before: savingsBefore) }
        advanceTrackGapHold(elapsed: elapsed)
        refreshKeepAwake(elapsed: elapsed)
        let wasPlaying = controller.isPlaying
        loadEmbeddedChaptersForCurrentTrackIfNeeded()
        let loopedBack = controller.enforceSegmentLoop()
        let ticked = controller.tick(elapsed: elapsed)
        skipMarkedChapterIfNeeded()
        let chapterEnded = enforceSleepAtChapterEnd()
        chapterPlaylists.check()
        let chapterLooped = repeatChapterIfNeeded()
        let clipEnded = enforceActiveAudioClipEnd()
        let auditionEnded = evaluateCommandPaletteAuditionBoundary() != .none
        let expired = ticked || chapterEnded
        recordListeningTimeIfPlaying(elapsed, wasPlaying: wasPlaying)
        advanceSpeedTrainerIfPlaying(elapsed: elapsed, wasPlaying: wasPlaying)
        evaluatePlayedThresholdForCurrentTrack()
        advanceFocusListening(elapsed: elapsed, wasPlaying: wasPlaying)
        _ = evaluateWakeUpAlarm()
        if loopedBack || chapterLooped || clipEnded || auditionEnded || controller.isPlaying || controller.sleepTimer.isActive {
            touch()
        } else {
            recordFinishedTracksIfNeeded()
            continuePlaybackAfterFinishIfNeeded()
            continueShowAutoplayIfNeeded()
            holdNextTrackForGapIfNeeded()
            recordStatisticsCompletionsIfNeeded()
            if unsavedListeningSeconds > 0 {
                persistListeningStatistics()
            }
        }
        syncNowPlaying()
        reconcileSpeedBoostWhileHeld()
        return expired
    }

    public var segmentLoop: SegmentLoop { controller.segmentLoop }

    public var canMarkSegmentLoop: Bool { controller.canMarkSegmentLoop }

    public var canMarkSegmentLoopEnd: Bool {
        controller.canMarkSegmentLoop && controller.segmentLoop.start != nil
    }

    public var hasSegmentLoopMarks: Bool { controller.segmentLoop.hasMarks }

    public var isSegmentLoopActive: Bool { controller.segmentLoop.isActive }

    public var segmentLoopButtonTitle: String {
        if controller.segmentLoop.isActive { return "A-B On" }
        if controller.segmentLoop.start != nil { return "A Set" }
        return "A-B"
    }

    public var segmentLoopHelp: String {
        if let text = segmentLoopStatusText { return "A-B loop: \(text)" }
        return "A-B loop"
    }

    public var segmentLoopStartButtonTitle: String {
        guard let start = controller.segmentLoop.start else { return "Set Loop Start (A)" }
        return "Set Loop Start (A) at \(TimeFormatting.clock(start))"
    }

    public var segmentLoopEndButtonTitle: String {
        guard let end = controller.segmentLoop.end else { return "Set Loop End (B)" }
        return "Set Loop End (B) at \(TimeFormatting.clock(end))"
    }

    public var segmentLoopStatusText: String? {
        let loop = controller.segmentLoop
        guard let start = loop.start else { return nil }
        guard let end = loop.end else { return "A \(TimeFormatting.clock(start))" }
        return "A \(TimeFormatting.clock(start))  B \(TimeFormatting.clock(end))"
    }

    public var segmentLoopStartProgress: Double? {
        guard controller.duration > 0, let start = controller.segmentLoop.start else { return nil }
        return min(max(start / controller.duration, 0), 1)
    }

    public var segmentLoopEndProgress: Double? {
        guard controller.duration > 0, let end = controller.segmentLoop.end else { return nil }
        return min(max(end / controller.duration, 0), 1)
    }

    @discardableResult
    public func markSegmentLoopStart() -> Bool {
        let marked = controller.markSegmentLoopStart()
        touch()
        return marked
    }

    @discardableResult
    public func markSegmentLoopEnd() -> Bool {
        let marked = controller.markSegmentLoopEnd()
        touch()
        return marked
    }

    public func clearSegmentLoop() {
        controller.clearSegmentLoop()
        touch()
    }

    public func saveResumePosition() {
        controller.saveCurrentPosition()
        dropDiscardedResumePositions()
    }

    public var errorHistory: [PlaybackErrorRecord] { controller.errorHistory }

    public var lastRecoveryOutcome: RecoveryOutcome { controller.lastRecoveryOutcome }

    public var currentError: PlaybackErrorRecord? { controller.visibleError }

    public var errorBannerMessage: String? {
        guard let error = controller.visibleError else { return nil }
        let prefix = "\(error.trackTitle) is \(error.kind.displayName)"
        switch error.result {
        case .pending:
            return prefix
        case .skippedToNextTrack:
            return "\(prefix), skipped to the next track"
        case .retriedSuccessfully:
            return nil
        case .stoppedNoPlayableTrack:
            return "\(prefix), no playable track remains"
        case .stoppedAtFailureLimit:
            return "\(prefix), stopped after repeated failures"
        case .stoppedByPolicy:
            return prefix
        }
    }

    public var isShowingErrorBanner: Bool { errorBannerMessage != nil }

    public var canRetryCurrentTrack: Bool {
        guard controller.currentTrack != nil else { return false }
        if case .failed = controller.state { return true }
        return controller.currentError?.kind == .failedToStart
    }

    public var canSkipFailedTrack: Bool {
        guard case .failed = controller.state,
              let index = controller.playlist.currentIndex else { return false }
        return index + 1 < controller.queue.count
    }

    @discardableResult
    public func playWithRecovery() -> RecoveryOutcome {
        let outcome = controller.playWithRecovery()
        touch()
        return outcome
    }

    @discardableResult
    public func recoverFromCurrentError() -> RecoveryOutcome {
        let outcome = controller.recoverFromCurrentError()
        touch()
        return outcome
    }

    @discardableResult
    public func retryCurrentTrack() -> RecoveryOutcome {
        let outcome = controller.retryCurrentTrack()
        touch()
        return outcome
    }

    @discardableResult
    public func skipFailedTrack() -> RecoveryOutcome {
        let outcome = controller.skipFailedTrack()
        touch()
        return outcome
    }

    @discardableResult
    public func retryFailedTrack(id: UUID) -> RecoveryOutcome {
        guard isFailedTrack(id) else { return .noError }
        guard let track = library.first(where: { $0.id == id }) ?? controller.queue.first(where: { $0.id == id }) else {
            return .noError
        }
        if !controller.queue.contains(where: { $0.id == track.id }) {
            controller.enqueue(track)
        }
        if controller.currentTrack?.id != track.id {
            _ = controller.load(trackID: track.id)
        }
        let outcome = controller.retryCurrentTrack()
        touch()
        return outcome
    }

    @discardableResult
    public func removeFailedTrack(id: UUID) -> Bool {
        guard isFailedTrack(id) else { return false }
        let removedFromLibrary = removeFromLibrary(trackID: id)
        let removedFromQueue = removeFromQueue(trackID: id)
        return removedFromLibrary || removedFromQueue
    }

    @discardableResult
    public func removeAllFailedTracks() -> Int {
        let ids = Set(library.map(\.id) + controller.queue.map(\.id)).filter(isFailedTrack)
        var removed = 0
        for id in ids where removeFailedTrack(id: id) {
            removed += 1
        }
        return removed
    }

    @discardableResult
    public func retryAllFailedTracks() -> Int {
        let ids = Set(library.map(\.id) + controller.queue.map(\.id)).filter(isFailedTrack)
        var succeeded = 0
        for id in ids {
            if case .retrySucceeded = retryFailedTrack(id: id) {
                succeeded += 1
            }
        }
        return succeeded
    }

    public var filteredFailedTrackIDs: [UUID] {
        var seen = Set<UUID>()
        let present = (library + controller.queue).filter { seen.insert($0.id).inserted }
        return present.filter { isFailedTrack($0.id) && matchesFailedTrackFilter($0.id) }.map(\.id)
    }

    public var filteredFailedTrackCount: Int {
        filteredFailedTrackIDs.count
    }

    public var canRetryFilteredFailedTracks: Bool {
        selectedSection == .failed && filteredFailedTrackCount > 0
    }

    @discardableResult
    public func retryFilteredFailedTracks() -> Int {
        guard canRetryFilteredFailedTracks else { return 0 }
        let ids = filteredFailedTrackIDs
        var succeeded = 0
        for id in ids {
            if case .retrySucceeded = retryFailedTrack(id: id) {
                succeeded += 1
            }
        }
        return succeeded
    }

    public var canRemoveFilteredFailedTracks: Bool {
        selectedSection == .failed && filteredFailedTrackCount > 0
    }

    @discardableResult
    public func removeFilteredFailedTracks() -> Int {
        guard canRemoveFilteredFailedTracks else { return 0 }
        let ids = filteredFailedTrackIDs
        var removed = 0
        for id in ids where removeFailedTrack(id: id) {
            removed += 1
        }
        return removed
    }

    public var canClearFilteredFailedMarks: Bool {
        selectedSection == .failed && filteredFailedTrackCount > 0
    }

    @discardableResult
    public func clearFilteredFailedMarks() -> Int {
        guard canClearFilteredFailedMarks else { return 0 }
        let ids = filteredFailedTrackIDs
        var cleared = 0
        for id in ids where clearFailedMark(id: id) {
            cleared += 1
        }
        return cleared
    }

    public func failedTrackCount(matching filter: FailedTrackFilter) -> Int {
        var seen = Set<UUID>()
        let present = (library + controller.queue).filter { seen.insert($0.id).inserted }
        return present.filter { track in
            guard isFailedTrack(track.id) else { return false }
            guard filter != .all else { return true }
            guard let kind = failedTrackKind(for: track.id) else { return false }
            return filter.matches(kind)
        }.count
    }

    public func failedTrackFilterTitle(_ filter: FailedTrackFilter) -> String {
        let count = failedTrackCount(matching: filter)
        return count == 0 ? filter.title : "\(filter.title) (\(count))"
    }

    public var canResetFailedTrackFilter: Bool {
        selectedSection == .failed && failedTrackFilter != .all
    }

    @discardableResult
    public func resetFailedTrackFilter() -> Bool {
        guard canResetFailedTrackFilter else { return false }
        failedTrackFilter = .all
        touch()
        return true
    }

    public var orderedErrorHistory: [PlaybackErrorRecord] {
        showsNewestErrorHistoryFirst ? Array(controller.errorHistory.reversed()) : controller.errorHistory
    }

    public var canToggleErrorHistoryOrder: Bool {
        controller.errorHistory.count > 1
    }

    public var errorHistoryOrderButtonTitle: String {
        showsNewestErrorHistoryFirst ? "Oldest First" : "Newest First"
    }

    @discardableResult
    public func toggleErrorHistoryOrder() -> Bool {
        guard canToggleErrorHistoryOrder else { return false }
        showsNewestErrorHistoryFirst.toggle()
        touch()
        return true
    }

    public var visibleErrorHistory: [PlaybackErrorRecord] {
        orderedErrorHistory.filter {
            errorHistoryFilter.matches($0.kind)
                && errorHistoryResultFilter.matches($0.result)
                && matchesErrorHistorySearch($0)
        }
    }

    public var visibleErrorHistoryCount: Int {
        visibleErrorHistory.count
    }

    public var errorHistoryVisibleCountText: String {
        let total = controller.errorHistory.count
        guard total > 0 else { return "0 records" }
        let shown = visibleErrorHistoryCount
        if shown == total {
            return total == 1 ? "1 record" : "\(total) records"
        }
        return "\(shown) of \(total) records"
    }

    public var isErrorHistorySearchActive: Bool {
        !normalizedErrorHistorySearch.isEmpty
    }

    private var normalizedErrorHistorySearch: String {
        errorHistorySearchText
            .replacingOccurrences(of: "\u{200B}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .precomposedStringWithCanonicalMapping
            .lowercased()
    }

    private func matchesErrorHistorySearch(_ record: PlaybackErrorRecord) -> Bool {
        let query = normalizedErrorHistorySearch
        guard !query.isEmpty else { return true }
        let fields = [
            record.trackTitle,
            record.kind.displayName,
            record.result.displayName
        ]
        return fields.contains { $0.precomposedStringWithCanonicalMapping.lowercased().contains(query) }
    }

    public func errorHistoryResultFilterTitle(_ filter: ErrorHistoryResultFilter) -> String {
        let count = controller.errorHistory.filter { filter.matches($0.result) }.count
        return count == 0 ? filter.title : "\(filter.title) (\(count))"
    }

    public var isErrorHistoryResultFilterActive: Bool {
        errorHistoryResultFilter != .all
    }

    public func errorHistoryFilterTitle(_ filter: FailedTrackFilter) -> String {
        let count = controller.errorHistory.filter { filter.matches($0.kind) }.count
        return count == 0 ? filter.title : "\(filter.title) (\(count))"
    }

    public var isErrorHistoryFilterActive: Bool {
        errorHistoryFilter != .all
    }

    public var canResetErrorHistoryFilter: Bool {
        errorHistoryFilter != .all
    }

    @discardableResult
    public func resetErrorHistoryFilter() -> Bool {
        guard canResetErrorHistoryFilter else { return false }
        errorHistoryFilter = .all
        touch()
        return true
    }

    public var canResetErrorHistoryResultFilter: Bool {
        errorHistoryResultFilter != .all
    }

    @discardableResult
    public func resetErrorHistoryResultFilter() -> Bool {
        guard canResetErrorHistoryResultFilter else { return false }
        errorHistoryResultFilter = .all
        touch()
        return true
    }

    public var canClearErrorHistorySearch: Bool {
        isErrorHistorySearchActive
    }

    @discardableResult
    public func clearErrorHistorySearch() -> Bool {
        guard canClearErrorHistorySearch else { return false }
        errorHistorySearchText = ""
        touch()
        return true
    }

    public var canResetErrorHistoryView: Bool {
        canResetErrorHistoryFilter || canResetErrorHistoryResultFilter || canClearErrorHistorySearch || showsNewestErrorHistoryFirst
    }

    @discardableResult
    public func resetErrorHistoryView() -> Bool {
        guard canResetErrorHistoryView else { return false }
        errorHistoryFilter = .all
        errorHistoryResultFilter = .all
        errorHistorySearchText = ""
        showsNewestErrorHistoryFirst = false
        touch()
        return true
    }

    public var filteredErrorHistoryTrackIDs: [UUID] {
        let presentIDs = Set(library.map(\.id) + controller.queue.map(\.id))
        var seen = Set<UUID>()
        return visibleErrorHistory.compactMap { record in
            guard seen.insert(record.trackID).inserted else { return nil }
            guard presentIDs.contains(record.trackID) else { return nil }
            guard isFailedTrack(record.trackID) else { return nil }
            return record.trackID
        }
    }

    public var filteredErrorHistoryTrackCount: Int {
        filteredErrorHistoryTrackIDs.count
    }

    public var canRetryFilteredErrorHistoryTracks: Bool {
        filteredErrorHistoryTrackCount > 0
    }

    @discardableResult
    public func retryFilteredErrorHistoryTracks() -> Int {
        guard canRetryFilteredErrorHistoryTracks else { return 0 }
        let ids = filteredErrorHistoryTrackIDs
        var succeeded = 0
        for id in ids {
            if case .retrySucceeded = retryFailedTrack(id: id) {
                succeeded += 1
            }
        }
        return succeeded
    }

    public var canRemoveFilteredErrorHistoryTracks: Bool {
        filteredErrorHistoryTrackCount > 0
    }

    @discardableResult
    public func removeFilteredErrorHistoryTracks() -> Int {
        guard canRemoveFilteredErrorHistoryTracks else { return 0 }
        let ids = filteredErrorHistoryTrackIDs
        var removed = 0
        for id in ids where removeFailedTrack(id: id) {
            removed += 1
        }
        return removed
    }

    public var canClearFilteredErrorHistoryMarks: Bool {
        filteredErrorHistoryTrackCount > 0
    }

    @discardableResult
    public func clearFilteredErrorHistoryMarks() -> Int {
        guard canClearFilteredErrorHistoryMarks else { return 0 }
        let ids = filteredErrorHistoryTrackIDs
        var cleared = 0
        for id in ids where clearFailedMark(id: id) {
            cleared += 1
        }
        return cleared
    }

    public func dismissErrorBanner() {
        controller.dismissErrorBanner()
        touch()
    }

    public var canRemoveBannerFailedTrack: Bool {
        guard let error = controller.visibleError, isFailedTrack(error.trackID) else { return false }
        return library.contains(where: { $0.id == error.trackID }) || controller.queue.contains(where: { $0.id == error.trackID })
    }

    public var canShowFailedTracksFromBanner: Bool {
        isShowingErrorBanner && presentFailedTrackCount > 0
    }

    @discardableResult
    public func showFailedTracksFromBanner() -> Bool {
        guard canShowFailedTracksFromBanner else { return false }
        searchText = ""
        select(section: .failed)
        return true
    }

    public var canClearErrorHistoryFromFailedSection: Bool {
        selectedSection == .failed && hasErrorHistory
    }

    @discardableResult
    public func clearErrorHistoryFromFailedSection() -> Bool {
        guard canClearErrorHistoryFromFailedSection else { return false }
        clearErrorHistory()
        return true
    }

    public var canShowFailedTracksFromErrorHistory: Bool {
        presentFailedTrackCount > 0
    }

    @discardableResult
    public func showFailedTracksFromErrorHistory() -> Bool {
        guard canShowFailedTracksFromErrorHistory else { return false }
        searchText = ""
        select(section: .failed)
        return true
    }

    public var canClearBannerFailedMark: Bool {
        guard let error = controller.visibleError else { return false }
        return isFailedTrack(error.trackID)
    }

    @discardableResult
    public func clearBannerFailedMark() -> Bool {
        guard let error = controller.visibleError, canClearBannerFailedMark else { return false }
        return clearFailedMark(id: error.trackID)
    }

    @discardableResult
    public func removeBannerFailedTrack() -> Bool {
        guard let error = controller.visibleError, canRemoveBannerFailedTrack else { return false }
        let removed = removeFailedTrack(id: error.trackID)
        if removed {
            dismissErrorBanner()
        }
        return removed
    }

    public var hasErrorHistory: Bool { !controller.errorHistory.isEmpty }

    public var errorHistoryButtonTitle: String {
        let count = controller.errorHistory.count
        return count == 0 ? "Errors" : "Errors (\(count))"
    }

    public func errorHistoryLine(for record: PlaybackErrorRecord) -> String {
        "\(record.trackTitle) is \(record.kind.displayName), \(record.result.displayName)"
    }

    public var errorHistoryLines: [String] {
        orderedErrorHistory.map(errorHistoryLine(for:))
    }

    public var visibleErrorHistoryExportText: String {
        visibleErrorHistory.map(errorHistoryLine(for:)).joined(separator: "\n")
    }

    public var canCopyVisibleErrorHistory: Bool {
        !visibleErrorHistory.isEmpty
    }

    @Published public private(set) var errorHistoryCopyStatusText: String?

    private func recordErrorHistoryCopy(succeeded: Bool, count: Int, visible: Bool, csv: Bool) {
        if succeeded {
            let noun = count == 1 ? "playback error" : "playback errors"
            let scope = visible ? "visible " : ""
            let format = csv ? " as CSV" : ""
            errorHistoryCopyStatusText = "Copied \(count) \(scope)\(noun)\(format)"
        } else {
            errorHistoryCopyStatusText = "Could not copy playback errors"
        }
        touch()
    }

    @discardableResult
    public func copyVisibleErrorHistory(to pasteboard: NSPasteboard = .general) -> Bool {
        guard canCopyVisibleErrorHistory else { return false }
        pasteboard.clearContents()
        let copied = pasteboard.setString(visibleErrorHistoryExportText, forType: .string)
        recordErrorHistoryCopy(succeeded: copied, count: visibleErrorHistory.count, visible: true, csv: false)
        return copied
    }

    public var errorHistoryExportText: String {
        errorHistoryLines.joined(separator: "\n")
    }

    public var canCopyAllErrorHistory: Bool {
        !errorHistoryLines.isEmpty
    }

    @discardableResult
    public func copyAllErrorHistory(to pasteboard: NSPasteboard = .general) -> Bool {
        guard canCopyAllErrorHistory else { return false }
        pasteboard.clearContents()
        let copied = pasteboard.setString(errorHistoryExportText, forType: .string)
        recordErrorHistoryCopy(succeeded: copied, count: errorHistoryLines.count, visible: false, csv: false)
        return copied
    }

    @Published public private(set) var errorHistorySaveStatusText: String?

    private func recordErrorHistorySave(count: Int, visible: Bool, csv: Bool) {
        let noun = count == 1 ? "playback error" : "playback errors"
        let scope = visible ? "visible " : ""
        let format = csv ? " as CSV" : ""
        errorHistorySaveStatusText = "Saved \(count) \(scope)\(noun)\(format)"
        touch()
    }

    @Published public private(set) var errorHistorySaveFailed = false

    public var canSaveAllErrorHistory: Bool {
        canCopyAllErrorHistory
    }

    public var errorHistorySaveFailureText: String? {
        errorHistorySaveFailed ? "Could not save playback errors" : nil
    }

    @discardableResult
    public func saveAllErrorHistory(to url: URL) -> Bool {
        guard canSaveAllErrorHistory else { return false }
        do {
            let text = errorHistoryExportText.hasSuffix("\n") ? errorHistoryExportText : errorHistoryExportText + "\n"
            try text.write(to: url, atomically: true, encoding: .utf8)
            errorHistorySaveFailed = false
            recordErrorHistorySave(count: errorHistoryLines.count, visible: false, csv: false)
            return true
        } catch {
            errorHistorySaveFailed = true
            errorHistorySaveStatusText = nil
            return false
        }
    }

    public var canSaveVisibleErrorHistory: Bool {
        canCopyVisibleErrorHistory
    }

    @discardableResult
    public func saveVisibleErrorHistory(to url: URL) -> Bool {
        guard canSaveVisibleErrorHistory else { return false }
        do {
            let text = visibleErrorHistoryExportText.hasSuffix("\n") ? visibleErrorHistoryExportText : visibleErrorHistoryExportText + "\n"
            try text.write(to: url, atomically: true, encoding: .utf8)
            errorHistorySaveFailed = false
            recordErrorHistorySave(count: visibleErrorHistory.count, visible: true, csv: false)
            return true
        } catch {
            errorHistorySaveFailed = true
            errorHistorySaveStatusText = nil
            return false
        }
    }

    public var visibleErrorHistoryCSVText: String {
        csvText(for: visibleErrorHistory)
    }

    public var errorHistoryCSVText: String {
        csvText(for: orderedErrorHistory)
    }

    public var canSaveAllErrorHistoryCSV: Bool {
        !controller.errorHistory.isEmpty
    }

    @discardableResult
    public func saveAllErrorHistoryCSV(to url: URL) -> Bool {
        guard canSaveAllErrorHistoryCSV else { return false }
        do {
            try errorHistoryCSVText.write(to: url, atomically: true, encoding: .utf8)
            errorHistorySaveFailed = false
            recordErrorHistorySave(count: orderedErrorHistory.count, visible: false, csv: true)
            return true
        } catch {
            errorHistorySaveFailed = true
            errorHistorySaveStatusText = nil
            return false
        }
    }

    private func csvText(for records: [PlaybackErrorRecord]) -> String {
        let header = "title,reason,result"
        let rows = records.map { record in
            [record.trackTitle, record.kind.displayName, record.result.displayName]
                .map(csvField)
                .joined(separator: ",")
        }
        return ([header] + rows).joined(separator: "\n") + "\n"
    }

    public var canCopyAllErrorHistoryCSV: Bool {
        !controller.errorHistory.isEmpty
    }

    @discardableResult
    public func copyAllErrorHistoryCSV(to pasteboard: NSPasteboard = .general) -> Bool {
        guard canCopyAllErrorHistoryCSV else { return false }
        pasteboard.clearContents()
        let copied = pasteboard.setString(errorHistoryCSVText, forType: .string)
        recordErrorHistoryCopy(succeeded: copied, count: orderedErrorHistory.count, visible: false, csv: true)
        return copied
    }

    public var canCopyVisibleErrorHistoryCSV: Bool {
        !visibleErrorHistory.isEmpty
    }

    @discardableResult
    public func copyVisibleErrorHistoryCSV(to pasteboard: NSPasteboard = .general) -> Bool {
        guard canCopyVisibleErrorHistoryCSV else { return false }
        pasteboard.clearContents()
        let copied = pasteboard.setString(visibleErrorHistoryCSVText, forType: .string)
        recordErrorHistoryCopy(succeeded: copied, count: visibleErrorHistory.count, visible: true, csv: true)
        return copied
    }

    public var canSaveVisibleErrorHistoryCSV: Bool {
        !visibleErrorHistory.isEmpty
    }

    @discardableResult
    public func saveVisibleErrorHistoryCSV(to url: URL) -> Bool {
        guard canSaveVisibleErrorHistoryCSV else { return false }
        do {
            try visibleErrorHistoryCSVText.write(to: url, atomically: true, encoding: .utf8)
            errorHistorySaveFailed = false
            recordErrorHistorySave(count: visibleErrorHistory.count, visible: true, csv: true)
            return true
        } catch {
            errorHistorySaveFailed = true
            errorHistorySaveStatusText = nil
            return false
        }
    }

    private func csvField(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }

    public func clearErrorHistory() {
        controller.clearErrorHistory()
        errorHistorySaveFailed = false
        errorHistorySaveStatusText = nil
        errorHistoryCopyStatusText = nil
        showsNewestErrorHistoryFirst = false
        touch()
    }

    public var canRemoveAllFailedTracksFromBanner: Bool {
        isShowingErrorBanner && presentFailedTrackCount > 0
    }

    @discardableResult
    public func removeAllFailedTracksFromBanner() -> Int {
        guard canRemoveAllFailedTracksFromBanner else { return 0 }
        return removeAllFailedTracks()
    }

    public var canRetryAllFailedTracksFromBanner: Bool {
        isShowingErrorBanner && presentFailedTrackCount > 0
    }

    @discardableResult
    public func retryAllFailedTracksFromBanner() -> Int {
        guard canRetryAllFailedTracksFromBanner else { return 0 }
        return retryAllFailedTracks()
    }

    public var canClearAllFailedMarksFromBanner: Bool {
        isShowingErrorBanner && failedTrackCount > 0
    }

    @discardableResult
    public func clearAllFailedMarksFromBanner() -> Int {
        guard canClearAllFailedMarksFromBanner else { return 0 }
        return clearAllFailedMarks()
    }

    public var canClearAllFailedMarks: Bool {
        failedTrackCount > 0
    }

    @discardableResult
    public func clearAllFailedMarks() -> Int {
        guard canClearAllFailedMarks else { return 0 }
        let cleared = controller.clearFailedErrorHistory()
        if cleared > 0 {
            errorHistoryCopyStatusText = nil
            errorHistorySaveStatusText = nil
        }
        touch()
        return cleared
    }

    @discardableResult
    public func clearFailedMark(id: UUID) -> Bool {
        guard isFailedTrack(id) else { return false }
        let cleared = controller.clearErrorHistory(for: id)
        if cleared {
            errorHistoryCopyStatusText = nil
            errorHistorySaveStatusText = nil
        }
        touch()
        return cleared
    }

    public func isFailedTrack(_ trackID: UUID) -> Bool {
        guard let record = controller.errorHistory.last(where: { $0.trackID == trackID }) else { return false }
        return record.result != .retriedSuccessfully
    }

    public func failedTrackKind(for trackID: UUID) -> PlaybackErrorKind? {
        guard isFailedTrack(trackID) else { return nil }
        return controller.errorHistory.last(where: { $0.trackID == trackID })?.kind
    }

    public func matchesFailedTrackFilter(_ trackID: UUID) -> Bool {
        guard failedTrackFilter != .all else { return true }
        guard let kind = failedTrackKind(for: trackID) else { return false }
        return failedTrackFilter.matches(kind)
    }

    public func failedTrackReason(for trackID: UUID) -> String? {
        guard isFailedTrack(trackID) else { return nil }
        guard let record = controller.errorHistory.last(where: { $0.trackID == trackID }) else { return nil }
        return record.kind.displayName
    }

    public var failedTrackCount: Int {
        Set(controller.errorHistory.map(\.trackID)).filter(isFailedTrack).count
    }

    public var presentFailedTrackCount: Int {
        Set(library.map(\.id) + controller.queue.map(\.id)).filter(isFailedTrack).count
    }

    public var failedSectionTitle: String {
        let count = presentFailedTrackCount
        return count == 0 ? LibrarySection.failed.title : "Failed (\(count))"
    }

    public var automaticallySkipsFailedTracks: Bool {
        controller.errorRecoveryPolicy.automaticallySkipsToNextPlayableTrack
    }

    public var errorRecoveryPolicyMenuTitle: String {
        automaticallySkipsFailedTracks ? "Skip failed tracks" : "Stop on failed track"
    }

    public func setAutomaticallySkipsFailedTracks(_ enabled: Bool) {
        setErrorRecoveryPolicy(
            ErrorRecoveryPolicy(
                automaticallySkipsToNextPlayableTrack: enabled,
                consecutiveFailureLimit: controller.errorRecoveryPolicy.consecutiveFailureLimit
            )
        )
    }

    public var consecutiveFailureLimit: Int {
        controller.errorRecoveryPolicy.consecutiveFailureLimit
    }

    public static let consecutiveFailureLimitOptions = [1, 2, 3, 5, 10]

    public var consecutiveFailureLimitMenuOptions: [Int] {
        var options = Self.consecutiveFailureLimitOptions
        if !options.contains(consecutiveFailureLimit) {
            options.append(consecutiveFailureLimit)
            options.sort()
        }
        return options
    }

    public func setConsecutiveFailureLimit(_ limit: Int) {
        setErrorRecoveryPolicy(
            ErrorRecoveryPolicy(
                automaticallySkipsToNextPlayableTrack: controller.errorRecoveryPolicy.automaticallySkipsToNextPlayableTrack,
                consecutiveFailureLimit: PlaybackPreferences.normalizedConsecutiveFailureLimit(limit)
            )
        )
    }

    public func setErrorRecoveryPolicy(_ policy: ErrorRecoveryPolicy) {
        controller.errorRecoveryPolicy = ErrorRecoveryPolicy(
            automaticallySkipsToNextPlayableTrack: policy.automaticallySkipsToNextPlayableTrack,
            consecutiveFailureLimit: PlaybackPreferences.normalizedConsecutiveFailureLimit(policy.consecutiveFailureLimit)
        )
        persistPlaybackPreferences()
        touch()
    }

    @Published public private(set) var lastImportResult: ImportResult?
    @Published public internal(set) var isLibraryDropTargeted = false
    @Published public internal(set) var libraryDropSummaryText: String?
    @Published public internal(set) var libraryDropImportedTracks: [AudioTrack] = []

    @discardableResult
    public func importAudio(from urls: [URL], recursive: Bool = true) async -> ImportResult {
        let result = await AudioLibraryImporter.scan(urls, existing: library, recursive: recursive)
        for track in result.tracks where !library.contains(where: { $0.id == track.id }) {
            library.append(track)
        }
        lastImportResult = result
        if !result.tracks.isEmpty {
            persistLibrary()
        }
        touch()
        return result
    }

    @discardableResult
    public func importFolder(_ folder: URL, recursive: Bool = true) async -> ImportResult {
        if rememberSourceFolder(folder) {
            persistSourceFolders()
        }
        let result = await importAudio(from: [folder], recursive: recursive)
        recordImportedSourceFolderInWatchBaseline(folder, recursive: recursive)
        return result
    }

    public var missingLibraryTracks: [AudioTrack] {
        LibraryRefresh.missingTracks(in: library)
    }

    public var missingLibraryTrackCount: Int {
        missingLibraryTracks.count
    }

    @discardableResult
    public func pruneMissingLibraryTracks() -> [AudioTrack] {
        let removed = missingLibraryTracks
        guard !removed.isEmpty else { return [] }
        let removedIDs = Set(removed.map(\.id))
        library.removeAll { removedIDs.contains($0.id) }
        persistLibrary()
        dropFavoritesForTracksNoLongerPresent()
        dropPinnedTracksNoLongerPresent()
        dropTrackRatingsNoLongerPresent()
            dropTrackTagsNoLongerPresent()
        dropListeningHistoryForTracksNoLongerPresent()
        dropListeningStatusesForTracksNoLongerPresent()
        dropPlaylistTracksNoLongerPresent()
        dropEpisodeNotesForTracksNoLongerPresent()
        dropUserChaptersForTracksNoLongerPresent()
        dropSkippedChaptersForTracksNoLongerPresent()
        dropAudioClipsForTracksNoLongerPresent()
        dropHiddenTracksNoLongerPresent()
        dropListenLaterTracksNoLongerPresent()
        dropCustomTrackNamesNoLongerPresent()
        dropListeningRemindersForTracksNoLongerPresent()
        dropListeningJournalTracksNoLongerPresent()
        dropEpisodeLinksForTracksNoLongerPresent()
        dropEpisodeSpeedOverridesForTracksNoLongerPresent()
        dropFileHealthIgnoredTracksNoLongerPresent()
        dropCommandPaletteEntriesForTracksNoLongerPresent()
        touch()
        return removed
    }

    @discardableResult
    public func refreshLibrary(recursive: Bool = true) async -> LibraryRefreshResult {
        let result = await LibraryRefresh.refresh(
            library: library,
            sourceFolders: librarySourceFolders,
            recursive: recursive
        )
        library = result.library
        lastRefreshResult = result
        if !result.removed.isEmpty || !result.added.isEmpty {
            persistLibrary()
        }
        persistSourceFolders()
        dropFavoritesForTracksNoLongerPresent()
        dropPinnedTracksNoLongerPresent()
        dropTrackRatingsNoLongerPresent()
            dropTrackTagsNoLongerPresent()
        dropListeningHistoryForTracksNoLongerPresent()
        dropListeningStatusesForTracksNoLongerPresent()
        dropPlaylistTracksNoLongerPresent()
        dropEpisodeNotesForTracksNoLongerPresent()
        dropUserChaptersForTracksNoLongerPresent()
        dropSkippedChaptersForTracksNoLongerPresent()
        dropAudioClipsForTracksNoLongerPresent()
        dropHiddenTracksNoLongerPresent()
        dropListenLaterTracksNoLongerPresent()
        dropCustomTrackNamesNoLongerPresent()
        dropListeningRemindersForTracksNoLongerPresent()
        dropListeningJournalTracksNoLongerPresent()
        dropEpisodeLinksForTracksNoLongerPresent()
        dropEpisodeSpeedOverridesForTracksNoLongerPresent()
        dropFileHealthIgnoredTracksNoLongerPresent()
        dropCommandPaletteEntriesForTracksNoLongerPresent()
        touch()
        adoptCurrentSourceFolderSnapshotAsWatchBaseline()
        return result
    }

    public var sourceFolderItems: [SourceFolderItem] {
        librarySourceFolders.map { SourceFolderItem(url: $0, isPresent: Self.sourceFolderIsPresent($0)) }
    }

    public var missingSourceFolders: [URL] {
        librarySourceFolders.filter { !Self.sourceFolderIsPresent($0) }
    }

    public var missingSourceFolderCount: Int {
        missingSourceFolders.count
    }

    public var sourceFoldersSectionTitle: String {
        let missing = missingSourceFolderCount
        if missing == 0 {
            return "Source Folders"
        }
        return "Source Folders (\(missing) missing)"
    }

    public func isSourceFolderPresent(_ folder: URL) -> Bool {
        Self.sourceFolderIsPresent(folder)
    }

    @discardableResult
    public func removeMissingSourceFolders() -> [URL] {
        let missing = missingSourceFolders
        guard !missing.isEmpty else { return [] }
        let missingKeys = Set(missing.map { LibrarySourceFolders.normalizedKey($0) })
        librarySourceFolders.removeAll { missingKeys.contains(LibrarySourceFolders.normalizedKey($0)) }
        persistSourceFolders()
        touch()
        return missing
    }

    private static func sourceFolderIsPresent(_ folder: URL) -> Bool {
        var isDirectory: ObjCBool = false
        let exists = FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory)
        return exists && isDirectory.boolValue
    }

    public var libraryCorruptionBackupURL: URL? {
        libraryStore?.corruptionBackupURL
    }

    public func dismissLibraryRecoveryWarning() {
        isLibraryRecoveryWarningDismissed = true
        touch()
    }

    public var libraryRecoveryWarningText: String? {
        guard let backup = libraryCorruptionBackupURL else { return nil }
        return "Library file was damaged and backed up as \(backup.lastPathComponent)"
    }

    public var resumeCorruptionBackupURL: URL? {
        controller.resumeStore?.corruptionBackupURL
    }

    public var resumeRecoveryWarningText: String? {
        guard let backup = resumeCorruptionBackupURL else { return nil }
        return "Resume positions file was damaged and backed up as \(backup.lastPathComponent)"
    }

    public func dismissResumeRecoveryWarning() {
        isResumeRecoveryWarningDismissed = true
        touch()
    }

    public var preferencesCorruptionBackupURL: URL? {
        preferencesStore?.corruptionBackupURL
    }

    public var preferencesRecoveryWarningText: String? {
        guard let backup = preferencesCorruptionBackupURL else { return nil }
        return "Playback preferences file was damaged and backed up as \(backup.lastPathComponent)"
    }

    public func dismissPreferencesRecoveryWarning() {
        isPreferencesRecoveryWarningDismissed = true
        touch()
    }

    public var refreshSummaryText: String? {
        guard let result = lastRefreshResult else { return nil }
        return "Removed \(result.removed.count), added \(result.added.count)"
    }

    public func persistSourceFolders() {
        libraryStore?.saveSourceFolders(librarySourceFolders)
    }

    @discardableResult
    public func addLibrarySourceFolder(_ folder: URL) -> Bool {
        guard rememberSourceFolder(folder) else { return false }
        persistSourceFolders()
        touch()
        return true
    }

    @discardableResult
    public func removeLibrarySourceFolder(_ folder: URL) -> Bool {
        let key = LibrarySourceFolders.normalizedKey(folder)
        let before = librarySourceFolders.count
        librarySourceFolders.removeAll { LibrarySourceFolders.normalizedKey($0) == key }
        guard librarySourceFolders.count != before else { return false }
        persistSourceFolders()
        touch()
        return true
    }

    @discardableResult
    private func rememberSourceFolder(_ folder: URL) -> Bool {
        guard !LibrarySourceFolders.contains(librarySourceFolders, folder) else { return false }
        librarySourceFolders.append(folder)
        return true
    }

    public var importSummaryText: String? {
        guard let result = lastImportResult else { return nil }
        var parts = ["Imported \(result.tracks.count)"]
        if result.duplicateCount > 0 {
            parts.append("duplicates skipped \(result.duplicateCount)")
        }
        if !result.rejections.isEmpty {
            parts.append("rejected \(result.rejections.count)")
        }
        return parts.joined(separator: ", ")
    }

    public func clearImportSummary() {
        lastImportResult = nil
        touch()
    }

    @discardableResult
    public func enqueueImportedTracks() -> Int {
        guard let result = lastImportResult else { return 0 }
        var added = 0
        for track in result.tracks where controller.enqueue(track) {
            added += 1
        }
        touch()
        return added
    }

    public func refresh() {
        touch()
    }

    public func isFavorite(_ trackID: UUID) -> Bool {
        favoriteTrackIDs.contains(trackID)
    }

    public var favoriteTracks: [AudioTrack] {
        LibrarySection.favorites.tracks(
            library: library,
            queue: controller.queue,
            search: "",
            favoriteIDs: Set(favoriteTrackIDs)
        )
    }

    public var favoriteTrackCount: Int {
        favoriteTracks.count
    }

    public var favoritesSectionTitle: String {
        let count = favoriteTrackCount
        return count == 0 ? LibrarySection.favorites.title : "Favorites (\(count))"
    }

    public func favoriteToggleTitle(for trackID: UUID) -> String {
        isFavorite(trackID) ? "Remove from Favorites" : "Add to Favorites"
    }

    public var isCurrentTrackFavorite: Bool {
        guard let currentTrack else { return false }
        return isFavorite(currentTrack.id)
    }

    public var currentTrackFavoriteHelp: String {
        guard let currentTrack else { return "Favorite" }
        return isFavorite(currentTrack.id) ? "Remove current track from Favorites" : "Add current track to Favorites"
    }

    @discardableResult
    public func toggleCurrentTrackFavorite() -> Bool {
        guard let currentTrack else { return false }
        return toggleFavorite(trackID: currentTrack.id)
    }

    @discardableResult
    public func toggleFavorite(trackID: UUID) -> Bool {
        setFavorite(!isFavorite(trackID), trackID: trackID)
    }

    @discardableResult
    public func setFavorite(_ isFavorite: Bool, trackID: UUID) -> Bool {
        guard isKnownTrack(trackID) else { return false }
        let alreadyFavorite = favoriteTrackIDs.contains(trackID)
        guard alreadyFavorite != isFavorite else { return false }
        if isFavorite {
            favoriteTrackIDs.append(trackID)
        } else {
            favoriteTrackIDs.removeAll { $0 == trackID }
        }
        persistFavorites()
        touch()
        return true
    }

    @discardableResult
    public func clearFavorites() -> Int {
        let removed = favoriteTrackIDs.count
        guard removed > 0 else { return 0 }
        favoriteTrackIDs = []
        persistFavorites()
        touch()
        return removed
    }

    public var canClearFavorites: Bool {
        !favoriteTrackIDs.isEmpty
    }

    public var emptyTrackListText: String {
        if isHiddenTracksSelected, visibleTracks.isEmpty {
            return hiddenTracksEmptyText
        }
        if isListenLaterSelected, visibleTracks.isEmpty {
            return listenLaterEmptyText
        }
        if isRenamedTracksSelected, visibleTracks.isEmpty {
            return renamedTracksEmptyText
        }
        if !searchText.isEmpty || isFailedTrackFilterActive {
            return "No matches"
        }
        if showsOnlyTracksWithNotes {
            return "No tracks with notes"
        }
        if libraryDurationFilter.isActive, !tracksMatchingFiltersExceptDuration.isEmpty {
            return "No tracks in this length range"
        }
        if libraryRatingFilter.isActive, visibleTracks.isEmpty {
            return "No tracks match \(libraryRatingFilter.title)"
        }
        if let colorLabelEmpty = libraryColorLabelFilterEmptyText {
            return colorLabelEmpty
        }
        if let tagName = selectedTrackTagName, visibleTracks.isEmpty {
            return "No tracks tagged \(tagName)"
        }
        if let smartPlaylist = selectedSmartPlaylist, visibleTracks.isEmpty {
            return "No tracks match \(smartPlaylist.name)"
        }
        if let playlist = selectedUserPlaylist, playlist.trackIDs.isEmpty, listeningStatusFilter == .all {
            return "This playlist is empty"
        }
        if listeningStatusFilter != .all, !tracksBeforeListeningStatusFilter.isEmpty {
            return "No \(listeningStatusFilter.title.lowercased()) tracks"
        }
        if selectedSection == .unplayed {
            return "No unplayed tracks"
        }
        if selectedSection == .inProgress {
            return "No tracks in progress"
        }
        if selectedSection == .favorites {
            return "No favorites yet"
        }
        if selectedSection == .recentlyPlayed {
            return "Nothing played yet"
        }
        return "No tracks"
    }

    private func isKnownTrack(_ trackID: UUID) -> Bool {
        library.contains { $0.id == trackID } || controller.queue.contains { $0.id == trackID }
    }

    private func persistFavorites() {
        libraryStore?.saveFavoriteTrackIDs(favoriteTrackIDs)
    }

    public func isPinned(_ trackID: UUID) -> Bool {
        pinnedTrackIDs.contains(trackID)
    }

    public func pinToggleTitle(for trackID: UUID) -> String {
        isPinned(trackID) ? "Unpin from Top" : "Pin to Top"
    }

    public var pinnedTrackCount: Int {
        let present = Set(library.map(\.id) + controller.queue.map(\.id))
        return pinnedTrackIDs.filter { present.contains($0) }.count
    }

    public var visiblePinnedTrackCount: Int {
        guard isPinningAvailable else { return 0 }
        return visibleTracks.filter { pinnedTrackIDs.contains($0.id) }.count
    }

    public var pinnedTracksSummaryText: String {
        let count = visiblePinnedTrackCount
        return count == 1 ? "1 pinned track at the top" : "\(count) pinned tracks at the top"
    }

    public var showsPinnedTracksSummary: Bool {
        visiblePinnedTrackCount > 0
    }

    public var canUnpinAllTracks: Bool {
        !pinnedTrackIDs.isEmpty
    }

    public var unpinAllTracksButtonTitle: String {
        pinnedTrackIDs.count == 1 ? "Unpin" : "Unpin All"
    }

    @discardableResult
    public func setPinned(_ pinned: Bool, trackID: UUID) -> Bool {
        guard isKnownTrack(trackID) else { return false }
        guard isPinned(trackID) != pinned else { return false }
        if pinned {
            pinnedTrackIDs = PinnedTrackIDs.pinning(trackID, in: pinnedTrackIDs)
        } else {
            pinnedTrackIDs = PinnedTrackIDs.unpinning(trackID, in: pinnedTrackIDs)
        }
        persistPinnedTracks()
        touch()
        return true
    }

    @discardableResult
    public func togglePinned(trackID: UUID) -> Bool {
        setPinned(!isPinned(trackID), trackID: trackID)
    }

    @discardableResult
    public func unpinAllTracks() -> Int {
        let removed = pinnedTrackIDs.count
        guard removed > 0 else { return 0 }
        pinnedTrackIDs = []
        persistPinnedTracks()
        touch()
        return removed
    }

    private func persistPinnedTracks() {
        libraryStore?.savePinnedTrackIDs(pinnedTrackIDs)
    }

    private func dropPinnedTracksNoLongerPresent() {
        let present = Set(library.map(\.id) + controller.queue.map(\.id))
        let kept = pinnedTrackIDs.filter { present.contains($0) }
        guard kept.count != pinnedTrackIDs.count else { return }
        pinnedTrackIDs = kept
        persistPinnedTracks()
    }

    private func dropFavoritesForTracksNoLongerPresent() {
        let present = Set(library.map(\.id) + controller.queue.map(\.id))
        let kept = favoriteTrackIDs.filter { present.contains($0) }
        guard kept.count != favoriteTrackIDs.count else { return }
        favoriteTrackIDs = kept
        persistFavorites()
    }

    public var recentlyPlayedTracks: [AudioTrack] {
        var known: [UUID: AudioTrack] = [:]
        for track in library + controller.queue where known[track.id] == nil {
            known[track.id] = track
        }
        return listeningHistory.compactMap { known[$0.trackID] }
    }

    public var recentlyPlayedTrackCount: Int {
        recentlyPlayedTracks.count
    }

    public var recentlyPlayedSectionTitle: String {
        let count = recentlyPlayedTrackCount
        return count == 0 ? LibrarySection.recentlyPlayed.title : "Recently Played (\(count))"
    }

    public func listeningHistoryEntry(for trackID: UUID) -> ListeningHistoryEntry? {
        listeningHistory.first { $0.trackID == trackID }
    }

    public func playCount(for trackID: UUID) -> Int {
        listeningHistoryEntry(for: trackID)?.playCount ?? 0
    }

    public func listeningDetailText(for trackID: UUID) -> String? {
        guard selectedSection == .recentlyPlayed, let entry = listeningHistoryEntry(for: trackID) else { return nil }
        return ListeningHistoryFormatting.detailText(playCount: entry.playCount, lastPlayedAt: entry.lastPlayedAt, now: currentDate())
    }

    public var mostRecentlyPlayedTrack: AudioTrack? {
        recentlyPlayedTracks.first
    }

    public var canClearListeningHistory: Bool {
        !listeningHistory.isEmpty
    }

    public func isInListeningHistory(_ trackID: UUID) -> Bool {
        listeningHistory.contains { $0.trackID == trackID }
    }

    @discardableResult
    public func removeFromListeningHistory(trackID: UUID) -> Bool {
        guard isInListeningHistory(trackID) else { return false }
        listeningHistory = ListeningHistory.removing(trackID: trackID, from: listeningHistory)
        persistListeningHistory()
        touch()
        return true
    }

    @discardableResult
    public func clearListeningHistory() -> Int {
        let removed = listeningHistory.count
        guard removed > 0 else { return 0 }
        listeningHistory = []
        persistListeningHistory()
        touch()
        return removed
    }

    @discardableResult
    public func playMostRecentlyPlayedTrack() -> Bool {
        guard let track = mostRecentlyPlayedTrack else { return false }
        return playFromLibrary(trackID: track.id)
    }

    public func listeningStatus(for trackID: UUID) -> ListeningStatus {
        ListeningStatusLog.status(of: trackID, in: listeningStatuses)
    }

    public func listeningStatusBadgeText(for trackID: UUID) -> String? {
        let status = listeningStatus(for: trackID)
        guard status == .inProgress else {
            return ListeningStatusFormatting.badgeText(for: status, remaining: nil)
        }
        return ListeningStatusFormatting.badgeText(for: status, remaining: remainingListeningTime(for: trackID))
    }

    public func listeningStatusBadgeSystemImage(for trackID: UUID) -> String? {
        let status = listeningStatus(for: trackID)
        return status == .unplayed ? nil : status.badgeSystemImage
    }

    private func remainingListeningTime(for trackID: UUID) -> TimeInterval? {
        if controller.currentTrack?.id == trackID, controller.duration > 0 {
            return controller.duration - controller.currentTime
        }
        guard let track = (library + controller.queue).first(where: { $0.id == trackID }),
              track.duration > 0,
              let position = controller.resumeStore?.position(for: trackID) else { return nil }
        return track.duration - position
    }

    public func listeningStatusCount(_ status: ListeningStatus) -> Int {
        libraryAndQueueOnlyTracks.filter { listeningStatus(for: $0.id) == status }.count
    }

    public var unplayedSectionTitle: String {
        let count = listeningStatusCount(.unplayed)
        return count == 0 ? LibrarySection.unplayed.title : "Unplayed (\(count))"
    }

    public var inProgressSectionTitle: String {
        let count = listeningStatusCount(.inProgress)
        return count == 0 ? LibrarySection.inProgress.title : "In Progress (\(count))"
    }

    public func listeningStatusFilterTitle(_ filter: ListeningStatusFilter) -> String {
        guard filter != .all else { return "All" }
        let status: ListeningStatus
        switch filter {
        case .all: return "All"
        case .unplayed: status = .unplayed
        case .inProgress: status = .inProgress
        case .played: status = .played
        }
        let count = tracksBeforeListeningStatusFilter.filter { listeningStatus(for: $0.id) == status }.count
        return "\(filter.title) (\(count))"
    }

    public var isListeningStatusFilterActive: Bool {
        listeningStatusFilter != .all
    }

    @discardableResult
    public func resetListeningStatusFilter() -> Bool {
        guard isListeningStatusFilterActive else { return false }
        listeningStatusFilter = .all
        return true
    }

    public func canMarkPlayed(trackID: UUID) -> Bool {
        isKnownTrack(trackID) && listeningStatus(for: trackID) != .played
    }

    public func canMarkUnplayed(trackID: UUID) -> Bool {
        isKnownTrack(trackID) && listeningStatus(for: trackID) != .unplayed
    }

    @discardableResult
    public func markPlayed(trackID: UUID) -> Bool {
        guard canMarkPlayed(trackID: trackID) else { return false }
        setListeningStatus(.played, for: trackID)
        discardResumePosition(for: trackID)
        touch()
        return true
    }

    @discardableResult
    public func markUnplayed(trackID: UUID) -> Bool {
        guard canMarkUnplayed(trackID: trackID) else { return false }
        setListeningStatus(.unplayed, for: trackID)
        discardResumePosition(for: trackID)
        touch()
        return true
    }

    public var visibleUnplayedTrackCount: Int {
        visibleTracks.filter { listeningStatus(for: $0.id) == .unplayed }.count
    }

    public var canMarkVisibleTracksPlayed: Bool {
        visibleTracks.contains { listeningStatus(for: $0.id) != .played }
    }

    @discardableResult
    public func markVisibleTracksPlayed() -> Int {
        let targets = visibleTracks.map(\.id).filter { listeningStatus(for: $0) != .played }
        guard !targets.isEmpty else { return 0 }
        for id in targets {
            setListeningStatus(.played, for: id)
            discardResumePosition(for: id)
        }
        touch()
        return targets.count
    }

    private func setListeningStatus(_ status: ListeningStatus, for trackID: UUID) {
        listeningStatuses = ListeningStatusLog.setting(status, for: trackID, in: listeningStatuses)
        persistListeningStatuses()
    }

    func applyListeningStatusKeepingResumePosition(_ status: ListeningStatus, for trackID: UUID) {
        setListeningStatus(status, for: trackID)
    }

    private func discardResumePosition(for trackID: UUID) {
        controller.resumeStore?.remove(trackID: trackID)
        trackIDsWithDiscardedResumePosition.insert(trackID)
    }

    private func dropDiscardedResumePositions() {
        guard let resumeStore = controller.resumeStore else { return }
        let present = Set(library.map(\.id) + controller.queue.map(\.id))
        trackIDsWithDiscardedResumePosition.formIntersection(present)
        for trackID in trackIDsWithDiscardedResumePosition {
            resumeStore.remove(trackID: trackID)
        }
    }

    private func persistListeningStatuses() {
        libraryStore?.saveListeningStatuses(listeningStatuses)
    }

    private func recordFinishedTracksIfNeeded() {
        deliverFinishNotificationForNewFinishIfNeeded()
        guard controller.finishedPlaybackCount != observedFinishedPlaybackCount else { return }
        observedFinishedPlaybackCount = controller.finishedPlaybackCount
        guard let finished = controller.lastFinishedTrackID else { return }
        guard listeningStatus(for: finished) != .played else { return }
        setListeningStatus(.played, for: finished)
        revision += 1
    }

    private func deliverFinishNotificationForNewFinishIfNeeded() {
        guard controller.finishedPlaybackCount != observedFinishNotificationCount else { return }
        observedFinishNotificationCount = controller.finishedPlaybackCount
        guard let finished = controller.lastFinishedTrackID else { return }
        deliverFinishNotificationIfNeeded(for: finished)
    }

    private func dropListeningStatusesForTracksNoLongerPresent() {
        let present = Set(library.map(\.id) + controller.queue.map(\.id))
        let kept = ListeningStatusLog.keeping(trackIDs: present, in: listeningStatuses)
        guard kept != listeningStatuses else { return }
        listeningStatuses = kept
        persistListeningStatuses()
    }

    private func recordListeningPlay(trackID: UUID) {
        let started = ListeningStatusLog.markingStarted(trackID, in: listeningStatuses)
        if started != listeningStatuses {
            listeningStatuses = started
            persistListeningStatuses()
        }
        trackIDsWithDiscardedResumePosition.remove(trackID)
        activeListeningTrackID = trackID
        listeningSessionStopCount = controller.playbackStopCount
        listeningHistory = ListeningHistory.recordingPlay(of: trackID, at: currentDate(), in: listeningHistory)
        persistListeningHistory()
    }

    private func endListeningSessionIfPlaybackStopped() {
        guard activeListeningTrackID != nil else { return }
        guard controller.playbackStopCount != listeningSessionStopCount else { return }
        activeListeningTrackID = nil
        listeningSessionStopCount = controller.playbackStopCount
    }

    private func recordListeningStartIfNeeded() {
        endListeningSessionIfPlaybackStopped()
        guard controller.isPlaying, let track = controller.currentTrack else { return }
        guard activeListeningTrackID != track.id else { return }
        recordListeningPlay(trackID: track.id)
    }

    private func persistListeningHistory() {
        libraryStore?.saveListeningHistory(listeningHistory)
    }

    private func dropListeningHistoryForTracksNoLongerPresent() {
        let present = Set(library.map(\.id) + controller.queue.map(\.id))
        let kept = ListeningHistory.keeping(trackIDs: present, in: listeningHistory)
        guard kept != listeningHistory else { return }
        listeningHistory = kept
        persistListeningHistory()
    }

    private func recordListeningTimeIfPlaying(_ elapsed: TimeInterval, wasPlaying: Bool) {
        guard wasPlaying, controller.isPlaying, elapsed.isFinite, elapsed > 0 else { return }
        guard let track = controller.currentTrack else { return }
        listeningStatistics = ListeningStatisticsLog.addingListeningTime(
            elapsed,
            on: currentDate(),
            showKey: ShowIdentity.key(for: track),
            showName: ShowIdentity.name(for: track),
            to: listeningStatistics,
            calendar: statisticsCalendar
        )
        weeklyStudyPlan.recordPlayback(track: track, seconds: elapsed, date: currentDate(), calendar: statisticsCalendar)
        unsavedListeningSeconds += elapsed
        if unsavedListeningSeconds >= Self.statisticsSaveInterval {
            persistListeningStatistics()
        }
    }

    private func recordStatisticsCompletionsIfNeeded() {
        let finished = controller.finishedPlaybackCount
        guard finished != observedStatisticsFinishedCount else { return }
        let delta = finished - observedStatisticsFinishedCount
        observedStatisticsFinishedCount = finished
        guard delta > 0, let trackID = controller.lastFinishedTrackID else { return }
        let track = (library + controller.queue).first { $0.id == trackID }
        for _ in 0..<delta {
            listeningStatistics = ListeningStatisticsLog.recordingCompletion(
                of: trackID,
                on: currentDate(),
                showKey: track.flatMap { ShowIdentity.key(for: $0) },
                showName: track.flatMap { ShowIdentity.name(for: $0) },
                in: listeningStatistics,
                calendar: statisticsCalendar
            )
        }
        if let track {
            weeklyStudyPlan.recordPlayback(track: track, seconds: 0, completed: min(delta, 100), date: currentDate(), calendar: statisticsCalendar)
        }
        persistListeningStatistics()
    }

    private func persistListeningStatistics() {
        unsavedListeningSeconds = 0
        libraryStore?.saveListeningStatistics(listeningStatistics)
    }

    public func flushListeningStatistics() {
        if weeklyStudyPlan.hasUnsavedPlayback {
            _ = weeklyStudyPlan.flush()
        }
        guard unsavedListeningSeconds > 0 else { return }
        persistListeningStatistics()
    }

    public var totalListenedSeconds: TimeInterval {
        ListeningStatisticsLog.totalListenedSeconds(in: listeningStatistics)
    }

    public var totalListenedText: String {
        ListeningStatisticsFormatting.durationText(totalListenedSeconds)
    }

    public var listenedTodaySeconds: TimeInterval {
        ListeningStatisticsLog.listenedSeconds(on: currentDate(), in: listeningStatistics, calendar: statisticsCalendar)
    }

    public var listenedTodayText: String {
        ListeningStatisticsFormatting.durationText(listenedTodaySeconds)
    }

    public var listenedLastSevenDaysSeconds: TimeInterval {
        ListeningStatisticsLog.listenedSeconds(inLast: 7, endingOn: currentDate(), in: listeningStatistics, calendar: statisticsCalendar)
    }

    public var listenedLastSevenDaysText: String {
        ListeningStatisticsFormatting.durationText(listenedLastSevenDaysSeconds)
    }

    public var completedEpisodeCount: Int {
        ListeningStatisticsLog.totalCompletedCount(in: listeningStatistics)
    }

    public var completedEpisodeText: String {
        ListeningStatisticsFormatting.completedText(completedEpisodeCount)
    }

    public var uniqueCompletedTrackCount: Int {
        listeningStatistics.completedTrackIDs.count
    }

    public var activeListeningDayCount: Int {
        ListeningStatisticsLog.activeDayCount(in: listeningStatistics)
    }

    public var currentListeningStreak: Int {
        ListeningStatisticsLog.currentStreak(endingOn: currentDate(), in: listeningStatistics, calendar: statisticsCalendar)
    }

    public var currentListeningStreakText: String {
        ListeningStatisticsFormatting.streakText(currentListeningStreak)
    }

    public var longestListeningStreak: Int {
        ListeningStatisticsLog.longestStreak(in: listeningStatistics, calendar: statisticsCalendar)
    }

    public var longestListeningStreakText: String {
        ListeningStatisticsFormatting.streakText(longestListeningStreak)
    }

    public var lastSevenDaysListening: [DailyListeningRecord] {
        ListeningStatisticsLog.recentDays(count: 7, endingOn: currentDate(), in: listeningStatistics, calendar: statisticsCalendar)
    }

    public var lastSevenDaysPeakSeconds: TimeInterval {
        lastSevenDaysListening.map(\.listenedSeconds).max() ?? 0
    }

    public func lastSevenDaysFraction(for record: DailyListeningRecord) -> Double {
        let peak = lastSevenDaysPeakSeconds
        guard peak > 0 else { return 0 }
        return min(1, max(0, record.listenedSeconds / peak))
    }

    public func weekdayLabel(for record: DailyListeningRecord) -> String {
        ListeningStatisticsFormatting.weekdayLabel(forDayKey: record.day, calendar: statisticsCalendar)
    }

    public var topListenedShows: [ShowListeningRecord] {
        ListeningStatisticsLog.topShows(limit: 5, in: listeningStatistics)
    }

    public func showListeningDetailText(for show: ShowListeningRecord) -> String {
        "\(ListeningStatisticsFormatting.durationText(show.listenedSeconds)), \(ListeningStatisticsFormatting.completedText(show.completedCount)) finished"
    }

    public var hasListeningStatistics: Bool {
        !listeningStatistics.isEmpty
    }

    public var listeningStatisticsEmptyText: String? {
        hasListeningStatistics ? nil : "Play something to start tracking your listening"
    }

    public var canClearListeningStatistics: Bool {
        hasListeningStatistics
    }

    @discardableResult
    public func clearListeningStatistics() -> Bool {
        guard hasListeningStatistics else { return false }
        listeningStatistics = .empty
        persistListeningStatistics()
        revision += 1
        return true
    }

    public var listeningStatisticsSummaryText: String {
        "\(totalListenedText) listened, \(completedEpisodeText) finished, \(currentListeningStreakText) streak"
    }


    public var selectedUserPlaylist: UserPlaylist? {
        guard let selectedPlaylistID else { return nil }
        return userPlaylists.first { $0.id == selectedPlaylistID }
    }

    public var trackListNavigationTitle: String {
        if let tagName = selectedTrackTagName { return tagName }
        if let smartPlaylist = selectedSmartPlaylist { return smartPlaylist.name }
        if let savedSearch = selectedSavedLibrarySearch { return savedSearch.name }
        if isHiddenTracksSelected { return "Hidden Tracks" }
        if isListenLaterSelected { return "Listen Later" }
        if isRenamedTracksSelected { return "Renamed Tracks" }
        return selectedUserPlaylist?.name ?? selectedSection.title
    }

    public func userPlaylist(id: UUID) -> UserPlaylist? {
        userPlaylists.first { $0.id == id }
    }

    public func userPlaylistTracks(_ playlist: UserPlaylist) -> [AudioTrack] {
        var known: [UUID: AudioTrack] = [:]
        for track in library + controller.queue where known[track.id] == nil {
            known[track.id] = track
        }
        return playlist.trackIDs.compactMap { known[$0] }
    }

    public func userPlaylistSidebarTitle(_ playlist: UserPlaylist) -> String {
        "\(playlist.name) (\(userPlaylistTracks(playlist).count))"
    }

    public func userPlaylistContains(trackID: UUID, playlistID: UUID) -> Bool {
        userPlaylist(id: playlistID)?.trackIDs.contains(trackID) ?? false
    }

    @discardableResult
    public func selectUserPlaylist(id: UUID) -> Bool {
        guard userPlaylist(id: id) != nil else { return false }
        selectedPlaylistID = id
        selectedTrackTagKey = nil
        selectedSmartPlaylistID = nil
        podcastFeedSelection = nil
        selectedSavedLibrarySearchID = nil
        isAudioClipLibrarySelected = false
        isHiddenTracksSelected = false
        isListenLaterSelected = false
        isRenamedTracksSelected = false
        isListeningRemindersSelected = false
        isEpisodeLinksSelected = false
        isListeningProfilesSelected = false
        isTimeBudgetsSelected = false
        touch()
        return true
    }

    @discardableResult
    public func createUserPlaylist(named name: String, adding trackID: UUID? = nil) -> UUID? {
        guard let normalized = UserPlaylist.normalizedName(name) else { return nil }
        guard !UserPlaylistCollection.containsName(normalized, in: userPlaylists) else { return nil }
        if let trackID, !isKnownTrack(trackID) { return nil }
        let playlist = UserPlaylist(name: normalized, trackIDs: trackID.map { [$0] } ?? [])
        userPlaylists.append(playlist)
        persistUserPlaylists()
        touch()
        return playlist.id
    }

    public func canUseUserPlaylistName(_ name: String, excluding playlistID: UUID? = nil) -> Bool {
        guard UserPlaylist.normalizedName(name) != nil else { return false }
        return !UserPlaylistCollection.containsName(name, in: userPlaylists, excluding: playlistID)
    }

    @discardableResult
    public func renameUserPlaylist(id: UUID, to name: String) -> Bool {
        guard let index = userPlaylists.firstIndex(where: { $0.id == id }) else { return false }
        guard let normalized = UserPlaylist.normalizedName(name) else { return false }
        guard !UserPlaylistCollection.containsName(normalized, in: userPlaylists, excluding: id) else { return false }
        guard userPlaylists[index].name != normalized else { return false }
        userPlaylists[index].name = normalized
        persistUserPlaylists()
        touch()
        return true
    }

    @discardableResult
    public func deleteUserPlaylist(id: UUID) -> Bool {
        guard userPlaylists.contains(where: { $0.id == id }) else { return false }
        userPlaylists.removeAll { $0.id == id }
        if selectedPlaylistID == id {
            selectedPlaylistID = nil
        }
        persistUserPlaylists()
        touch()
        return true
    }

    @discardableResult
    public func addTrack(_ trackID: UUID, toUserPlaylist playlistID: UUID) -> Bool {
        guard isKnownTrack(trackID) else { return false }
        guard let index = userPlaylists.firstIndex(where: { $0.id == playlistID }) else { return false }
        guard !userPlaylists[index].trackIDs.contains(trackID) else { return false }
        userPlaylists[index].trackIDs.append(trackID)
        persistUserPlaylists()
        touch()
        return true
    }

    @discardableResult
    public func removeTrack(_ trackID: UUID, fromUserPlaylist playlistID: UUID) -> Bool {
        guard let index = userPlaylists.firstIndex(where: { $0.id == playlistID }) else { return false }
        guard userPlaylists[index].trackIDs.contains(trackID) else { return false }
        userPlaylists[index].trackIDs.removeAll { $0 == trackID }
        persistUserPlaylists()
        touch()
        return true
    }

    public func canMoveTrack(_ trackID: UUID, inUserPlaylist playlistID: UUID, direction: UserPlaylistMoveDirection) -> Bool {
        guard let playlist = userPlaylist(id: playlistID) else { return false }
        return UserPlaylistCollection.moving(trackID, direction, in: playlist.trackIDs) != nil
    }

    @discardableResult
    public func moveTrack(_ trackID: UUID, inUserPlaylist playlistID: UUID, direction: UserPlaylistMoveDirection) -> Bool {
        guard let index = userPlaylists.firstIndex(where: { $0.id == playlistID }) else { return false }
        guard let moved = UserPlaylistCollection.moving(trackID, direction, in: userPlaylists[index].trackIDs) else { return false }
        userPlaylists[index].trackIDs = moved
        persistUserPlaylists()
        touch()
        return true
    }

    @discardableResult
    public func addUserPlaylistToQueue(_ playlistID: UUID) -> Int {
        guard let playlist = userPlaylist(id: playlistID) else { return 0 }
        var added = 0
        for track in userPlaylistTracks(playlist) where controller.enqueue(track) {
            added += 1
        }
        touch()
        return added
    }

    @discardableResult
    public func playUserPlaylist(_ playlistID: UUID) -> Bool {
        guard let playlist = userPlaylist(id: playlistID) else { return false }
        let tracks = userPlaylistTracks(playlist)
        for track in tracks {
            controller.enqueue(track)
        }
        for track in tracks where playFromLibrary(trackID: track.id) {
            return true
        }
        return false
    }

    private func persistUserPlaylists() {
        libraryStore?.saveUserPlaylists(userPlaylists)
    }

    private func dropPlaylistTracksNoLongerPresent() {
        let present = Set(library.map(\.id) + controller.queue.map(\.id))
        let kept = UserPlaylistCollection.droppingTracks(notIn: present, from: userPlaylists)
        guard kept != userPlaylists else { return }
        userPlaylists = kept
        persistUserPlaylists()
    }

    func touch() {
        releaseChangedRegisteredAudioTools()
        if let activeAudioToolDriver {
            activeAudioToolDriver.releaseIfPlayerChanged()
        }
        reconcileMiniPlayerTranscriptEpisode()
        reconcileMiniPlayerBookmarkEdit()
        reconcileMiniPlayerTranscriptSave()
        reconcileFollowedShowInbox()
        loadEmbeddedChaptersForCurrentTrackIfNeeded()
        applyRememberedShowSpeedIfTrackChanged()
        applyRememberedShowSilenceIfTrackChanged()
        applyRememberedShowSkipIntervalsIfTrackChanged()
        applyRememberedShowVolumeIfTrackChanged()
        applyShowTrimForCurrentTrack()
        if chapterAudioProfileSyncEnabled {
            chapterPlaylists.audioProfiles.synchronize()
        }
        recordListeningStartIfNeeded()
        recordFinishedTracksIfNeeded()
        continuePlaybackAfterFinishIfNeeded()
        continueShowAutoplayIfNeeded()
        holdNextTrackForGapIfNeeded()
        refreshKeepAwake(elapsed: 0)
        recordStatisticsCompletionsIfNeeded()
        if !controller.isPlaying, unsavedListeningSeconds > 0 {
            persistListeningStatistics()
        }
        dropDiscardedResumePositions()
        dropPlayedThresholdHistoryForTracksNoLongerPresent()
        pruneLibraryBulkSelection()
        syncNowPlaying()
        syncAmbientSoundPlaybackState()
        syncDockBadge()
        reconcileSpeedBoostWhileHeld()
        reconcileMiniPlayerTranscriptEpisode()
        revision += 1
    }
}

public enum TimeFormatting {
    public static func clock(_ time: TimeInterval) -> String {
        guard time.isFinite, time > 0 else { return "0:00" }
        let total = Int(time.rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }

    public static func rateLabel(_ rate: PlaybackRate) -> String {
        let value = rate.value
        if value == value.rounded() {
            return String(format: "%.1fx", value)
        }
        return String(format: "%gx", value)
    }
}

public enum SilenceThresholdOption {
    public static let presets: [Double] = [-60, -50, -45, -40, -35, -30, -25, -20]

    public static func label(for dBFS: Double) -> String {
        let rounded = (dBFS * 10).rounded() / 10
        if rounded == rounded.rounded() {
            return "\(Int(rounded)) dB"
        }
        return String(format: "%.1f dB", rounded)
    }

    public static func options(including current: Double) -> [Double] {
        guard current.isFinite, !presets.contains(current) else { return presets }
        return (presets + [current]).sorted()
    }
}

public enum SleepTimerInputResult: Equatable, Sendable {
    case valid(Double)
    case invalid(String)
}

public enum SleepTimerInput {
    public static let minimumMinutes = 1.0
    public static let maximumMinutes = 720.0
    public static let extensionMinutes: [Double] = [5, 15]
    public static let rangeMessage = "Enter minutes from 1 to 720"

    public static func validate(_ text: String) -> SleepTimerInputResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .invalid("Enter minutes") }
        guard let minutes = Double(trimmed), minutes.isFinite else { return .invalid("Enter a number of minutes") }
        guard minutes >= minimumMinutes, minutes <= maximumMinutes else { return .invalid(rangeMessage) }
        return .valid(minutes)
    }
}
