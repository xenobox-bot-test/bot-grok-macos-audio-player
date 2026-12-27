import Foundation
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastQuizModelTests: XCTestCase {
    private var directory: URL!
    private var episode: AudioTrack!
    private var player: PlayerViewModel!

    private var quizzes: PodcastQuizModel { player.podcastQuizzes }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("podcast-quizzes-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        episode = AudioTrack(url: directory.appendingPathComponent("episode.mp3"), title: "Ocean Science", album: "Daily", duration: 1_200, kind: .podcast)
        player = PlayerViewModel(
            library: [episode],
            controller: PlaybackController(playlist: Playlist(tracks: [episode], currentTrackID: episode.id), engine: StubAudioEngine())
        )
        player.currentDate = { Date(timeIntervalSince1970: 1_800_000_000) }
        quizzes.attach(store())
        XCTAssertTrue(player.selectQueueTrack(id: episode.id))
        quizzes.open(player: player)
        quizzes.shuffle = false
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> StudyFileStore<PodcastQuizState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("quizzes.json"))
    }

    private func source(_ time: TimeInterval = 30) throws -> PodcastGlossarySource {
        try PodcastGlossarySource(track: episode, timestamp: time)
    }

    private func question(_ prompt: String = "Where do whales migrate?", time: TimeInterval = 30) throws -> PodcastQuizQuestion {
        PodcastQuizQuestion(prompt: prompt, choices: ["Ocean", "Desert", "Mountain"], correctIndex: 0, explanation: "Whales live in the ocean.", source: try source(time))
    }

    private func addQuestion(_ prompt: String, time: String = "0:30") {
        XCTAssertTrue(quizzes.beginQuestion(trackID: episode.id, timeText: time))
        quizzes.draft?.prompt = prompt
        quizzes.draft?.choices = ["Ocean", "Desert", "Mountain"]
        quizzes.draft?.correctIndex = 0
        XCTAssertTrue(quizzes.saveDraft())
    }

    private func createQuiz() throws -> UUID {
        XCTAssertTrue(quizzes.create(title: "Ocean Quiz"))
        addQuestion("Where do whales migrate?", time: "1:30")
        addQuestion("Where do dolphins swim?", time: "2:00")
        return try XCTUnwrap(quizzes.selectedID)
    }

    private func answerCurrent(correctly: Bool) throws {
        let current = try XCTUnwrap(quizzes.saved.active?.currentQuestion)
        let choice = correctly ? current.correctIndex : (current.correctIndex + 1) % current.choices.count
        XCTAssertTrue(quizzes.answer(choice))
        XCTAssertTrue(quizzes.advance())
    }

    func testQuestionCleaningPreservesCorrectChoiceAndRejectsInvalidInput() throws {
        var value = try question()
        value.prompt = "  Which habitat?  "
        value.choices = ["", " Desert ", "", " Ocean "]
        value.correctIndex = 3
        let cleaned = try value.cleaned()
        XCTAssertEqual(cleaned.prompt, "Which habitat?")
        XCTAssertEqual(cleaned.choices, ["Desert", "Ocean"])
        XCTAssertEqual(cleaned.correctIndex, 1)
        XCTAssertEqual(cleaned.correctAnswer, "Ocean")

        value.choices = ["Café", "cafe"]
        value.correctIndex = 0
        XCTAssertThrowsError(try value.cleaned())
        value.choices = ["Only", ""]
        XCTAssertThrowsError(try value.cleaned())
        value.choices = ["One", "Two"]
        value.correctIndex = 8
        XCTAssertThrowsError(try value.cleaned())
        value.correctIndex = 0
        value.prompt = " "
        XCTAssertThrowsError(try value.cleaned())
    }

    func testGeneratorHidesRepeatedAnswersAndUsesTranscriptTimestamps() throws {
        let cues = [
            TranscriptCue(id: 2, startTime: 80, endTime: 85, text: "Researchers studied migration across northern waters"),
            TranscriptCue(id: 1, startTime: 10, endTime: 15, text: "Photosynthesis feeds plants, and photosynthesis releases oxygen"),
            TranscriptCue(id: 3, startTime: 2_000, endTime: 2_005, text: "Beyond the episode boundary")
        ]
        let generated = try PodcastQuizGenerator.generate(from: cues, track: episode, limit: 5)
        XCTAssertEqual(generated.count, 2)
        XCTAssertEqual(generated[0].correctAnswer, "Photosynthesis")
        XCTAssertEqual(generated[0].prompt, "_____ feeds plants, and _____ releases oxygen")
        XCTAssertEqual(generated.map { $0.source.timestamp }, [10, 80])
        for item in generated {
            XCTAssertNoThrow(try item.validate())
            XCTAssertEqual(item.choices.filter { $0 == item.correctAnswer }.count, 1)
            XCTAssertEqual(item.source.trackID, episode.id)
            XCTAssertTrue(item.explanation.contains(item.correctAnswer))
        }
        XCTAssertEqual(try PodcastQuizGenerator.generate(from: cues, track: episode, limit: 1).count, 1)
    }

    func testGeneratorRejectsMissingTranscriptAndInvalidLimits() {
        XCTAssertThrowsError(try PodcastQuizGenerator.generate(from: [], track: episode))
        XCTAssertThrowsError(try PodcastQuizGenerator.generate(from: [], track: episode, limit: 0))
        let cues = [TranscriptCue(id: 0, startTime: 0, endTime: 2, text: "Hello")]
        XCTAssertThrowsError(try PodcastQuizGenerator.generate(from: cues, track: episode))
        XCTAssertFalse(quizzes.generate(trackID: episode.id, limit: 5))
        XCTAssertTrue(quizzes.saved.quizzes.isEmpty)
        XCTAssertNotNil(quizzes.errorText)
    }

    func testGenerateFromSidecarCreatesUniquePersistentQuizzes() throws {
        let transcript = """
        WEBVTT

        00:00:05.000 --> 00:00:09.000
        Dolphins communicate using sophisticated echolocation

        00:00:20.000 --> 00:00:24.000
        Whales travel between feeding territories

        """
        try transcript.write(to: directory.appendingPathComponent("episode.vtt"), atomically: true, encoding: .utf8)
        XCTAssertTrue(quizzes.generate(trackID: episode.id, limit: 5))
        XCTAssertEqual(quizzes.selected?.title, "Ocean Science Quiz")
        XCTAssertEqual(quizzes.selected?.questions.count, 2)
        XCTAssertTrue(quizzes.generate(trackID: episode.id, limit: 1))
        XCTAssertEqual(quizzes.selected?.title, "Ocean Science Quiz 2")
        XCTAssertEqual(quizzes.selected?.questions.count, 1)
        XCTAssertEqual(try store().load(), quizzes.saved)
    }

    func testCaptureEditAndDeleteQuestionWithUndo() throws {
        XCTAssertTrue(quizzes.create(title: "Manual Quiz"))
        XCTAssertTrue(player.seek(to: 75))
        XCTAssertTrue(quizzes.beginQuestion(trackID: episode.id))
        XCTAssertEqual(quizzes.draft?.source.timestamp, 75)
        XCTAssertFalse(quizzes.saveDraft())
        XCTAssertNotNil(quizzes.draft)
        quizzes.draft?.prompt = "Which animal sings?"
        quizzes.draft?.choices = ["Whale", "Crab"]
        quizzes.draft?.correctIndex = 0
        XCTAssertFalse(quizzes.updateDraftSource(trackID: episode.id, timeText: "30:00"))
        XCTAssertEqual(quizzes.draft?.source.timestamp, 75)
        XCTAssertTrue(quizzes.updateDraftSource(trackID: episode.id, timeText: "2:00"))
        XCTAssertTrue(quizzes.saveDraft())
        let savedQuestion = try XCTUnwrap(quizzes.selected?.questions.first)
        XCTAssertEqual(savedQuestion.source.timestamp, 120)

        quizzes.editQuestion(savedQuestion.id)
        quizzes.draft?.prompt = "Which animal sings underwater?"
        XCTAssertTrue(quizzes.saveDraft())
        XCTAssertEqual(quizzes.selected?.questions.first?.id, savedQuestion.id)
        XCTAssertEqual(quizzes.selected?.questions.first?.prompt, "Which animal sings underwater?")

        XCTAssertTrue(quizzes.deleteQuestion(savedQuestion.id))
        XCTAssertEqual(quizzes.selected?.questions.count, 0)
        XCTAssertTrue(quizzes.undo())
        XCTAssertEqual(quizzes.selected?.questions.first?.id, savedQuestion.id)
        XCTAssertEqual(try store().load(), quizzes.saved)
    }

    func testDuplicateTitlesQuestionsAndEmptyQuizAreRejected() throws {
        XCTAssertTrue(quizzes.create(title: "Ocean Quiz"))
        XCTAssertFalse(quizzes.start())
        XCTAssertFalse(quizzes.create(title: " ocean quiz "))
        XCTAssertFalse(quizzes.create(title: "  "))
        addQuestion("Where do whales migrate?")
        XCTAssertTrue(quizzes.beginQuestion(trackID: episode.id, timeText: "0"))
        quizzes.draft?.prompt = "WHERE DO WHALES MIGRATE?"
        quizzes.draft?.choices = ["Ocean", "Desert"]
        XCTAssertFalse(quizzes.saveDraft())
        quizzes.cancelDraft()
        XCTAssertEqual(quizzes.selected?.questions.count, 1)
        XCTAssertFalse(quizzes.beginQuestion(trackID: UUID(), timeText: "0"))
        XCTAssertFalse(quizzes.beginQuestion(trackID: episode.id, timeText: "21:00"))
    }

    func testAttemptPersistsScoresAndRetriesOnlyMissedQuestions() throws {
        let id = try createQuiz()
        XCTAssertTrue(quizzes.start())
        XCTAssertFalse(quizzes.advance())
        XCTAssertFalse(quizzes.answer(9))
        XCTAssertFalse(quizzes.rename(title: "Locked"))
        XCTAssertTrue(quizzes.answer(1))
        XCTAssertFalse(quizzes.answer(0))

        let restored = PodcastQuizModel()
        restored.attach(store())
        XCTAssertEqual(restored.saved.active, quizzes.saved.active)
        XCTAssertEqual(restored.selectedID, id)
        XCTAssertEqual(restored.saved.active?.currentAnswer, 1)

        XCTAssertTrue(quizzes.advance())
        try answerCurrent(correctly: true)
        XCTAssertNil(quizzes.saved.active)
        let result = try XCTUnwrap(quizzes.result)
        XCTAssertTrue(result.isFinished)
        XCTAssertEqual(result.correctCount, 1)
        XCTAssertEqual(result.percentage, 50)
        XCTAssertEqual(result.incorrectQuestions.map { $0.prompt }, ["Where do whales migrate?"])
        XCTAssertTrue(quizzes.canRetry(result))

        XCTAssertTrue(quizzes.start(retry: result.id))
        XCTAssertEqual(quizzes.saved.active?.isRetry, true)
        XCTAssertEqual(quizzes.saved.active?.questions.map { $0.prompt }, ["Where do whales migrate?"])
        try answerCurrent(correctly: true)
        let retry = try XCTUnwrap(quizzes.result)
        XCTAssertEqual(retry.percentage, 100)
        XCTAssertFalse(quizzes.canRetry(retry))
        XCTAssertFalse(quizzes.start(retry: retry.id))
        XCTAssertEqual(quizzes.saved.results(for: id).count, 2)
    }

    func testShufflingPreservesQuestionsAndCorrectAnswers() throws {
        let first = try question("First question")
        let second = try question("Second question")
        let quiz = PodcastQuiz(title: "Shuffle", questions: [first, second])
        for _ in 0..<10 {
            let session = try PodcastQuizSession(quiz: quiz, questions: quiz.questions, shuffle: true, isRetry: false, now: Date())
            XCTAssertEqual(Set(session.questions.map { $0.id }), Set([first.id, second.id]))
            for item in session.questions {
                XCTAssertEqual(item.correctAnswer, "Ocean")
                XCTAssertEqual(Set(item.choices), Set(["Ocean", "Desert", "Mountain"]))
            }
            XCTAssertNoThrow(try session.validate())
        }
    }

    func testPlaybackJumpsToQuestionAndStartingQuizPausesAudio() throws {
        _ = try createQuiz()
        let linked = try XCTUnwrap(quizzes.selected?.questions.first?.source)
        XCTAssertTrue(quizzes.play(linked))
        XCTAssertEqual(player.currentTime, 90, accuracy: 0.01)
        XCTAssertTrue(player.isPlaying)
        XCTAssertTrue(quizzes.start())
        XCTAssertFalse(player.isPlaying)
        let missing = PodcastGlossarySource(trackID: UUID(), episodeTitle: "Missing", show: "", timestamp: 0)
        XCTAssertFalse(quizzes.play(missing))
        XCTAssertTrue(quizzes.abandon())
        XCTAssertNil(quizzes.saved.active)
        XCTAssertTrue(quizzes.saved.history.isEmpty)
    }

    func testExportDeleteAndClearHistory() throws {
        let id = try createQuiz()
        XCTAssertTrue(quizzes.start())
        try answerCurrent(correctly: false)
        try answerCurrent(correctly: true)
        let result = try XCTUnwrap(quizzes.result)
        let output = directory.appendingPathComponent("result.md")
        XCTAssertTrue(quizzes.exportResult(result, to: output))
        let text = try String(contentsOf: output, encoding: .utf8)
        XCTAssertTrue(text.contains("Score: 1/2 (50%)"))
        XCTAssertTrue(text.contains("Your answer: Desert"))
        XCTAssertTrue(text.contains("Correct answer: Ocean"))
        XCTAssertTrue(text.contains("Ocean Science at 1:30"))
        XCTAssertFalse(quizzes.exportResult(result, to: directory.appendingPathComponent("result.txt")))

        XCTAssertTrue(quizzes.clearHistory())
        XCTAssertTrue(quizzes.saved.history.isEmpty)
        XCTAssertTrue(quizzes.undo())
        XCTAssertEqual(quizzes.saved.history.count, 1)
        XCTAssertTrue(quizzes.deleteSelected())
        XCTAssertTrue(quizzes.saved.quizzes.isEmpty)
        XCTAssertTrue(quizzes.saved.history.isEmpty)
        XCTAssertTrue(quizzes.undo())
        XCTAssertEqual(quizzes.saved.quizzes.first?.id, id)
    }

    func testCorruptStorageBlocksChangesUntilRecovery() throws {
        _ = try createQuiz()
        let file = store().fileURL
        let corrupt = Data("not json".utf8)
        try corrupt.write(to: file)
        quizzes.reload()
        XCTAssertTrue(quizzes.loadFailed)
        XCTAssertFalse(quizzes.create(title: "Another Quiz"))
        XCTAssertEqual(try Data(contentsOf: file), corrupt)
        XCTAssertTrue(quizzes.recover())
        XCTAssertFalse(quizzes.loadFailed)
        XCTAssertEqual(try Data(contentsOf: store().backupURL), corrupt)
        XCTAssertTrue(quizzes.create(title: "Another Quiz"))
    }

    func testFailedSaveLeavesPreviousStateUnchanged() throws {
        _ = try createQuiz()
        let before = quizzes.saved
        let file = store().fileURL
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        XCTAssertFalse(quizzes.rename(title: "Changed"))
        XCTAssertEqual(quizzes.saved, before)
        XCTAssertNotNil(quizzes.errorText)
    }

    func testHistoryLimitAndInvalidStoredProgress() throws {
        let item = try question()
        var state = PodcastQuizState()
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let id = try state.create(title: "History", questions: [item], now: date)
        for _ in 0...PodcastQuizState.historyLimit {
            try state.start(id, shuffle: false, now: date)
            try state.answer(0)
            try state.advance(now: date)
        }
        XCTAssertEqual(state.history.count, PodcastQuizState.historyLimit)
        XCTAssertNoThrow(try state.validate())

        try state.start(id, shuffle: false, now: date)
        let encoded = try JSONEncoder().encode(state)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        var active = try XCTUnwrap(object["active"] as? [String: Any])
        active["index"] = 5
        object["active"] = active
        let invalid = try JSONDecoder().decode(PodcastQuizState.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertThrowsError(try invalid.validate())
    }

    func testLauncherFindsPodcastQuizzes() {
        XCTAssertEqual(ToolLauncher.search(query: "podcast quizzes").first?.tool, .podcastQuizzes)
        XCTAssertTrue(ToolLauncher.search(query: "multiple choice").contains { $0.tool == .podcastQuizzes })
    }
}
