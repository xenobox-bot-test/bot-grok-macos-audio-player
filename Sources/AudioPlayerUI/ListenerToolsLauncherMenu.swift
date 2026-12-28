import SwiftUI

private enum ListenerToolSelection: String, Identifiable {
    case warnings
    case subtitles
    case moods
    case coverage
    case breathing
    case preview
    case rhythm
    case products
    case drama
    case decisions
    case experiments
    case expiring
    case audioPresentation
    case podcastLectureOutline
    case episodeSittingPlanner
    case podcastOpinionSurvey
    case audioPrivacyReview
    case audioMeeting
    case podcastTutorial
    case audioQuality
    case podcastDubbing
    case fieldRecordingJournals
    case audioAuctions
    case audioFamilyTrees
    case podcastInterviewPreps
    case podcastListenerMailbags
    case podcastAdBreaks
    case podcastAudioJigsaws
    case podcastWordSearches
    case podcastRecordingSchedules
    case podcastCrowdfundings
    case podcastTeleprompters
    case podcastRankedVotings
    case podcastVersionAlignments
    case podcastVideoShots
    case podcastListeningBingos
    case podcastStudioEquipment
    case podcastAudioDescriptions
    case podcastProductionBudgets
    case podcastCutPlans
    case podcastSponsorships
    case podcastLiveShows
    case audioMuseumExhibitions
    case audioEscapeRooms
    case sportsMatchLogs
    case foleyCueSheets
    case podcastRightsClearances
    case audioMysteryCases
    case oralHistoryArchive
    case listeningScavengerHunt
    case podcastData

    var id: String { rawValue }
}

struct ListenerToolsLauncherMenu: View {
    @ObservedObject var player: PlayerViewModel
    @State private var selection: ListenerToolSelection?

