import Foundation
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class DictationReviewModelTests: XCTestCase {
    private var directory: URL!
    private var episode: AudioTrack!
    private var plain: AudioTrack!
    private var model: PlayerViewModel!
    private var date = Date(timeIntervalSince1970: 1_800_000_000)

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("dictation-review-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let vtt = """
        WEBVTT

        00:00:01.000 --> 00:00:04.000
        Welcome back to the show

        00:00:10.000 --> 00:00:14.000
        Today we talk about sleep
        """
        try Data(vtt.utf8).write(to: directory.appendingPathComponent("Episode.vtt"))
        episode = AudioTrack(url: directory.appendingPathComponent("Episode.mp3"), title: "Episode", duration: 300, kind: .podcast)
        plain = AudioTrack(url: directory.appendingPathComponent("Plain.mp3"), title: "Plain", duration: 300, kind: .podcast)
        model = PlayerViewModel(
            library: [episode, plain],
            controller: PlaybackController(playlist: Playlist(tracks: [episode, plain], currentTrackID: episode.id), engine: StubAudioEngine())
        )
        model.selectQueueTrack(id: episode.id)
        date = Date(timeIntervalSince1970: 1_800_000_000)
        model.currentDate = { [unowned self] in self.date }
    }

    override func tearDown() async throws {
        model.dictationReview.stopListening()
        model.dictationPractice.stopListening()
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> StudyFileStore<DictationReviewState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("review.json"))
    }

    private func makeMistake() {
        let practice = model.dictationPractice
        practice.open(player: model)
        practice.answer = "Welcome back to the"
        XCTAssertTrue(practice.submit())
    }

    func testAutomaticCollectionSessionPersistenceAndUndo() throws {
        let storage = store()
        let review = model.dictationReview
        review.attach(storage)
        makeMistake()
        XCTAssertEqual(review.saved.cards.map(\.target), ["show"])

        review.open(player: model)
        XCTAssertEqual(review.saved.cards.count, 1)
        XCTAssertEqual(review.saved.cards[0].occurrences, 1)
        XCTAssertTrue(review.startSession())
        review.answer = "sho"
        XCTAssertTrue(review.close())

        let restored = DictationReviewModel()
        restored.attach(storage)
        restored.open(player: model)
        XCTAssertEqual(restored.answer, "sho")
        restored.answer = "show"
        XCTAssertTrue(restored.checkAnswer())
        XCTAssertEqual(restored.saved.session?.feedback?.correct, true)
        XCTAssertTrue(restored.grade(.good))
        XCTAssertEqual(restored.saved.session?.isFinished, true)
        XCTAssertEqual(restored.dueCount, 0)

        XCTAssertTrue(restored.undoLastReview())
        XCTAssertEqual(restored.saved.session?.index, 0)
        XCTAssertTrue(restored.grade(.easy))
        date = date.addingTimeInterval(3 * 86_400)
        XCTAssertEqual(restored.dueCount, 1)
        XCTAssertTrue(restored.startSession())
    }

    func testManualCollectionFromAnotherEpisodeAndRevealedAnswer() throws {
        let review = model.dictationReview
        review.attach(store())
        XCTAssertTrue(review.updateSettings(DictationReviewSettings(collectAutomatically: false)))
        makeMistake()
        XCTAssertTrue(review.saved.cards.isEmpty)

        let practice = model.dictationPractice
        XCTAssertTrue(practice.selectLine(practice.lines[1].id))
        XCTAssertTrue(practice.revealAnswer())
        XCTAssertTrue(model.selectQueueTrack(id: plain.id))

        review.open(player: model)
        XCTAssertTrue(review.saved.cards.isEmpty)
        XCTAssertTrue(review.synchronize())
        XCTAssertEqual(Set(review.saved.cards.map(\.target)), Set(["show", "Today we talk about sleep"]))
        XCTAssertTrue(review.synchronize())
        XCTAssertEqual(review.saved.cards.count, 2)
        XCTAssertTrue(review.saved.cards.allSatisfy { $0.occurrences == 1 })

        review.onlyCurrentEpisode = true
        XCTAssertTrue(review.visibleCards.isEmpty)
        XCTAssertFalse(review.startSession())
        review.onlyCurrentEpisode = false
        review.search = "SLEEP"
        XCTAssertEqual(review.visibleCards.map(\.target), ["Today we talk about sleep"])
    }

    func testPlaybackStopsAtSegmentAndReportsMissingAudio() throws {
        let review = model.dictationReview
        review.open(player: model)
        makeMistake()
        let card = try XCTUnwrap(review.saved.cards.first)
        XCTAssertTrue(model.selectQueueTrack(id: plain.id))
        XCTAssertTrue(review.play(card, startMonitoring: false))
        XCTAssertEqual(model.currentTrack?.id, episode.id)
        XCTAssertEqual(model.currentTime, 1, accuracy: 0.01)
        XCTAssertTrue(model.seek(to: 4))
        review.checkPlayback()
        XCTAssertFalse(review.isListening)
        XCTAssertFalse(model.isPlaying)

        XCTAssertTrue(review.addManual(target: "memory", context: "Sleep helps memory", attachToCurrentEpisode: false))
        let manual = try XCTUnwrap(review.saved.cards.first { $0.target == "memory" })
        XCTAssertFalse(review.play(manual, startMonitoring: false))
        XCTAssertNotNil(review.errorText)
        XCTAssertFalse(review.addManual(target: "memory", context: "", attachToCurrentEpisode: false))
    }

    func testSkippingSuspendingNotesAndExport() throws {
        let review = model.dictationReview
        review.open(player: model)
        XCTAssertTrue(review.addManual(target: "alpha", context: "", attachToCurrentEpisode: false))
        XCTAssertTrue(review.addManual(target: "beta", context: "", attachToCurrentEpisode: true))
        XCTAssertTrue(review.startSession())
        let first = try XCTUnwrap(review.saved.currentCard)
        XCTAssertTrue(review.skipCurrent())
        let second = try XCTUnwrap(review.saved.currentCard)
        XCTAssertNotEqual(first.id, second.id)
        XCTAssertTrue(review.setSuspended(second.id, true))
        XCTAssertEqual(review.saved.currentCard?.id, first.id)
        XCTAssertFalse(review.skipCurrent())

        XCTAssertTrue(review.updateNote(first.id, note: "Greek letter"))
        review.filter = .suspended
        XCTAssertEqual(review.visibleCards.map(\.id), [second.id])

        let report = directory.appendingPathComponent("review.md")
        XCTAssertTrue(review.export(to: report))
        XCTAssertTrue(try String(contentsOf: report, encoding: .utf8).contains("Greek letter"))
        XCTAssertFalse(review.export(to: episode.url))
        XCTAssertTrue(review.remove(first.id))
        XCTAssertEqual(review.saved.session?.isFinished, true)
        XCTAssertTrue(review.endSession())
        XCTAssertNil(review.saved.session)
    }

    func testSaveFailureKeepsReviewAndCorruptionCanRecover() throws {
        let storage = store()
        try Data("broken".utf8).write(to: storage.fileURL)
        let review = model.dictationReview
        review.attach(storage)
        XCTAssertTrue(review.loadFailed)
        makeMistake()
        XCTAssertEqual(try String(contentsOf: storage.fileURL, encoding: .utf8), "broken")
        XCTAssertTrue(review.recover())
        XCTAssertEqual(try String(contentsOf: storage.backupURL, encoding: .utf8), "broken")
        review.open(player: model)
        XCTAssertEqual(review.saved.cards.map(\.target), ["show"])

        let folder = directory.appendingPathComponent("folder", isDirectory: true)
        let movable = StudyFileStore<DictationReviewState>(fileURL: folder.appendingPathComponent("review.json"))
        review.attach(movable)
        XCTAssertTrue(review.addManual(target: "alpha", context: "", attachToCurrentEpisode: false))
        XCTAssertTrue(review.startSession())
        review.answer = "alpha"

        try FileManager.default.removeItem(at: folder)
        try Data("blocker".utf8).write(to: folder)
        XCTAssertFalse(review.checkAnswer())
        XCTAssertEqual(review.answer, "alpha")
        XCTAssertNil(review.saved.session?.feedback)
        XCTAssertNotNil(review.errorText)

        try FileManager.default.removeItem(at: folder)
        XCTAssertTrue(review.checkAnswer())
        XCTAssertEqual(try movable.load()?.session?.feedback?.correct, true)
    }
}
