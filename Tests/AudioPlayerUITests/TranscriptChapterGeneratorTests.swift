import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class TranscriptChapterGeneratorTests: XCTestCase {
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
            .appendingPathComponent("transcript-generated-chapters-\(UUID().uuidString)", isDirectory: true)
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

    func testGeneratesNamedChaptersAtAnnouncedTopicChanges() {
        let draft = TranscriptChapterGenerator.generate(cues: makeCues(), trackID: episode.id, duration: 720)
        XCTAssertEqual(draft.chapters.compactMap { $0.startTime }, [0, 120, 240, 360, 480, 600])
        XCTAssertEqual(draft.chapters.first?.reason, .beginning)
        XCTAssertTrue(draft.chapters.dropFirst().allSatisfy { $0.reason == .transition })
        XCTAssertTrue(draft.chapters[0].title.lowercased().contains("ocean"))
        XCTAssertTrue(draft.chapters[1].title.lowercased().contains("bread"))
        XCTAssertTrue(draft.chapters[2].title.lowercased().contains("telescopes") ||
                      draft.chapters[2].title.lowercased().contains("galaxies"))
    }

    func testDetailLevelChangesTheNumberOfChapters() {
        let detailed = TranscriptChapterGenerator.generate(
            cues: makeCues(), trackID: episode.id, duration: 720, detail: .detailed
        )
        let balanced = TranscriptChapterGenerator.generate(
            cues: makeCues(), trackID: episode.id, duration: 720, detail: .balanced
        )
        let broad = TranscriptChapterGenerator.generate(
            cues: makeCues(), trackID: episode.id, duration: 720, detail: .broad
        )
        XCTAssertGreaterThan(detailed.chapters.count, balanced.chapters.count)
        XCTAssertGreaterThan(balanced.chapters.count, broad.chapters.count)
    }

    func testKoreanTranscriptUsesExplicitHeadingsAndTimingOffset() {
        let cues = [
            TranscriptCue(id: 0, startTime: 2, endTime: 50, text: "챕터 1: 수면과 기억"),
            TranscriptCue(id: 1, startTime: 50, endTime: 100, text: "수면은 기억을 정리합니다"),
            TranscriptCue(id: 2, startTime: 100, endTime: 150, text: "챕터 2: 운동과 건강"),
            TranscriptCue(id: 3, startTime: 150, endTime: 200, text: "운동은 건강을 지킵니다"),
            TranscriptCue(id: 4, startTime: 800, endTime: 820, text: "Beyond the episode")
        ]
        let draft = TranscriptChapterGenerator.generate(
            cues: Array(cues.reversed()), trackID: episode.id, duration: 240, offset: -2, detail: .balanced
        )
        XCTAssertEqual(draft.chapters.map { $0.title }, ["수면과 기억", "운동과 건강"])
        XCTAssertEqual(draft.chapters.compactMap { $0.startTime }, [0, 102])
        XCTAssertEqual(draft.cues.count, 4)
    }

    func testEmptyAndShortTranscripts() {
        let empty = TranscriptChapterGenerator.generate(cues: [], trackID: episode.id, duration: 100)
        XCTAssertTrue(empty.chapters.isEmpty)
        let short = TranscriptChapterGenerator.generate(
            cues: [TranscriptCue(id: 0, startTime: 3, endTime: 8, text: "Coffee brewing temperatures")],
            trackID: episode.id,
            duration: 10
        )
        XCTAssertEqual(short.chapters.count, 1)
        XCTAssertEqual(short.chapters.first?.startTime, 0)
    }

    func testSplittingMergingAndUndoingPreviewEdits() throws {
        let editor = TranscriptChapterEditor()
        editor.load(player: model)
        let original = try XCTUnwrap(editor.draft)
        let first = try XCTUnwrap(original.chapters.first)
        editor.split(id: first.id)
        XCTAssertEqual(editor.draft?.chapters.count, original.chapters.count + 1)
        XCTAssertEqual(editor.draft?.chapters[1].startTime, 60)
        XCTAssertEqual(editor.draft?.chapters[1].reason, .manual)

        editor.edit { draft in
            _ = draft.mergeWithNext(id: first.id)
        }
        XCTAssertEqual(editor.draft?.chapters.count, original.chapters.count)
        XCTAssertEqual(editor.draft?.chapters.first?.id, first.id)

        editor.undoEdit()
        XCTAssertEqual(editor.draft?.chapters.count, original.chapters.count + 1)
        editor.undoEdit()
        XCTAssertEqual(editor.draft, original)
        XCTAssertFalse(editor.canUndoEdit)
        XCTAssertTrue(model.currentTrackChapters.isEmpty)
    }

    func testSavingPreservesExistingChaptersAndPersistsEditedSelections() throws {
        let embedded = Chapter(trackID: episode.id, title: "Opening", startTime: 0)
        model.embeddedChaptersByTrackID[episode.id] = [embedded]
        let otherChapter = Chapter(trackID: other.id, title: "Other episode", startTime: 10)
        model.userChapters = [otherChapter]
        store.saveUserChapters([otherChapter])

        let editor = TranscriptChapterEditor()
        editor.load(player: model)
        let draft = try XCTUnwrap(editor.draft)
        XCTAssertFalse(draft.chapters[0].isIncluded)
        XCTAssertTrue(draft.chapters[1].isIncluded)

        editor.edit { value in
            value.chapters[1].title = "  Baking at home  "
            value.chapters[1].timeText = "2:05"
            value.setIncluded(false, id: value.chapters[2].id)
        }
        model.showsTranscriptChapterHeaders = false
        XCTAssertTrue(editor.save(player: model))
        XCTAssertTrue(model.showsTranscriptChapterHeaders)
        XCTAssertEqual(model.currentTrackChapters.map { $0.startTime }, [0, 125, 360, 480, 600])
        XCTAssertEqual(model.currentTrackChapters[0], embedded)
        XCTAssertEqual(model.currentTrackChapters[1].title, "Baking at home")
        XCTAssertTrue(model.userChapters.contains(otherChapter))
        XCTAssertEqual(
            Set(FileLibraryStore(fileURL: store.fileURL).loadUserChapters()),
            Set(model.userChapters)
        )
        XCTAssertFalse(editor.save(player: model))

        editor.undoSave(player: model)
        XCTAssertEqual(model.userChapters, [otherChapter])
        XCTAssertEqual(model.currentTrackChapters, [embedded])
        XCTAssertEqual(store.loadUserChapters(), [otherChapter])
    }

    func testReplacingUserChaptersRestoresChaptersAndSkippingOnUndo() throws {
        let embedded = Chapter(trackID: episode.id, title: "Opening", startTime: 0)
        let manual = Chapter(trackID: episode.id, title: "My chapter", startTime: 120)
        model.embeddedChaptersByTrackID[episode.id] = [embedded]
        model.userChapters = [manual]
        store.saveUserChapters([manual])
        XCTAssertTrue(model.toggleChapterSkip(manual))

        let editor = TranscriptChapterEditor()
        editor.load(player: model)
        XCTAssertFalse(try XCTUnwrap(editor.draft).chapters[1].isIncluded)
        editor.setMode(.replaceUserChapters)
        XCTAssertTrue(try XCTUnwrap(editor.draft).chapters[1].isIncluded)
        XCTAssertFalse(try XCTUnwrap(editor.draft).chapters[0].isIncluded)
        XCTAssertTrue(editor.save(player: model))
        XCTAssertFalse(model.userChapters.contains(manual))
        XCTAssertTrue(model.currentTrackChapters.contains(embedded))
        XCTAssertTrue(model.skippedChapters.isEmpty)

        XCTAssertTrue(model.undoTranscriptChapterSave())
        XCTAssertEqual(model.userChapters, [manual])
        XCTAssertTrue(model.isChapterSkipped(manual))
        XCTAssertEqual(store.loadSkippedChapters(), [SkippedChapterMark(chapter: manual)])
    }

    func testInvalidEditsPreventSaving() throws {
        let editor = TranscriptChapterEditor()
        editor.load(player: model)
        let original = try XCTUnwrap(editor.draft)

        editor.edit { $0.chapters[1].timeText = "2:99" }
        XCTAssertNotNil(editor.validationProblem)
        XCTAssertFalse(editor.save(player: model))

        editor.edit { $0.chapters[1].timeText = "12:00" }
        XCTAssertFalse(editor.save(player: model))

        editor.edit { $0.chapters[1].timeText = "0:00" }
        XCTAssertFalse(editor.save(player: model))

        editor.edit {
            $0.chapters[1].timeText = original.chapters[1].timeText
            $0.chapters[1].title = "   "
        }
        XCTAssertFalse(editor.save(player: model))
        XCTAssertTrue(model.userChapters.isEmpty)

        editor.edit { $0.chapters[1].title = "Bread" }
        XCTAssertNil(editor.validationProblem)
        XCTAssertTrue(editor.save(player: model))
    }

    func testChangedEpisodeTimingOrChaptersBlocksStalePreview() throws {
        let editor = TranscriptChapterEditor()
        editor.load(player: model)
        let first = try XCTUnwrap(editor.draft?.chapters.first)

        model.selectQueueTrack(id: other.id)
        XCTAssertFalse(editor.save(player: model))
        XCTAssertFalse(editor.preview(id: first.id, player: model, play: false))
        XCTAssertTrue(model.userChapters.isEmpty)

        model.selectQueueTrack(id: episode.id)
        editor.load(player: model)
        XCTAssertTrue(model.setTranscriptTimingOffset(-3))
        XCTAssertFalse(editor.save(player: model))

        editor.load(player: model)
        XCTAssertEqual(editor.draft?.chapters[1].startTime, 123)
        XCTAssertNotNil(model.addChapterAtCurrentTime(title: "Added meanwhile", at: 50))
        XCTAssertFalse(editor.save(player: model))
        XCTAssertEqual(model.currentTrackChapters.map { $0.title }, ["Added meanwhile"])
    }

    func testPreviewSeeksAndUndoDoesNotOverwriteLaterChapterEdits() throws {
        let editor = TranscriptChapterEditor()
        editor.load(player: model)
        let second = try XCTUnwrap(editor.draft?.chapters[1])
        XCTAssertTrue(editor.preview(id: second.id, player: model, play: false))
        XCTAssertEqual(model.currentTime, 120, accuracy: 0.01)
        XCTAssertTrue(editor.save(player: model))
        XCTAssertTrue(model.renameUserChapter(id: second.id, title: "Renamed later"))
        XCTAssertFalse(model.canUndoTranscriptChapterSave)
        XCTAssertFalse(model.undoTranscriptChapterSave())
        XCTAssertTrue(model.currentTrackChapters.contains { $0.title == "Renamed later" })
    }

    func testStorageFailureLeavesChaptersUnchanged() throws {
        let blocker = directory.appendingPathComponent("blocked")
        try Data("file".utf8).write(to: blocker)
        let broken = FileLibraryStore(fileURL: blocker.appendingPathComponent("library.json"))
        let controller = PlaybackController(
            playlist: Playlist(tracks: [episode], currentTrackID: episode.id),
            engine: StubAudioEngine()
        )
        let player = PlayerViewModel(library: [episode], controller: controller, libraryStore: broken)
        player.selectQueueTrack(id: episode.id)
        player.transcriptsByTrackID[episode.id] = model.currentTrackTranscript

        let editor = TranscriptChapterEditor()
        editor.load(player: player)
        XCTAssertFalse(editor.save(player: player))
        XCTAssertNotNil(editor.error)
        XCTAssertFalse(editor.saved)
        XCTAssertTrue(player.userChapters.isEmpty)
    }

    func testChapterListExportIncludesRetainedAndSelectedChaptersInOrder() throws {
        let embedded = Chapter(trackID: episode.id, title: "Opening", startTime: 0)
        model.embeddedChaptersByTrackID[episode.id] = [embedded]
        let editor = TranscriptChapterEditor()
        editor.load(player: model)
        editor.edit { draft in
            for index in draft.chapters.indices where index != 1 {
                draft.chapters[index].isIncluded = false
            }
            draft.chapters[1].title = "Bread"
        }
        let draft = try XCTUnwrap(editor.draft)
        XCTAssertEqual(
            draft.timestampText(existing: editor.existingChapters, userChapterIDs: editor.userChapterIDs, mode: editor.mode),
            "0:00 Opening\n2:00 Bread"
        )
        XCTAssertEqual(TranscriptChapterGenerator.formatTime(3661.25), "1:01:01.250")
    }

    func testMergingChapterExcludedForExistingChapterKeepsNextSelectedStart() throws {
        let embedded = Chapter(trackID: episode.id, title: "Opening", startTime: 0)
        model.embeddedChaptersByTrackID[episode.id] = [embedded]
        let editor = TranscriptChapterEditor()
        editor.load(player: model)
        let original = try XCTUnwrap(editor.draft)
        XCTAssertFalse(original.chapters[0].isIncluded)
        XCTAssertTrue(original.chapters[0].excludedForConflict)

        editor.mergeWithNext(id: original.chapters[0].id)

        let merged = try XCTUnwrap(editor.draft)
        XCTAssertEqual(merged.chapters.count, original.chapters.count - 1)
        XCTAssertEqual(merged.chapters[0].startTime, 120)
        XCTAssertEqual(merged.chapters[0].title, original.chapters[1].title)
        XCTAssertTrue(merged.chapters[0].isIncluded)
        XCTAssertFalse(merged.chapters[0].excludedForConflict)
        let combinedExcerpt = original.chapters[0].excerpt + " " + original.chapters[1].excerpt
        XCTAssertGreaterThan(combinedExcerpt.count, 240)
        XCTAssertEqual(merged.chapters[0].excerpt, String(combinedExcerpt.prefix(239)) + "…")
        XCTAssertTrue(merged.chapters[0].excerpt.hasPrefix("Ocean whales"))
        XCTAssertNil(editor.validationProblem)

        editor.undoEdit()
        XCTAssertEqual(editor.draft, original)
        editor.mergeWithNext(id: original.chapters[0].id)

        XCTAssertTrue(editor.save(player: model))
        XCTAssertEqual(model.currentTrackChapters.map { $0.startTime }, [0, 120, 240, 360, 480, 600])
        XCTAssertEqual(model.currentTrackChapters[0], embedded)
        XCTAssertEqual(model.currentTrackChapters[1].title, original.chapters[1].title)
        XCTAssertEqual(Set(store.loadUserChapters()), Set(model.userChapters))

        editor.undoSave(player: model)
        XCTAssertEqual(model.currentTrackChapters, [embedded])
        XCTAssertTrue(store.loadUserChapters().isEmpty)
    }

    func testMergingUsesSaveModeToDecideWhetherExistingUserChapterIsRetained() throws {
        let manual = Chapter(trackID: episode.id, title: "My baking chapter", startTime: 120)
        model.userChapters = [manual]
        store.saveUserChapters([manual])
        let editor = TranscriptChapterEditor()
        editor.load(player: model)
        let original = try XCTUnwrap(editor.draft)
        XCTAssertFalse(original.chapters[1].isIncluded)

        editor.mergeWithNext(id: original.chapters[1].id)
        XCTAssertEqual(editor.draft?.chapters[1].startTime, 240)
        XCTAssertNil(editor.validationProblem)

        editor.setMode(.replaceUserChapters)
        XCTAssertEqual(editor.draft?.chapters[1].startTime, 240)
        editor.load(player: model)
        XCTAssertTrue(try XCTUnwrap(editor.draft).chapters[1].isIncluded)
        editor.mergeWithNext(id: try XCTUnwrap(editor.draft).chapters[1].id)
        XCTAssertEqual(editor.draft?.chapters[1].startTime, 120)
        XCTAssertEqual(editor.draft?.chapters[1].title, original.chapters[1].title)
        XCTAssertTrue(editor.save(player: model))
        XCTAssertFalse(model.userChapters.contains(manual))
    }

    func testMergingConflictingChaptersRespectsEditedTimesAndUnselectedNextChapter() throws {
        model.embeddedChaptersByTrackID[episode.id] = [
            Chapter(trackID: episode.id, title: "Opening", startTime: 0),
            Chapter(trackID: episode.id, title: "Baking", startTime: 120)
        ]
        let editor = TranscriptChapterEditor()
        editor.load(player: model)
        let original = try XCTUnwrap(editor.draft)

        editor.mergeWithNext(id: original.chapters[0].id)
        XCTAssertEqual(editor.draft?.chapters[0].startTime, 0)
        XCTAssertFalse(try XCTUnwrap(editor.draft).chapters[0].isIncluded)

        editor.undoEdit()
        editor.edit { draft in
            draft.chapters[0].timeText = "0:30"
            draft.setIncluded(true, id: draft.chapters[0].id)
        }
        editor.mergeWithNext(id: original.chapters[0].id)
        XCTAssertEqual(editor.draft?.chapters[0].startTime, 30)
        XCTAssertEqual(editor.draft?.chapters[0].title, original.chapters[0].title)
        XCTAssertTrue(try XCTUnwrap(editor.draft).chapters[0].isIncluded)
        XCTAssertNil(editor.validationProblem)

        editor.load(player: model)
        editor.edit { draft in
            draft.setIncluded(true, id: draft.chapters[1].id)
            draft.chapters[1].timeText = "2:30"
        }
        editor.mergeWithNext(id: try XCTUnwrap(editor.draft).chapters[0].id)
        XCTAssertEqual(editor.draft?.chapters[0].startTime, 150)
        XCTAssertNil(editor.validationProblem)
    }
}
