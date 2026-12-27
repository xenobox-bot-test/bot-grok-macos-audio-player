import Foundation
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastDebateModelTests: XCTestCase {
    private var directory: URL!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var player: PlayerViewModel!

    private var debates: PodcastDebateModel { player.podcastDebates }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("podcast-debates-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        first = AudioTrack(url: directory.appendingPathComponent("first.mp3"), title: "City Transport", album: "Daily", duration: 1_200, kind: .podcast)
        second = AudioTrack(url: directory.appendingPathComponent("second.mp3"), title: "Public Budgets", album: "Weekly", duration: 900, kind: .podcast)
        player = PlayerViewModel(
            library: [first, second],
            controller: PlaybackController(playlist: Playlist(tracks: [first, second], currentTrackID: first.id), engine: StubAudioEngine())
        )
        player.currentDate = { Date(timeIntervalSince1970: 1_800_000_000) }
        debates.attach(store())
        XCTAssertTrue(player.selectQueueTrack(id: first.id))
        debates.open(player: player)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> StudyFileStore<PodcastDebateState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("debates.json"))
    }

    @discardableResult
    private func add(_ claim: String, side: PodcastDebateSide, strength: Int = 3, track: AudioTrack? = nil, time: String = "1:00", rebuts: UUID? = nil) throws -> UUID {
        let episode = track ?? first!
        XCTAssertTrue(debates.beginArgument(side: side, trackID: episode.id, rebuts: rebuts))
        debates.draft?.claim = claim
        debates.draft?.strength = strength
        XCTAssertTrue(debates.setDraftSource(trackID: episode.id, timeText: time))
        XCTAssertTrue(debates.saveDraft())
        return try XCTUnwrap(debates.selected?.arguments.last?.id)
    }

    private func argument(_ id: UUID) throws -> PodcastDebateArgument {
        try XCTUnwrap(debates.selected?.arguments.first { $0.id == id })
    }

    func testCreateSearchRenameAndDeleteDebates() throws {
        XCTAssertFalse(debates.create(title: "   "))
        XCTAssertTrue(debates.create(title: "  Should transit be free?  "))
        let id = try XCTUnwrap(debates.selectedID)
        XCTAssertEqual(debates.selected?.title, "Should transit be free?")
        XCTAssertFalse(debates.create(title: "should transit be FREE?"))
        XCTAssertEqual(debates.saved.debates.count, 1)
        XCTAssertTrue(debates.editDetails(title: "Free public transport?", context: "Compare city policies"))
        try add("More people leave cars at home", side: .pro)
        let debate = try XCTUnwrap(debates.selected)
        XCTAssertTrue(debate.matches("city policies"))
        XCTAssertTrue(debate.matches("CARS"))
        XCTAssertFalse(debate.matches("unrelated topic"))
        XCTAssertTrue(debates.create(title: "Another question"))
        debates.select(id)
        XCTAssertTrue(debates.deleteSelected())
        XCTAssertEqual(debates.saved.debates.map { $0.title }, ["Another question"])
        XCTAssertEqual(debates.selected?.title, "Another question")
        XCTAssertTrue(debates.undo())
        XCTAssertEqual(debates.saved.debates.first { $0.id == id }?.arguments.count, 1)
    }

    func testCaptureCurrentMomentAcrossEpisodesAndPersist() throws {
        XCTAssertTrue(debates.create(title: "Free transit?"))
        XCTAssertTrue(player.seek(to: 75))
        XCTAssertTrue(debates.beginArgument(side: .pro, trackID: first.id))
        XCTAssertEqual(debates.draft?.source.timestamp, 75)
        debates.draft?.claim = "  Riders save money  "
        debates.draft?.speaker = "  Host  "
        debates.draft?.evidence = "Household survey"
        XCTAssertTrue(debates.saveDraft())
        let other = try add("Taxpayers fund the service", side: .con, strength: 4, track: second, time: "0:00")
        XCTAssertEqual(try argument(other).source.trackID, second.id)
        XCTAssertEqual(debates.selected?.arguments.first?.claim, "Riders save money")
        XCTAssertEqual(debates.selected?.arguments.first?.speaker, "Host")

        let reopened = PodcastDebateModel()
        reopened.attach(store())
        XCTAssertEqual(reopened.saved, debates.saved)
        XCTAssertEqual(reopened.selected?.arguments.count, 2)
    }

    func testInvalidDraftsRemainEditableAndDoNotPersist() throws {
        XCTAssertFalse(debates.beginArgument(side: .pro, trackID: first.id))
        XCTAssertTrue(debates.create(title: "Free transit?"))
        XCTAssertTrue(debates.beginArgument(side: .pro, trackID: second.id))
        XCTAssertEqual(debates.draft?.source.timestamp, 0)
        XCTAssertFalse(debates.saveDraft())
        XCTAssertNotNil(debates.draft)
        XCTAssertFalse(debates.create(title: "Blocked while editing"))
        XCTAssertFalse(debates.setDraftSource(trackID: second.id, timeText: "20:00"))
        XCTAssertFalse(debates.setDraftSource(trackID: second.id, timeText: "invalid"))
        XCTAssertFalse(debates.setDraftSource(trackID: UUID(), timeText: "0:10"))
        XCTAssertTrue(player.seek(to: 40))
        XCTAssertTrue(debates.useCurrentMoment())
        XCTAssertEqual(debates.draft?.source.trackID, first.id)
        XCTAssertEqual(debates.draft?.source.timestamp, 40)
        debates.draft?.claim = "Valid claim"
        debates.draft?.strength = 6
        XCTAssertFalse(debates.saveDraft())
        debates.cancelDraft()
        XCTAssertNil(debates.draft)
        XCTAssertEqual(debates.selected?.arguments.count, 0)

        try add("Valid claim", side: .pro)
        XCTAssertTrue(debates.beginArgument(side: .pro, trackID: first.id))
        debates.draft?.claim = "VALID CLAIM"
        XCTAssertFalse(debates.saveDraft())
        debates.cancelDraft()
        XCTAssertEqual(debates.selected?.arguments.count, 1)
    }

    func testWeightedBalanceRatingsExclusionAndUndo() throws {
        XCTAssertTrue(debates.create(title: "Free transit?"))
        XCTAssertNil(debates.selected?.balance.proShare)
        let pro = try add("Reduces traffic", side: .pro, strength: 5)
        let con = try add("Increases taxes", side: .con, strength: 2, track: second)
        try add("Trial lasted one year", side: .neutral, strength: 5)
        XCTAssertEqual(debates.selected?.balance.pro, 5)
        XCTAssertEqual(debates.selected?.balance.con, 2)
        XCTAssertEqual(debates.selected?.balance.neutralCount, 1)
        XCTAssertEqual(debates.selected?.balance.episodeCount, 2)
        XCTAssertFalse(debates.rate(pro, strength: 0))
        XCTAssertFalse(debates.rate(pro, strength: 6))
        XCTAssertTrue(debates.rate(con, strength: 5))
        XCTAssertEqual(debates.selected?.balance.summary, "Both sides carry equal weight")
        XCTAssertTrue(debates.toggleIncluded(pro))
        XCTAssertEqual(debates.selected?.balance.proShare, 0)
        XCTAssertEqual(debates.selected?.balance.excludedCount, 1)
        XCTAssertEqual(debates.selected?.balance.summary, "Arguments against lead by 5 points")
        XCTAssertTrue(debates.undo())
        XCTAssertTrue(try argument(pro).included)
        XCTAssertEqual(try store().load(), debates.saved)
    }

    func testRebuttalsRejectCyclesAndCleanUpAfterEditsAndDeletion() throws {
        XCTAssertTrue(debates.create(title: "Free transit?"))
        let pro = try add("Reduces traffic", side: .pro)
        XCTAssertTrue(debates.beginRebuttal(to: pro))
        XCTAssertEqual(debates.draft?.side, .con)
        XCTAssertEqual(debates.draft?.rebuts, pro)
        debates.draft?.claim = "Traffic stayed the same"
        XCTAssertTrue(debates.saveDraft())
        let con = try XCTUnwrap(debates.selected?.arguments.last?.id)
        XCTAssertEqual(debates.selected?.rebuttals(to: pro).map { $0.id }, [con])

        XCTAssertTrue(debates.editArgument(pro))
        debates.draft?.rebuts = con
        XCTAssertFalse(debates.saveDraft())
        debates.draft?.rebuts = pro
        XCTAssertFalse(debates.saveDraft())
        debates.cancelDraft()

        XCTAssertTrue(debates.editArgument(pro))
        debates.draft?.side = .neutral
        XCTAssertTrue(debates.saveDraft())
        XCTAssertNil(try argument(con).rebuts)
        XCTAssertFalse(debates.beginRebuttal(to: pro))

        XCTAssertTrue(debates.editArgument(pro))
        debates.draft?.side = .pro
        debates.draft?.rebuts = con
        XCTAssertTrue(debates.saveDraft())
        XCTAssertTrue(debates.deleteArgument(con))
        XCTAssertNil(try argument(pro).rebuts)
        XCTAssertTrue(debates.undo())
        XCTAssertEqual(try argument(pro).rebuts, con)
    }

    func testFilteringAndSortingArguments() throws {
        XCTAssertTrue(debates.create(title: "Free transit?"))
        let late = try add("Later claim", side: .pro, strength: 2, time: "3:00")
        let early = try add("Earlier claim", side: .pro, strength: 4, time: "0:30")
        let other = try add("Budget claim", side: .con, strength: 5, track: second, time: "0:10")
        let debate = try XCTUnwrap(debates.selected)
        XCTAssertEqual(debate.filteredArguments().map { $0.id }, [other, early, late])
        XCTAssertEqual(debate.filteredArguments(sort: .timeline).map { $0.id }, [early, late, other])
        XCTAssertEqual(debate.filteredArguments(sort: .newest).map { $0.id }, [other, early, late])
        XCTAssertEqual(debate.filteredArguments(side: .pro, minimumStrength: 3).map { $0.id }, [early])
        XCTAssertEqual(debate.filteredArguments(search: "weekly").map { $0.id }, [other])
    }

    func testTranscriptImportUsesCueTimeAndSkipsInvalidLines() throws {
        let transcript = """
        WEBVTT

        00:00:20.000 --> 00:00:25.000
        Free buses increased ridership

        00:00:05.000 --> 00:00:09.000
        The city introduced a pilot program

        00:30:00.000 --> 00:30:05.000
        Beyond the end

        """
        try transcript.write(to: directory.appendingPathComponent("first.vtt"), atomically: true, encoding: .utf8)
        XCTAssertTrue(debates.create(title: "Free transit?"))
        let cues = debates.transcriptCues(for: first.id)
        XCTAssertEqual(cues.map { $0.startTime }, [5, 20])
        let cue = try XCTUnwrap(cues.last)
        XCTAssertTrue(debates.beginFromTranscript(trackID: first.id, cue: cue, side: .pro))
        XCTAssertEqual(debates.draft?.claim, "Free buses increased ridership")
        XCTAssertEqual(debates.draft?.evidence, "Free buses increased ridership")
        XCTAssertEqual(debates.draft?.source.timestamp, 20)
        XCTAssertTrue(debates.saveDraft())
        XCTAssertTrue(debates.transcriptCues(for: second.id).isEmpty)
        XCTAssertFalse(debates.beginFromTranscript(trackID: UUID(), cue: cue, side: .con))
    }

    func testPlaybackJumpsBetweenEpisodesAndRejectsMissingSources() throws {
        XCTAssertTrue(debates.create(title: "Free transit?"))
        let one = try add("First point", side: .pro, time: "1:30")
        let two = try add("Second point", side: .con, track: second, time: "2:15")
        XCTAssertTrue(debates.play(try argument(two).source))
        XCTAssertEqual(player.currentTrack?.id, second.id)
        XCTAssertEqual(player.currentTime, 135, accuracy: 0.01)
        XCTAssertTrue(player.isPlaying)
        XCTAssertTrue(debates.play(try argument(one).source))
        XCTAssertEqual(player.currentTrack?.id, first.id)
        XCTAssertEqual(player.currentTime, 90, accuracy: 0.01)
        let missing = PodcastGlossarySource(trackID: UUID(), episodeTitle: "Missing", show: "", timestamp: 0)
        XCTAssertFalse(debates.play(missing))
        XCTAssertNotNil(debates.errorText)
        let beyond = PodcastGlossarySource(trackID: first.id, episodeTitle: first.title, show: "", timestamp: 1_201)
        XCTAssertFalse(debates.isAvailable(beyond))
    }

    func testQuestionsAndConclusionHistoryTrackChanges() throws {
        XCTAssertTrue(debates.create(title: "Free transit?"))
        XCTAssertFalse(debates.saveConclusion(verdict: .support, reasoning: "Sounds good", confidence: 3))
        XCTAssertFalse(debates.saveConclusion(verdict: .undecided, reasoning: " ", confidence: 3))
        XCTAssertFalse(debates.saveConclusion(verdict: .undecided, reasoning: "Need more evidence", confidence: 0))
        XCTAssertTrue(debates.addQuestion("Who pays for maintenance?"))
        XCTAssertFalse(debates.addQuestion("who pays for maintenance?"))
        let question = try XCTUnwrap(debates.selected?.questions.first?.id)
        XCTAssertTrue(debates.saveConclusion(verdict: .undecided, reasoning: "Need more evidence", confidence: 2))
        XCTAssertEqual(debates.selected?.conclusion?.unresolvedQuestions, ["Who pays for maintenance?"])
        XCTAssertEqual(debates.selected?.conclusionNeedsReview, false)

        XCTAssertTrue(debates.answerQuestion(question, answer: "The city budget"))
        XCTAssertEqual(debates.selected?.conclusionNeedsReview, true)
        XCTAssertTrue(debates.selected?.unresolvedQuestions.isEmpty == true)
        let pro = try add("Ridership doubled", side: .pro, strength: 5)
        XCTAssertTrue(debates.saveConclusion(verdict: .support, reasoning: "Ridership doubled during the trial", confidence: 4))
        XCTAssertEqual(debates.selected?.conclusions.count, 2)
        XCTAssertEqual(debates.selected?.conclusion?.savedAt, Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertEqual(debates.selected?.conclusionNeedsReview, false)

        XCTAssertTrue(debates.rate(pro, strength: 1))
        XCTAssertEqual(debates.selected?.conclusionNeedsReview, true)
        XCTAssertEqual(debates.selected?.conclusion?.arguments.first?.strength, 5)
        XCTAssertTrue(debates.undo())
        XCTAssertEqual(debates.selected?.conclusionNeedsReview, false)
        XCTAssertTrue(debates.deleteQuestion(question))
        XCTAssertTrue(debates.selected?.questions.isEmpty == true)
    }

    func testExportsIncludeStructuredEvidenceAndProtectSavedData() throws {
        XCTAssertTrue(debates.create(title: "Free *transit*?"))
        let pro = try add("=More riders", side: .pro, strength: 4)
        try add("Higher taxes", side: .con, strength: 3, track: second, time: "2:00", rebuts: pro)
        XCTAssertTrue(debates.addQuestion("What happens next year?"))
        XCTAssertTrue(debates.saveConclusion(verdict: .support, reasoning: "Benefits outweigh costs", confidence: 3))
        XCTAssertTrue(debates.saveConclusion(verdict: .oppose, reasoning: "Costs are too high", confidence: 2))
        XCTAssertTrue(debates.rate(pro, strength: 2))

        let markdownURL = directory.appendingPathComponent("debate.md")
        XCTAssertTrue(debates.exportSelected(to: markdownURL))
        let markdown = try String(contentsOf: markdownURL, encoding: .utf8)
        XCTAssertTrue(markdown.contains("# Free \\*transit\\*?"))
        XCTAssertTrue(markdown.contains("## For"))
        XCTAssertTrue(markdown.contains("## Against"))
        XCTAssertTrue(markdown.contains("Public Budgets at 2:00"))
        XCTAssertTrue(markdown.contains("Rebuts: =More riders"))
        XCTAssertTrue(markdown.contains("Unresolved: What happens next year?"))
        XCTAssertTrue(markdown.contains("**Oppose** — confidence 2/5"))
        XCTAssertTrue(markdown.contains("Benefits outweigh costs"))
        XCTAssertTrue(markdown.contains("changed after this conclusion"))

        let csvURL = directory.appendingPathComponent("debate.csv")
        XCTAssertTrue(debates.exportSelected(to: csvURL))
        let csv = try String(contentsOf: csvURL, encoding: .utf8)
        XCTAssertTrue(csv.contains("\"'=More riders\""))
        XCTAssertEqual(csv.split(separator: "\n").count, 3)
        XCTAssertFalse(debates.exportSelected(to: directory.appendingPathComponent("debate.txt")))
        XCTAssertFalse(debates.exportSelected(to: store().fileURL))

        let protectedURL = directory.appendingPathComponent("protected.md")
        let protectedStore = StudyFileStore<PodcastDebateState>(fileURL: protectedURL)
        try protectedStore.save(debates.saved)
        debates.attach(protectedStore)
        XCTAssertFalse(debates.exportSelected(to: protectedURL))
        XCTAssertEqual(try protectedStore.load(), debates.saved)
    }

    func testCorruptStorageBlocksChangesAndRecoveryKeepsBackup() throws {
        XCTAssertTrue(debates.create(title: "Free transit?"))
        let corrupt = Data("not json".utf8)
        try corrupt.write(to: store().fileURL)
        debates.reload()
        XCTAssertTrue(debates.loadFailed)
        XCTAssertFalse(debates.create(title: "Another debate"))
        XCTAssertEqual(try Data(contentsOf: store().fileURL), corrupt)
        XCTAssertTrue(debates.recover())
        XCTAssertFalse(debates.loadFailed)
        XCTAssertTrue(debates.saved.debates.isEmpty)
        XCTAssertEqual(try Data(contentsOf: store().backupURL), corrupt)
        XCTAssertTrue(debates.create(title: "Another debate"))
    }

    func testFailedSaveDoesNotChangeMemoryOrDiscardDraft() throws {
        XCTAssertTrue(debates.create(title: "Free transit?"))
        XCTAssertTrue(debates.beginArgument(side: .con, trackID: first.id))
        debates.draft?.claim = "Service becomes crowded"
        let file = store().fileURL
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        let before = debates.saved
        XCTAssertFalse(debates.saveDraft())
        XCTAssertEqual(debates.saved, before)
        XCTAssertNotNil(debates.draft)
        XCTAssertNotNil(debates.errorText)
    }

    func testStoredInvalidRebuttalIsRejected() throws {
        XCTAssertTrue(debates.create(title: "Free transit?"))
        try add("One point", side: .pro)
        var state = debates.saved
        state.debates[0].arguments[0].rebuts = UUID()
        XCTAssertThrowsError(try state.validate())
    }

    func testChangingResolvedAnswerRequiresConclusionReview() throws {
        XCTAssertTrue(debates.create(title: "Free transit?"))
        XCTAssertTrue(debates.addQuestion("Who pays for maintenance?"))
        let question = try XCTUnwrap(debates.selected?.questions.first?.id)
        XCTAssertTrue(debates.answerQuestion(question, answer: "The city budget"))
        XCTAssertTrue(debates.saveConclusion(verdict: .undecided, reasoning: "The city can fund maintenance", confidence: 3))
        XCTAssertEqual(debates.selected?.conclusionNeedsReview, false)

        XCTAssertTrue(debates.answerQuestion(question, answer: "  The city budget  "))
        XCTAssertEqual(debates.selected?.conclusionNeedsReview, false)

        XCTAssertTrue(debates.answerQuestion(question, answer: "Private sponsors"))
        XCTAssertTrue(try XCTUnwrap(debates.selected).unresolvedQuestions.isEmpty)
        XCTAssertEqual(debates.selected?.conclusionNeedsReview, true)
        XCTAssertTrue(try XCTUnwrap(debates.selected).markdown().contains("changed after this conclusion"))

        let reopened = PodcastDebateModel()
        reopened.attach(store())
        XCTAssertEqual(reopened.selected?.conclusionNeedsReview, true)
        XCTAssertEqual(reopened.selected?.conclusion?.questions?.first?.answer, "The city budget")

        XCTAssertTrue(debates.undo())
        XCTAssertEqual(debates.selected?.conclusionNeedsReview, false)
        XCTAssertTrue(debates.answerQuestion(question, answer: "Private sponsors"))
        XCTAssertTrue(debates.saveConclusion(verdict: .undecided, reasoning: "Sponsors may fund maintenance", confidence: 2))
        XCTAssertEqual(debates.selected?.conclusionNeedsReview, false)
        XCTAssertFalse(try XCTUnwrap(debates.selected).markdown().contains("changed after this conclusion"))
    }

    func testDeletingResolvedQuestionRequiresConclusionReview() throws {
        XCTAssertTrue(debates.create(title: "Free transit?"))
        XCTAssertTrue(debates.addQuestion("Who pays for maintenance?"))
        let question = try XCTUnwrap(debates.selected?.questions.first?.id)
        XCTAssertTrue(debates.answerQuestion(question, answer: "The city budget"))
        XCTAssertTrue(debates.saveConclusion(verdict: .undecided, reasoning: "The city can fund maintenance", confidence: 3))

        XCTAssertTrue(debates.deleteQuestion(question))
        XCTAssertEqual(debates.selected?.conclusionNeedsReview, true)
        XCTAssertTrue(debates.undo())
        XCTAssertEqual(debates.selected?.conclusionNeedsReview, false)
    }

    func testLegacyConclusionWithoutQuestionSnapshotStillLoads() throws {
        XCTAssertTrue(debates.create(title: "Free transit?"))
        XCTAssertTrue(debates.addQuestion("Who pays for maintenance?"))
        let question = try XCTUnwrap(debates.selected?.questions.first?.id)
        XCTAssertTrue(debates.saveConclusion(verdict: .undecided, reasoning: "Need more evidence", confidence: 2))

        let data = try Data(contentsOf: store().fileURL)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var savedDebates = try XCTUnwrap(json["debates"] as? [[String: Any]])
        var conclusions = try XCTUnwrap(savedDebates[0]["conclusions"] as? [[String: Any]])
        XCTAssertNotNil(conclusions[0].removeValue(forKey: "questions"))
        savedDebates[0]["conclusions"] = conclusions
        json["debates"] = savedDebates
        try JSONSerialization.data(withJSONObject: json).write(to: store().fileURL)

        debates.reload()
        XCTAssertFalse(debates.loadFailed)
        XCTAssertNil(debates.selected?.conclusion?.questions)
        XCTAssertEqual(debates.selected?.conclusionNeedsReview, false)
        XCTAssertTrue(debates.answerQuestion(question, answer: "The city budget"))
        XCTAssertEqual(debates.selected?.conclusionNeedsReview, true)
        XCTAssertTrue(debates.saveConclusion(verdict: .undecided, reasoning: "The city pays", confidence: 3))
        XCTAssertEqual(debates.selected?.conclusionNeedsReview, false)
        XCTAssertTrue(debates.answerQuestion(question, answer: "Private sponsors"))
        XCTAssertEqual(debates.selected?.conclusionNeedsReview, true)
    }

    func testLauncherFindsDebateBoard() {
        let matches = ToolLauncher.entries.filter { $0.tool == .podcastDebates }
        XCTAssertEqual(matches.count, 1)
        XCTAssertEqual(matches.first?.title, "Podcast Debate Board")
    }
}
