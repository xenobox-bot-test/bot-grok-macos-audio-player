import Foundation
import SwiftUI
import AppKit
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastQAModelTests: XCTestCase {
    private var directory: URL!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var engine: StubAudioEngine!
    private var player: PlayerViewModel!
    private var turns: [SpeakerTurn] = []

    private var qa: PodcastQAModel { player.podcastQA }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("podcast-qa-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        first = AudioTrack(url: directory.appendingPathComponent("first.mp3"), title: "Interview", duration: 300, kind: .podcast)
        second = AudioTrack(url: directory.appendingPathComponent("second.mp3"), title: "Panel", duration: 300, kind: .podcast)
        engine = StubAudioEngine()
        player = PlayerViewModel(
            library: [first, second],
            controller: PlaybackController(playlist: Playlist(tracks: [first, second], currentTrackID: first.id), engine: engine)
        )
        turns = [
            SpeakerTurn(trackID: first.id, speaker: "Bob", start: 0, end: 10, text: "Welcome back. How do batteries work?"),
            SpeakerTurn(trackID: first.id, speaker: "Alice", start: 10, end: 20, text: "They store chemical energy."),
            SpeakerTurn(trackID: first.id, speaker: "Alice", start: 20, end: 30, text: "Then they release electricity."),
            SpeakerTurn(trackID: first.id, speaker: "Bob", start: 30, end: 40, text: "Let us talk about recycling."),
            SpeakerTurn(trackID: second.id, speaker: "Alice", start: 0, end: 10, text: "What comes next？"),
            SpeakerTurn(trackID: second.id, speaker: "Bob", start: 60, end: 70, text: "A later discussion.")
        ]
        try saveMap(turns)
        qa.playback.automaticMonitoring = false
        qa.attach(store())
        qa.open(player: player)
    }

    override func tearDown() async throws {
        qa.close()
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> StudyFileStore<PodcastQAState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("podcast-qa.json"))
    }

    private func saveMap(_ values: [SpeakerTurn]) throws {
        var state = SpeakerMapState()
        state.turns = values
        let mapStore = StudyFileStore<SpeakerMapState>(fileURL: directory.appendingPathComponent("speaker-map.json"))
        try mapStore.save(state)
        player.speakerMap.attach(mapStore)
    }

    func testDetectionPairsConsecutiveAnswersAndLeavesDistantQuestionsUnanswered() throws {
        let suggestions = qa.suggestions
        XCTAssertEqual(suggestions.count, 2)
        XCTAssertEqual(suggestions[0].questionText, "How do batteries work?")
        XCTAssertEqual(suggestions[0].answers.map(\.id), [turns[1].id, turns[2].id])
        XCTAssertEqual(suggestions[0].status, .answered)
        XCTAssertTrue(suggestions[1].answers.isEmpty)
        XCTAssertEqual(suggestions[1].status, .unanswered)
        XCTAssertNil(PodcastQAState.questionSentences("No question here."))
    }

    func testSavingHidingAndRestoringSuggestions() throws {
        let suggestions = qa.suggestions
        XCTAssertTrue(qa.saveSuggestion(suggestions[0]))
        XCTAssertFalse(qa.saveSuggestion(suggestions[0]))
        XCTAssertTrue(qa.dismissSuggestion(suggestions[1]))
        XCTAssertTrue(qa.suggestions.isEmpty)

        let reopened = PodcastQAModel()
        reopened.attach(store())
        reopened.open(player: player)
        XCTAssertEqual(reopened.storage.saved.entries, qa.storage.saved.entries)
        XCTAssertTrue(reopened.suggestions.isEmpty)

        XCTAssertTrue(qa.restoreSuggestions())
        XCTAssertEqual(qa.suggestions.map(\.id), [turns[4].id])
        XCTAssertTrue(qa.saveAllSuggestions())
        XCTAssertEqual(qa.storage.saved.entries.count, 2)
        XCTAssertTrue(qa.undo())
        XCTAssertEqual(qa.storage.saved.entries.count, 1)
    }

    func testManualQuestionEditingTagsAndFiltering() throws {
        XCTAssertFalse(qa.beginManual(questionID: UUID()))
        XCTAssertTrue(qa.beginManual(questionID: turns[3].id))
        qa.draft?.entry.questionText = "   "
        XCTAssertFalse(qa.saveDraft())
        XCTAssertNotNil(qa.draft)

        qa.draft?.entry.questionText = "Can these batteries be recycled?"
        qa.draft?.entry.status = .answered
        XCTAssertFalse(qa.saveDraft())
        qa.draft?.entry.note = "Look up local recycling rules."
        qa.draft?.tagsText = "Energy, energy, Recycling"
        XCTAssertTrue(qa.saveDraft(), qa.storage.errorText ?? "")
        let saved = try XCTUnwrap(qa.storage.saved.entries.first)
        XCTAssertEqual(saved.tags, ["Energy", "Recycling"])

        XCTAssertTrue(qa.saveAllSuggestions())
        XCTAssertTrue(qa.togglePin(saved.id))
        XCTAssertEqual(qa.entries.first?.id, saved.id)
        qa.filter.tag = "energy"
        XCTAssertEqual(qa.entries.map(\.id), [saved.id])
        qa.filter = PodcastQAFilter()
        qa.filter.episodeID = second.id
        XCTAssertEqual(qa.entries.map { $0.question.id }, [turns[4].id])
        qa.close()

        let reopened = PodcastQAModel()
        reopened.attach(store())
        XCTAssertEqual(reopened.filter.episodeID, second.id)
    }

    func testEditingRejectsAnswersBeforeQuestionAndAllowsLaterAnswers() throws {
        XCTAssertTrue(qa.beginManual(questionID: turns[3].id))
        qa.toggleDraftAnswer(turns[0])
        XCTAssertTrue(qa.draft?.entry.answers.isEmpty == true)
        XCTAssertNotNil(qa.storage.errorText)
        qa.toggleDraftAnswer(turns[4])
        XCTAssertTrue(qa.draft?.entry.answers.isEmpty == true)
        qa.cancelDraft()

        XCTAssertTrue(qa.beginManual(questionID: turns[4].id))
        qa.toggleDraftAnswer(turns[5])
        XCTAssertEqual(qa.draft?.entry.status, .answered)
        XCTAssertTrue(qa.saveDraft())
        XCTAssertEqual(qa.entries.first?.answers, [turns[5]])
    }

    func testPlaybackPausesForThinkingAndContinuesAcrossEpisodes() throws {
        XCTAssertTrue(qa.saveAllSuggestions())
        XCTAssertTrue(qa.play(qa.entries))
        engine.currentTime = 10
        qa.playback.check()
        XCTAssertTrue(qa.awaitingAnswer)
        XCTAssertFalse(player.isPlaying)
        qa.playback.check()
        XCTAssertEqual(qa.playback.active?.id, turns[0].id)

        qa.continueToAnswer()
        XCTAssertFalse(qa.awaitingAnswer)
        XCTAssertEqual(qa.playback.active?.id, turns[1].id)
        XCTAssertTrue(player.isPlaying)
        engine.currentTime = 20
        qa.playback.check()
        engine.currentTime = 30
        qa.playback.check()
        XCTAssertEqual(player.currentTrack?.id, second.id)
        engine.currentTime = 10
        qa.playback.check()
        XCTAssertNil(qa.playback.active)
        XCTAssertFalse(player.isPlaying)
    }

    func testChangedSourcesPreserveSavedCopyAndSupportRefresh() throws {
        let suggestion = try XCTUnwrap(qa.suggestions.first)
        XCTAssertTrue(qa.saveSuggestion(suggestion))
        var changed = turns
        changed[1].text = "They store energy chemically."
        try saveMap(changed)
        let saved = try XCTUnwrap(qa.entries.first)
        XCTAssertTrue(saved.sourceChanged(in: qa.map))
        XCTAssertEqual(saved.answers.first?.text, "They store chemical energy.")
        XCTAssertFalse(qa.saveSuggestion(suggestion))
        XCTAssertTrue(qa.refresh(saved.id))
        XCTAssertEqual(qa.entries.first?.answers.first?.text, "They store energy chemically.")

        changed.remove(at: 1)
        try saveMap(changed)
        XCTAssertFalse(qa.refresh(saved.id))
        XCTAssertEqual(qa.entries.first?.answers.count, 2)
        XCTAssertTrue(qa.edit(saved.id))
        qa.toggleDraftAnswer(changed.first(where: { $0.id == turns[2].id }) ?? turns[2])
        XCTAssertTrue(qa.saveDraft())
        XCTAssertEqual(qa.entries.first?.answers.map(\.id), [turns[1].id])

        XCTAssertTrue(qa.edit(saved.id))
        qa.toggleDraftAnswer(turns[1])
        qa.draft?.entry.status = .followUp
        XCTAssertTrue(qa.saveDraft())
        XCTAssertTrue(qa.refresh(saved.id))
    }

    func testPlaybackAndPersistenceFailures() throws {
        XCTAssertFalse(qa.play([]))
        XCTAssertTrue(qa.saveAllSuggestions())
        let unanswered = try XCTUnwrap(qa.entries.first { $0.answers.isEmpty })
        XCTAssertFalse(qa.play([unanswered], answersOnly: true))
        engine.missingURLs = [first.url, second.url]
        XCTAssertFalse(qa.play(qa.entries))
        XCTAssertNotNil(qa.playback.errorText)

        let blocked = directory.appendingPathComponent("blocked")
        try Data("file".utf8).write(to: blocked)
        let failing = PodcastQAModel()
        failing.attach(StudyFileStore(fileURL: blocked.appendingPathComponent("qa.json")))
        failing.open(player: player)
        qa.delete(unanswered.id)
        XCTAssertTrue(failing.beginManual(questionID: turns[4].id))
        XCTAssertFalse(failing.saveDraft())
        XCTAssertNotNil(failing.draft)
        XCTAssertTrue(failing.storage.saved.entries.isEmpty)
    }

    func testCorruptStorageRecoveryExportAndRendering() throws {
        let corrupt = Data("{}".utf8)
        try corrupt.write(to: store().fileURL)
        qa.attach(store())
        XCTAssertTrue(qa.storage.loadFailed)
        XCTAssertFalse(qa.beginManual(questionID: turns[0].id))
        XCTAssertTrue(qa.recover())
        XCTAssertEqual(try Data(contentsOf: store().backupURL), corrupt)

        let output = directory.appendingPathComponent("qa.md")
        XCTAssertFalse(qa.export(to: output))
        XCTAssertTrue(qa.saveAllSuggestions())
        XCTAssertTrue(qa.export(to: output))
        let content = try String(contentsOf: output, encoding: .utf8)
        XCTAssertTrue(content.contains("## How do batteries work?"))
        XCTAssertTrue(content.contains("**Alice**"))
        XCTAssertFalse(qa.export(to: first.url))

        let host = NSHostingView(rootView: PodcastQAView(model: player, onClose: {}))
        host.frame = NSRect(x: 0, y: 0, width: 1000, height: 720)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, 1000)
    }
}
