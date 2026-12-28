import Combine
import Foundation
import AudioPlayerCore

private struct ChapterPlaylistOrigin {
    let track: AudioTrack
    let position: TimeInterval
    let rate: Float
}

@MainActor
public final class ChapterPlaylistModel: ObservableObject {
    @Published public private(set) var saved = ChapterPlaylistState()
    @Published public private(set) var activePlaylistID: UUID?
    @Published public private(set) var activeEntryID: UUID?
    @Published public private(set) var isWaiting = false
    @Published public private(set) var warnings: [String] = []
    @Published public internal(set) var errorText: String?
    @Published public internal(set) var statusText: String?
    @Published public private(set) var loadFailed = false
    @Published public private(set) var isLoadingChapters = false
    @Published public private(set) var catalogRevision = 0
    @Published public private(set) var canReturnToOrigin = false
    @Published private var undoStack: [ChapterPlaylistState] = []

    public private(set) lazy var pendingAlerts: PendingChapterAlertsModel = {
        let alerts = PendingChapterAlertsModel()
        alerts.connect(playlists: self)
        return alerts
    }()

    public private(set) lazy var notebook = ChapterNotebookModel()
    public private(set) lazy var insights = ChapterInsightsModel()
    public private(set) lazy var archive = ChapterArchiveModel()
    public private(set) lazy var audioProfiles = ChapterAudioProfileModel()
    public private(set) lazy var smartChapters = SmartChapterPlaylistModel()
    public private(set) lazy var listeningRoutines = ListeningRoutineModel()
    public private(set) lazy var timelineEditor = ChapterTimelineEditorModel()
    public private(set) lazy var loopPractice = LoopPracticeModel()
    public private(set) lazy var libraryBackup = LibraryBackupModel()
    public private(set) lazy var snippets = AudioSnippetStudioModel()
    public private(set) lazy var knowledgeSearch = PodcastKnowledgeSearchModel()
    public private(set) lazy var cueAlbums = CueAlbumModel()
    public private(set) lazy var plsPlaylists = PLSPlaylistModel()
    public private(set) lazy var recordingComparisons = RecordingComparisonModel()
    public private(set) lazy var listeningTournaments = ListeningTournamentModel()
    public private(set) lazy var listeningClubs = ListeningClubModel()
    public private(set) lazy var audioIntervals = AudioIntervalModel()
    public private(set) lazy var podcastErrata = PodcastErrataModel()
    public private(set) lazy var contentWarnings = ContentWarningsModel()
    public private(set) lazy var bilingualSubtitles = BilingualSubtitlesModel()
    public private(set) lazy var listeningMoodMaps = ListeningMoodMapModel()
    public private(set) lazy var listeningCoverage = ListeningCoverageModel()
    public private(set) lazy var guidedBreathing = GuidedBreathingModel()
    public private(set) lazy var episodePreviewSampler = EpisodePreviewSamplerModel()
    public private(set) lazy var dramaGuides = DramaGuideModel()
    public private(set) lazy var podcastDecisions = PodcastDecisionModel()
    public private(set) lazy var podcastExperiments = PodcastExperimentModel()
    public private(set) lazy var expiringAudio = ExpiringAudioModel()
    public private(set) lazy var audioPresentations = AudioPresentationModel()
    public private(set) lazy var podcastLectureOutlines = PodcastLectureOutlineModel()
    public private(set) lazy var episodeSittingPlans = EpisodeSittingPlannerModel()
    public private(set) lazy var podcastOpinionSurveys = PodcastOpinionSurveyModel()
    public private(set) lazy var audioPrivacyReviews = AudioPrivacyReviewModel()
    public private(set) lazy var audioMeetingMinutes = AudioMeetingMinutesModel()
    public private(set) lazy var podcastTutorials = PodcastTutorialModel()
    public private(set) lazy var audioQualityReports = AudioQualityReportModel()
    public private(set) lazy var podcastDubbingProjects = PodcastDubbingModel()
    public private(set) lazy var fieldRecordingJournals = FieldRecordingModel()
    public private(set) lazy var audioAuctions = AudioAuctionModel()
    public private(set) lazy var audioFamilyTrees = AudioFamilyTreeModel()
    public private(set) lazy var podcastInterviewPreps = PodcastInterviewPrepModel()
    public private(set) lazy var podcastListenerMailbags = PodcastListenerMailbagModel()
    public private(set) lazy var podcastAdBreaks = PodcastAdBreaksModel()
    public private(set) lazy var podcastAudioJigsaws = PodcastAudioJigsawModel()
    public private(set) lazy var podcastWordSearches = PodcastWordSearchModel()
    public private(set) lazy var podcastRecordingSchedules = PodcastRecordingScheduleModel()
    public private(set) lazy var podcastCrowdfundings = PodcastCrowdfundingModel()
    public private(set) lazy var podcastTeleprompters = PodcastTeleprompterModel()
    public private(set) lazy var podcastRankedVotings = PodcastRankedVotingModel()
    public private(set) lazy var podcastVersionAlignments = PodcastVersionAlignmentModel()
    public private(set) lazy var podcastVideoShots = PodcastVideoShotsModel()
    public private(set) lazy var podcastListeningBingos = PodcastListeningBingoModel()
    public private(set) lazy var podcastStudioEquipment = PodcastStudioEquipmentModel()
    public private(set) lazy var podcastAudioDescriptions = PodcastAudioDescriptionModel()
    public private(set) lazy var podcastProductionBudgets = PodcastProductionBudgetModel()
    public private(set) lazy var podcastCutPlans = PodcastCutPlanModel()
    public private(set) lazy var podcastSponsorships = PodcastSponsorshipModel()
    public private(set) lazy var podcastLiveShows = PodcastLiveShowModel()
    public private(set) lazy var audioMuseumExhibitions = AudioMuseumModel()
    public private(set) lazy var audioEscapeRooms = AudioEscapeRoomModel()
    public private(set) lazy var sportsMatchLogs = SportsMatchModel()
    public private(set) lazy var foleyCueSheets = FoleyModel()
    public private(set) lazy var podcastRightsClearances = PodcastRightsModel()
    public private(set) lazy var audioMysteryCases = AudioMysteryModel()
    public private(set) lazy var oralHistoryArchives = OralHistoryArchiveModel()
    public private(set) lazy var listeningScavengerHunts = ListeningScavengerHuntModel()
    public private(set) lazy var podcastDataNotebooks = PodcastDataNotebookModel()
    public private(set) lazy var productWishlists = ProductWishlistModel()
    public private(set) lazy var rhythmMaps = RhythmMapModel()
    public private(set) lazy var audacityLabels = AudacityLabelsModel()
    public private(set) lazy var audioCourses = AudioCourseModel()
    public private(set) lazy var audiobooks = MultipartAudiobookModel()
    public private(set) lazy var soundboards = SoundboardModel()
    public private(set) lazy var branchingStories = BranchingAudioStoryModel()

    public var automaticMonitoring = true
    private weak var player: PlayerViewModel?
    private var store: StudyFileStore<ChapterPlaylistState>?
    private var monitor: Task<Void, Never>?
    private var loadingTask: Task<Void, Never>?
    private var loadingToken = UUID()
    private var transitioning = false
    private var expectedSeekCount = 0
    private var expectedStopCount = 0
    private var expectedFinishedCount = 0
    private var expectedSleepCount = 0
    private var lastPosition: TimeInterval = 0
    private var lastSavedPosition: TimeInterval = 0
    private var origin: ChapterPlaylistOrigin?
    private var changedRate = false
    private var timedBreakTask: Task<Void, Never>?

    public init() {}

    deinit {
        monitor?.cancel()
        loadingTask?.cancel()
        timedBreakTask?.cancel()
    }

    public var isActive: Bool { activePlaylistID != nil && activeEntryID != nil }
    public var canUndo: Bool { !undoStack.isEmpty && !loadFailed }

    public var activePlaylist: ChapterPlaylist? {
        guard let activePlaylistID else { return nil }
        return saved.playlists.first { $0.id == activePlaylistID }
    }