    var body: some View {
        Menu {
            Button("Content Warnings") { open(.warnings) }
            Button("Bilingual Subtitles") { open(.subtitles) }
            Button("Listening Mood Map") { open(.moods) }
            Button("Listening Coverage") { open(.coverage) }
            Button("Guided Breathing") { open(.breathing) }
            Button("Episode Preview Sampler") { open(.preview) }
            Button("Audio Drama Guide") { open(.drama) }
            Button("Podcast Decision Matrix") { open(.decisions) }
            Button("Podcast Experiment Log") { open(.experiments) }
            Button("Time-Sensitive Audio") { open(.expiring) }
            Button("Audio Presentation Planner") { open(.audioPresentation) }
            Button("Podcast Lecture Outline") { open(.podcastLectureOutline) }
            Button("Episode Sitting Planner") { open(.episodeSittingPlanner) }
            Button("Podcast Opinion Survey") { open(.podcastOpinionSurvey) }
            Button("Audio Privacy Review") { open(.audioPrivacyReview) }
            Button("Audio Meeting Minutes") { open(.audioMeeting) }
            Button("Podcast Tutorial Walkthrough") { open(.podcastTutorial) }
            Button("Audio Quality Report") { open(.audioQuality) }
            Button("Podcast Dubbing Studio") { open(.podcastDubbing) }
            Button("Field Recording Journal") { open(.fieldRecordingJournals) }
            Button("Audio Auction") { open(.audioAuctions) }
            Button("Audio Family Tree") { open(.audioFamilyTrees) }
            Button("Podcast Interview Preparation") { open(.podcastInterviewPreps) }
            Button("Podcast Listener Mailbag") { open(.podcastListenerMailbags) }
            Button("Podcast Ad Breaks") { open(.podcastAdBreaks) }
            Button("Podcast Audio Jigsaw") { open(.podcastAudioJigsaws) }
            Button("Podcast Word Search") { open(.podcastWordSearches) }
            Button("Podcast Recording Schedule") { open(.podcastRecordingSchedules) }
            Button("Podcast Crowdfunding") { open(.podcastCrowdfundings) }
            Button("Podcast Teleprompter") { open(.podcastTeleprompters) }
            Button("Podcast Ranked Voting") { open(.podcastRankedVotings) }
            Button("Podcast Version Alignment") { open(.podcastVersionAlignments) }
            Button("Podcast Video Shots") { open(.podcastVideoShots) }
            Button("Podcast Listening Bingo") { open(.podcastListeningBingos) }
            Button("Podcast Studio Equipment") { open(.podcastStudioEquipment) }
            Button("Podcast Audio Descriptions") { open(.podcastAudioDescriptions) }
            Button("Podcast Production Budget") { open(.podcastProductionBudgets) }
            Button("Podcast Cut Planner") { open(.podcastCutPlans) }
            Button("Podcast Sponsorship Ledger") { open(.podcastSponsorships) }
            Button("Podcast Live Show") { open(.podcastLiveShows) }
            Button("Audio Museum Exhibition") { open(.audioMuseumExhibitions) }
            Button("Audio Escape Room") { open(.audioEscapeRooms) }
            Button("Sports Match Log") { open(.sportsMatchLogs) }
            Button("Foley Cue Sheet") { open(.foleyCueSheets) }
            Button("Podcast Rights Clearance") { open(.podcastRightsClearances) }
            Button("Audio Mystery Casebook") { open(.audioMysteryCases) }
            Button("Oral History Archive") { open(.oralHistoryArchive) }
            Button("Listening Scavenger Hunt") { open(.listeningScavengerHunt) }
            Button("Podcast Data Notebook") { open(.podcastData) }
            Button("Product Wishlist") { open(.products) }
            Button("Rhythm Map") { open(.rhythm) }
        } label: {
            Label("More Listening Tools", systemImage: "ellipsis.circle")
        }
        .fixedSize()
        .help("More Listening Tools")
        .accessibilityIdentifier("openMoreListeningTools")
        .sheet(item: $selection) { selected in
            switch selected {
            case .warnings:
                ContentWarningsView(player: player, model: player.contentWarnings,
                                    close: { selection = nil })
            case .subtitles:
                BilingualSubtitlesView(player: player, model: player.bilingualSubtitles,
                                       close: { selection = nil })
            case .rhythm:
                RhythmMapView(player: player, model: player.rhythmMaps,
                       close: { selection = nil })
            case .products:
                ProductWishlistView(player: player, model: player.productWishlists,
                       close: { selection = nil })
            case .podcastData:
                PodcastDataNotebookView(player: player, model: player.podcastDataNotebooks,
                       close: { selection = nil })
            case .podcastTutorial:
                PodcastTutorialView(player: player, model: player.podcastTutorials,
                       close: { selection = nil })
            case .audioMeeting:
                AudioMeetingMinutesView(player: player, model: player.audioMeetingMinutes,
                       close: { selection = nil })
            case .podcastLectureOutline:
                PodcastLectureOutlineView(player: player, model: player.podcastLectureOutlines,
                       close: { selection = nil })
            case .episodeSittingPlanner:
                EpisodeSittingPlannerView(player: player, model: player.episodeSittingPlans,
                       close: { selection = nil })
            case .podcastOpinionSurvey:
                PodcastOpinionSurveyView(player: player, model: player.podcastOpinionSurveys,
                       close: { selection = nil })
            case .audioPrivacyReview:
                AudioPrivacyReviewView(player: player, model: player.audioPrivacyReviews,
                       close: { selection = nil })
            case .listeningScavengerHunt:
                ListeningScavengerHuntView(player: player, model: player.listeningScavengerHunts, close: { selection = nil })
            case .oralHistoryArchive:
                OralHistoryArchiveView(player: player, model: player.oralHistoryArchives, close: { selection = nil })
            case .podcastDubbing:
                PodcastDubbingView(player: player, model: player.podcastDubbingProjects, close: { selection = nil })
            case .fieldRecordingJournals:
                FieldRecordingJournalView(player: player, model: player.fieldRecordingJournals, close: { selection = nil })
            case .audioAuctions:
                AudioAuctionView(player: player, model: player.audioAuctions, close: { selection = nil })
            case .audioFamilyTrees:
                AudioFamilyTreeView(player: player, model: player.audioFamilyTrees, close: { selection = nil })
            case .podcastInterviewPreps:
                PodcastInterviewPrepView(player: player, model: player.podcastInterviewPreps, close: { selection = nil })
            case .podcastListenerMailbags:
                PodcastListenerMailbagView(player: player, model: player.podcastListenerMailbags, close: { selection = nil })
            case .podcastAdBreaks:
                PodcastAdBreaksView(player: player, model: player.podcastAdBreaks, close: { selection = nil })
            case .podcastAudioJigsaws:
                PodcastAudioJigsawView(player: player, model: player.podcastAudioJigsaws, close: { selection = nil })
            case .podcastWordSearches:
                PodcastWordSearchView(player: player, model: player.podcastWordSearches, close: { selection = nil })
            case .podcastRecordingSchedules:
                PodcastRecordingScheduleView(player: player, model: player.podcastRecordingSchedules, close: { selection = nil })
            case .podcastCrowdfundings:
                PodcastCrowdfundingView(player: player, model: player.podcastCrowdfundings, close: { selection = nil })
            case .podcastTeleprompters:
                PodcastTeleprompterView(player: player, model: player.podcastTeleprompters, close: { selection = nil })
            case .podcastRankedVotings:
                PodcastRankedVotingView(player: player, model: player.podcastRankedVotings, close: { selection = nil })
            case .podcastVersionAlignments:
                PodcastVersionAlignmentView(player: player, model: player.podcastVersionAlignments, close: { selection = nil })
            case .podcastVideoShots:
                PodcastVideoShotsView(player: player, model: player.podcastVideoShots, close: { selection = nil })
            case .podcastListeningBingos:
                PodcastListeningBingoView(player: player, model: player.podcastListeningBingos, close: { selection = nil })
            case .podcastStudioEquipment:
                PodcastStudioEquipmentView(player: player, model: player.podcastStudioEquipment, close: { selection = nil })
            case .podcastAudioDescriptions:
                PodcastAudioDescriptionView(player: player, model: player.podcastAudioDescriptions, close: { selection = nil })
            case .podcastProductionBudgets:
                PodcastProductionBudgetView(player: player, model: player.podcastProductionBudgets, close: { selection = nil })
            case .podcastCutPlans:
                PodcastCutPlanView(player: player, model: player.podcastCutPlans, close: { selection = nil })
            case .podcastSponsorships:
                PodcastSponsorshipView(player: player, model: player.podcastSponsorships, close: { selection = nil })
            case .podcastLiveShows:
                PodcastLiveShowView(player: player, model: player.podcastLiveShows, close: { selection = nil })
            case .audioMuseumExhibitions:
                AudioMuseumExhibitionView(player: player, model: player.audioMuseumExhibitions, close: { selection = nil })
            case .audioEscapeRooms:
                AudioEscapeRoomView(player: player, model: player.audioEscapeRooms, close: { selection = nil })
            case .sportsMatchLogs:
                SportsMatchLogView(player: player, model: player.sportsMatchLogs, close: { selection = nil })
            case .foleyCueSheets:
                FoleyCueSheetView(player: player, model: player.foleyCueSheets, close: { selection = nil })
            case .podcastRightsClearances:
                PodcastRightsClearanceView(player: player, model: player.podcastRightsClearances, close: { selection = nil })
            case .audioMysteryCases:
                AudioMysteryCasebookView(player: player, model: player.audioMysteryCases, close: { selection = nil })
            case .audioQuality:
                AudioQualityReportView(player: player, model: player.audioQualityReports,
                       close: { selection = nil })
            case .audioPresentation:
                AudioPresentationView(player: player, model: player.audioPresentations,
                       close: { selection = nil })
            case .expiring:
                ExpiringAudioView(player: player, model: player.expiringAudio,
                       close: { selection = nil })
            case .experiments:
                PodcastExperimentView(player: player, model: player.podcastExperiments,
                       close: { selection = nil })
            case .decisions:
                PodcastDecisionView(player: player, model: player.podcastDecisions,
                       close: { selection = nil })
            case .drama:
                DramaGuideView(player: player, model: player.dramaGuides,
                       close: { selection = nil })
            case .preview:
                EpisodePreviewSamplerView(player: player, model: player.episodePreviewSampler,
                       close: { selection = nil })
            case .breathing:
                GuidedBreathingView(player: player, model: player.guidedBreathing,
                       close: { selection = nil })
            case .coverage:
                ListeningCoverageView(player: player, model: player.listeningCoverage,
                       close: { selection = nil })
            case .moods:
                ListeningMoodMapView(player: player, model: player.listeningMoodMaps,
                                     close: { selection = nil })
            }
        }
    }

