import Foundation
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class DictationPracticeModelTests: XCTestCase {
    private var directory: URL!
    private var episode: AudioTrack!
    private var plain: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("dictation-practice-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let vtt = """
        WEBVTT

        00:00:01.000 --> 00:00:04.000
        Welcome back to the show

        00:00:10.000 --> 00:00:14.000
        Today we talk about sleep

        00:00:20.000 --> 00:00:24.000
        Sleep helps memory
        """
        try Data(vtt.utf8).write(to: directory.appendingPathComponent("Episode.vtt"))
        episode = AudioTrack(url: directory.appendingPathComponent("Episode.mp3"), title: "Episode", duration: 300, kind: .podcast)
        plain = AudioTrack(url: directory.appendingPathComponent("Plain.mp3"), title: "Plain", duration: 300, kind: .podcast)
        model = PlayerViewModel(
            library: [episode, plain],
            controller: PlaybackController(playlist: Playlist(tracks: [episode, plain], currentTrackID: episode.id), engine: StubAudioEngine())
        )
        model.selectQueueTrack(id: episode.id)
    }

    override func tearDown() async throws {
        model.dictationPractice.stopListening()
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> MiniPlayerJSONFileStore<DictationPracticeSavedState> {
        MiniPlayerJSONFileStore(fileURL: directory.appendingPathComponent("dictation.json"))
    }

    func testPlaybackStartsAtLineAndStopsAtItsEnd() throws {
        let practice = model.dictationPractice
        practice.open(player: model)
        XCTAssertEqual(practice.lines.count, 3)
        let second = practice.lines[1]
        XCTAssertTrue(practice.selectLine(second.id))
        XCTAssertTrue(practice.playSelectedLine(startMonitoring: false))
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.currentTime, 10, accuracy: 0.01)
        XCTAssertTrue(model.seek(to: 12))
        practice.checkPlayback()
        XCTAssertTrue(practice.isListening)
        XCTAssertTrue(model.seek(to: 14))
        practice.checkPlayback()
        XCTAssertFalse(practice.isListening)
        XCTAssertFalse(model.isPlaying)
    }

    func testSwitchingEpisodeStopsMonitoringWithoutPausingAnotherEpisode() throws {
        let practice = model.dictationPractice
        practice.open(player: model)
        XCTAssertTrue(practice.playSelectedLine(startMonitoring: false))
        XCTAssertTrue(model.playFromLibrary(trackID: plain.id))
        practice.checkPlayback()
        XCTAssertFalse(practice.isListening)
        XCTAssertTrue(model.isPlaying)
        XCTAssertFalse(practice.playSelectedLine(startMonitoring: false))
        practice.open(player: model)
        XCTAssertEqual(practice.trackID, plain.id)
        XCTAssertTrue(practice.lines.isEmpty)
        XCTAssertEqual(practice.errorText, DictationPracticeError.noTranscript.localizedDescription)
    }

    func testSubmitRetryRevealAndPersistProgress() throws {
        let storage = store()
        let practice = model.dictationPractice
        practice.attach(storage)
        practice.open(player: model)
        let first = practice.lines[0]

        XCTAssertFalse(practice.submit())
        XCTAssertEqual(practice.errorText, DictationPracticeError.emptyAnswer.localizedDescription)
        practice.showHint()
        XCTAssertEqual(practice.hintText, "W______ b___ t_ t__ s___")

        practice.answer = "Welcome back"
        XCTAssertTrue(practice.submit())
        XCTAssertEqual(practice.result?.passed, false)
        XCTAssertFalse(practice.submit())
        practice.filter = .needsPractice
        XCTAssertEqual(practice.visibleLines.map(\.id), [first.id])

        practice.retry()
        practice.answer = "Welcome back to the show"
        XCTAssertTrue(practice.submit())
        XCTAssertEqual(practice.result?.accuracy, 100)

        let second = practice.lines[1]
        XCTAssertTrue(practice.selectLine(second.id))
        XCTAssertTrue(practice.revealAnswer())
        XCTAssertEqual(practice.revealedText, second.text)
        XCTAssertEqual(practice.episode?.progress(for: second.id)?.passed, false)

        let third = practice.lines[2]
        XCTAssertTrue(practice.selectLine(third.id))
        practice.answer = "Sleep helps"
        practice.close()

        let restored = DictationPracticeModel()
        restored.attach(storage)
        restored.open(player: model)
        XCTAssertEqual(restored.selectedLineID, third.id)
        XCTAssertEqual(restored.answer, "Sleep helps")
        XCTAssertEqual(restored.episode?.progress(for: first.id)?.attempts, 2)
        XCTAssertEqual(restored.episode?.progress(for: first.id)?.bestAccuracy, 100)
        XCTAssertEqual(restored.summary.passed, 1)
    }

    func testAutoAdvanceAndPreferencesPersist() throws {
        let storage = store()
        let practice = model.dictationPractice
        practice.attach(storage)
        practice.open(player: model)
        let preferences = DictationPreferences(ignoreCase: true, ignorePunctuation: true, passingPercentage: 90, autoAdvance: true)
        XCTAssertTrue(practice.updatePreferences(preferences))
        practice.answer = "Welcome back to the show"
        XCTAssertTrue(practice.submit())
        XCTAssertEqual(practice.selectedLineID, practice.lines[1].id)
        XCTAssertEqual(practice.answer, "")
        XCTAssertNil(practice.result)
        XCTAssertEqual(try storage.load()?.preferences, preferences)

        var invalid = preferences
        invalid.passingPercentage = 10
        XCTAssertFalse(practice.updatePreferences(invalid))
        XCTAssertEqual(practice.saved.preferences, preferences)
    }

    func testEpisodeSwitchPreservesDraftAndReopensSavedEpisode() throws {
        let practice = model.dictationPractice
        practice.open(player: model)
        practice.answer = "Welcome"
        XCTAssertTrue(model.selectQueueTrack(id: plain.id))
        practice.open(player: model)
        XCTAssertEqual(practice.trackID, plain.id)

        XCTAssertTrue(practice.openSavedEpisode(episode.id, player: model))
        XCTAssertEqual(model.currentTrack?.id, episode.id)
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(practice.answer, "Welcome")
        XCTAssertFalse(practice.openSavedEpisode(UUID(), player: model))
    }

    func testReloadTranscriptKeepsMatchingProgressAndExportAndReset() throws {
        let practice = model.dictationPractice
        practice.open(player: model)
        let report = directory.appendingPathComponent("practice.md")
        XCTAssertFalse(practice.exportReport(to: report))
        practice.answer = "Welcome back to the show"
        XCTAssertTrue(practice.submit())
        practice.open(player: model, reload: true)
        XCTAssertEqual(practice.summary.passed, 1)

        XCTAssertTrue(practice.exportReport(to: report))
        XCTAssertTrue(try String(contentsOf: report, encoding: .utf8).contains("Welcome back to the show"))
        XCTAssertFalse(practice.exportReport(to: episode.url))

        XCTAssertTrue(practice.resetEpisode())
        XCTAssertNil(practice.episode)
        XCTAssertEqual(practice.summary.attempted, 0)

        try FileManager.default.removeItem(at: directory.appendingPathComponent("Episode.vtt"))
        practice.open(player: model, reload: true)
        XCTAssertTrue(practice.lines.isEmpty)
        XCTAssertNotNil(practice.errorText)
    }

    func testStorageFailuresKeepAnswerAndCorruptDataCanRecover() throws {
        let storage = store()
        try Data("broken".utf8).write(to: storage.fileURL)
        let practice = model.dictationPractice
        practice.attach(storage)
        practice.open(player: model)
        XCTAssertTrue(practice.loadFailed)
        practice.answer = "Welcome back to the show"
        XCTAssertFalse(practice.submit())
        XCTAssertEqual(try String(contentsOf: storage.fileURL, encoding: .utf8), "broken")
        XCTAssertTrue(practice.recover())
        XCTAssertEqual(try String(contentsOf: storage.backupURL, encoding: .utf8), "broken")

        let blocker = directory.appendingPathComponent("blocker")
        try Data("file".utf8).write(to: blocker)
        practice.attach(MiniPlayerJSONFileStore(fileURL: blocker.appendingPathComponent("state.json")))
        practice.open(player: model)
        practice.answer = "Welcome back to the show"
        XCTAssertFalse(practice.submit())
        XCTAssertEqual(practice.answer, "Welcome back to the show")
        XCTAssertNil(practice.result)
        XCTAssertEqual(practice.summary.attempted, 0)
        let firstID = practice.lines[0].id
        XCTAssertFalse(practice.selectLine(practice.lines[1].id))
        XCTAssertEqual(practice.selectedLineID, firstID)
    }
}
