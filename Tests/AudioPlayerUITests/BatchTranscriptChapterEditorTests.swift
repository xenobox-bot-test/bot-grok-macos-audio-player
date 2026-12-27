import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class BatchTranscriptChapterEditorTests: XCTestCase {
    private var directory: URL!
    private var episode: AudioTrack!
    private var other: AudioTrack!
    private var model: PlayerViewModel!
    private var store: FileLibraryStore!

    private let topics = [
        "Ocean whales migrate across ocean waters. Whales communicate beneath ocean waves.",
        "Bread dough needs flour yeast and water. Bakers ferment bread dough before baking.",
        "Telescopes observe distant galaxies and planets. Astronomers measure starlight through telescopes.",
        "Railways carried passengers between cities. Railway engineers built tracks and locomotives.",
        "Gardens grow tomatoes carrots and peppers. Gardeners water vegetables and enrich soil.",
        "Violins and cellos form string orchestras. Musicians tune violins before concerts."
    ]

    private func makeCues() -> [TranscriptCue] {
        var result: [TranscriptCue] = []
        for (section, topic) in topics.enumerated() {
            for line in 0..<6 {
                let start = Double(section * 120 + line * 20)
                let prefix = section > 0 && line == 0 ? "Moving on. " : ""
                result.append(TranscriptCue(
                    id: result.count,
                    startTime: start,
                    endTime: start + 19,
                    text: prefix + topic
                ))
            }
        }
        return result
    }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("batch-transcript-chapters-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        episode = AudioTrack(url: directory.appendingPathComponent("Episode.mp3"), title: "Episode", duration: 720, kind: .podcast)
        other = AudioTrack(url: directory.appendingPathComponent("Other.mp3"), title: "Other", duration: 720, kind: .podcast)
        store = FileLibraryStore(fileURL: directory.appendingPathComponent("library.json"))
        store.saveLibrary([episode, other])
        let controller = PlaybackController(
            playlist: Playlist(tracks: [episode, other], currentTrackID: episode.id),
            engine: StubAudioEngine()
        )
        model = PlayerViewModel(library: [episode, other], controller: controller, libraryStore: store)
        model.selectQueueTrack(id: episode.id)
        model.transcriptsByTrackID[episode.id] = TranscriptDocument(
            sourceFileName: "Episode.vtt",
            cues: makeCues(),
            status: .loaded
        )
    }

    override func tearDown() async throws {
        model = nil
        store = nil
        try? FileManager.default.removeItem(at: directory)
    }

    private func addOtherTranscript() {
        model.transcriptsByTrackID[other.id] = TranscriptDocument(
            sourceFileName: "Other.vtt",
            cues: [
                TranscriptCue(id: 0, startTime: 0, endTime: 100, text: "챕터 1: 수면과 기억"),
                TranscriptCue(id: 1, startTime: 100, endTime: 200, text: "수면은 기억을 정리합니다"),
                TranscriptCue(id: 2, startTime: 200, endTime: 300, text: "챕터 2: 운동과 건강"),
                TranscriptCue(id: 3, startTime: 300, endTime: 400, text: "운동은 건강을 지킵니다")
            ],
            status: .loaded
        )
    }

    private func makeBatch() -> BatchTranscriptChapterEditor {
        addOtherTranscript()
        let editor = BatchTranscriptChapterEditor()
        editor.start(player: model)
        editor.selectVisible()
        XCTAssertTrue(editor.generate(player: model))
        return editor
    }

    private func entry(_ editor: BatchTranscriptChapterEditor, _ track: AudioTrack) throws -> BatchTranscriptChapterEntry {
        try XCTUnwrap(editor.entries.first { $0.id == track.id })
    }

    func testSelectionFindsTranscriptsAndFiltersEpisodesWithoutChangingPlayback() throws {
        let editor = BatchTranscriptChapterEditor()
        editor.start(player: model)
        XCTAssertEqual(editor.selectedIDs, [episode.id])
        XCTAssertEqual(editor.visibleCandidates.map { $0.id }, [episode.id])
        editor.setSelected(true, id: other.id)
        XCTAssertFalse(editor.selectedIDs.contains(other.id))

        editor.showUnavailable = true
        XCTAssertEqual(editor.visibleCandidates.count, 2)
        XCTAssertEqual(editor.candidates.first { $0.id == other.id }?.unavailableReason, "No transcript")

        let vtt = "WEBVTT\n\n00:00:00.000 --> 00:00:20.000\nChapter 1: Coffee brewing\n"
        try vtt.write(to: directory.appendingPathComponent("Other.vtt"), atomically: true, encoding: .utf8)
        editor.scan(player: model, refreshMissing: true)
        XCTAssertTrue(try XCTUnwrap(editor.candidates.first { $0.id == other.id }).isAvailable)

        model.embeddedChaptersByTrackID[episode.id] = [Chapter(trackID: episode.id, title: "Opening", startTime: 0)]
        editor.scan(player: model)
        editor.clearSelection()
        editor.selectVisible(onlyWithoutChapters: true)
        XCTAssertEqual(editor.selectedIDs, [other.id])

        editor.search = "other"
        XCTAssertEqual(editor.visibleCandidates.map { $0.id }, [other.id])
        editor.onlyEpisodesWithoutChapters = true
        editor.search = ""
        XCTAssertEqual(editor.visibleCandidates.map { $0.id }, [other.id])

        editor.selectVisible()
        editor.setSelected(true, id: episode.id)
        XCTAssertTrue(editor.generate(player: model))
        XCTAssertEqual(editor.entries.map { $0.id }, [episode.id, other.id])
        XCTAssertEqual(model.currentTrack?.id, episode.id)
        XCTAssertTrue(model.userChapters.isEmpty)
    }

    func testGeneratesAndSavesEditedChaptersForMultipleEpisodesPersistently() throws {
        let embedded = Chapter(trackID: episode.id, title: "Opening", startTime: 0)
        model.embeddedChaptersByTrackID[episode.id] = [embedded]
        let editor = makeBatch()
        XCTAssertEqual(editor.entries.count, 2)
        XCTAssertTrue(model.userChapters.isEmpty)
        XCTAssertEqual(try entry(editor, other).draft.chapters.map { $0.title }, ["수면과 기억", "운동과 건강"])
        XCTAssertFalse(try entry(editor, episode).draft.chapters[0].isIncluded)

        editor.edit(id: other.id) { draft in
            draft.chapters[1].title = "  Evening exercise  "
            draft.chapters[1].timeText = "3:30"
        }
        let first = try entry(editor, other).draft.chapters[0]
        editor.split(id: other.id, chapterID: first.id)
        XCTAssertEqual(try entry(editor, other).draft.chapters.count, 3)
        editor.mergeWithNext(id: other.id, chapterID: first.id)
        XCTAssertEqual(try entry(editor, other).draft.chapters.count, 2)

        XCTAssertTrue(editor.save(player: model))
        XCTAssertTrue(editor.entries.allSatisfy { $0.isSaved })
        XCTAssertEqual(ChapterIndex.chapters(model.userChapters, for: episode.id).map { $0.startTime }, [120, 240, 360, 480, 600])
        let savedOther = ChapterIndex.chapters(model.userChapters, for: other.id)
        XCTAssertEqual(savedOther.map { $0.title }, ["수면과 기억", "Evening exercise"])
        XCTAssertEqual(savedOther.map { $0.startTime }, [0, 210])
        XCTAssertEqual(model.currentTrackChapters.first, embedded)
        XCTAssertEqual(Set(FileLibraryStore(fileURL: store.fileURL).loadUserChapters()), Set(model.userChapters))
        XCTAssertEqual(model.batchTranscriptChapterSaves.count, 1)
        XCTAssertFalse(editor.save(player: model))
    }

    func testInvalidEpisodeBlocksEntireSaveUntilFixedOrExcluded() throws {
        let editor = makeBatch()
        editor.edit(id: other.id) { $0.chapters[0].title = " " }
        XCTAssertFalse(editor.save(player: model))
        XCTAssertTrue(model.userChapters.isEmpty)
        XCTAssertTrue(store.loadUserChapters().isEmpty)
        XCTAssertEqual(editor.focusedID, other.id)
        XCTAssertTrue(editor.error?.contains("Other") == true)

        editor.setIncluded(false, id: other.id)
        XCTAssertTrue(editor.save(player: model))
        XCTAssertTrue(try entry(editor, episode).isSaved)
        XCTAssertFalse(try entry(editor, other).isSaved)
        XCTAssertTrue(ChapterIndex.chapters(model.userChapters, for: other.id).isEmpty)

        editor.edit(id: other.id) { $0.chapters[0].title = "Sleep" }
        editor.setIncluded(true, id: other.id)
        XCTAssertTrue(editor.save(player: model, only: other.id))
        XCTAssertEqual(model.batchTranscriptChapterSaves.count, 2)
        XCTAssertEqual(ChapterIndex.chapters(model.userChapters, for: other.id).first?.title, "Sleep")
    }

    func testStaleEpisodeRequiresRegenerationAndOtherEpisodeCanSaveSeparately() throws {
        let editor = makeBatch()
        XCTAssertTrue(model.setTranscriptTimingOffset(-3))
        XCTAssertNotNil(editor.staleReason(for: episode.id, player: model))
        XCTAssertNil(editor.staleReason(for: other.id, player: model))
        XCTAssertFalse(editor.save(player: model))
        XCTAssertTrue(model.userChapters.isEmpty)

        XCTAssertTrue(editor.save(player: model, only: other.id))
        editor.regenerate(id: episode.id, player: model)
        XCTAssertEqual(try entry(editor, episode).draft.chapters[1].startTime, 123)
        XCTAssertTrue(editor.save(player: model))
        XCTAssertEqual(ChapterIndex.chapters(model.userChapters, for: episode.id)[1].startTime, 123)
    }

    func testChangedChaptersAndRemovedEpisodesAreNotOverwritten() throws {
        let editor = makeBatch()
        let manual = Chapter(trackID: other.id, title: "Added meanwhile", startTime: 50)
        model.userChapters = [manual]
        store.saveUserChapters([manual])
        XCTAssertFalse(editor.save(player: model))
        XCTAssertEqual(model.userChapters, [manual])

        editor.regenerate(id: other.id, player: model)
        XCTAssertNil(editor.staleReason(for: other.id, player: model))

        XCTAssertTrue(model.removeFromQueue(trackID: other.id))
        XCTAssertTrue(model.removeFromLibrary(trackID: other.id))
        XCTAssertEqual(editor.staleReason(for: other.id, player: model), "This episode was removed from the library")
        XCTAssertFalse(editor.save(player: model))
        XCTAssertTrue(ChapterIndex.chapters(model.userChapters, for: episode.id).isEmpty)
    }

    func testReplacementRestoresChaptersAndSkippingAcrossEpisodes() throws {
        let first = Chapter(trackID: episode.id, title: "My first chapter", startTime: 120)
        let second = Chapter(trackID: other.id, title: "My second chapter", startTime: 200)
        model.userChapters = UserChapterLog.normalized([first, second])
        store.saveUserChapters(model.userChapters)
        XCTAssertTrue(model.toggleChapterSkip(first))
        model.skippedChapters = SkippedChapterLog.normalized(model.skippedChapters + [SkippedChapterMark(chapter: second)])
        store.saveSkippedChapters(model.skippedChapters)
        let originalSkipped = model.skippedChapters

        let editor = makeBatch()
        editor.setMode(.replaceUserChapters, ids: [episode.id, other.id])
        XCTAssertTrue(editor.entries.allSatisfy { $0.mode == .replaceUserChapters })
        XCTAssertTrue(editor.save(player: model))
        XCTAssertFalse(model.userChapters.contains(first))
        XCTAssertFalse(model.userChapters.contains(second))
        XCTAssertTrue(model.skippedChapters.isEmpty)

        let saved = try XCTUnwrap(model.batchTranscriptChapterSaves.first)
        XCTAssertTrue(editor.undoSave(saveID: saved.id, player: model))
        XCTAssertEqual(Set(model.userChapters), Set([first, second]))
        XCTAssertEqual(Set(model.skippedChapters), Set(originalSkipped))
        XCTAssertEqual(Set(store.loadSkippedChapters()), Set(originalSkipped))
        XCTAssertTrue(model.batchTranscriptChapterSaves.isEmpty)
        XCTAssertTrue(editor.entries.allSatisfy { !$0.isSaved })
        XCTAssertTrue(editor.entries.allSatisfy { editor.problem(for: $0.id, player: model) == nil })
        XCTAssertTrue(editor.save(player: model))
    }

    func testUndoPreservesLaterEditsAndRestoresOtherEpisodes() throws {
        let editor = makeBatch()
        XCTAssertTrue(editor.save(player: model))
        let saved = try XCTUnwrap(model.batchTranscriptChapterSaves.first)
        let chapter = try XCTUnwrap(model.userChapters.first { $0.trackID == episode.id })
        XCTAssertTrue(model.renameUserChapter(id: chapter.id, title: "Renamed later"))

        let restored = model.undoBatchTranscriptChapterSave(id: saved.id)
        XCTAssertEqual(restored, [other.id])
        XCTAssertTrue(ChapterIndex.chapters(model.userChapters, for: other.id).isEmpty)
        XCTAssertTrue(model.userChapters.contains { $0.id == chapter.id && $0.title == "Renamed later" })
        XCTAssertEqual(model.batchTranscriptChapterSaves.first?.changes.map { $0.trackID }, [episode.id])
        XCTAssertTrue(model.undoBatchTranscriptChapterSave(id: saved.id).isEmpty)
    }

    func testIndividualUndoKeepsOtherSavedEpisodesAndDraftEdits() throws {
        let editor = makeBatch()
        editor.edit(id: other.id) { $0.chapters[0].title = "Custom opening" }
        XCTAssertTrue(editor.save(player: model))
        let saved = try XCTUnwrap(model.batchTranscriptChapterSaves.first)

        XCTAssertTrue(editor.undoSave(saveID: saved.id, trackID: other.id, player: model))
        XCTAssertTrue(try entry(editor, episode).isSaved)
        XCTAssertFalse(try entry(editor, other).isSaved)
        XCTAssertEqual(try entry(editor, other).draft.chapters[0].title, "Custom opening")
        XCTAssertEqual(ChapterIndex.chapters(model.userChapters, for: episode.id).count, 6)
        XCTAssertTrue(ChapterIndex.chapters(model.userChapters, for: other.id).isEmpty)
    }

    func testTitleChangesAcrossEpisodesCanBeUndoneTogether() throws {
        let editor = makeBatch()
        editor.edit(id: episode.id) { $0.chapters[0].title = "Intro Ocean" }
        editor.edit(id: other.id) { $0.chapters[0].title = "INTRO Sleep" }
        let before = editor.entries

        XCTAssertEqual(editor.replaceInTitles(find: "intro", replacement: "Opening"), 2)
        XCTAssertEqual(try entry(editor, episode).draft.chapters[0].title, "Opening Ocean")
        XCTAssertEqual(try entry(editor, other).draft.chapters[0].title, "Opening Sleep")
        editor.undoEdit()
        XCTAssertEqual(editor.entries, before)

        editor.setIncluded(false, id: episode.id)
        XCTAssertEqual(editor.numberChapterTitles(), 2)
        XCTAssertEqual(try entry(editor, other).draft.chapters.map { $0.title }, ["1. INTRO Sleep", "2. 운동과 건강"])
        XCTAssertEqual(try entry(editor, episode).draft.chapters[0].title, "Intro Ocean")

        XCTAssertEqual(editor.replaceInTitles(find: "INTRO", replacement: String(repeating: "x", count: 121)), 0)
        XCTAssertEqual(try entry(editor, other).draft.chapters[0].title, "1. INTRO Sleep")
        editor.undoEdit()
        XCTAssertEqual(try entry(editor, other).draft.chapters[0].title, "INTRO Sleep")
    }

    func testEpisodesWithOnlyConflictingChaptersAreExcludedInitially() throws {
        model.embeddedChaptersByTrackID[other.id] = [
            Chapter(trackID: other.id, title: "Sleep", startTime: 0),
            Chapter(trackID: other.id, title: "Exercise", startTime: 200)
        ]
        let editor = makeBatch()
        XCTAssertFalse(try entry(editor, other).isIncluded)
        XCTAssertTrue(try entry(editor, episode).isIncluded)
        XCTAssertTrue(editor.save(player: model))
        XCTAssertTrue(ChapterIndex.chapters(model.userChapters, for: other.id).isEmpty)
    }

    func testPreviewSwitchesEpisodesWithoutInvalidatingBatch() throws {
        let editor = makeBatch()
        let chapter = try entry(editor, other).draft.chapters[1]
        XCTAssertTrue(editor.preview(id: other.id, chapterID: chapter.id, player: model, play: false))
        XCTAssertEqual(model.currentTrack?.id, other.id)
        XCTAssertEqual(model.currentTime, 200, accuracy: 0.01)
        XCTAssertTrue(editor.entries.allSatisfy { editor.staleReason(for: $0.id, player: model) == nil })
        XCTAssertTrue(editor.save(player: model))
    }

    func testStorageFailureKeepsAllEpisodesUnsaved() async throws {
        let blocker = directory.appendingPathComponent("blocked")
        try Data("file".utf8).write(to: blocker)
        let broken = FileLibraryStore(fileURL: blocker.appendingPathComponent("library.json"))
        let controller = PlaybackController(
            playlist: Playlist(tracks: [episode, other], currentTrackID: episode.id),
            engine: StubAudioEngine()
        )
        let player = PlayerViewModel(library: [episode, other], controller: controller, libraryStore: broken)
        player.transcriptsByTrackID[episode.id] = model.transcriptsByTrackID[episode.id]
        player.transcriptsByTrackID[other.id] = model.transcriptsByTrackID[episode.id]

        let editor = BatchTranscriptChapterEditor()
        editor.start(player: player)
        editor.selectVisible()
        await editor.generateAfterLoadingEmbeddedChapters(player: player)
        XCTAssertEqual(editor.entries.count, 2)
        XCTAssertFalse(editor.isLoading)
        XCTAssertFalse(editor.save(player: player))
        XCTAssertNotNil(editor.error)
        XCTAssertTrue(editor.entries.allSatisfy { !$0.isSaved })
        XCTAssertTrue(player.userChapters.isEmpty)
        XCTAssertTrue(player.batchTranscriptChapterSaves.isEmpty)
    }
}