    private func open(_ tool: ListenerToolSelection) {
        switch tool {
        case .warnings: player.contentWarnings.connect(player: player)
        case .subtitles: player.bilingualSubtitles.connect(player: player)
        case .moods: player.listeningMoodMaps.connect(player: player)
        case .coverage: player.listeningCoverage.connect(player: player)
        case .breathing: player.guidedBreathing.connect(player: player)
        case .preview: player.episodePreviewSampler.connect(player: player)
        case .drama: player.dramaGuides.connect(player: player)
        case .decisions: player.podcastDecisions.connect(player: player)
        case .experiments: player.podcastExperiments.connect(player: player)
        case .expiring: player.expiringAudio.connect(player: player)
        case .audioPresentation: player.audioPresentations.connect(player: player)
        case .podcastLectureOutline: player.podcastLectureOutlines.connect(player: player)
        case .episodeSittingPlanner: player.episodeSittingPlans.connect(player: player)
        case .podcastOpinionSurvey: player.podcastOpinionSurveys.connect(player: player)
        case .audioPrivacyReview: player.audioPrivacyReviews.connect(player: player)
        case .audioMeeting: player.audioMeetingMinutes.connect(player: player)
        case .podcastTutorial: player.podcastTutorials.connect(player: player)
        case .audioQuality: player.audioQualityReports.connect(player: player)
        case .podcastDubbing: player.podcastDubbingProjects.connect(player: player)
        case .fieldRecordingJournals: player.fieldRecordingJournals.connect(player: player)
        case .audioAuctions: player.audioAuctions.connect(player: player)
        case .audioFamilyTrees: player.audioFamilyTrees.connect(player: player)
        case .podcastInterviewPreps: player.podcastInterviewPreps.connect(player: player)
        case .podcastListenerMailbags: player.podcastListenerMailbags.connect(player: player)
        case .podcastAdBreaks: player.podcastAdBreaks.connect(player: player)
        case .podcastAudioJigsaws: player.podcastAudioJigsaws.connect(player: player)
        case .podcastWordSearches: player.podcastWordSearches.connect(player: player)
        case .podcastRankedVotings: player.podcastRankedVotings.connect(player: player)
        case .podcastRecordingSchedules: player.podcastRecordingSchedules.connect(player: player)
        case .podcastCrowdfundings: player.podcastCrowdfundings.connect(player: player)
        case .podcastTeleprompters: player.podcastTeleprompters.connect(player: player)
        case .podcastVersionAlignments: player.podcastVersionAlignments.connect(player: player)
        case .podcastVideoShots: player.podcastVideoShots.connect(player: player)
        case .podcastListeningBingos: player.podcastListeningBingos.connect(player: player)
        case .podcastStudioEquipment: player.podcastStudioEquipment.connect(player: player)
        case .podcastAudioDescriptions: player.podcastAudioDescriptions.connect(player: player)
        case .podcastProductionBudgets: player.podcastProductionBudgets.connect(player: player)
        case .podcastCutPlans: player.podcastCutPlans.connect(player: player)
        case .podcastSponsorships: player.podcastSponsorships.connect(player: player)
        case .podcastLiveShows: player.podcastLiveShows.connect(player: player)
        case .audioMuseumExhibitions: player.audioMuseumExhibitions.connect(player: player)
        case .audioEscapeRooms: player.audioEscapeRooms.connect(player: player)
        case .sportsMatchLogs: player.sportsMatchLogs.connect(player: player)
        case .foleyCueSheets: player.foleyCueSheets.connect(player: player)
        case .podcastRightsClearances: player.podcastRightsClearances.connect(player: player)
        case .audioMysteryCases: player.audioMysteryCases.connect(player: player)
        case .oralHistoryArchive: player.oralHistoryArchives.connect(player: player)
        case .listeningScavengerHunt: player.listeningScavengerHunts.connect(player: player)
        case .podcastData: player.podcastDataNotebooks.connect(player: player)
        case .products: player.productWishlists.connect(player: player)
        case .rhythm: player.rhythmMaps.connect(player: player)
        }
        selection = tool
    }
}
