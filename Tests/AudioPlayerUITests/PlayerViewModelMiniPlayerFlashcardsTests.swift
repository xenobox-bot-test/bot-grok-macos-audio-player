import AppKit
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelMiniPlayerFlashcardsTests: XCTestCase {
    private var directory: URL!
    private var episode: AudioTrack!
    private var plain: AudioTrack!
    private var model: PlayerViewModel!

    private let vtt = """
    WEBVTT

    00:00:01.000 --> 00:00:04.000
    Welcome back to the show

    00:01:05.000 --> 00:01:09.000
    Today we talk about sleep

    00:01:12.000 --> 00:01:15.000
    Sleep helps memory

    00:01:18.000 --> 00:01:21.000
    Thanks for listening
    """

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("mini-player-transcript-export-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(vtt.utf8).write(to: directory.appendingPathComponent("Episode.vtt"))
        episode = AudioTrack(url: directory.appendingPathComponent("Episode.mp3"), title: "Episode", duration: 300, kind: .podcast)
        plain = AudioTrack(url: directory.appendingPathComponent("Plain.mp3"), title: "Plain", duration: 300, kind: .podcast)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [episode, plain], currentTrackID: episode.id),
            engine: StubAudioEngine()
        )
        model = PlayerViewModel(library: [episode, plain], controller: controller)
        model.selectQueueTrack(id: episode.id)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private var now = Date(timeIntervalSince1970: 1_800_000_000)

    private func useFixedDate() {
        now = Date(timeIntervalSince1970: 1_800_000_000)
        model.currentDate = { [unowned self] in self.now }
    }

    private func store() -> MiniPlayerJSONFileStore<MiniPlayerFlashcardDeck> {
        MiniPlayerJSONFileStore(fileURL: directory.appendingPathComponent("flashcards.json"))
    }

    private func createCard(_ question: String = "What helps memory?", answer: String = "Sleep") throws -> MiniPlayerFlashcard {
        model.beginNewMiniPlayerFlashcard()
        model.miniPlayerFlashcardDraft?.question = question
        model.miniPlayerFlashcardDraft?.answer = answer
        XCTAssertTrue(model.saveMiniPlayerFlashcardDraft())
        return try XCTUnwrap(model.miniPlayerFlashcardDeck.cards.last)
    }

    func testCreateFromTranscriptAndPersistAcrossModels() throws {
        useFixedDate()
        let storage = store()
        model.attachMiniPlayerFlashcardStore(storage)
        XCTAssertTrue(model.seek(to: 73))
        XCTAssertTrue(model.beginMiniPlayerFlashcard())
        XCTAssertEqual(model.miniPlayerFlashcardDraft?.answer, "Sleep helps memory")
        XCTAssertEqual(model.miniPlayerFlashcardDraft?.position, 72)
        XCTAssertTrue(model.saveMiniPlayerFlashcardDraft())
        XCTAssertNil(model.miniPlayerFlashcardDraft)
        model.setMiniPlayerFlashcardScope(.currentEpisode)

        let restored = PlayerViewModel(
            library: [episode, plain],
            controller: PlaybackController(playlist: Playlist(tracks: [episode, plain], currentTrackID: episode.id), engine: StubAudioEngine())
        )
        restored.attachMiniPlayerFlashcardStore(storage)
        XCTAssertEqual(restored.miniPlayerFlashcardDeck, model.miniPlayerFlashcardDeck)
        XCTAssertEqual(restored.miniPlayerFlashcardDeck.cards.count, 1)
        XCTAssertEqual(restored.miniPlayerFlashcardDeck.scope, .currentEpisode)
    }

    func testDraftKeepsItsOriginalEpisodeWhenPlaybackChanges() throws {
        XCTAssertTrue(model.seek(to: 66))
        XCTAssertTrue(model.beginMiniPlayerFlashcard())
        XCTAssertTrue(model.selectQueueTrack(id: plain.id))
        XCTAssertTrue(model.saveMiniPlayerFlashcardDraft())
        XCTAssertEqual(model.miniPlayerFlashcardDeck.cards.first?.trackID, episode.id)
        XCTAssertEqual(model.miniPlayerFlashcardDeck.cards.first?.episodeTitle, "Episode")
        model.setMiniPlayerFlashcardScope(.currentEpisode)
        XCTAssertTrue(model.miniPlayerScopedFlashcards.isEmpty)
        model.setMiniPlayerFlashcardScope(.allEpisodes)
        XCTAssertEqual(model.miniPlayerScopedFlashcards.count, 1)
    }

    func testInvalidDraftAndMissingTranscriptLineShowErrors() throws {
        XCTAssertFalse(model.beginMiniPlayerFlashcard())
        XCTAssertEqual(model.miniPlayerFlashcardErrorText, MiniPlayerTranscriptText.noCurrentLine)
        model.beginNewMiniPlayerFlashcard()
        model.miniPlayerFlashcardDraft?.question = "Question"
        XCTAssertFalse(model.saveMiniPlayerFlashcardDraft())
        XCTAssertEqual(model.miniPlayerFlashcardErrorText, MiniPlayerFlashcardError.emptyAnswer.localizedDescription)
        XCTAssertEqual(model.miniPlayerFlashcardDraft?.question, "Question")
        model.cancelMiniPlayerFlashcardDraft()
        XCTAssertNil(model.miniPlayerFlashcardDraft)
        XCTAssertNil(model.miniPlayerFlashcardErrorText)
        let foreign = MiniPlayerTranscriptRow(cueID: 99, startTime: 0, timeText: "0:00", text: "Other", isCurrent: false)
        XCTAssertFalse(model.beginMiniPlayerFlashcard(from: foreign))
    }

    func testReviewRequiresRevealAndSchedulesTheNextReview() throws {
        useFixedDate()
        let first = try createCard("First?", answer: "One")
        let second = try createCard("Second?", answer: "Two")
        XCTAssertEqual(model.miniPlayerReviewFlashcard?.id, first.id)
        XCTAssertFalse(model.rateMiniPlayerFlashcard(id: first.id, rating: .good))
        XCTAssertEqual(model.miniPlayerFlashcardErrorText, MiniPlayerFlashcardError.answerHidden.localizedDescription)
        model.skipMiniPlayerFlashcard()
        XCTAssertEqual(model.miniPlayerReviewFlashcard?.id, second.id)
        model.skipMiniPlayerFlashcard()
        XCTAssertEqual(model.miniPlayerReviewFlashcard?.id, first.id)
        model.revealMiniPlayerFlashcard(id: first.id)
        XCTAssertEqual(model.miniPlayerFlashcardRevealedID, first.id)
        XCTAssertTrue(model.rateMiniPlayerFlashcard(id: first.id, rating: .good))
        XCTAssertNil(model.miniPlayerFlashcardRevealedID)
        XCTAssertEqual(model.miniPlayerDueFlashcards.map(\.id), [second.id])
        XCTAssertFalse(model.rateMiniPlayerFlashcard(id: first.id, rating: .easy))
        now = now.addingTimeInterval(86_400)
        XCTAssertEqual(model.miniPlayerDueFlashcards.count, 2)
    }

    func testEditDeleteSearchAndUndo() throws {
        useFixedDate()
        let card = try createCard()
        XCTAssertTrue(model.editMiniPlayerFlashcard(id: card.id))
        model.miniPlayerFlashcardDraft?.answer = "Restful sleep"
        XCTAssertTrue(model.saveMiniPlayerFlashcardDraft())
        model.miniPlayerFlashcardSearchText = "restful"
        XCTAssertEqual(model.miniPlayerVisibleFlashcards.map(\.id), [card.id])
        XCTAssertTrue(model.deleteMiniPlayerFlashcard(id: card.id))
        XCTAssertTrue(model.miniPlayerFlashcardDeck.cards.isEmpty)
        XCTAssertTrue(model.canUndoMiniPlayerFlashcardChange)
        XCTAssertTrue(model.undoMiniPlayerFlashcardChange())
        XCTAssertEqual(model.miniPlayerFlashcardDeck.cards.first?.answer, "Restful sleep")
        XCTAssertFalse(model.undoMiniPlayerFlashcardChange())
        XCTAssertFalse(model.deleteMiniPlayerFlashcard(id: UUID()))
    }

    func testSaveFailureKeepsPreviousDeckAndDraft() throws {
        let blocker = directory.appendingPathComponent("blocker")
        try Data("file".utf8).write(to: blocker)
        let card = try createCard()
        model.miniPlayerFlashcardDraft = nil
        let storage = MiniPlayerJSONFileStore<MiniPlayerFlashcardDeck>(fileURL: blocker.appendingPathComponent("cards.json"))
        let working = store()
        try working.save(model.miniPlayerFlashcardDeck)
        model.attachMiniPlayerFlashcardStore(working)
        model.miniPlayerFlashcardStore = storage
        XCTAssertTrue(model.editMiniPlayerFlashcard(id: card.id))
        model.miniPlayerFlashcardDraft?.answer = "Changed"
        XCTAssertFalse(model.saveMiniPlayerFlashcardDraft())
        XCTAssertEqual(model.miniPlayerFlashcardDeck.cards.first?.answer, "Sleep")
        XCTAssertEqual(model.miniPlayerFlashcardDraft?.answer, "Changed")
        XCTAssertNotNil(model.miniPlayerFlashcardErrorText)
        model.miniPlayerFlashcardStore = working
        XCTAssertTrue(model.saveMiniPlayerFlashcardDraft())
        XCTAssertEqual(try working.load()?.cards.first?.answer, "Changed")
    }

    func testCorruptDeckBlocksChangesUntilRecovered() throws {
        let storage = store()
        try Data("broken".utf8).write(to: storage.fileURL)
        model.attachMiniPlayerFlashcardStore(storage)
        XCTAssertTrue(model.miniPlayerFlashcardLoadFailed)
        model.beginNewMiniPlayerFlashcard()
        model.miniPlayerFlashcardDraft?.question = "Question"
        model.miniPlayerFlashcardDraft?.answer = "Answer"
        XCTAssertFalse(model.saveMiniPlayerFlashcardDraft())
        XCTAssertEqual(try String(contentsOf: storage.fileURL, encoding: .utf8), "broken")
        XCTAssertTrue(model.recoverMiniPlayerFlashcards())
        XCTAssertFalse(model.miniPlayerFlashcardLoadFailed)
        XCTAssertEqual(try String(contentsOf: storage.backupURL, encoding: .utf8), "broken")
        XCTAssertTrue(model.saveMiniPlayerFlashcardDraft())
    }

    func testOpenSourceSwitchesEpisodeAndSeeksToTheCard() throws {
        XCTAssertTrue(model.seek(to: 73))
        XCTAssertTrue(model.beginMiniPlayerFlashcard())
        XCTAssertTrue(model.saveMiniPlayerFlashcardDraft())
        let card = try XCTUnwrap(model.miniPlayerFlashcardDeck.cards.first)
        XCTAssertTrue(model.selectQueueTrack(id: plain.id))
        XCTAssertTrue(model.openMiniPlayerFlashcardSource(id: card.id))
        XCTAssertEqual(model.currentTrack?.id, episode.id)
        XCTAssertEqual(model.currentTime, 72, accuracy: 0.01)

        let missing = MiniPlayerFlashcard(
            trackID: UUID(), episodeTitle: "Removed", position: 10,
            question: "Question", answer: "Answer", dueAt: now, createdAt: now
        )
        model.miniPlayerFlashcardDeck.cards.append(missing)
        XCTAssertFalse(model.canOpenMiniPlayerFlashcardSource(missing))
        XCTAssertFalse(model.openMiniPlayerFlashcardSource(id: missing.id))
        XCTAssertEqual(model.currentTrack?.id, episode.id)
    }
}