    public var activeEntry: ChapterPlaylistEntry? {
        guard let activeEntryID else { return nil }
        return activePlaylist?.entries.first { $0.id == activeEntryID }
    }

    public var activeIndex: Int? {
        guard let activeEntryID else { return nil }
        return activePlaylist?.entries.firstIndex { $0.id == activeEntryID }
    }

    public var isPlaying: Bool {
        guard let player, let entry = activeEntry else { return false }
        return player.currentTrack?.id == entry.trackID && player.isPlaying
    }

    public var position: TimeInterval {
        guard let entry = activeEntry else { return 0 }
        guard let player, player.currentTrack?.id == entry.trackID else { return lastPosition }
        let time = player.currentTime
        guard time.isFinite else { return lastPosition }
        return min(entry.endTime, max(entry.startTime, time))
    }

    public func attach(_ store: StudyFileStore<ChapterPlaylistState>) {
        self.store = store
        libraryBackup.attach(playlistURL: store.fileURL, playlists: self)
        defer {
            libraryBackup.finishAttaching()
            let name = store.fileURL.deletingPathExtension().lastPathComponent + "-alerts.json"
            pendingAlerts.attach(StudyFileStore<PendingChapterAlertPreferences>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(name)
            ))
            let choicesName = store.fileURL.deletingPathExtension().lastPathComponent + "-banner-choices.json"
            pendingAlerts.quickChoices.attach(StudyFileStore<SharedChapterBannerState>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(choicesName)
            ))
            let notebookName = store.fileURL.deletingPathExtension().lastPathComponent + "-notebook.json"
            notebook.attach(StudyFileStore<ChapterNotebookState>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(notebookName)
            ))
            let insightsName = store.fileURL.deletingPathExtension().lastPathComponent + "-insights.json"
            insights.attach(StudyFileStore<ChapterInsightsState>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(insightsName)
            ))
            let archiveName = store.fileURL.deletingPathExtension().lastPathComponent + "-archive.json"
            archive.attach(StudyFileStore<ChapterArchiveState>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(archiveName)
            ))
            let audioProfilesName = store.fileURL.deletingPathExtension().lastPathComponent + "-audio-profiles.json"
            audioProfiles.attach(StudyFileStore<ChapterAudioProfileState>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(audioProfilesName)
            ))
            let loopPracticeName = store.fileURL.deletingPathExtension().lastPathComponent + "-loop-practice.json"
            loopPractice.attach(StudyFileStore<LoopPracticeState>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(loopPracticeName)
            ))
            let timelineEditorName = store.fileURL.deletingPathExtension().lastPathComponent + "-chapter-timelines.json"
            timelineEditor.attach(StudyFileStore<ChapterTimelineEditorState>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(timelineEditorName)
            ))
            let listeningRoutinesName = store.fileURL.deletingPathExtension().lastPathComponent + "-listening-routines.json"
            listeningRoutines.attach(StudyFileStore<ListeningRoutineState>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(listeningRoutinesName)
            ))
            let snippetsName = store.fileURL.deletingPathExtension().lastPathComponent + "-snippets.json"
            snippets.attach(StudyFileStore<AudioSnippetState>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(snippetsName)
            ))
            let cueName = store.fileURL.deletingPathExtension().lastPathComponent + "-cue-albums.json"
            cueAlbums.attach(StudyFileStore<CueAlbumState>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(cueName)
            ))
            let plsName = store.fileURL.deletingPathExtension().lastPathComponent + "-pls-playlists.json"
            plsPlaylists.attach(StudyFileStore<PLSPlaylistState>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(plsName)
            ))
            let comparisonName = store.fileURL.deletingPathExtension().lastPathComponent + "-recording-comparisons.json"
            recordingComparisons.attach(StudyFileStore<RecordingComparisonState>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(comparisonName)
            ))
            let listeningTournamentsName = store.fileURL.deletingPathExtension().lastPathComponent + "-listening-tournaments.json"
            listeningTournaments.attach(StudyFileStore<ListeningTournamentState>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(listeningTournamentsName)
            ))
            let audiobooksName = store.fileURL.deletingPathExtension().lastPathComponent + "-audiobooks.json"
            audiobooks.attach(StudyFileStore<MultipartAudiobookState>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(audiobooksName)
            ))
            let audioCoursesName = store.fileURL.deletingPathExtension().lastPathComponent + "-audio-courses.json"
            audioCourses.attach(StudyFileStore<AudioCourseState>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(audioCoursesName)
            ))
            let listeningClubsName = store.fileURL.deletingPathExtension().lastPathComponent + "-listening-clubs.json"
            listeningClubs.attach(StudyFileStore<ListeningClubState>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(listeningClubsName)
            ))
            let audioIntervalsName = store.fileURL.deletingPathExtension().lastPathComponent + "-audio-intervals.json"
            audioIntervals.attach(StudyFileStore<AudioProjectState<AudioIntervalProgram>>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(audioIntervalsName)
            ))
            let podcastErrataName = store.fileURL.deletingPathExtension().lastPathComponent + "-podcast-errata.json"
            podcastErrata.attach(StudyFileStore<AudioProjectState<PodcastErrataProject>>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(podcastErrataName)
            ))
            let contentWarningsName = store.fileURL.deletingPathExtension().lastPathComponent + "-content-warnings.json"
            contentWarnings.attach(StudyFileStore<AudioProjectState<ContentWarningProject>>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(contentWarningsName)
            ))
            let bilingualSubtitlesName = store.fileURL.deletingPathExtension().lastPathComponent + "-bilingual-subtitles.json"
            bilingualSubtitles.attach(StudyFileStore<AudioProjectState<BilingualSubtitleProject>>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(bilingualSubtitlesName)
            ))
            let listeningMoodMapsName = store.fileURL.deletingPathExtension().lastPathComponent + "-listening-mood-maps.json"
            listeningMoodMaps.attach(StudyFileStore<AudioProjectState<ListeningMoodProject>>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(listeningMoodMapsName)
            ))
            let listeningCoverageName = store.fileURL.deletingPathExtension().lastPathComponent + "-listening-coverage.json"
            listeningCoverage.attach(StudyFileStore<AudioProjectState<ListeningCoverageProject>>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(listeningCoverageName)
            ))
            let guidedBreathingName = store.fileURL.deletingPathExtension().lastPathComponent + "-guided-breathing.json"
            guidedBreathing.attach(StudyFileStore<AudioProjectState<GuidedBreathingProject>>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(guidedBreathingName)
            ))
            let episodePreviewSamplerName = store.fileURL.deletingPathExtension().lastPathComponent + "-episode-preview-sampler.json"
            episodePreviewSampler.attach(StudyFileStore<AudioProjectState<EpisodePreviewProject>>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(episodePreviewSamplerName)
            ))
            let expiringAudioName = store.fileURL.deletingPathExtension().lastPathComponent + "-expiring-audio.json"
            expiringAudio.attach(StudyFileStore<AudioProjectState<ExpiringAudioProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(expiringAudioName)))
            let audioPresentationsName = store.fileURL.deletingPathExtension().lastPathComponent + "-audio-presentation.json"
            audioPresentations.attach(StudyFileStore<AudioProjectState<AudioPresentationProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(audioPresentationsName)))
            let podcastLectureOutlinesName = store.fileURL.deletingPathExtension().lastPathComponent + "-podcast-lecture-outline.json"
            podcastLectureOutlines.attach(StudyFileStore<AudioProjectState<PodcastLectureOutlineProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(podcastLectureOutlinesName)))
            let episodeSittingPlansName = store.fileURL.deletingPathExtension().lastPathComponent + "-episode-sitting-planner.json"
            episodeSittingPlans.attach(StudyFileStore<AudioProjectState<EpisodeSittingProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(episodeSittingPlansName)))
            let podcastOpinionSurveysName = store.fileURL.deletingPathExtension().lastPathComponent + "-podcast-opinion-survey.json"
            podcastOpinionSurveys.attach(StudyFileStore<AudioProjectState<PodcastOpinionSurveyProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(podcastOpinionSurveysName)))
            let audioPrivacyReviewsName = store.fileURL.deletingPathExtension().lastPathComponent + "-audio-privacy-review.json"
            audioPrivacyReviews.attach(StudyFileStore<AudioProjectState<AudioPrivacyProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(audioPrivacyReviewsName)))
            let audioMeetingMinutesName = store.fileURL.deletingPathExtension().lastPathComponent + "-audio-meeting.json"
            audioMeetingMinutes.attach(StudyFileStore<AudioProjectState<AudioMeetingProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(audioMeetingMinutesName)))
            let podcastTutorialsName = store.fileURL.deletingPathExtension().lastPathComponent + "-podcast-tutorial.json"
            podcastTutorials.attach(StudyFileStore<AudioProjectState<PodcastTutorialProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(podcastTutorialsName)))
            let audioQualityReportsName = store.fileURL.deletingPathExtension().lastPathComponent + "-audio-quality.json"
            audioQualityReports.attach(StudyFileStore<AudioProjectState<AudioQualityProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(audioQualityReportsName)))
            let podcastDubbingProjectsName = store.fileURL.deletingPathExtension().lastPathComponent + "-podcast-dubbing.json"
            let fieldRecordingJournalsName = store.fileURL.deletingPathExtension().lastPathComponent + "-field-recording.json"
            let audioAuctionsName = store.fileURL.deletingPathExtension().lastPathComponent + "-audio-auction.json"
            let audioFamilyTreesName = store.fileURL.deletingPathExtension().lastPathComponent + "-audio-family-tree.json"
            let podcastInterviewPrepsName = store.fileURL.deletingPathExtension().lastPathComponent + "-podcast-interview-prep.json"
            let podcastListenerMailbagsName = store.fileURL.deletingPathExtension().lastPathComponent + "-podcast-listener-mailbag.json"
            let podcastAdBreaksName = store.fileURL.deletingPathExtension().lastPathComponent + "-podcast-ad-breaks.json"
            let podcastAudioJigsawsName = store.fileURL.deletingPathExtension().lastPathComponent + "-podcast-audio-jigsaw.json"
            let podcastWordSearchesName = store.fileURL.deletingPathExtension().lastPathComponent + "-podcast-word-search.json"
            let podcastRecordingSchedulesName = store.fileURL.deletingPathExtension().lastPathComponent + "-podcast-recording-schedule.json"
            let podcastCrowdfundingsName = store.fileURL.deletingPathExtension().lastPathComponent + "-podcast-crowdfunding.json"
            let podcastTelepromptersName = store.fileURL.deletingPathExtension().lastPathComponent + "-podcast-teleprompter.json"
            let podcastRankedVotingsName = store.fileURL.deletingPathExtension().lastPathComponent + "-podcast-ranked-voting.json"
            let podcastVersionAlignmentsName = store.fileURL.deletingPathExtension().lastPathComponent + "-podcast-version-alignment.json"
            let podcastVideoShotsName = store.fileURL.deletingPathExtension().lastPathComponent + "-podcast-video-shots.json"
            let podcastListeningBingosName = store.fileURL.deletingPathExtension().lastPathComponent + "-podcast-listening-bingo.json"
            let podcastStudioEquipmentName = store.fileURL.deletingPathExtension().lastPathComponent + "-podcast-studio-equipment.json"
            let podcastAudioDescriptionsName = store.fileURL.deletingPathExtension().lastPathComponent + "-podcast-audio-description.json"
            let podcastProductionBudgetsName = store.fileURL.deletingPathExtension().lastPathComponent + "-podcast-production-budget.json"
            let podcastCutPlansName = store.fileURL.deletingPathExtension().lastPathComponent + "-podcast-cut-plan.json"
            let podcastSponsorshipsName = store.fileURL.deletingPathExtension().lastPathComponent + "-podcast-sponsorship.json"
            let podcastLiveShowsName = store.fileURL.deletingPathExtension().lastPathComponent + "-podcast-live-show.json"
            let audioMuseumExhibitionsName = store.fileURL.deletingPathExtension().lastPathComponent + "-audio-museum.json"
            let audioEscapeRoomsName = store.fileURL.deletingPathExtension().lastPathComponent + "-audio-escape-room.json"
            let sportsMatchLogsName = store.fileURL.deletingPathExtension().lastPathComponent + "-sports-match-log.json"
            let foleyCueSheetsName = store.fileURL.deletingPathExtension().lastPathComponent + "-foley-cue-sheet.json"
            let podcastRightsClearancesName = store.fileURL.deletingPathExtension().lastPathComponent + "-podcast-rights.json"
            let audioMysteryCasesName = store.fileURL.deletingPathExtension().lastPathComponent + "-audio-mystery.json"
            podcastDubbingProjects.attach(StudyFileStore<AudioProjectState<PodcastDubbingProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(podcastDubbingProjectsName)))
            fieldRecordingJournals.attach(StudyFileStore<AudioProjectState<FieldRecordingProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(fieldRecordingJournalsName)))
            audioAuctions.attach(StudyFileStore<AudioProjectState<AudioAuctionProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(audioAuctionsName)))
            audioFamilyTrees.attach(StudyFileStore<AudioProjectState<AudioFamilyTreeProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(audioFamilyTreesName)))
            podcastInterviewPreps.attach(StudyFileStore<AudioProjectState<PodcastInterviewPrepProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(podcastInterviewPrepsName)))
            podcastListenerMailbags.attach(StudyFileStore<AudioProjectState<PodcastListenerMailbagProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(podcastListenerMailbagsName)))
            podcastAdBreaks.attach(StudyFileStore<AudioProjectState<PodcastAdBreaksProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(podcastAdBreaksName)))
            podcastAudioJigsaws.attach(StudyFileStore<AudioProjectState<PodcastAudioJigsawProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(podcastAudioJigsawsName)))
            podcastWordSearches.attach(StudyFileStore<AudioProjectState<PodcastWordSearchProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(podcastWordSearchesName)))
            podcastRecordingSchedules.attach(StudyFileStore<AudioProjectState<PodcastRecordingScheduleProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(podcastRecordingSchedulesName)))
            podcastCrowdfundings.attach(StudyFileStore<AudioProjectState<PodcastCrowdfundingProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(podcastCrowdfundingsName)))
            podcastTeleprompters.attach(StudyFileStore<AudioProjectState<PodcastTeleprompterProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(podcastTelepromptersName)))
            podcastRankedVotings.attach(StudyFileStore<AudioProjectState<PodcastRankedVotingProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(podcastRankedVotingsName)))
            podcastVersionAlignments.attach(StudyFileStore<AudioProjectState<PodcastVersionAlignmentProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(podcastVersionAlignmentsName)))
            podcastVideoShots.attach(StudyFileStore<AudioProjectState<PodcastVideoShotsProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(podcastVideoShotsName)))
            podcastListeningBingos.attach(StudyFileStore<AudioProjectState<PodcastListeningBingoProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(podcastListeningBingosName)))
            podcastStudioEquipment.attach(StudyFileStore<AudioProjectState<PodcastStudioEquipmentProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(podcastStudioEquipmentName)))
            podcastAudioDescriptions.attach(StudyFileStore<AudioProjectState<PodcastAudioDescriptionProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(podcastAudioDescriptionsName)))
            podcastProductionBudgets.attach(StudyFileStore<AudioProjectState<PodcastProductionBudgetProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(podcastProductionBudgetsName)))
            podcastCutPlans.attach(StudyFileStore<AudioProjectState<PodcastCutPlanProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(podcastCutPlansName)))
            podcastSponsorships.attach(StudyFileStore<AudioProjectState<PodcastSponsorshipProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(podcastSponsorshipsName)))
            podcastLiveShows.attach(StudyFileStore<AudioProjectState<PodcastLiveShowProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(podcastLiveShowsName)))
            audioMuseumExhibitions.attach(StudyFileStore<AudioProjectState<AudioMuseumProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(audioMuseumExhibitionsName)))
            audioEscapeRooms.attach(StudyFileStore<AudioProjectState<AudioEscapeRoomProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(audioEscapeRoomsName)))
            sportsMatchLogs.attach(StudyFileStore<AudioProjectState<SportsMatchProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(sportsMatchLogsName)))
            foleyCueSheets.attach(StudyFileStore<AudioProjectState<FoleyProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(foleyCueSheetsName)))
            podcastRightsClearances.attach(StudyFileStore<AudioProjectState<PodcastRightsProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(podcastRightsClearancesName)))
            audioMysteryCases.attach(StudyFileStore<AudioProjectState<AudioMysteryProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(audioMysteryCasesName)))
            let oralHistoryArchivesName = store.fileURL.deletingPathExtension().lastPathComponent + "-oral-history.json"
            oralHistoryArchives.attach(StudyFileStore<AudioProjectState<OralHistoryProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(oralHistoryArchivesName)))
            let listeningScavengerHuntsName = store.fileURL.deletingPathExtension().lastPathComponent + "-listening-scavenger-hunt.json"
            listeningScavengerHunts.attach(StudyFileStore<AudioProjectState<ListeningScavengerHuntProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(listeningScavengerHuntsName)))
            let podcastDataNotebooksName = store.fileURL.deletingPathExtension().lastPathComponent + "-podcast-data.json"
            podcastDataNotebooks.attach(StudyFileStore<AudioProjectState<PodcastDataProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(podcastDataNotebooksName)))
            let podcastExperimentsName = store.fileURL.deletingPathExtension().lastPathComponent + "-podcast-experiments.json"
            podcastExperiments.attach(StudyFileStore<AudioProjectState<PodcastExperimentProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(podcastExperimentsName)))
            let podcastDecisionsName = store.fileURL.deletingPathExtension().lastPathComponent + "-podcast-decisions.json"
            podcastDecisions.attach(StudyFileStore<AudioProjectState<PodcastDecisionProject>>(fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(podcastDecisionsName)))
            let dramaGuidesName = store.fileURL.deletingPathExtension().lastPathComponent + "-drama-guide.json"
            dramaGuides.attach(StudyFileStore<AudioProjectState<DramaGuideProject>>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(dramaGuidesName)
            ))
            let productWishlistsName = store.fileURL.deletingPathExtension().lastPathComponent + "-product-wishlist.json"
            productWishlists.attach(StudyFileStore<AudioProjectState<ProductWishlistProject>>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(productWishlistsName)
            ))
            let rhythmMapsName = store.fileURL.deletingPathExtension().lastPathComponent + "-rhythm-map.json"
            rhythmMaps.attach(StudyFileStore<AudioProjectState<RhythmMapProject>>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(rhythmMapsName)
            ))
            let audacityLabelsName = store.fileURL.deletingPathExtension().lastPathComponent + "-audacity-labels.json"
            audacityLabels.attach(StudyFileStore<AudioProjectState<AudacityLabelProject>>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(audacityLabelsName)
            ))
            let soundboardsName = store.fileURL.deletingPathExtension().lastPathComponent + "-soundboards.json"
            soundboards.attach(StudyFileStore<SoundboardState>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(soundboardsName)
            ))
            let branchingStoriesName = store.fileURL.deletingPathExtension().lastPathComponent + "-branching-stories.json"
            branchingStories.attach(StudyFileStore<BranchingAudioStoryState>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(branchingStoriesName)
            ))
            let knowledgeName = store.fileURL.deletingPathExtension().lastPathComponent + "-knowledge-search.json"
            knowledgeSearch.attach(StudyFileStore<KnowledgeSearchState>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(knowledgeName)
            ))
            let smartChaptersName = store.fileURL.deletingPathExtension().lastPathComponent + "-smart-chapters.json"
            smartChapters.attach(StudyFileStore<SmartChapterPlaylistState>(
                fileURL: store.fileURL.deletingLastPathComponent().appendingPathComponent(smartChaptersName)
            ))
        }
        do {
            saved = try store.load() ?? ChapterPlaylistState()
            loadFailed = false
            errorText = nil
            undoStack = []
        } catch {
            loadFailed = true
            errorText = "Could not read saved chapter playlists: \(error.localizedDescription)"
        }
    }

    public func recoverUnreadablePlaylists() {
        guard loadFailed, let store else { return }
        do {
            let empty = ChapterPlaylistState()
            try store.save(empty)
            saved = empty
            loadFailed = false
            errorText = nil
            statusText = "Saved chapter playlists were reset and the unreadable file was backed up"
        } catch {
            errorText = "Could not recover chapter playlists: \(error.localizedDescription)"
        }
    }

    func reloadAfterLibraryBackup(_ sections: Set<LibraryBackupSection>) {
        guard let store else { return }
        let root = store.fileURL
        for section in LibraryBackupSection.allCases where sections.contains(section) {
            let url = section.url(playlistURL: root)
            switch section {
            case .playlists:
                pendingAlerts.quickChoices.discardUndoAfterLibraryRestore()
                do {
                    saved = try store.load() ?? ChapterPlaylistState()
                    loadFailed = false
                    errorText = nil
                    undoStack = []
                } catch {
                    loadFailed = true
                    errorText = "Could not read saved chapter playlists: \(error.localizedDescription)"
                }
            case .notebook:
                notebook.attach(StudyFileStore<ChapterNotebookState>(fileURL: url))
            case .insights:
                insights.attach(StudyFileStore<ChapterInsightsState>(fileURL: url), discardUnsavedChanges: true)
            case .smartPlaylists:
                smartChapters.attach(StudyFileStore<SmartChapterPlaylistState>(fileURL: url))
            case .audioProfiles:
                audioProfiles.attach(StudyFileStore<ChapterAudioProfileState>(fileURL: url))
            case .loops:
                loopPractice.attach(StudyFileStore<LoopPracticeState>(fileURL: url))
            case .routines:
                listeningRoutines.attach(StudyFileStore<ListeningRoutineState>(fileURL: url))
            case .archive:
                archive.attach(StudyFileStore<ChapterArchiveState>(fileURL: url))
            case .timelines:
                timelineEditor.attach(StudyFileStore<ChapterTimelineEditorState>(fileURL: url))
            case .alerts:
                pendingAlerts.attach(StudyFileStore<PendingChapterAlertPreferences>(fileURL: url))
            case .sharedChoices:
                pendingAlerts.quickChoices.attach(StudyFileStore<SharedChapterBannerState>(fileURL: url))
            }
        }
        catalogRevision += 1
    }

    func timelineDidChange() {
        catalogRevision += 1
    }

    public func candidates(player: PlayerViewModel) -> [ChapterPlaylistCandidate] {
        player.batchTranscriptChapterTracks.flatMap { track in
            candidates(for: track.id, player: player)
        }
    }

    public func candidates(for trackID: UUID, player: PlayerViewModel) -> [ChapterPlaylistCandidate] {
        guard let track = player.batchTranscriptChapterTrack(trackID) else { return [] }
        var duration = track.duration
        if duration <= 0, player.currentTrack?.id == trackID, player.controller.duration > 0 {
            duration = player.controller.duration
        }
        let source = duration == track.duration ? track : AudioTrack(
            id: track.id,
            url: track.url,
            title: track.title,
            artist: track.artist,
            album: track.album,
            duration: duration,
            kind: track.kind
        )
        return ChapterPlaylistState.candidates(
            track: source,
            episodeTitle: player.displayTitle(for: track),
            chapters: player.batchTranscriptChapters(for: trackID)
        )
    }

    public func sourceCandidate(for entry: ChapterPlaylistEntry, player: PlayerViewModel) -> ChapterPlaylistCandidate? {
        let available = candidates(for: entry.trackID, player: player)
        if let exact = available.first(where: { $0.chapter.id == entry.chapterID }) {
            return exact
        }
        return available.first { abs($0.chapter.startTime - entry.chapterStart) < 0.01 }
    }

    public func unavailableReason(for entry: ChapterPlaylistEntry, player: PlayerViewModel) -> String? {
        entry.unavailableReason(track: player.batchTranscriptChapterTrack(entry.trackID))
    }

    public func loadEmbeddedChapters(player: PlayerViewModel) async {
        guard !isLoadingChapters else { return }
        let token = UUID()
        loadingToken = token
        isLoadingChapters = true
        let tracks = player.batchTranscriptChapterTracks
        for track in tracks {
            guard loadingToken == token, !Task.isCancelled else {
                if loadingToken == token { isLoadingChapters = false }
                return
            }
            if player.embeddedChaptersByTrackID[track.id] == nil,
               ChapterIndex.chapters(player.chapters, for: track.id).isEmpty {
                let loaded = await EmbeddedChapterReader.loadChapters(
                    from: track.url,
                    trackID: track.id,
                    duration: track.duration
                )
                guard loadingToken == token else { return }
                if let current = player.batchTranscriptChapterTrack(track.id),
                   current.url == track.url,
                   current.duration == track.duration,
                   player.embeddedChaptersByTrackID[track.id] == nil {
                    player.embeddedChaptersByTrackID[track.id] = loaded
                    if !loaded.isEmpty { catalogRevision += 1 }
                }
            }
            await Task.yield()
        }
        if loadingToken == token {
            isLoadingChapters = false
            catalogRevision += 1
        }
    }

    public func startLoadingEmbeddedChapters(player: PlayerViewModel) {
        guard !isLoadingChapters else { return }
        loadingTask = Task { [weak self, weak player] in
            guard let self, let player else { return }
            await self.loadEmbeddedChapters(player: player)
        }
    }

    public func cancelLoadingEmbeddedChapters() {
        loadingToken = UUID()
        loadingTask?.cancel()
        loadingTask = nil
        isLoadingChapters = false
    }

    @discardableResult
    func commit(_ next: ChapterPlaylistState, recordUndo: Bool = true) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved chapter playlists before making changes"
            return false
        }
        guard next != saved else {
            errorText = nil
            return true
        }
        do {
            try next.validate()
            try store?.save(next)
            if recordUndo {
                undoStack.append(saved)
                if undoStack.count > 30 { undoStack.removeFirst() }
            }
            saved = next
            errorText = nil
            return true
        } catch {
            errorText = "Could not save chapter playlists: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    private func editPlaylist(_ id: UUID? = nil, _ change: (inout ChapterPlaylist) throws -> Void) -> Bool {
        guard let target = id ?? saved.selected?.id,
              let index = saved.playlists.firstIndex(where: { $0.id == target }) else {
            errorText = "Create or choose a chapter playlist first"
            return false
        }
        if isActive && activePlaylistID == target {
            capturePosition()
        }
        let before = saved
        var next = saved
        do {
            try change(&next.playlists[index])
            next.playlists[index].normalizeCheckpoint()
        } catch {
            errorText = error.localizedDescription
            return false
        }
        guard commit(next) else { return false }
        reconcilePlayback(before: before)
        return true
    }

    func validatedName(_ name: String, excluding id: UUID? = nil) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ChapterPlaylistError.invalid("Enter a name for the chapter playlist")
        }
        guard trimmed.count <= 120 else {
            throw ChapterPlaylistError.invalid("Use a playlist name of 120 characters or fewer")
        }
        if saved.playlists.contains(where: { $0.id != id && $0.name.lowercased() == trimmed.lowercased() }) {
            throw ChapterPlaylistError.invalid("A chapter playlist with this name already exists")
        }
        return trimmed
    }

    func uniqueName(_ base: String) -> String {
        let root = String(base.prefix(100))
        var candidate = root
        var number = 2
        while saved.playlists.contains(where: { $0.name.lowercased() == candidate.lowercased() }) {
            candidate = "\(root) \(number)"
            number += 1
        }
        return candidate
    }

    @discardableResult
    public func create(name: String, candidates: [ChapterPlaylistCandidate] = []) -> UUID? {
        do {
            let trimmed = try validatedName(name)
            var playlist = ChapterPlaylist(name: trimmed)
            playlist.add(candidates)
            var next = saved
            next.playlists.append(playlist)
            next.selectedID = playlist.id
            guard commit(next) else { return nil }
            statusText = "Created \(trimmed)"
            return playlist.id
        } catch {
            errorText = error.localizedDescription
            return nil
        }
    }

    public func select(_ id: UUID) {
        guard saved.playlists.contains(where: { $0.id == id }), saved.selectedID != id else { return }
        var next = saved
        next.selectedID = id
        _ = commit(next, recordUndo: false)
    }

    @discardableResult
    public func rename(_ name: String) -> Bool {
        guard let selected = saved.selected else { return false }
        do {
            let trimmed = try validatedName(name, excluding: selected.id)
            return editPlaylist(selected.id) { $0.name = trimmed }
        } catch {
            errorText = error.localizedDescription
            return false
        }
    }

    @discardableResult
    public func duplicateSelected() -> UUID? {
        guard let selected = saved.selected else { return nil }
        var copy = ChapterPlaylist(name: uniqueName(selected.name + " Copy"))
        copy.entries = selected.entries.map { $0.duplicate() }
        copy.repeats = selected.repeats
        copy.pausesBetweenChapters = selected.pausesBetweenChapters
        var next = saved
        next.playlists.append(copy)
        next.selectedID = copy.id
        return commit(next) ? copy.id : nil
    }

    public func deleteSelected() {
        guard let selected = saved.selected else { return }
        var next = saved
        next.playlists.removeAll { $0.id == selected.id }
        next.selectedID = next.playlists.first?.id
        let before = saved
        if commit(next) {
            reconcilePlayback(before: before)
            statusText = "Deleted \(selected.name)"
        }
    }

    @discardableResult
    public func add(_ candidates: [ChapterPlaylistCandidate], to playlistID: UUID? = nil) -> Int {
        var added = 0
        let success = editPlaylist(playlistID) { playlist in
            added = playlist.add(candidates)
        }
        guard success else { return 0 }
        if added == 0 {
            statusText = "No new playable chapters were added"
        } else {
            statusText = added == 1 ? "Added 1 chapter" : "Added \(added) chapters"
        }
        return added
    }

    @discardableResult
    public func addChapter(_ chapter: Chapter, player: PlayerViewModel, to playlistID: UUID? = nil) -> Bool {
        guard let candidate = candidates(for: chapter.trackID, player: player).first(where: {
            $0.chapter.id == chapter.id
        }), candidate.isPlayable else {
            errorText = "This chapter cannot be added because its audio range is unavailable"
            return false
        }
        if let playlistID {
            return add([candidate], to: playlistID) > 0
        }
        if let selected = saved.selected {
            return add([candidate], to: selected.id) > 0
        }
        return create(name: uniqueName("My Chapters"), candidates: [candidate]) != nil
    }

    public func move(_ entryID: UUID, to destination: Int) {
        _ = editPlaylist { try $0.move(entryID: entryID, to: destination) }
    }

    public func move(_ entryID: UUID, by offset: Int) {
        guard let entries = saved.selected?.entries,
              let index = entries.firstIndex(where: { $0.id == entryID }) else { return }
        move(entryID, to: index + offset)
    }

    public func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        _ = editPlaylist { playlist in
            guard !source.isEmpty,
                  source.allSatisfy({ playlist.entries.indices.contains($0) }),
                  destination >= 0, destination <= playlist.entries.count else {
                throw ChapterPlaylistError.invalid("These chapters cannot be moved there")
            }
            let moving = source.map { playlist.entries[$0] }
            var remaining = playlist.entries.enumerated()
                .filter { !source.contains($0.offset) }
                .map { $0.element }
            let insertion = destination - source.filter { $0 < destination }.count
            remaining.insert(contentsOf: moving, at: insertion)
            playlist.entries = remaining
        }
    }

    public func remove(_ entryID: UUID) {
        _ = editPlaylist { $0.remove(entryID: entryID) }
    }

    public func duplicateEntry(_ entryID: UUID) {
        _ = editPlaylist { playlist in
            guard let index = playlist.entries.firstIndex(where: { $0.id == entryID }) else { return }
            playlist.entries.insert(playlist.entries[index].duplicate(), at: index + 1)
        }
    }

    @discardableResult
    public func updateEntry(
        _ entryID: UUID,
        title: String,
        start: TimeInterval,
        end: TimeInterval,
        rate: Float?
    ) -> Bool {
        editPlaylist { playlist in
            guard let index = playlist.entries.firstIndex(where: { $0.id == entryID }) else {
                throw ChapterPlaylistError.invalid("This chapter is no longer in the playlist")
            }
            let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                throw ChapterPlaylistError.invalid("Enter a title for this chapter")
            }
            try playlist.entries[index].trim(start: start, end: end)
            playlist.entries[index].title = trimmed
            playlist.entries[index].playbackRate = rate
        }
    }

    public func refreshEntry(_ entryID: UUID, player: PlayerViewModel) {
        _ = editPlaylist { playlist in
            guard let index = playlist.entries.firstIndex(where: { $0.id == entryID }),
                  let source = sourceCandidate(for: playlist.entries[index], player: player),
                  let updated = playlist.entries[index].updated(from: source) else {
                throw ChapterPlaylistError.invalid("The original chapter is no longer available")
            }
            playlist.entries[index] = updated
        }
    }

    public func sortByLibrary(player: PlayerViewModel) {
        let tracks = player.batchTranscriptChapterTracks
        var order: [UUID: Int] = [:]
        for (index, track) in tracks.enumerated() { order[track.id] = index }
        _ = editPlaylist { playlist in
            playlist.entries = playlist.entries.enumerated().sorted { lhs, rhs in
                let left = order[lhs.element.trackID] ?? Int.max
                let right = order[rhs.element.trackID] ?? Int.max
                if left != right { return left < right }
                if lhs.element.startTime != rhs.element.startTime {
                    return lhs.element.startTime < rhs.element.startTime
                }
                return lhs.offset < rhs.offset
            }.map { $0.element }
        }
    }

    public func setRepeats(_ value: Bool) {
        _ = editPlaylist { $0.repeats = value }
    }

    public func setPausesBetweenChapters(_ value: Bool) {
        _ = editPlaylist { $0.pausesBetweenChapters = value }
    }

    public func undo() {
        guard canUndo, let previous = undoStack.last else { return }
        if isActive { capturePosition() }
        let before = saved
        var restored = previous
        for index in restored.playlists.indices {
            let id = restored.playlists[index].id
            if let current = saved.playlists.first(where: { $0.id == id }) {
                restored.playlists[index].checkpoint = current.checkpoint
            }
            restored.playlists[index].normalizeCheckpoint()
        }
        if let selected = saved.selectedID, restored.playlists.contains(where: { $0.id == selected }) {
            restored.selectedID = selected
        } else {
            restored.selectedID = restored.playlists.first?.id
        }
        if commit(restored, recordUndo: false) {
            undoStack.removeLast()
            reconcilePlayback(before: before)
            statusText = "Undid the last chapter playlist change"
        }
    }

    @discardableResult
    public func start(player: PlayerViewModel, playlistID: UUID? = nil, entryID: UUID? = nil, resume: Bool = false) -> Bool {
        guard !loadFailed else {
            errorText = "Recover the saved chapter playlists before playing"
            return false
        }
        let target = playlistID ?? saved.selected?.id
        guard let playlist = saved.playlists.first(where: { $0.id == target }), !playlist.entries.isEmpty else {
            errorText = "Add chapters to this playlist before playing"
            return false
        }
        var index = 0
        var startPosition: TimeInterval?
        if let entryID {
            guard let found = playlist.entries.firstIndex(where: { $0.id == entryID }) else {
                errorText = "This chapter is no longer in the playlist"
                return false
            }
            index = found
        } else if resume, let checkpoint = playlist.checkpoint,
                  let found = playlist.entries.firstIndex(where: { $0.id == checkpoint.entryID }) {
            index = found
            startPosition = checkpoint.position
        }

        guard playlist.entries.dropFirst(index).contains(where: { unavailableReason(for: $0, player: player) == nil })
                || (playlist.repeats && playlist.entries.contains(where: { unavailableReason(for: $0, player: player) == nil })) else {
            errorText = "None of these chapters can be played"
            return false
        }

        if loopPractice.isActive { loopPractice.stop() }
        cueAlbums.relinquish()
        plsPlaylists.relinquish()
        recordingComparisons.relinquish()
        listeningTournaments.relinquish()
        listeningClubs.relinquish()
        audioIntervals.relinquish()
        podcastErrata.relinquish()
        contentWarnings.relinquish()
        bilingualSubtitles.relinquish()
        listeningMoodMaps.relinquish()
        listeningCoverage.relinquish()
        guidedBreathing.relinquish()
        episodePreviewSampler.relinquish()
        dramaGuides.relinquish()
        podcastDecisions.relinquish()
        podcastExperiments.relinquish()
        expiringAudio.relinquish()
        audioPresentations.relinquish()
        podcastLectureOutlines.relinquish()
        episodeSittingPlans.relinquish()
        podcastOpinionSurveys.relinquish()
        audioPrivacyReviews.relinquish()
        audioMeetingMinutes.relinquish()
        podcastTutorials.relinquish()
        audioQualityReports.relinquish()
        podcastDubbingProjects.relinquish()
        fieldRecordingJournals.relinquish()
        audioAuctions.relinquish()
        audioFamilyTrees.relinquish()
        podcastInterviewPreps.relinquish()
        podcastListenerMailbags.relinquish()
        podcastAdBreaks.relinquish()
        podcastAudioJigsaws.relinquish()
        podcastWordSearches.relinquish()
        podcastRecordingSchedules.relinquish()
        podcastCrowdfundings.relinquish()
        podcastTeleprompters.relinquish()
        podcastRankedVotings.relinquish()
        podcastVersionAlignments.relinquish()
        podcastVideoShots.relinquish()
        podcastListeningBingos.relinquish()
        podcastStudioEquipment.relinquish()
        podcastAudioDescriptions.relinquish()
        podcastProductionBudgets.relinquish()
        podcastCutPlans.relinquish()
        podcastSponsorships.relinquish()
        podcastLiveShows.relinquish()
        audioMuseumExhibitions.relinquish()
        audioEscapeRooms.relinquish()
        sportsMatchLogs.relinquish()
        foleyCueSheets.relinquish()
        podcastRightsClearances.relinquish()
        audioMysteryCases.relinquish()
        oralHistoryArchives.relinquish()
        listeningScavengerHunts.relinquish()
        podcastDataNotebooks.relinquish()
        productWishlists.relinquish()
        rhythmMaps.relinquish()
        audacityLabels.relinquish()
        audioCourses.relinquish()
        audiobooks.relinquish()
        soundboards.relinquish()
        branchingStories.relinquish()
        player.relinquishRegisteredAudioTools()
        let preservedOrigin: ChapterPlaylistOrigin?
        if isActive {
            capturePosition()
            persistProgress()
            pauseOwnedPlayback()
            preservedOrigin = origin
            endSession()
        } else {
            preservedOrigin = nil
        }

        self.player = player
        if let preservedOrigin {
            origin = preservedOrigin
        } else if let track = player.currentTrack {
            let time = player.currentTime
            origin = ChapterPlaylistOrigin(
                track: track,
                position: time.isFinite ? max(0, time) : 0,
                rate: player.controller.rate.value
            )
            changedRate = false
        } else {
            origin = nil
            changedRate = false
        }
        canReturnToOrigin = false
        warnings = []
        errorText = nil
        activePlaylistID = playlist.id
        player.controller.clearChapterRepeat()
        player.controller.clearSegmentLoop()
        player.controller.chapterPlaylistFinishHandler = { [weak self] in
            self?.trackFinished()
        }
        let started = load(from: index, position: startPosition, hold: false, wrapping: playlist.repeats)
        if started && automaticMonitoring {
            monitor?.cancel()
            monitor = Task { [weak self] in
                while !Task.isCancelled {
                    do {
                        try await Task.sleep(nanoseconds: 100_000_000)
                    } catch {
                        return
                    }
                    guard let self, !Task.isCancelled else { return }
                    self.check()
                    if !self.isActive { return }
                }
            }
        }
        return started
    }

    @discardableResult
    private func load(from startIndex: Int, position requested: TimeInterval? = nil, hold: Bool, wrapping: Bool) -> Bool {
        guard let player, let playlist = activePlaylist, !playlist.entries.isEmpty else {
            endSession()
            return false
        }
        timedBreakTask?.cancel()
        timedBreakTask = nil
        transitioning = true
        defer { transitioning = false }
        var index = startIndex
        var attempts = 0
        while playlist.entries.indices.contains(index), attempts < playlist.entries.count {
            attempts += 1
            let entry = playlist.entries[index]
            var failure = unavailableReason(for: entry, player: player)
            if failure == nil, let track = player.batchTranscriptChapterTrack(entry.trackID) {
                if !player.controller.queue.contains(where: { $0.id == track.id }) {
                    _ = player.controller.enqueue(track)
                }
                if player.controller.load(trackID: track.id) {
                    let time: TimeInterval
                    if index == startIndex, let requested, entry.contains(requested) {
                        time = requested
                    } else {
                        time = entry.startTime
                    }
                    let actualDuration = player.controller.duration
                    if actualDuration > 0 && time >= actualDuration {
                        failure = "This chapter starts beyond the end of the audio"
                    } else if player.controller.play() {
                        if player.controller.seek(to: time) {
                            if hold { _ = player.controller.pause() }
                            activeEntryID = entry.id
                            isWaiting = hold
                            lastPosition = time
                            lastSavedPosition = time
                            recordCounters()
                            player.consumeChapterPlaylistFinishedTracks()
                            player.refresh()
                            applyRate(for: entry)
                            recordCounters()
                            setCheckpoint(ChapterPlaylistCheckpoint(entryID: entry.id, position: time), playlistID: playlist.id)
                            persistProgress()
                            statusText = hold ? "Paused before \(entry.title)" : "Playing \(entry.title)"
                            return true
                        } else {
                            failure = "Could not move to this chapter"
                        }
                    } else {
                        failure = "Could not play this episode"
                    }
                } else {
                    failure = "Could not open this episode. Check that its audio file is available"
                }
            }
            warnings.append("\(entry.title): \(failure ?? "Unavailable")")
            if let next = playlist.nextIndex(after: index, wrapping: wrapping) {
                index = next
            } else {
                break
            }
        }
        if player.currentTrack != nil, player.isPlaying {
            _ = player.controller.pause()
        }
        if activeEntryID == nil {
            errorText = "None of these chapters could be played"
            endSession()
        } else {
            finish()
        }
        player.refresh()
        return false
    }

    private func applyRate(for entry: ChapterPlaylistEntry) {
        guard let player else { return }
        if let rate = entry.playbackRate {
            player.controller.setRate(rate)
            changedRate = true
        } else if changedRate {
            if let origin { player.controller.setRate(origin.rate) }
            changedRate = false
        }
    }

    private func recordCounters() {
        guard let player else { return }
        expectedSeekCount = player.controller.userSeekCount
        expectedStopCount = player.controller.playbackStopCount
        expectedFinishedCount = player.controller.finishedPlaybackCount
        expectedSleepCount = player.controller.sleepPauseCount + player.controller.sleepStoppedFinishCount
    }

    private func setCheckpoint(_ checkpoint: ChapterPlaylistCheckpoint?, playlistID: UUID) {
        guard let index = saved.playlists.firstIndex(where: { $0.id == playlistID }) else { return }
        if saved.playlists[index].checkpoint != checkpoint {
            saved.playlists[index].checkpoint = checkpoint
        }
    }

    func capturePosition() {
        guard let player, let entry = activeEntry, let playlistID = activePlaylistID else { return }
        if player.currentTrack?.id == entry.trackID,
           player.controller.finishedPlaybackCount == expectedFinishedCount {
            let time = player.currentTime
            if entry.contains(time) {
                lastPosition = time
            }
        }
        let safe = entry.contains(lastPosition) ? lastPosition : entry.startTime
        setCheckpoint(ChapterPlaylistCheckpoint(entryID: entry.id, position: safe), playlistID: playlistID)
    }

    private func persistProgress() {
        guard !loadFailed else { return }
        do {
            try store?.save(saved)
            lastSavedPosition = lastPosition
        } catch {
            errorText = "Could not save the chapter playlist position: \(error.localizedDescription)"
        }
    }

    public func check() {
        guard isActive, !transitioning else { return }
        guard let player, let entry = activeEntry else {
            endSession()
            return
        }
        let controller = player.controller
        let sleepCount = controller.sleepPauseCount + controller.sleepStoppedFinishCount
        if sleepCount != expectedSleepCount {
            if controller.finishedPlaybackCount != expectedFinishedCount
                || (player.currentTrack?.id == entry.trackID && player.currentTime >= entry.endTime - 0.05) {
                saveNextCheckpoint()
            } else {
                capturePosition()
            }
            persistProgress()
            endSession()
            statusText = "Chapter playlist paused by the sleep timer"
            return
        }
        if controller.finishedPlaybackCount != expectedFinishedCount {
            trackFinished()
            return
        }
        guard player.currentTrack?.id == entry.trackID else {
            interrupt("Chapter playlist ended because another episode was opened")
            return
        }
        if case .failed = controller.state {
            warnings.append("\(entry.title): The audio could not be played")
            advance(automatic: true)
            return
        }
        if controller.playbackStopCount != expectedStopCount || controller.state == .stopped || controller.state == .idle {
            persistProgress()
            endSession()
            statusText = "Chapter playlist stopped"
            return
        }
        if controller.userSeekCount != expectedSeekCount {
            expectedSeekCount = controller.userSeekCount
            let time = player.currentTime
            guard time.isFinite, time >= entry.startTime - 0.05, time <= entry.endTime else {
                interrupt("Chapter playlist ended because you moved outside the chapter")
                return
            }
        }
        let time = player.currentTime
        guard time.isFinite else {
            stop()
            errorText = "The current playback time is unavailable"
            return
        }
        if isWaiting { return }
        if time >= entry.endTime {
            if controller.isPlaying {
                advance(automatic: true)
            } else {
                saveNextCheckpoint()
                persistProgress()
                endSession()
                statusText = "Chapter playlist paused at the end of \(entry.title)"
            }
            return
        }
        if time < entry.startTime - 0.5 {
            interrupt("Chapter playlist ended because you moved outside the chapter")
            return
        }
        if entry.contains(time) {
            lastPosition = time
        }
        if abs(lastPosition - lastSavedPosition) >= 5 {
            capturePosition()
            persistProgress()
        }
    }

    private func trackFinished() {
        guard isActive, !transitioning, let player else { return }
        player.consumeChapterPlaylistFinishedTracks()
        let sleepCount = player.controller.sleepPauseCount + player.controller.sleepStoppedFinishCount
        if sleepCount != expectedSleepCount {
            saveNextCheckpoint()
            persistProgress()
            endSession()
            statusText = "Chapter playlist paused by the sleep timer"
            return
        }
        advance(automatic: true)
    }

    private func saveNextCheckpoint() {
        guard let playlist = activePlaylist, let index = activeIndex else { return }
        if let next = playlist.nextIndex(after: index, wrapping: playlist.repeats) {
            let entry = playlist.entries[next]
            setCheckpoint(ChapterPlaylistCheckpoint(entryID: entry.id, position: entry.startTime), playlistID: playlist.id)
        } else {
            setCheckpoint(nil, playlistID: playlist.id)
        }
    }

    private func advance(automatic: Bool) {
        guard let playlist = activePlaylist, let index = activeIndex else { return }
        pauseOwnedPlayback()
        guard let next = playlist.nextIndex(after: index, wrapping: playlist.repeats) else {
            finish()
            return
        }
        timedBreakTask?.cancel()
        timedBreakTask = nil
        let timed = playlist.timedBreakSeconds ?? 0
        let hold = automatic && (playlist.pausesBetweenChapters || timed > 0)
        let loaded = load(
            from: next,
            hold: hold,
            wrapping: playlist.repeats
        )
        if loaded, automatic, timed > 0, !playlist.pausesBetweenChapters, let entryID = activeEntryID {
            let playlistID = playlist.id
            statusText = "Break for \(Int(timed.rounded())) seconds"
            timedBreakTask = Task { @MainActor [weak self] in
                do {
                    try await Task.sleep(nanoseconds: UInt64(timed * 1_000_000_000))
                } catch {
                    return
                }
                guard let self, !Task.isCancelled,
                      self.activePlaylistID == playlistID,
                      self.activeEntryID == entryID,
                      self.isWaiting else { return }
                self.check()
                guard self.activePlaylistID == playlistID,
                      self.activeEntryID == entryID,
                      self.isWaiting else { return }
                self.togglePause()
            }
        }
    }

    public func next() {
        guard isActive else { return }
        advance(automatic: false)
    }

    public func previous() {
        guard let playlist = activePlaylist, let index = activeIndex else { return }
        if position - playlist.entries[index].startTime > 3 || index == 0 {
            _ = seek(to: playlist.entries[index].startTime)
            return
        }
        pauseOwnedPlayback()
        _ = load(from: index - 1, hold: false, wrapping: false)
    }

    public func playEntry(_ entryID: UUID, player: PlayerViewModel) {
        guard let selected = saved.selected else { return }
        if activePlaylistID == selected.id,
           let index = selected.entries.firstIndex(where: { $0.id == entryID }) {
            pauseOwnedPlayback()
            _ = load(from: index, hold: false, wrapping: selected.repeats)
        } else {
            _ = start(player: player, playlistID: selected.id, entryID: entryID)
        }
    }

    @discardableResult
    public func seek(to time: TimeInterval) -> Bool {
        guard let player, let entry = activeEntry, time.isFinite,
              player.currentTrack?.id == entry.trackID else { return false }
        let upper = max(entry.startTime, entry.endTime - 0.1)
        let target = min(upper, max(entry.startTime, time))
        guard player.seek(to: target) else {
            errorText = "Could not move within this chapter"
            return false
        }
        expectedSeekCount = player.controller.userSeekCount
        lastPosition = target
        capturePosition()
        persistProgress()
        return true
    }

    public func togglePause() {
        guard let player, let entry = activeEntry, player.currentTrack?.id == entry.trackID else { return }
        if player.isPlaying {
            capturePosition()
            pauseOwnedPlayback()
            persistProgress()
            statusText = "Paused \(entry.title)"
        } else {
            let before = lastPosition
            transitioning = true
            let started = player.controller.play()
            if started {
                if abs(player.currentTime - before) > 0.01 {
                    _ = player.controller.seek(to: before)
                }
                isWaiting = false
                timedBreakTask?.cancel()
                timedBreakTask = nil
                statusText = "Playing \(entry.title)"
            }
            recordCounters()
            transitioning = false
            player.refresh()
            if !started {
                errorText = "Could not resume this chapter"
            }
        }
    }

    public func stop() {
        guard isActive else { return }
        capturePosition()
        persistProgress()
        pauseOwnedPlayback()
        endSession()
        statusText = "Chapter playlist stopped. Your place was saved"
    }

    public func stopAndReturn() {
        if isActive { stop() }
        guard let player, let origin else { return }
        guard let track = player.batchTranscriptChapterTrack(origin.track.id) else {
            errorText = "The previous episode is no longer available"
            return
        }
        if !player.controller.queue.contains(where: { $0.id == track.id }) {
            _ = player.controller.enqueue(track)
        }
        guard player.controller.load(trackID: track.id), player.controller.seek(to: origin.position) else {
            errorText = "Could not return to the previous episode"
            return
        }
        player.controller.setRate(origin.rate)
        self.origin = nil
        changedRate = false
        canReturnToOrigin = false
        statusText = "Returned to \(player.displayTitle(for: track))"
        player.refresh()
    }

    public func dismissReturn() {
        canReturnToOrigin = false
        origin = nil
    }

    func reconcilePlayback(before: ChapterPlaylistState) {
        guard isActive, let playlistID = activePlaylistID, let entryID = activeEntryID, let player else { return }
        let previousEntry = before.playlists.first(where: { $0.id == playlistID })?.entries.first(where: { $0.id == entryID })
        let wasPlaying = player.isPlaying
        func pausePreviousEntry() {
            guard let previousEntry, player.currentTrack?.id == previousEntry.trackID, player.isPlaying else { return }
            _ = player.controller.pause()
            player.refresh()
        }
        guard let playlist = activePlaylist else {
            pausePreviousEntry()
            endSession()
            statusText = "Chapter playlist stopped because the playlist was removed"
            return
        }
        if let entry = playlist.entries.first(where: { $0.id == entryID }) {
            let old = before.playlists.first(where: { $0.id == playlistID })?.entries.first(where: { $0.id == entryID })
            if player.currentTrack?.id == entry.trackID {
                if !entry.contains(player.currentTime) {
                    _ = seek(to: entry.startTime)
                }
                if old?.playbackRate != entry.playbackRate {
                    applyRate(for: entry)
                }
            }
            return
        }
        let oldEntries = before.playlists.first(where: { $0.id == playlistID })?.entries ?? []
        guard let oldIndex = oldEntries.firstIndex(where: { $0.id == entryID }) else {
            pausePreviousEntry()
            endSession()
            return
        }
        let following = oldEntries.dropFirst(oldIndex + 1)
        if let successor = following.first(where: { old in playlist.entries.contains(where: { $0.id == old.id }) }),
           let index = playlist.entries.firstIndex(where: { $0.id == successor.id }) {
            pausePreviousEntry()
            _ = load(from: index, hold: !wasPlaying, wrapping: playlist.repeats)
        } else {
            pausePreviousEntry()
            finish()
        }
    }

    private func pauseOwnedPlayback() {
        guard let player, let entry = activeEntry,
              player.currentTrack?.id == entry.trackID, player.isPlaying else { return }
        _ = player.controller.pause()
        player.refresh()
    }

    private func finish() {
        pauseOwnedPlayback()
        if let playlistID = activePlaylistID {
            setCheckpoint(nil, playlistID: playlistID)
            persistProgress()
        }
        endSession()
        statusText = "Finished the chapter playlist"
    }

    private func interrupt(_ message: String) {
        if let entry = activeEntry, let playlistID = activePlaylistID {
            let safe = entry.contains(lastPosition) ? lastPosition : entry.startTime
            setCheckpoint(ChapterPlaylistCheckpoint(entryID: entry.id, position: safe), playlistID: playlistID)
            persistProgress()
        }
        endSession(restoreRate: false)
        canReturnToOrigin = false
        origin = nil
        statusText = message
    }

    private func endSession(restoreRate: Bool = true) {
        monitor?.cancel()
        monitor = nil
        if let player {
            player.controller.chapterPlaylistFinishHandler = nil
            if restoreRate && changedRate, let origin {
                player.controller.setRate(origin.rate)
            }
        }
        timedBreakTask?.cancel()
        timedBreakTask = nil
        changedRate = false
        activePlaylistID = nil
        activeEntryID = nil
        isWaiting = false
        canReturnToOrigin = origin != nil
    }
}

extension PlayerViewModel {
    func consumeChapterPlaylistFinishedTracks() {
        observedContinuousPlayFinishedCount = controller.finishedPlaybackCount
        observedContinuousPlaySleepStopCount = controller.sleepStoppedFinishCount
        observedShowAutoplayFinishedCount = controller.finishedPlaybackCount
        observedShowAutoplaySleepStopCount = controller.sleepStoppedFinishCount
        observedTrackGapFinishedCount = controller.finishedPlaybackCount
        observedTrackGapSleepStopCount = controller.sleepStoppedFinishCount
    }
}
