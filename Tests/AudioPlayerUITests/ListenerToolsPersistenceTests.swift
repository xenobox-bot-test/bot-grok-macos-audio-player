import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ListenerToolsPersistenceTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var track: AudioTrack!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("listener-tools-persistence-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        track = AudioTrack(url: directory.appendingPathComponent("episode.mp3"),
                           title: "Episode", duration: 100, kind: .podcast)
        try Data([1, 2, 3]).write(to: track.url)
        engine = StubAudioEngine()
        player = PlayerViewModel(
            library: [track],
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: engine)
        )
        player.chapterPlaylists.automaticMonitoring = false
    }

    override func tearDown() async throws {
        player.chapterPlaylists.stop()
        player = nil
        engine = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func verify<Project: AudioProject>(_ first: Project, _ second: Project,
                                               file: StaticString = #filePath, line: UInt = #line) throws {
        let label = Project.kindName
        let url = directory.appendingPathComponent("\(UUID().uuidString).json")
        let store = StudyFileStore<AudioProjectState<Project>>(fileURL: url)
        let model = AudioProjectModel<Project>()
        model.attach(store)
        model.connect(player: player)
        defer { model.stop() }

        let firstID = try XCTUnwrap(model.add(first), label, file: file, line: line)
        let secondID = try XCTUnwrap(model.add(second), label, file: file, line: line)
        XCTAssertEqual(model.state.selectedID, secondID, label, file: file, line: line)

        let before = model.state
        for invalid in [-1.0, 100.0, 101.0, Double.nan, Double.infinity, -Double.infinity] {
            XCTAssertFalse(model.seek(firstID, to: invalid), label, file: file, line: line)
        }
        XCTAssertFalse(model.rename(firstID, to: "   "), label, file: file, line: line)
        XCTAssertFalse(model.rename(UUID(), to: "Missing"), label, file: file, line: line)
        XCTAssertFalse(model.delete(UUID()), label, file: file, line: line)
        XCTAssertEqual(model.state, before, label, file: file, line: line)

        model.select(firstID)
        XCTAssertTrue(model.rename(firstID, to: "  Renamed  "), label, file: file, line: line)
        XCTAssertEqual(model.project(firstID)?.name, "Renamed", label, file: file, line: line)

        let reloaded = AudioProjectModel<Project>()
        reloaded.attach(StudyFileStore<AudioProjectState<Project>>(fileURL: url))
        XCTAssertFalse(reloaded.loadFailed, label, file: file, line: line)
        XCTAssertEqual(reloaded.state, model.state, label, file: file, line: line)

        XCTAssertTrue(model.play(firstID), label + ": " + (model.errorText ?? ""), file: file, line: line)
        XCTAssertTrue(model.delete(firstID), label, file: file, line: line)
        XCTAssertFalse(model.isActive, label, file: file, line: line)
        XCTAssertEqual(model.state.projects.map(\.id), [secondID], label, file: file, line: line)
        XCTAssertEqual(model.state.selectedID, secondID, label, file: file, line: line)

        model.undo()
        XCTAssertEqual(Set(model.state.projects.map(\.id)), Set([firstID, secondID]), label, file: file, line: line)

        var object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any],
            file: file, line: line
        )
        var entries = try XCTUnwrap(object["projects"] as? [Any], file: file, line: line)
        entries.append(["damaged": true])
        entries.append(entries[0])
        object["projects"] = entries
        object["selectedID"] = "invalid"
        let damaged = try JSONSerialization.data(withJSONObject: object)
        try damaged.write(to: url)

        model.reload()
        XCTAssertTrue(model.loadFailed, label, file: file, line: line)
        XCTAssertFalse(model.play(secondID), label, file: file, line: line)
        XCTAssertFalse(model.delete(secondID), label, file: file, line: line)
        XCTAssertEqual(try Data(contentsOf: url), damaged, label, file: file, line: line)

        XCTAssertTrue(model.salvageUnreadableData(), label, file: file, line: line)
        XCTAssertFalse(model.loadFailed, label, file: file, line: line)
        XCTAssertEqual(Set(model.state.projects.map(\.id)), Set([firstID, secondID]), label, file: file, line: line)
        XCTAssertEqual(model.state.selectedID, model.state.projects.first?.id, label, file: file, line: line)
        XCTAssertEqual(try Data(contentsOf: url.appendingPathExtension("corrupt")), damaged, label, file: file, line: line)
        XCTAssertFalse(model.canUndo, label, file: file, line: line)

        XCTAssertTrue(model.delete(firstID), label, file: file, line: line)
        XCTAssertTrue(model.delete(secondID), label, file: file, line: line)
        XCTAssertNil(model.state.selectedID, label, file: file, line: line)
        XCTAssertEqual(try store.load()?.projects.count, 0, label, file: file, line: line)
    }

    private func check<Project: AudioProject>(_ make: (String, AudioTrack) throws -> Project,
                                              file: StaticString = #filePath, line: UInt = #line) throws {
        try verify(try make("First", track), try make("Second", track), file: file, line: line)
    }

    func testEveryListenerToolPersistsDeletesAndRecovers() throws {
        try check { name, track in
            var project = try AudioEscapeRoomProject(name: name, track: track)
            try project.save(EscapePuzzle(title: "Opening lock", start: 10, end: 30, question: "What opens the door?", answer: "Key"))
            return project
        }
        try check { name, track in
            var project = try AudioMuseumProject(name: name, track: track)
            try project.save(MuseumExhibit(title: "Opening exhibit", start: 10, end: 30))
            try project.planTour()
            return project
        }
        try check { name, track in
            var project = try PodcastLiveShowProject(name: name, track: track)
            try project.save(LiveShowCue(title: "Opening", start: 10, end: 30, owner: "Mina"))
            return project
        }
        try check { name, track in
            var project = try PodcastSponsorshipProject(name: name, track: track)
            try project.save(SponsorshipRead(sponsor: "Acme", start: 10, end: 30, fee: 5000))
            return project
        }
        try check { name, track in
            var project = try PodcastInterviewPrepProject(name: name, track: track)
            try project.save(InterviewQuestion(text: "How did you start?", start: 10, end: 30))
            return project
        }
        try check { name, track in
            var project = try PodcastListenerMailbagProject(name: name, track: track)
            try project.save(ListenerLetter(sender: "Mina", subject: "Question", message: "Hello", start: 10, end: 30, permission: .allowed))
            return project
        }
        try check { name, track in
            var project = try PodcastAdBreaksProject(name: name, track: track)
            try project.save(PodcastAdBreak(title: "Opening break", start: 10, end: 30))
            return project
        }
        try check { name, track in
            var project = try PodcastAudioJigsawProject(name: name, track: track)
            try project.save(PodcastJigsawPiece(title: "Opening piece", start: 10, end: 30))
            return project
        }
        try check { name, track in
            var project = try PodcastWordSearchProject(name: name, track: track)
            try project.save(PodcastWordSearchEntry(word: "OPENING", start: 10, end: 30))
            return project
        }
        try check { name, track in
            var project = try PodcastRecordingScheduleProject(name: name, track: track)
            try project.saveParticipant(PodcastRecordingParticipant(name: "Host", timeZoneID: "UTC", availability: [PodcastAvailabilityWindow(start: Date(timeIntervalSince1970: 1800000000), end: Date(timeIntervalSince1970: 1800003600))]))
            try project.saveSession(PodcastRecordingSession(title: "Interview", start: Date(timeIntervalSince1970: 1800000000), end: Date(timeIntervalSince1970: 1800003600), audioStart: 10, audioEnd: 30))
            return project
        }
        try check { name, track in
            var project = try PodcastCrowdfundingProject(name: name, track: track)
            try project.saveGoal(PodcastCrowdfundingGoal(title: "Bonus", threshold: 100, start: 10, end: 30))
            try project.savePledge(PodcastCrowdfundingPledge(supporter: "Mina", amount: 100))
            try project.setStatus(project.pledges[0].id, to: .received)
            return project
        }
        try check { name, track in
            var project = try PodcastTeleprompterProject(name: name, track: track)
            try project.save(PodcastTeleprompterPage(text: "Welcome to the podcast", start: 10, end: 30))
            return project
        }
        try check { name, track in
            var project = try PodcastRankedVotingProject(name: name, track: track)
            try project.saveCandidate(PodcastRankedCandidate(title: "Opening candidate", start: 10, end: 30))
            return project
        }
        try check { name, track in
            var project = try PodcastVersionAlignmentProject(name: name, track: track)
            try project.saveMarker(PodcastVersionMarker(title: "Opening marker", position: 10))
            return project
        }
        try check { name, track in
            var project = try PodcastVideoShotsProject(name: name, track: track)
            try project.save(PodcastVideoShot(title: "Opening shot", start: 10, end: 30))
            return project
        }
        try check { name, track in
            var project = try PodcastListeningBingoProject(name: name, track: track)
            try project.save(PodcastBingoClue(title: "Opening clue", start: 10, end: 30))
            return project
        }
        try check { name, track in
            var project = try PodcastStudioEquipmentProject(name: name, track: track)
            try project.save(StudioEquipmentReservation(title: "Opening", borrower: "Mina", start: 10, end: 30))
            return project
        }
        try check { name, track in
            var project = try PodcastAudioDescriptionProject(name: name, track: track)
            try project.save(PodcastDescriptionCue(title: "Opening scene", narration: "Two hosts wave.", start: 10, end: 30))
            return project
        }
        try check { name, track in
            var project = try PodcastProductionBudgetProject(name: name, track: track)
            try project.save(ProductionExpense(title: "Studio", vendor: "Room A", start: 10, end: 30, estimated: 5000))
            return project
        }
        try check { name, track in
            var project = try PodcastCutPlanProject(name: name, track: track)
            try project.save(PodcastCut(title: "Opening cut", start: 10, end: 30, status: .approved))
            return project
        }
        try check { name, track in
            var project = try AudioFamilyTreeProject(name: name, track: track)
            try project.save(FamilyTreePerson(name: "Henry", start: 10, end: 30, deathYear: 1970))
            return project
        }
        try check { name, track in
            var project = try AudioAuctionProject(name: name, track: track)
            try project.save(AuctionLot(title: "Opening clip", start: 10, end: 30))
            return project
        }
        try check { name, track in
            var project = try SportsMatchProject(name: name, track: track)
            try project.save(SportsMatchEvent(title: "Opening goal", start: 10, end: 30))
            return project
        }
        try check { name, track in
            var project = try FoleyProject(name: name, track: track)
            try project.save(FoleyCue(title: "Door slam", start: 10, end: 30))
            return project
        }
        try check { name, track in
            var project = try FieldRecordingProject(name: name, track: track)
            try project.save(FieldObservation(description: "Bird call", start: 10, end: 30))
            return project
        }
        try check { name, track in
            var project = try PodcastRightsProject(name: name, track: track)
            try project.save(PodcastRightsAsset(title: "Theme", start: 10, end: 30))
            return project
        }
        try check { name, track in
            var project = try AudioMysteryProject(name: name, track: track)
            try project.save(MysteryClue(title: "Door", start: 10, end: 30))
            return project
        }
        try check { name, track in
            var project = try PodcastDubbingProject(name: name, track: track)
            try project.save(PodcastDubbingLine(character: "Host", start: 10, end: 30, original: "Welcome"))
            return project
        }
        try check { name, track in
            var project = try OralHistoryProject(name: name, track: track)
            try project.save(OralHistoryTestimony(title: "Childhood", narrator: "Anna", year: 1960, start: 10, end: 30))
            return project
        }
        try check { name, track in
            var project = try ListeningScavengerHuntProject(name: name, track: track)
            try project.save(ListeningHuntTarget(title: "Laughter", category: .sound, hint: "Listen for a joke", points: 10))
            return project
        }
        try check { try ContentWarningProject(name: $0, track: $1) }
        try check { try BilingualSubtitleProject(name: $0, track: $1) }
        try check { try ListeningMoodProject(name: $0, track: $1) }
        try check { try ListeningCoverageProject(name: $0, track: $1) }
        try check { try GuidedBreathingProject(name: $0, track: $1) }
        try check { try EpisodePreviewProject(name: $0, track: $1) }
        try check { try RhythmMapProject(name: $0, track: $1) }
        try check { try ProductWishlistProject(name: $0, track: $1) }
        try check { try DramaGuideProject(name: $0, track: $1) }
        try check { try ExpiringAudioProject(name: $0, track: $1) }
        try check { name, track in
            var project = try PodcastTutorialProject(name: name, track: track)
            try project.save(TutorialStep(title: "First Step", start: 10, end: 30))
            return project
        }
        try check { name, track in
            var project = try AudioMeetingProject(name: name, track: track)
            try project.save(MeetingAgendaItem(title: "Opening", start: 10, end: 30))
            return project
        }
        try check { name, track in
            var project = try AudioPrivacyProject(name: name, track: track)
            try project.save(PrivacyDetail(title: "Opening", start: 10, end: 30))
            return project
        }
        try check { name, track in
            var project = try PodcastOpinionSurveyProject(name: name, track: track)
            try project.save(SurveyQuestion(prompt: "Opening", start: 10, end: 30))
            return project
        }
        try check { name, track in
            var project = try EpisodeSittingProject(name: name, track: track)
            try project.save(SittingBreakPoint(title: "Opening", time: 30))
            try project.generatePlan()
            return project
        }
        try check { name, track in
            var project = try PodcastLectureOutlineProject(name: name, track: track)
            try project.save(LectureOutlineNode(title: "Opening", start: 10, end: 30))
            return project
        }
        try check { name, track in
            var project = try AudioPresentationProject(name: name, track: track)
            try project.save(PresentationExcerpt(title: "Opening", audio: AudioToolSegment(track: track, start: 10, end: 30)))
            return project
        }
        try check { name, track in
            var project = try AudioQualityProject(name: name, track: track)
            try project.save(AudioQualityIssue(kind: .clipping, severity: .severe, start: 10, end: 30))
            return project
        }
        try check { name, track in
            var project = try PodcastDataProject(name: name, track: track)
            try project.save(PodcastDataPoint(topic: "Distance", start: 10, end: 30, value: 2, unit: .kilometers))
            return project
        }
        try check { name, track in
            var project = try PodcastExperimentProject(name: name, track: track)
            try project.setMode(.fullEpisode)
            return project
        }
        try check { name, track in
            var project = try PodcastDecisionProject(name: name, track: track)
            try project.setMode(.fullEpisode)
            return project
        }
    }

    func testAttachedListenerToolsKeepSeparateFilesAcrossStores() throws {
        let chapters = player.chapterPlaylists
        let firstURL = directory.appendingPathComponent("first.json")
        let secondURL = directory.appendingPathComponent("second.json")
        chapters.attach(StudyFileStore<ChapterPlaylistState>(fileURL: firstURL))

        let warnings = try XCTUnwrap(chapters.contentWarnings.add(try ContentWarningProject(name: "Warnings", track: track)))
        let subtitles = try XCTUnwrap(chapters.bilingualSubtitles.add(try BilingualSubtitleProject(name: "Subtitles", track: track)))
        let moods = try XCTUnwrap(chapters.listeningMoodMaps.add(try ListeningMoodProject(name: "Moods", track: track)))
        let coverage = try XCTUnwrap(chapters.listeningCoverage.add(try ListeningCoverageProject(name: "Coverage", track: track)))
        let breathing = try XCTUnwrap(chapters.guidedBreathing.add(try GuidedBreathingProject(name: "Breathing", track: track)))
        let preview = try XCTUnwrap(chapters.episodePreviewSampler.add(try EpisodePreviewProject(name: "Preview", track: track)))
        let rhythm = try XCTUnwrap(chapters.rhythmMaps.add(try RhythmMapProject(name: "Rhythm", track: track)))
        let products = try XCTUnwrap(chapters.productWishlists.add(try ProductWishlistProject(name: "Products", track: track)))
        let drama = try XCTUnwrap(chapters.dramaGuides.add(try DramaGuideProject(name: "Drama", track: track)))
        let expiring = try XCTUnwrap(chapters.expiringAudio.add(try ExpiringAudioProject(name: "Expiring", track: track)))
        var podcastTutorialsProject = try PodcastTutorialProject(name: "Podcast Tutorial Walkthrough", track: track)
        try podcastTutorialsProject.save(TutorialStep(title: "First Step", start: 10, end: 30))
        let podcastTutorials = try XCTUnwrap(chapters.podcastTutorials.add(podcastTutorialsProject))
        var audioMeetingMinutesProject = try AudioMeetingProject(name: "Audio Meeting Minutes", track: track)
        try audioMeetingMinutesProject.save(MeetingAgendaItem(title: "Opening", start: 10, end: 30))
        let audioMeetingMinutes = try XCTUnwrap(chapters.audioMeetingMinutes.add(audioMeetingMinutesProject))
        var podcastLectureOutlinesProject = try PodcastLectureOutlineProject(name: "Podcast Lecture Outline", track: track)
        try podcastLectureOutlinesProject.save(LectureOutlineNode(title: "Opening", start: 10, end: 30))
        let podcastLectureOutlines = try XCTUnwrap(chapters.podcastLectureOutlines.add(podcastLectureOutlinesProject))
        var episodeSittingPlansProject = try EpisodeSittingProject(name: "Episode Sitting Planner", track: track)
        try episodeSittingPlansProject.save(SittingBreakPoint(title: "Opening", time: 30))
        try episodeSittingPlansProject.generatePlan()
        let episodeSittingPlans = try XCTUnwrap(chapters.episodeSittingPlans.add(episodeSittingPlansProject))
        var podcastOpinionSurveysProject = try PodcastOpinionSurveyProject(name: "Podcast Opinion Survey", track: track)
        try podcastOpinionSurveysProject.save(SurveyQuestion(prompt: "Opening", start: 10, end: 30))
        let podcastOpinionSurveys = try XCTUnwrap(chapters.podcastOpinionSurveys.add(podcastOpinionSurveysProject))
        var audioPrivacyReviewsProject = try AudioPrivacyProject(name: "Audio Privacy Review", track: track)
        try audioPrivacyReviewsProject.save(PrivacyDetail(title: "Opening", start: 10, end: 30))
        let audioPrivacyReviews = try XCTUnwrap(chapters.audioPrivacyReviews.add(audioPrivacyReviewsProject))
        var audioPresentationsProject = try AudioPresentationProject(name: "Audio Presentation Planner", track: track)
        try audioPresentationsProject.save(PresentationExcerpt(title: "Opening", audio: AudioToolSegment(track: track, start: 10, end: 30)))
        let audioPresentations = try XCTUnwrap(chapters.audioPresentations.add(audioPresentationsProject))
        var audioQualityReportsProject = try AudioQualityProject(name: "Audio Quality Report", track: track)
        try audioQualityReportsProject.save(AudioQualityIssue(kind: .clipping, severity: .severe, start: 10, end: 30))
        let audioQualityReports = try XCTUnwrap(chapters.audioQualityReports.add(audioQualityReportsProject))
        var podcastDataNotebooksProject = try PodcastDataProject(name: "Podcast Data Notebook", track: track)
        try podcastDataNotebooksProject.save(PodcastDataPoint(topic: "Distance", start: 10, end: 30, value: 2, unit: .kilometers))
        let podcastDataNotebooks = try XCTUnwrap(chapters.podcastDataNotebooks.add(podcastDataNotebooksProject))
        let experiments = try XCTUnwrap(chapters.podcastExperiments.add(try PodcastExperimentProject(name: "Experiments", track: track)))
        let decisions = try XCTUnwrap(chapters.podcastDecisions.add(try PodcastDecisionProject(name: "Decisions", track: track)))

        var listeningScavengerHuntsProject = try ListeningScavengerHuntProject(name: "Listening Scavenger Hunt", track: track)
        try listeningScavengerHuntsProject.save(ListeningHuntTarget(title: "Laughter", category: .sound, hint: "Listen for a joke", points: 10))
        let listeningScavengerHunts = try XCTUnwrap(chapters.listeningScavengerHunts.add(listeningScavengerHuntsProject))

        var oralHistoryArchivesProject = try OralHistoryProject(name: "Oral History Archive", track: track)
        try oralHistoryArchivesProject.save(OralHistoryTestimony(title: "Childhood", narrator: "Anna", year: 1960, start: 10, end: 30))
        let oralHistoryArchives = try XCTUnwrap(chapters.oralHistoryArchives.add(oralHistoryArchivesProject))

        var podcastDubbingProjectsProject = try PodcastDubbingProject(name: "Podcast Dubbing Studio", track: track)
        try podcastDubbingProjectsProject.save(PodcastDubbingLine(character: "Host", start: 10, end: 30, original: "Welcome"))
        let podcastDubbingProjects = try XCTUnwrap(chapters.podcastDubbingProjects.add(podcastDubbingProjectsProject))

        var audioMysteryCasesProject = try AudioMysteryProject(name: "Audio Mystery Casebook", track: track)
        try audioMysteryCasesProject.save(MysteryClue(title: "Door", start: 10, end: 30))
        let audioMysteryCases = try XCTUnwrap(chapters.audioMysteryCases.add(audioMysteryCasesProject))

        var podcastRightsClearancesProject = try PodcastRightsProject(name: "Podcast Rights Clearance", track: track)
        try podcastRightsClearancesProject.save(PodcastRightsAsset(title: "Theme", start: 10, end: 30))
        let podcastRightsClearances = try XCTUnwrap(chapters.podcastRightsClearances.add(podcastRightsClearancesProject))

        var fieldRecordingJournalsProject = try FieldRecordingProject(name: "Field Recording Journal", track: track)
        try fieldRecordingJournalsProject.save(FieldObservation(description: "Bird call", start: 10, end: 30))
        let fieldRecordingJournals = try XCTUnwrap(chapters.fieldRecordingJournals.add(fieldRecordingJournalsProject))

        var foleyCueSheetsProject = try FoleyProject(name: "Foley Cue Sheet", track: track)
        try foleyCueSheetsProject.save(FoleyCue(title: "Door slam", start: 10, end: 30))
        let foleyCueSheets = try XCTUnwrap(chapters.foleyCueSheets.add(foleyCueSheetsProject))

        var sportsMatchLogsProject = try SportsMatchProject(name: "Sports Match Log", track: track)
        try sportsMatchLogsProject.save(SportsMatchEvent(title: "Opening goal", start: 10, end: 30))
        let sportsMatchLogs = try XCTUnwrap(chapters.sportsMatchLogs.add(sportsMatchLogsProject))

        var audioEscapeRoomsProject = try AudioEscapeRoomProject(name: "Audio Escape Room", track: track)
        try audioEscapeRoomsProject.save(EscapePuzzle(title: "Opening lock", start: 10, end: 30, question: "What opens the door?", answer: "Key"))
        let audioEscapeRooms = try XCTUnwrap(chapters.audioEscapeRooms.add(audioEscapeRoomsProject))

        var audioMuseumExhibitionsProject = try AudioMuseumProject(name: "Audio Museum Exhibition", track: track)
        try audioMuseumExhibitionsProject.save(MuseumExhibit(title: "Opening exhibit", start: 10, end: 30))
        try audioMuseumExhibitionsProject.planTour()
        let audioMuseumExhibitions = try XCTUnwrap(chapters.audioMuseumExhibitions.add(audioMuseumExhibitionsProject))

        var podcastLiveShowsProject = try PodcastLiveShowProject(name: "Podcast Live Show", track: track)
        try podcastLiveShowsProject.save(LiveShowCue(title: "Opening", start: 10, end: 30, owner: "Mina"))
        let podcastLiveShows = try XCTUnwrap(chapters.podcastLiveShows.add(podcastLiveShowsProject))

        var podcastSponsorshipsProject = try PodcastSponsorshipProject(name: "Podcast Sponsorship Ledger", track: track)
        try podcastSponsorshipsProject.save(SponsorshipRead(sponsor: "Acme", start: 10, end: 30, fee: 5000))
        let podcastSponsorships = try XCTUnwrap(chapters.podcastSponsorships.add(podcastSponsorshipsProject))

        var podcastInterviewPrepsProject = try PodcastInterviewPrepProject(name: "Podcast Interview Preparation", track: track)
        try podcastInterviewPrepsProject.save(InterviewQuestion(text: "How did you start?", start: 10, end: 30))
        let podcastInterviewPreps = try XCTUnwrap(chapters.podcastInterviewPreps.add(podcastInterviewPrepsProject))

        var podcastListenerMailbagsProject = try PodcastListenerMailbagProject(name: "Podcast Listener Mailbag", track: track)
        try podcastListenerMailbagsProject.save(ListenerLetter(sender: "Mina", subject: "Question", message: "Hello", start: 10, end: 30, permission: .allowed))
        let podcastListenerMailbags = try XCTUnwrap(chapters.podcastListenerMailbags.add(podcastListenerMailbagsProject))
        var podcastAdBreaksProject = try PodcastAdBreaksProject(name: "Podcast Ad Breaks", track: track)
        try podcastAdBreaksProject.save(PodcastAdBreak(title: "Opening break", start: 10, end: 30))
        let podcastAdBreaks = try XCTUnwrap(chapters.podcastAdBreaks.add(podcastAdBreaksProject))
        var podcastAudioJigsawsProject = try PodcastAudioJigsawProject(name: "Podcast Audio Jigsaw", track: track)
        try podcastAudioJigsawsProject.save(PodcastJigsawPiece(title: "Opening piece", start: 10, end: 30))
        let podcastAudioJigsaws = try XCTUnwrap(chapters.podcastAudioJigsaws.add(podcastAudioJigsawsProject))
        var podcastWordSearchesProject = try PodcastWordSearchProject(name: "Podcast Word Search", track: track)
        try podcastWordSearchesProject.save(PodcastWordSearchEntry(word: "OPENING", start: 10, end: 30))
        let podcastWordSearches = try XCTUnwrap(chapters.podcastWordSearches.add(podcastWordSearchesProject))
        var podcastRecordingSchedulesProject = try PodcastRecordingScheduleProject(name: "Podcast Recording Schedule", track: track)
        try podcastRecordingSchedulesProject.saveParticipant(PodcastRecordingParticipant(name: "Host", timeZoneID: "UTC", availability: [PodcastAvailabilityWindow(start: Date(timeIntervalSince1970: 1800000000), end: Date(timeIntervalSince1970: 1800003600))]))
        try podcastRecordingSchedulesProject.saveSession(PodcastRecordingSession(title: "Interview", start: Date(timeIntervalSince1970: 1800000000), end: Date(timeIntervalSince1970: 1800003600), audioStart: 10, audioEnd: 30))
        let podcastRecordingSchedules = try XCTUnwrap(chapters.podcastRecordingSchedules.add(podcastRecordingSchedulesProject))
        var podcastCrowdfundingsProject = try PodcastCrowdfundingProject(name: "Podcast Crowdfunding", track: track)
        try podcastCrowdfundingsProject.saveGoal(PodcastCrowdfundingGoal(title: "Bonus", threshold: 100, start: 10, end: 30))
        try podcastCrowdfundingsProject.savePledge(PodcastCrowdfundingPledge(supporter: "Mina", amount: 100))
        try podcastCrowdfundingsProject.setStatus(podcastCrowdfundingsProject.pledges[0].id, to: .received)
        let podcastCrowdfundings = try XCTUnwrap(chapters.podcastCrowdfundings.add(podcastCrowdfundingsProject))
        var podcastTelepromptersProject = try PodcastTeleprompterProject(name: "Podcast Teleprompter", track: track)
        try podcastTelepromptersProject.save(PodcastTeleprompterPage(text: "Welcome to the podcast", start: 10, end: 30))
        let podcastTeleprompters = try XCTUnwrap(chapters.podcastTeleprompters.add(podcastTelepromptersProject))
        var podcastRankedVotingsProject = try PodcastRankedVotingProject(name: "Podcast Ranked Voting", track: track)
        try podcastRankedVotingsProject.saveCandidate(PodcastRankedCandidate(title: "Opening candidate", start: 10, end: 30))
        let podcastRankedVotings = try XCTUnwrap(chapters.podcastRankedVotings.add(podcastRankedVotingsProject))
        var podcastVersionAlignmentsProject = try PodcastVersionAlignmentProject(name: "Podcast Version Alignment", track: track)
        try podcastVersionAlignmentsProject.saveMarker(PodcastVersionMarker(title: "Opening marker", position: 10))
        let podcastVersionAlignments = try XCTUnwrap(chapters.podcastVersionAlignments.add(podcastVersionAlignmentsProject))
        var podcastVideoShotsProject = try PodcastVideoShotsProject(name: "Podcast Video Shots", track: track)
        try podcastVideoShotsProject.save(PodcastVideoShot(title: "Opening shot", start: 10, end: 30))
        let podcastVideoShots = try XCTUnwrap(chapters.podcastVideoShots.add(podcastVideoShotsProject))
        var podcastListeningBingosProject = try PodcastListeningBingoProject(name: "Podcast Listening Bingo", track: track)
        try podcastListeningBingosProject.save(PodcastBingoClue(title: "Opening clue", start: 10, end: 30))
        let podcastListeningBingos = try XCTUnwrap(chapters.podcastListeningBingos.add(podcastListeningBingosProject))
        var podcastStudioEquipmentProject = try PodcastStudioEquipmentProject(name: "Podcast Studio Equipment", track: track)
        try podcastStudioEquipmentProject.save(StudioEquipmentReservation(title: "Opening", borrower: "Mina", start: 10, end: 30))
        let podcastStudioEquipment = try XCTUnwrap(chapters.podcastStudioEquipment.add(podcastStudioEquipmentProject))
        var podcastAudioDescriptionsProject = try PodcastAudioDescriptionProject(name: "Podcast Audio Descriptions", track: track)
        try podcastAudioDescriptionsProject.save(PodcastDescriptionCue(title: "Opening scene", narration: "Two hosts wave.", start: 10, end: 30))
        let podcastAudioDescriptions = try XCTUnwrap(chapters.podcastAudioDescriptions.add(podcastAudioDescriptionsProject))
        var podcastProductionBudgetsProject = try PodcastProductionBudgetProject(name: "Podcast Production Budget", track: track)
        try podcastProductionBudgetsProject.save(ProductionExpense(title: "Studio", vendor: "Room A", start: 10, end: 30, estimated: 5000))
        let podcastProductionBudgets = try XCTUnwrap(chapters.podcastProductionBudgets.add(podcastProductionBudgetsProject))
        var podcastCutPlansProject = try PodcastCutPlanProject(name: "Podcast Cut Planner", track: track)
        try podcastCutPlansProject.save(PodcastCut(title: "Opening cut", start: 10, end: 30, status: .approved))
        let podcastCutPlans = try XCTUnwrap(chapters.podcastCutPlans.add(podcastCutPlansProject))
        var audioFamilyTreesProject = try AudioFamilyTreeProject(name: "Audio Family Tree", track: track)
        try audioFamilyTreesProject.save(FamilyTreePerson(name: "Henry", start: 10, end: 30, deathYear: 1970))
        let audioFamilyTrees = try XCTUnwrap(chapters.audioFamilyTrees.add(audioFamilyTreesProject))

        var audioAuctionsProject = try AudioAuctionProject(name: "Audio Auction", track: track)
        try audioAuctionsProject.save(AuctionLot(title: "Opening clip", start: 10, end: 30))
        let audioAuctions = try XCTUnwrap(chapters.audioAuctions.add(audioAuctionsProject))

        func selections() -> [UUID?] {
            [
                player.contentWarnings.state.selectedID,
                player.bilingualSubtitles.state.selectedID,
                player.listeningMoodMaps.state.selectedID,
                player.listeningCoverage.state.selectedID,
                player.guidedBreathing.state.selectedID,
                player.episodePreviewSampler.state.selectedID,
                player.rhythmMaps.state.selectedID,
                player.productWishlists.state.selectedID,
                player.dramaGuides.state.selectedID,
                player.expiringAudio.state.selectedID,
                player.podcastExperiments.state.selectedID,
                player.podcastDecisions.state.selectedID,
                player.podcastDataNotebooks.state.selectedID,
                player.audioQualityReports.state.selectedID,
                player.audioPresentations.state.selectedID,
                player.podcastTutorials.state.selectedID,
                player.audioMeetingMinutes.state.selectedID,
                player.podcastLectureOutlines.state.selectedID,
                player.audioPrivacyReviews.state.selectedID,
                player.podcastOpinionSurveys.state.selectedID,
                player.listeningScavengerHunts.state.selectedID,
                player.oralHistoryArchives.state.selectedID,
                player.podcastDubbingProjects.state.selectedID,
                player.audioMysteryCases.state.selectedID,
                player.podcastRightsClearances.state.selectedID,
                player.fieldRecordingJournals.state.selectedID,
                player.foleyCueSheets.state.selectedID,
                player.sportsMatchLogs.state.selectedID,
                player.audioAuctions.state.selectedID,
                player.audioFamilyTrees.state.selectedID,
                player.podcastInterviewPreps.state.selectedID,
                player.podcastListenerMailbags.state.selectedID,
                player.podcastAdBreaks.state.selectedID,
                player.podcastAudioJigsaws.state.selectedID,
                player.podcastWordSearches.state.selectedID,
                player.podcastRecordingSchedules.state.selectedID,
                player.podcastCrowdfundings.state.selectedID,
                player.podcastTeleprompters.state.selectedID,
                player.podcastRankedVotings.state.selectedID,
                player.podcastVersionAlignments.state.selectedID,
                player.podcastVideoShots.state.selectedID,
                player.podcastListeningBingos.state.selectedID,
                player.podcastStudioEquipment.state.selectedID,
                player.podcastAudioDescriptions.state.selectedID,
                player.podcastProductionBudgets.state.selectedID,
                player.podcastCutPlans.state.selectedID,
                player.podcastSponsorships.state.selectedID,
                player.podcastLiveShows.state.selectedID,
                player.audioMuseumExhibitions.state.selectedID,
                player.audioEscapeRooms.state.selectedID,
                player.episodeSittingPlans.state.selectedID
            ]
        }

        let expected: [UUID?] = [warnings, subtitles, moods, coverage, breathing, preview,
                                 rhythm, products, drama, expiring, experiments, decisions, podcastDataNotebooks, audioQualityReports, audioPresentations, podcastTutorials, audioMeetingMinutes, podcastLectureOutlines, audioPrivacyReviews, podcastOpinionSurveys, listeningScavengerHunts, oralHistoryArchives, podcastDubbingProjects, audioMysteryCases, podcastRightsClearances, fieldRecordingJournals, foleyCueSheets, sportsMatchLogs, audioAuctions, audioFamilyTrees, podcastInterviewPreps, podcastListenerMailbags, podcastAdBreaks, podcastAudioJigsaws, podcastWordSearches, podcastRecordingSchedules, podcastCrowdfundings, podcastTeleprompters, podcastRankedVotings, podcastVersionAlignments,  podcastVideoShots, podcastListeningBingos, podcastStudioEquipment, podcastAudioDescriptions, podcastProductionBudgets, podcastCutPlans, podcastSponsorships, podcastLiveShows, audioMuseumExhibitions, audioEscapeRooms, episodeSittingPlans]
        XCTAssertEqual(selections(), expected)

        chapters.contentWarnings.connect(player: player)
        XCTAssertTrue(chapters.contentWarnings.play(warnings))
        engine.currentTime = 12
        chapters.contentWarnings.check()

        chapters.attach(StudyFileStore<ChapterPlaylistState>(fileURL: secondURL))
        XCTAssertFalse(chapters.contentWarnings.isActive)
        XCTAssertEqual(selections(), Array<UUID?>(repeating: nil, count: 51))

        chapters.attach(StudyFileStore<ChapterPlaylistState>(fileURL: firstURL))
        XCTAssertEqual(selections(), expected)
        XCTAssertEqual(chapters.contentWarnings.project(warnings)?.position ?? -1, 12, accuracy: 0.001)
    }
}
