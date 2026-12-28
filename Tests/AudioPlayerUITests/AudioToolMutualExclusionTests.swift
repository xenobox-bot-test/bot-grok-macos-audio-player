import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class AudioToolMutualExclusionTests: XCTestCase {
    private struct Tool {
        let name: String
        let start: () -> Bool
        let active: () -> Bool
        let stop: () -> Void
    }

    private var directory: URL!
    private var player: PlayerViewModel!
    private var tools: [Tool] = []

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("audio-tool-exclusion-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let a = AudioTrack(url: directory.appendingPathComponent("a.mp3"), title: "First", duration: 100, kind: .podcast)
        let b = AudioTrack(url: directory.appendingPathComponent("b.mp3"), title: "Second", duration: 100, kind: .podcast)
        for track in [a, b] {
            try Data([1, 2, 3]).write(to: track.url)
        }
        let chapter = Chapter(trackID: a.id, title: "Opening", startTime: 0)
        player = PlayerViewModel(
            library: [a, b],
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: StubAudioEngine()),
            chapters: [chapter]
        )
        let p = player!
        let c = p.chapterPlaylists
        c.automaticMonitoring = false

        c.cueAlbums.connect(player: p)
        c.plsPlaylists.connect(player: p)
        c.recordingComparisons.connect(player: p)
        c.branchingStories.connect(player: p)
        c.soundboards.connect(player: p)
        c.listeningTournaments.connect(player: p)
        c.audiobooks.connect(player: p)
        c.audioCourses.connect(player: p)
        c.listeningClubs.connect(player: p)
        c.audacityLabels.connect(player: p)
        c.podcastErrata.connect(player: p)
        c.contentWarnings.connect(player: p)
        c.bilingualSubtitles.connect(player: p)
        c.listeningMoodMaps.connect(player: p)
        c.listeningCoverage.connect(player: p)
        c.guidedBreathing.connect(player: p)
        c.episodePreviewSampler.connect(player: p)
        c.dramaGuides.connect(player: p)
        c.podcastDecisions.connect(player: p)
        c.podcastExperiments.connect(player: p)
        c.expiringAudio.connect(player: p)
        c.audioPresentations.connect(player: p)
        c.podcastLectureOutlines.connect(player: p)
        c.episodeSittingPlans.connect(player: p)
        c.podcastOpinionSurveys.connect(player: p)
        c.audioPrivacyReviews.connect(player: p)
        c.audioMeetingMinutes.connect(player: p)
        c.podcastTutorials.connect(player: p)
        c.audioQualityReports.connect(player: p)
        c.podcastDubbingProjects.connect(player: p)
        c.fieldRecordingJournals.connect(player: p)
        c.audioAuctions.connect(player: p)
        c.audioFamilyTrees.connect(player: p)
        c.podcastInterviewPreps.connect(player: p)
        c.podcastListenerMailbags.connect(player: p)
        c.podcastAdBreaks.connect(player: p)
        c.podcastAudioJigsaws.connect(player: p)
        c.podcastWordSearches.connect(player: p)
        c.podcastRecordingSchedules.connect(player: p)
        c.podcastCrowdfundings.connect(player: p)
        c.podcastTeleprompters.connect(player: p)
        c.podcastRankedVotings.connect(player: p)
        c.podcastVersionAlignments.connect(player: p)
        c.podcastVideoShots.connect(player: p)
        c.podcastListeningBingos.connect(player: p)
        c.podcastStudioEquipment.connect(player: p)
        c.podcastAudioDescriptions.connect(player: p)
        c.podcastProductionBudgets.connect(player: p)
        c.podcastCutPlans.connect(player: p)
        c.podcastSponsorships.connect(player: p)
        c.podcastLiveShows.connect(player: p)
        c.audioMuseumExhibitions.connect(player: p)
        c.audioEscapeRooms.connect(player: p)
        c.sportsMatchLogs.connect(player: p)
        c.foleyCueSheets.connect(player: p)
        c.podcastRightsClearances.connect(player: p)
        c.audioMysteryCases.connect(player: p)
        c.oralHistoryArchives.connect(player: p)
        c.listeningScavengerHunts.connect(player: p)
        c.podcastDataNotebooks.connect(player: p)
        c.productWishlists.connect(player: p)
        c.rhythmMaps.connect(player: p)
        c.audioIntervals.connect(player: p)
        c.loopPractice.connect(player: p)

        let cue = try XCTUnwrap(c.cueAlbums.createFromLibrary(a.id))
        tools.append(Tool(name: "CUE", start: { c.cueAlbums.resume(cue) },
                          active: { c.cueAlbums.isActive }, stop: { c.cueAlbums.stop() }))

        let pls = try XCTUnwrap(c.plsPlaylists.create(name: "Playlist"))
        XCTAssertTrue(c.plsPlaylists.add(b.id, to: pls))
        tools.append(Tool(name: "PLS", start: { c.plsPlaylists.resume(pls) },
                          active: { c.plsPlaylists.isActive }, stop: { c.plsPlaylists.stop() }))

        let comparison = try XCTUnwrap(c.recordingComparisons.create(name: "Compare", trackA: a.id, trackB: b.id))
        tools.append(Tool(name: "Comparison", start: { c.recordingComparisons.play(comparison, side: .a, at: 0) },
                          active: { c.recordingComparisons.isActive }, stop: { c.recordingComparisons.stop() }))

        let story = try XCTUnwrap(c.branchingStories.create(name: "Story", openingTrackID: a.id))
        tools.append(Tool(name: "Story", start: { c.branchingStories.resume(story) },
                          active: { c.branchingStories.isActive }, stop: { c.branchingStories.stop() }))

        let board = try XCTUnwrap(c.soundboards.create(name: "Board"))
        let pad = SoundboardPad(name: "Pad", audio: AudioToolSegment(track: b))
        XCTAssertTrue(c.soundboards.savePad(pad, in: board))
        tools.append(Tool(name: "Soundboard", start: { c.soundboards.trigger(pad.id, in: board) },
                          active: { c.soundboards.isActive }, stop: { c.soundboards.stop() }))

        let tournament = try XCTUnwrap(c.listeningTournaments.create(name: "Tournament", trackIDs: [a.id, b.id]))
        let match = try XCTUnwrap(c.listeningTournaments.state.selected?.nextMatch)
        tools.append(Tool(name: "Tournament",
                          start: { c.listeningTournaments.play(tournament, matchID: match.id, side: .first) },
                          active: { c.listeningTournaments.isActive }, stop: { c.listeningTournaments.stop() }))

        let book = try XCTUnwrap(c.audiobooks.create(name: "Book", trackIDs: [a.id, b.id]))
        tools.append(Tool(name: "Audiobook", start: { c.audiobooks.play(book) },
                          active: { c.audiobooks.isActive }, stop: { c.audiobooks.stop() }))

        let course = try XCTUnwrap(c.audioCourses.create(name: "Course"))
        XCTAssertTrue(c.audioCourses.addLessons([a.id], to: course))
        let lesson = try XCTUnwrap(c.audioCourses.state.selected?.lessons.first)
        tools.append(Tool(name: "Course", start: { c.audioCourses.play(lesson.id, in: course) },
                          active: { c.audioCourses.isActive }, stop: { c.audioCourses.stop() }))

        let club = try XCTUnwrap(c.listeningClubs.create(name: "Club", firstMember: "Alex"))
        XCTAssertTrue(c.listeningClubs.nominate(b.id, in: club))
        let episode = try XCTUnwrap(c.listeningClubs.state.selected?.episodes.first)
        tools.append(Tool(name: "Club", start: { c.listeningClubs.play(episode.id, in: club) },
                          active: { c.listeningClubs.isActive }, stop: { c.listeningClubs.stop() }))

        var labels = try AudacityLabelProject(name: "Labels", track: a)
        try labels.importLabels([AudacityLabel(start: 0, end: 20, text: "Opening")], replacing: true)
        let labelID = try XCTUnwrap(c.audacityLabels.add(labels))
        tools.append(Tool(name: "Labels", start: { c.audacityLabels.play(labelID) },
                          active: { c.audacityLabels.isActive }, stop: { c.audacityLabels.stop() }))

        let errata = try XCTUnwrap(c.podcastErrata.add(try PodcastErrataProject(name: "Corrections", track: b)))
        tools.append(Tool(name: "Corrections", start: { c.podcastErrata.play(errata) },
                          active: { c.podcastErrata.isActive }, stop: { c.podcastErrata.stop() }))

        let interval = try XCTUnwrap(c.audioIntervals.add(try AudioIntervalProgram(name: "Intervals", track: a)))
        tools.append(Tool(name: "Intervals", start: { c.audioIntervals.play(interval) },
                          active: { c.audioIntervals.isActive }, stop: { c.audioIntervals.stop() }))

        let warnings = try XCTUnwrap(c.contentWarnings.add(try ContentWarningProject(name: "Warnings", track: a)))
        tools.append(Tool(name: "Content Warnings", start: { c.contentWarnings.play(warnings) },
                          active: { c.contentWarnings.isActive }, stop: { c.contentWarnings.stop() }))

        let bilingual = try XCTUnwrap(c.bilingualSubtitles.add(try BilingualSubtitleProject(name: "Subtitles", track: a)))
        tools.append(Tool(name: "Bilingual Subtitles", start: { c.bilingualSubtitles.play(bilingual) },
                          active: { c.bilingualSubtitles.isActive }, stop: { c.bilingualSubtitles.stop() }))

        let moodMap = try XCTUnwrap(c.listeningMoodMaps.add(try ListeningMoodProject(name: "Moods", track: a)))
        tools.append(Tool(name: "Mood Map", start: { c.listeningMoodMaps.play(moodMap) },
                          active: { c.listeningMoodMaps.isActive }, stop: { c.listeningMoodMaps.stop() }))

        let listeningCoverageID = try XCTUnwrap(c.listeningCoverage.add(try ListeningCoverageProject(name: "Listening Coverage", track: a)))
        tools.append(Tool(name: "Listening Coverage", start: { c.listeningCoverage.play(listeningCoverageID) },
                          active: { c.listeningCoverage.isActive }, stop: { c.listeningCoverage.stop() }))

        let guidedBreathingID = try XCTUnwrap(c.guidedBreathing.add(try GuidedBreathingProject(name: "Guided Breathing", track: a)))
        tools.append(Tool(name: "Guided Breathing", start: { c.guidedBreathing.play(guidedBreathingID) },
                          active: { c.guidedBreathing.isActive }, stop: { c.guidedBreathing.stop() }))

        let episodePreviewSamplerID = try XCTUnwrap(c.episodePreviewSampler.add(try EpisodePreviewProject(name: "Episode Preview Sampler", track: a)))
        tools.append(Tool(name: "Episode Preview Sampler", start: { c.episodePreviewSampler.play(episodePreviewSamplerID) },
                          active: { c.episodePreviewSampler.isActive }, stop: { c.episodePreviewSampler.stop() }))

        let rhythmMapsID = try XCTUnwrap(c.rhythmMaps.add(try RhythmMapProject(name: "Rhythm Map", track: a)))
        tools.append(Tool(name: "Rhythm Map", start: { c.rhythmMaps.play(rhythmMapsID) },
                          active: { c.rhythmMaps.isActive }, stop: { c.rhythmMaps.stop() }))

        let productWishlistsID = try XCTUnwrap(c.productWishlists.add(try ProductWishlistProject(name: "Product Wishlist", track: a)))
        tools.append(Tool(name: "Product Wishlist", start: { c.productWishlists.play(productWishlistsID) },
                          active: { c.productWishlists.isActive }, stop: { c.productWishlists.stop() }))

        let dramaGuidesID = try XCTUnwrap(c.dramaGuides.add(try DramaGuideProject(name: "Audio Drama Guide", track: a)))
        tools.append(Tool(name: "Audio Drama Guide", start: { c.dramaGuides.play(dramaGuidesID) },
                          active: { c.dramaGuides.isActive }, stop: { c.dramaGuides.stop() }))

        let expiringAudioID = try XCTUnwrap(c.expiringAudio.add(try ExpiringAudioProject(name: "Time-Sensitive Audio", track: a)))
        tools.append(Tool(name: "Time-Sensitive Audio", start: { c.expiringAudio.play(expiringAudioID) },
                          active: { c.expiringAudio.isActive }, stop: { c.expiringAudio.stop() }))

        let podcastExperimentsID = try XCTUnwrap(c.podcastExperiments.add(try PodcastExperimentProject(name: "Podcast Experiment Log", track: a)))
        XCTAssertTrue(c.podcastExperiments.edit(podcastExperimentsID) {
            try $0.save(PodcastExperiment(title: "Morning walk", start: 10, end: 30, metric: "Minutes"))
        })
        tools.append(Tool(name: "Podcast Experiment Log", start: { c.podcastExperiments.play(podcastExperimentsID) },
                          active: { c.podcastExperiments.isActive }, stop: { c.podcastExperiments.stop() }))

        let podcastDecisionsID = try XCTUnwrap(c.podcastDecisions.add(try PodcastDecisionProject(name: "Podcast Decision Matrix", track: a)))
        XCTAssertTrue(c.podcastDecisions.edit(podcastDecisionsID) {
            try $0.saveOption(PodcastDecisionOption(title: "First option", start: 10, end: 30))
        })
        tools.append(Tool(name: "Podcast Decision Matrix", start: { c.podcastDecisions.play(podcastDecisionsID) },
                          active: { c.podcastDecisions.isActive }, stop: { c.podcastDecisions.stop() }))

        var podcastDataNotebooksProject = try PodcastDataProject(name: "Podcast Data Notebook", track: a)
        try podcastDataNotebooksProject.save(PodcastDataPoint(topic: "Distance", start: 10, end: 30, value: 2, unit: .kilometers))
        let podcastDataNotebooksID = try XCTUnwrap(c.podcastDataNotebooks.add(podcastDataNotebooksProject))
        tools.append(Tool(name: "Podcast Data Notebook", start: { c.podcastDataNotebooks.play(podcastDataNotebooksID) },
                          active: { c.podcastDataNotebooks.isActive }, stop: { c.podcastDataNotebooks.stop() }))

        var audioQualityReportsProject = try AudioQualityProject(name: "Audio Quality Report", track: a)
        try audioQualityReportsProject.save(AudioQualityIssue(kind: .clipping, severity: .severe, start: 10, end: 30))
        let audioQualityReportsID = try XCTUnwrap(c.audioQualityReports.add(audioQualityReportsProject))
        tools.append(Tool(name: "Audio Quality Report", start: { c.audioQualityReports.play(audioQualityReportsID) },
                          active: { c.audioQualityReports.isActive }, stop: { c.audioQualityReports.stop() }))

        var podcastDubbingProjectsProject = try PodcastDubbingProject(name: "Podcast Dubbing Studio", track: a)
        try podcastDubbingProjectsProject.save(PodcastDubbingLine(character: "Host", start: 10, end: 30, original: "Welcome"))
        let podcastDubbingProjectsID = try XCTUnwrap(c.podcastDubbingProjects.add(podcastDubbingProjectsProject))
        tools.append(Tool(name: "Podcast Dubbing Studio", start: { c.podcastDubbingProjects.play(podcastDubbingProjectsID) },
                          active: { c.podcastDubbingProjects.isActive }, stop: { c.podcastDubbingProjects.stop() }))

        var audioMysteryCasesProject = try AudioMysteryProject(name: "Audio Mystery Casebook", track: a)
        try audioMysteryCasesProject.save(MysteryClue(title: "Door", start: 10, end: 30))
        let audioMysteryCasesID = try XCTUnwrap(c.audioMysteryCases.add(audioMysteryCasesProject))
        tools.append(Tool(name: "Audio Mystery Casebook", start: { c.audioMysteryCases.play(audioMysteryCasesID) },
                          active: { c.audioMysteryCases.isActive }, stop: { c.audioMysteryCases.stop() }))

        var podcastRightsClearancesProject = try PodcastRightsProject(name: "Podcast Rights Clearance", track: a)
        try podcastRightsClearancesProject.save(PodcastRightsAsset(title: "Theme", start: 10, end: 30))
        let podcastRightsClearancesID = try XCTUnwrap(c.podcastRightsClearances.add(podcastRightsClearancesProject))
        tools.append(Tool(name: "Podcast Rights Clearance", start: { c.podcastRightsClearances.play(podcastRightsClearancesID) },
                          active: { c.podcastRightsClearances.isActive }, stop: { c.podcastRightsClearances.stop() }))

        var fieldRecordingJournalsProject = try FieldRecordingProject(name: "Field Recording Journal", track: a)
        try fieldRecordingJournalsProject.save(FieldObservation(description: "Bird call", start: 10, end: 30))
        let fieldRecordingJournalsID = try XCTUnwrap(c.fieldRecordingJournals.add(fieldRecordingJournalsProject))
        tools.append(Tool(name: "Field Recording Journal", start: { c.fieldRecordingJournals.play(fieldRecordingJournalsID) },
                          active: { c.fieldRecordingJournals.isActive }, stop: { c.fieldRecordingJournals.stop() }))

        var foleyCueSheetsProject = try FoleyProject(name: "Foley Cue Sheet", track: a)
        try foleyCueSheetsProject.save(FoleyCue(title: "Door slam", start: 10, end: 30))
        let foleyCueSheetsID = try XCTUnwrap(c.foleyCueSheets.add(foleyCueSheetsProject))
        tools.append(Tool(name: "Foley Cue Sheet", start: { c.foleyCueSheets.play(foleyCueSheetsID) },
                          active: { c.foleyCueSheets.isActive }, stop: { c.foleyCueSheets.stop() }))

        var sportsMatchLogsProject = try SportsMatchProject(name: "Sports Match Log", track: a)
        try sportsMatchLogsProject.save(SportsMatchEvent(title: "Opening goal", start: 10, end: 30))
        let sportsMatchLogsID = try XCTUnwrap(c.sportsMatchLogs.add(sportsMatchLogsProject))
        tools.append(Tool(name: "Sports Match Log", start: { c.sportsMatchLogs.play(sportsMatchLogsID) },
                          active: { c.sportsMatchLogs.isActive }, stop: { c.sportsMatchLogs.stop() }))

        var audioEscapeRoomsProject = try AudioEscapeRoomProject(name: "Audio Escape Room", track: a)
        try audioEscapeRoomsProject.save(EscapePuzzle(title: "Opening lock", start: 10, end: 30, question: "What opens the door?", answer: "Key"))
        let audioEscapeRoomsID = try XCTUnwrap(c.audioEscapeRooms.add(audioEscapeRoomsProject))
        tools.append(Tool(name: "Audio Escape Room", start: { c.audioEscapeRooms.play(audioEscapeRoomsID) },
                          active: { c.audioEscapeRooms.isActive }, stop: { c.audioEscapeRooms.stop() }))

        var audioMuseumExhibitionsProject = try AudioMuseumProject(name: "Audio Museum Exhibition", track: a)
        try audioMuseumExhibitionsProject.save(MuseumExhibit(title: "Opening exhibit", start: 10, end: 30))
        try audioMuseumExhibitionsProject.planTour()
        let audioMuseumExhibitionsID = try XCTUnwrap(c.audioMuseumExhibitions.add(audioMuseumExhibitionsProject))
        tools.append(Tool(name: "Audio Museum Exhibition", start: { c.audioMuseumExhibitions.play(audioMuseumExhibitionsID) },
                          active: { c.audioMuseumExhibitions.isActive }, stop: { c.audioMuseumExhibitions.stop() }))

        var audioFamilyTreesProject = try AudioFamilyTreeProject(name: "Audio Family Tree", track: a)
        try audioFamilyTreesProject.save(FamilyTreePerson(name: "Henry", start: 10, end: 30, deathYear: 1970))
        let audioFamilyTreesID = try XCTUnwrap(c.audioFamilyTrees.add(audioFamilyTreesProject))
        tools.append(Tool(name: "Audio Family Tree", start: { c.audioFamilyTrees.play(audioFamilyTreesID) },
                          active: { c.audioFamilyTrees.isActive }, stop: { c.audioFamilyTrees.stop() }))

        var podcastLiveShowsProject = try PodcastLiveShowProject(name: "Podcast Live Show", track: a)
        try podcastLiveShowsProject.save(LiveShowCue(title: "Opening", start: 10, end: 30, owner: "Mina"))
        let podcastLiveShowsID = try XCTUnwrap(c.podcastLiveShows.add(podcastLiveShowsProject))
        tools.append(Tool(name: "Podcast Live Show", start: { c.podcastLiveShows.play(podcastLiveShowsID) },
                          active: { c.podcastLiveShows.isActive }, stop: { c.podcastLiveShows.stop() }))

        var podcastSponsorshipsProject = try PodcastSponsorshipProject(name: "Podcast Sponsorship Ledger", track: a)
        try podcastSponsorshipsProject.save(SponsorshipRead(sponsor: "Acme", start: 10, end: 30, fee: 5000))
        let podcastSponsorshipsID = try XCTUnwrap(c.podcastSponsorships.add(podcastSponsorshipsProject))
        tools.append(Tool(name: "Podcast Sponsorship Ledger", start: { c.podcastSponsorships.play(podcastSponsorshipsID) },
                          active: { c.podcastSponsorships.isActive }, stop: { c.podcastSponsorships.stop() }))

        var podcastInterviewPrepsProject = try PodcastInterviewPrepProject(name: "Podcast Interview Preparation", track: a)
        try podcastInterviewPrepsProject.save(InterviewQuestion(text: "How did you start?", start: 10, end: 30))
        let podcastInterviewPrepsID = try XCTUnwrap(c.podcastInterviewPreps.add(podcastInterviewPrepsProject))
        tools.append(Tool(name: "Podcast Interview Preparation", start: { c.podcastInterviewPreps.play(podcastInterviewPrepsID) },
                          active: { c.podcastInterviewPreps.isActive }, stop: { c.podcastInterviewPreps.stop() }))

        var podcastListenerMailbagsProject = try PodcastListenerMailbagProject(name: "Podcast Listener Mailbag", track: a)
        try podcastListenerMailbagsProject.save(ListenerLetter(sender: "Mina", subject: "Question", message: "Hello", start: 10, end: 30, permission: .allowed))
        let podcastListenerMailbagsID = try XCTUnwrap(c.podcastListenerMailbags.add(podcastListenerMailbagsProject))
        tools.append(Tool(name: "Podcast Listener Mailbag", start: { c.podcastListenerMailbags.play(podcastListenerMailbagsID) },
                          active: { c.podcastListenerMailbags.isActive }, stop: { c.podcastListenerMailbags.stop() }))
        var podcastAdBreaksProject = try PodcastAdBreaksProject(name: "Podcast Ad Breaks", track: a)
        try podcastAdBreaksProject.save(PodcastAdBreak(title: "Opening break", start: 10, end: 30))
        let podcastAdBreaksID = try XCTUnwrap(c.podcastAdBreaks.add(podcastAdBreaksProject))
        tools.append(Tool(name: "Podcast Ad Breaks", start: { c.podcastAdBreaks.play(podcastAdBreaksID) },
                          active: { c.podcastAdBreaks.isActive }, stop: { c.podcastAdBreaks.stop() }))
        var podcastAudioJigsawsProject = try PodcastAudioJigsawProject(name: "Podcast Audio Jigsaw", track: a)
        try podcastAudioJigsawsProject.save(PodcastJigsawPiece(title: "Opening piece", start: 10, end: 30))
        let podcastAudioJigsawsID = try XCTUnwrap(c.podcastAudioJigsaws.add(podcastAudioJigsawsProject))
        tools.append(Tool(name: "Podcast Audio Jigsaw", start: { c.podcastAudioJigsaws.play(podcastAudioJigsawsID) },
                          active: { c.podcastAudioJigsaws.isActive }, stop: { c.podcastAudioJigsaws.stop() }))
        var podcastWordSearchesProject = try PodcastWordSearchProject(name: "Podcast Word Search", track: a)
        try podcastWordSearchesProject.save(PodcastWordSearchEntry(word: "OPENING", start: 10, end: 30))
        let podcastWordSearchesID = try XCTUnwrap(c.podcastWordSearches.add(podcastWordSearchesProject))
        tools.append(Tool(name: "Podcast Word Search", start: { c.podcastWordSearches.play(podcastWordSearchesID) },
                          active: { c.podcastWordSearches.isActive }, stop: { c.podcastWordSearches.stop() }))
        var podcastRecordingSchedulesProject = try PodcastRecordingScheduleProject(name: "Podcast Recording Schedule", track: a)
        try podcastRecordingSchedulesProject.saveParticipant(PodcastRecordingParticipant(name: "Host", timeZoneID: "UTC", availability: [PodcastAvailabilityWindow(start: Date(timeIntervalSince1970: 1800000000), end: Date(timeIntervalSince1970: 1800003600))]))
        try podcastRecordingSchedulesProject.saveSession(PodcastRecordingSession(title: "Interview", start: Date(timeIntervalSince1970: 1800000000), end: Date(timeIntervalSince1970: 1800003600), audioStart: 10, audioEnd: 30))
        let podcastRecordingSchedulesID = try XCTUnwrap(c.podcastRecordingSchedules.add(podcastRecordingSchedulesProject))
        tools.append(Tool(name: "Podcast Recording Schedule", start: { c.podcastRecordingSchedules.play(podcastRecordingSchedulesID) },
                          active: { c.podcastRecordingSchedules.isActive }, stop: { c.podcastRecordingSchedules.stop() }))
        var podcastCrowdfundingsProject = try PodcastCrowdfundingProject(name: "Podcast Crowdfunding", track: a)
        try podcastCrowdfundingsProject.saveGoal(PodcastCrowdfundingGoal(title: "Bonus", threshold: 100, start: 10, end: 30))
        try podcastCrowdfundingsProject.savePledge(PodcastCrowdfundingPledge(supporter: "Mina", amount: 100))
        try podcastCrowdfundingsProject.setStatus(podcastCrowdfundingsProject.pledges[0].id, to: .received)
        let podcastCrowdfundingsID = try XCTUnwrap(c.podcastCrowdfundings.add(podcastCrowdfundingsProject))
        tools.append(Tool(name: "Podcast Crowdfunding", start: { c.podcastCrowdfundings.play(podcastCrowdfundingsID) },
                          active: { c.podcastCrowdfundings.isActive }, stop: { c.podcastCrowdfundings.stop() }))
        var podcastTelepromptersProject = try PodcastTeleprompterProject(name: "Podcast Teleprompter", track: a)
        try podcastTelepromptersProject.save(PodcastTeleprompterPage(text: "Welcome to the podcast", start: 10, end: 30))
        let podcastTelepromptersID = try XCTUnwrap(c.podcastTeleprompters.add(podcastTelepromptersProject))
        tools.append(Tool(name: "Podcast Teleprompter", start: { c.podcastTeleprompters.play(podcastTelepromptersID) },
                          active: { c.podcastTeleprompters.isActive }, stop: { c.podcastTeleprompters.stop() }))
        var podcastRankedVotingsProject = try PodcastRankedVotingProject(name: "Podcast Ranked Voting", track: a)
        try podcastRankedVotingsProject.saveCandidate(PodcastRankedCandidate(title: "Opening candidate", start: 10, end: 30))
        let podcastRankedVotingsID = try XCTUnwrap(c.podcastRankedVotings.add(podcastRankedVotingsProject))
        tools.append(Tool(name: "Podcast Ranked Voting", start: { c.podcastRankedVotings.play(podcastRankedVotingsID) },
                          active: { c.podcastRankedVotings.isActive }, stop: { c.podcastRankedVotings.stop() }))
        var podcastVersionAlignmentsProject = try PodcastVersionAlignmentProject(name: "Podcast Version Alignment", track: a)
        try podcastVersionAlignmentsProject.saveMarker(PodcastVersionMarker(title: "Opening marker", position: 10))
        let podcastVersionAlignmentsID = try XCTUnwrap(c.podcastVersionAlignments.add(podcastVersionAlignmentsProject))
        tools.append(Tool(name: "Podcast Version Alignment", start: { c.podcastVersionAlignments.play(podcastVersionAlignmentsID) },
                          active: { c.podcastVersionAlignments.isActive }, stop: { c.podcastVersionAlignments.stop() }))
        var podcastVideoShotsProject = try PodcastVideoShotsProject(name: "Podcast Video Shots", track: a)
        try podcastVideoShotsProject.save(PodcastVideoShot(title: "Opening shot", start: 10, end: 30))
        let podcastVideoShotsID = try XCTUnwrap(c.podcastVideoShots.add(podcastVideoShotsProject))
        tools.append(Tool(name: "Podcast Video Shots", start: { c.podcastVideoShots.play(podcastVideoShotsID) },
                          active: { c.podcastVideoShots.isActive }, stop: { c.podcastVideoShots.stop() }))
        var podcastListeningBingosProject = try PodcastListeningBingoProject(name: "Podcast Listening Bingo", track: a)
        try podcastListeningBingosProject.save(PodcastBingoClue(title: "Opening clue", start: 10, end: 30))
        let podcastListeningBingosID = try XCTUnwrap(c.podcastListeningBingos.add(podcastListeningBingosProject))
        tools.append(Tool(name: "Podcast Listening Bingo", start: { c.podcastListeningBingos.play(podcastListeningBingosID) },
                          active: { c.podcastListeningBingos.isActive }, stop: { c.podcastListeningBingos.stop() }))
        var podcastStudioEquipmentProject = try PodcastStudioEquipmentProject(name: "Podcast Studio Equipment", track: a)
        try podcastStudioEquipmentProject.save(StudioEquipmentReservation(title: "Opening", borrower: "Mina", start: 10, end: 30))
        let podcastStudioEquipmentID = try XCTUnwrap(c.podcastStudioEquipment.add(podcastStudioEquipmentProject))
        tools.append(Tool(name: "Podcast Studio Equipment", start: { c.podcastStudioEquipment.play(podcastStudioEquipmentID) },
                          active: { c.podcastStudioEquipment.isActive }, stop: { c.podcastStudioEquipment.stop() }))
        var podcastAudioDescriptionsProject = try PodcastAudioDescriptionProject(name: "Podcast Audio Descriptions", track: a)
        try podcastAudioDescriptionsProject.save(PodcastDescriptionCue(title: "Opening scene", narration: "Two hosts wave.", start: 10, end: 30))
        let podcastAudioDescriptionsID = try XCTUnwrap(c.podcastAudioDescriptions.add(podcastAudioDescriptionsProject))
        tools.append(Tool(name: "Podcast Audio Descriptions", start: { c.podcastAudioDescriptions.play(podcastAudioDescriptionsID) },
                          active: { c.podcastAudioDescriptions.isActive }, stop: { c.podcastAudioDescriptions.stop() }))

        var podcastProductionBudgetsProject = try PodcastProductionBudgetProject(name: "Podcast Production Budget", track: a)
        try podcastProductionBudgetsProject.save(ProductionExpense(title: "Studio", vendor: "Room A", start: 10, end: 30, estimated: 5000))
        let podcastProductionBudgetsID = try XCTUnwrap(c.podcastProductionBudgets.add(podcastProductionBudgetsProject))
        tools.append(Tool(name: "Podcast Production Budget", start: { c.podcastProductionBudgets.play(podcastProductionBudgetsID) },
                          active: { c.podcastProductionBudgets.isActive }, stop: { c.podcastProductionBudgets.stop() }))

        var podcastCutPlansProject = try PodcastCutPlanProject(name: "Podcast Cut Planner", track: a)
        try podcastCutPlansProject.save(PodcastCut(title: "Opening cut", start: 10, end: 30, status: .approved))
        let podcastCutPlansID = try XCTUnwrap(c.podcastCutPlans.add(podcastCutPlansProject))
        tools.append(Tool(name: "Podcast Cut Planner", start: { c.podcastCutPlans.play(podcastCutPlansID) },
                          active: { c.podcastCutPlans.isActive }, stop: { c.podcastCutPlans.stop() }))

        var audioAuctionsProject = try AudioAuctionProject(name: "Audio Auction", track: a)
        try audioAuctionsProject.save(AuctionLot(title: "Opening clip", start: 10, end: 30))
        let audioAuctionsID = try XCTUnwrap(c.audioAuctions.add(audioAuctionsProject))
        tools.append(Tool(name: "Audio Auction", start: { c.audioAuctions.play(audioAuctionsID) },
                          active: { c.audioAuctions.isActive }, stop: { c.audioAuctions.stop() }))

        var oralHistoryArchivesProject = try OralHistoryProject(name: "Oral History Archive", track: a)
        try oralHistoryArchivesProject.save(OralHistoryTestimony(title: "Childhood", narrator: "Anna", year: 1960, start: 10, end: 30))
        let oralHistoryArchivesID = try XCTUnwrap(c.oralHistoryArchives.add(oralHistoryArchivesProject))
        tools.append(Tool(name: "Oral History Archive", start: { c.oralHistoryArchives.play(oralHistoryArchivesID) },
                          active: { c.oralHistoryArchives.isActive }, stop: { c.oralHistoryArchives.stop() }))

        var listeningScavengerHuntsProject = try ListeningScavengerHuntProject(name: "Listening Scavenger Hunt", track: a)
        try listeningScavengerHuntsProject.save(ListeningHuntTarget(title: "Laughter", category: .sound, hint: "Listen for a joke", points: 10))
        let listeningScavengerHuntsID = try XCTUnwrap(c.listeningScavengerHunts.add(listeningScavengerHuntsProject))
        tools.append(Tool(name: "Listening Scavenger Hunt", start: { c.listeningScavengerHunts.play(listeningScavengerHuntsID) },
                          active: { c.listeningScavengerHunts.isActive }, stop: { c.listeningScavengerHunts.stop() }))

        var audioPresentationsProject = try AudioPresentationProject(name: "Audio Presentation Planner", track: a)
        try audioPresentationsProject.save(PresentationExcerpt(title: "Opening", audio: AudioToolSegment(track: a, start: 10, end: 30)))
        let audioPresentationsID = try XCTUnwrap(c.audioPresentations.add(audioPresentationsProject))
        tools.append(Tool(name: "Audio Presentation Planner", start: { c.audioPresentations.play(audioPresentationsID) },
                          active: { c.audioPresentations.isActive }, stop: { c.audioPresentations.stop() }))

        var podcastTutorialsProject = try PodcastTutorialProject(name: "Podcast Tutorial Walkthrough", track: a)
        try podcastTutorialsProject.save(TutorialStep(title: "First Step", start: 10, end: 30))
        let podcastTutorialsID = try XCTUnwrap(c.podcastTutorials.add(podcastTutorialsProject))
        tools.append(Tool(name: "Podcast Tutorial Walkthrough", start: { c.podcastTutorials.play(podcastTutorialsID) },
                          active: { c.podcastTutorials.isActive }, stop: { c.podcastTutorials.stop() }))

        var audioMeetingMinutesProject = try AudioMeetingProject(name: "Audio Meeting Minutes", track: a)
        try audioMeetingMinutesProject.save(MeetingAgendaItem(title: "Opening", start: 10, end: 30))
        let audioMeetingMinutesID = try XCTUnwrap(c.audioMeetingMinutes.add(audioMeetingMinutesProject))
        tools.append(Tool(name: "Audio Meeting Minutes", start: { c.audioMeetingMinutes.play(audioMeetingMinutesID) },
                          active: { c.audioMeetingMinutes.isActive }, stop: { c.audioMeetingMinutes.stop() }))

        var podcastLectureOutlinesProject = try PodcastLectureOutlineProject(name: "Podcast Lecture Outline", track: a)
        try podcastLectureOutlinesProject.save(LectureOutlineNode(title: "Opening", start: 10, end: 30))
        let podcastLectureOutlinesID = try XCTUnwrap(c.podcastLectureOutlines.add(podcastLectureOutlinesProject))
        tools.append(Tool(name: "Podcast Lecture Outline", start: { c.podcastLectureOutlines.play(podcastLectureOutlinesID) },
                          active: { c.podcastLectureOutlines.isActive }, stop: { c.podcastLectureOutlines.stop() }))

        var audioPrivacyReviewsProject = try AudioPrivacyProject(name: "Audio Privacy Review", track: a)
        try audioPrivacyReviewsProject.save(PrivacyDetail(title: "Opening", start: 10, end: 30))
        let audioPrivacyReviewsID = try XCTUnwrap(c.audioPrivacyReviews.add(audioPrivacyReviewsProject))
        tools.append(Tool(name: "Audio Privacy Review", start: { c.audioPrivacyReviews.play(audioPrivacyReviewsID) },
                          active: { c.audioPrivacyReviews.isActive }, stop: { c.audioPrivacyReviews.stop() }))

        var podcastOpinionSurveysProject = try PodcastOpinionSurveyProject(name: "Podcast Opinion Survey", track: a)
        try podcastOpinionSurveysProject.save(SurveyQuestion(prompt: "Opening", start: 10, end: 30))
        let podcastOpinionSurveysID = try XCTUnwrap(c.podcastOpinionSurveys.add(podcastOpinionSurveysProject))
        tools.append(Tool(name: "Podcast Opinion Survey", start: { c.podcastOpinionSurveys.play(podcastOpinionSurveysID) },
                          active: { c.podcastOpinionSurveys.isActive }, stop: { c.podcastOpinionSurveys.stop() }))

        var episodeSittingPlansProject = try EpisodeSittingProject(name: "Episode Sitting Planner", track: a)
        try episodeSittingPlansProject.save(SittingBreakPoint(title: "Opening", time: 30))
        try episodeSittingPlansProject.generatePlan()
        let episodeSittingPlansID = try XCTUnwrap(c.episodeSittingPlans.add(episodeSittingPlansProject))
        tools.append(Tool(name: "Episode Sitting Planner", start: { c.episodeSittingPlans.play(episodeSittingPlansID) },
                          active: { c.episodeSittingPlans.isActive }, stop: { c.episodeSittingPlans.stop() }))

        let candidate = try XCTUnwrap(c.candidates(for: a.id, player: p).first)
        let chapters = try XCTUnwrap(c.create(name: "Chapters", candidates: [candidate]))
        tools.append(Tool(name: "Chapters", start: { c.start(player: p, playlistID: chapters) },
                          active: { c.isActive }, stop: { c.stop() }))

        let loop = try XCTUnwrap(c.loopPractice.save(
            LoopPracticeSegment(trackID: b.id, episodeTitle: b.title, title: "Phrase", start: 10, end: 20)
        ))
        tools.append(Tool(name: "Loop", start: { c.loopPractice.start(loop) },
                          active: { c.loopPractice.isActive }, stop: { c.loopPractice.stop() }))
    }

    override func tearDown() async throws {
        for tool in tools where tool.active() {
            tool.stop()
        }
        tools = []
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    func testEveryToolStopsEveryOtherTool() throws {
        XCTAssertEqual(tools.count, 65)
        for previous in tools.indices {
            for next in tools.indices where previous != next {
                let from = tools[previous]
                let to = tools[next]
                let context = "\(from.name) to \(to.name)"
                XCTAssertTrue(from.start(), context)
                XCTAssertTrue(from.active(), context)
                XCTAssertTrue(to.start(), context)
                XCTAssertTrue(player.isPlaying, context)
                for index in tools.indices {
                    XCTAssertEqual(tools[index].active(), index == next, context + ": " + tools[index].name)
                }
                to.stop()
            }
        }
    }

    func testMainPlayerTakesOverFromEveryTool() throws {
        let track = try XCTUnwrap(player.library.last)
        for tool in tools {
            XCTAssertTrue(tool.start(), tool.name)
            XCTAssertTrue(player.playFromLibrary(trackID: track.id), tool.name)
            XCTAssertFalse(tool.active(), tool.name)
            XCTAssertTrue(player.isPlaying, tool.name)
            XCTAssertEqual(player.currentTrack?.id, track.id, tool.name)
        }
    }
}
