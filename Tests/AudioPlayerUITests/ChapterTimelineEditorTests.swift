import XCTest
@testable import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class ChapterTimelineEditorTests: XCTestCase {
    private var directory: URL!
    private var player: PlayerViewModel!
    private var engine: StubAudioEngine!
    private var episode: AudioTrack!
    private var other: AudioTrack!
    private var intro: Chapter!
    private var middle: Chapter!
    private var ending: Chapter!
    private var model: ChapterTimelineEditorModel!

    private var url: URL { directory.appendingPathComponent("timelines.json") }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("chapter-timeline-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        episode = AudioTrack(url: directory.appendingPathComponent("one.mp3"), title: "Morning Show", duration: 300, kind: .podcast)
        other = AudioTrack(url: directory.appendingPathComponent("two.mp3"), title: "No Chapters", duration: 300, kind: .podcast)
        for track in [episode!, other!] {
            try Data([1, 2, 3]).write(to: track.url)
        }
        intro = Chapter(trackID: episode.id, title: "Introduction", startTime: 0)
        middle = Chapter(trackID: episode.id, title: "Interview", startTime: 60)
        ending = Chapter(trackID: episode.id, title: "Ending", startTime: 240)
        engine = StubAudioEngine()
        player = PlayerViewModel(
            library: [episode, other],
            controller: PlaybackController(playlist: Playlist(tracks: [], currentTrackID: nil), engine: engine),
            chapters: [intro, middle, ending]
        )
        player.chapterPlaylists.automaticMonitoring = false
        model = player.chapterPlaylists.timelineEditor
        model.attach(StudyFileStore<ChapterTimelineEditorState>(fileURL: url))
        model.connect(player: player)
        XCTAssertTrue(model.selectTrack(episode.id))
    }

    override func tearDown() async throws {
        player.chapterPlaylists.stop()
        model = nil
        player = nil
        try? FileManager.default.removeItem(at: directory)
    }

    func testEditingUndoRedoAndApplyingChangesToPlayer() throws {
        XCTAssertTrue(model.split(middle.id, at: 120, title: "Questions"))
        XCTAssertEqual(model.chapters.map { $0.title }, ["Introduction", "Interview", "Questions", "Ending"])
        XCTAssertEqual(player.batchTranscriptChapters(for: episode.id), [intro, middle, ending])

        let questions = try XCTUnwrap(model.chapters.first(where: { $0.title == "Questions" }))
        model.selection = [middle.id, questions.id]
        XCTAssertTrue(model.mergeSelection(title: "Conversation"))
        XCTAssertEqual(model.chapters.map { $0.title }, ["Introduction", "Conversation", "Ending"])

        model.undo()
        XCTAssertEqual(model.chapters.count, 4)
        model.redo()
        XCTAssertEqual(model.chapters.count, 3)

        model.selection = [ending.id]
        XCTAssertTrue(model.shift(by: 10))
        XCTAssertEqual(model.chapters.last?.startTime, 250)
        XCTAssertTrue(model.update(intro.id, title: "Welcome", time: 0))
        XCTAssertTrue(model.apply())

        XCTAssertFalse(model.hasDraft)
        XCTAssertEqual(player.batchTranscriptChapters(for: episode.id).map { $0.title }, ["Welcome", "Conversation", "Ending"])
        XCTAssertEqual(ChapterIndex.chapters(player.allKnownChapters, for: episode.id), player.batchTranscriptChapters(for: episode.id))
        XCTAssertEqual(player.chapterPlaylists.candidates(for: episode.id, player: player).count, 3)

        let version = try XCTUnwrap(model.versions.first)
        XCTAssertEqual(version.chapters, [intro, middle, ending])
        XCTAssertTrue(model.restoreVersion(version.id))
        XCTAssertEqual(model.chapters, [intro, middle, ending])
        XCTAssertTrue(model.discardDraft())
        XCTAssertTrue(model.restoreOriginal())
        XCTAssertEqual(player.batchTranscriptChapters(for: episode.id), [intro, middle, ending])
    }

    func testDraftsAndAppliedChaptersPersistAcrossEpisodes() throws {
        XCTAssertTrue(model.selectTrack(other.id))
        XCTAssertTrue(model.divide(every: 100, prefix: "Part"))
        XCTAssertEqual(model.chapters.map { $0.startTime }, [0, 100, 200])
        XCTAssertTrue(model.apply())
        XCTAssertTrue(model.replaceTitles(find: "part", replacement: "Section"))

        let restored = ChapterTimelineEditorModel()
        restored.attach(StudyFileStore<ChapterTimelineEditorState>(fileURL: url))
        restored.connect(player: player)
        XCTAssertEqual(restored.trackID, other.id)
        XCTAssertEqual(restored.chapters.map { $0.title }, ["Section 1", "Section 2", "Section 3"])
        XCTAssertEqual(player.batchTranscriptChapters(for: other.id).map { $0.title }, ["Part 1", "Part 2", "Part 3"])

        XCTAssertTrue(restored.selectTrack(episode.id))
        XCTAssertEqual(restored.chapters, [intro, middle, ending])
        XCTAssertTrue(restored.selectTrack(other.id))
        XCTAssertTrue(restored.clear())
        XCTAssertTrue(restored.apply())
        XCTAssertTrue(player.batchTranscriptChapters(for: other.id).isEmpty)
    }

    func testAllFormatsRoundTrip() throws {
        let chapters = [
            Chapter(trackID: episode.id, title: "Intro & <Welcome>", startTime: 0),
            Chapter(trackID: episode.id, title: "A=B; #1 \\ path", startTime: 61.25),
            Chapter(trackID: episode.id, title: "終わり", startTime: 180.5)
        ]
        for format in ChapterTimelineFormat.allCases {
            let text = try ChapterTimelineEditor.export(chapters, format: format, trackID: episode.id, duration: 300)
            XCTAssertEqual(ChapterTimelineEditor.detectFormat(text), format)
            let parsed = try ChapterTimelineEditor.parse(text, format: nil, trackID: episode.id)
            XCTAssertEqual(parsed.map { $0.title }, chapters.map { $0.title }, format.title)
            XCTAssertEqual(parsed.map { $0.startTime }, chapters.map { $0.startTime }, format.title)
        }
    }

    func testImportModesPreserveAndReplaceMatchingChapters() throws {
        let text = "[02:00] Questions\n00:00 - Welcome\n(04:00) Closing"
        XCTAssertTrue(model.previewImport(text, format: .timestamps, mode: .keepExisting))
        XCTAssertEqual(model.importPreview?.result.map { $0.title }, ["Introduction", "Interview", "Questions", "Ending"])
        XCTAssertTrue(model.acceptImport())

        XCTAssertTrue(model.previewImport(text, format: nil, mode: .useImported))
        XCTAssertTrue(model.acceptImport())
        XCTAssertEqual(model.chapters.map { $0.title }, ["Welcome", "Interview", "Questions", "Closing"])
        XCTAssertEqual(model.chapters.first?.id, intro.id)

        XCTAssertTrue(model.previewImport(#"{"version":"1.2.0","chapters":[{"startTime":30,"title":"Only"}]}"#, format: .podcastJSON, mode: .replace))
        XCTAssertTrue(model.acceptImport())
        XCTAssertEqual(model.chapters.map { $0.title }, ["Only"])
        XCTAssertEqual(model.chapters.map { $0.startTime }, [30])
    }

    func testMalformedImportsLeaveDraftUnchanged() throws {
        let invalid: [(ChapterTimelineFormat, String)] = [
            (.podcastJSON, #"{"chapters":[{"title":"Missing start"}]}"#),
            (.podcastJSON, #"{"chapters":[{"startTime":-1,"title":"Negative"}]}"#),
            (.podcastJSON, #"{"chapters":[{"startTime":400,"title":"Too late"}]}"#),
            (.ffmpeg, ";FFMETADATA1\n[CHAPTER]\nTIMEBASE=1/0\nSTART=0\nEND=10"),
            (.podlove, "<psc:chapters xmlns:psc=\"http://podlove.org/simple-chapters\"><psc:chapter title=\"Missing\"/></psc:chapters>"),
            (.timestamps, "00:00 Start\nThis is not a chapter"),
            (.timestamps, "00:10 First\n00:10 Second")
        ]
        for (format, text) in invalid {
            XCTAssertFalse(model.previewImport(text, format: format, mode: .replace), text)
            XCTAssertNil(model.importPreview)
            XCTAssertNotNil(model.errorText)
            XCTAssertEqual(model.chapters, [intro, middle, ending])
        }

        XCTAssertTrue(model.previewImport("00:00 New", format: .timestamps, mode: .replace))
        XCTAssertTrue(model.add(title: "Extra", at: 100))
        XCTAssertFalse(model.acceptImport())
        XCTAssertEqual(model.chapters.count, 4)
    }

    func testFFmpegTimeBasesAndPodloveInFeed() throws {
        let ffmpeg = ";FFMETADATA1\ntitle=Episode\n[CHAPTER]\nTIMEBASE=1/10\nSTART=25\nEND=100\ntitle=First\n[CHAPTER]\nTIMEBASE=1/1\nSTART=10\nEND=20\ntitle=Second"
        let parsed = try ChapterTimelineEditor.parse(ffmpeg, format: .ffmpeg, trackID: episode.id)
        XCTAssertEqual(parsed.map { $0.startTime }, [2.5, 10])

        let feed = "<rss xmlns:psc=\"http://podlove.org/simple-chapters\"><channel><item><psc:chapters version=\"1.2\"><psc:chapter start=\"12.5\" title=\"One &amp; Two\"/></psc:chapters></item></channel></rss>"
        let podlove = try ChapterTimelineEditor.parse(feed, format: .podlove, trackID: episode.id)
        XCTAssertEqual(podlove.first?.startTime, 12.5)
        XCTAssertEqual(podlove.first?.title, "One & Two")

        let multiple = "<rss><psc:chapters xmlns:psc=\"http://podlove.org/simple-chapters\"/><psc:chapters xmlns:psc=\"http://podlove.org/simple-chapters\"/></rss>"
        XCTAssertThrowsError(try ChapterTimelineEditor.parse(multiple, format: .podlove, trackID: episode.id))
    }

    func testInvalidEditsAndRepairOfExistingChapters() throws {
        XCTAssertFalse(model.add(title: "Duplicate", at: 60.1))
        XCTAssertFalse(model.split(middle.id, at: 250))
        model.selection = [intro.id, ending.id]
        XCTAssertFalse(model.mergeSelection())
        model.selection = []
        XCTAssertFalse(model.shift(by: -1))
        XCTAssertEqual(model.chapters, [intro, middle, ending])

        let broken: [Chapter] = [
            intro,
            Chapter(trackID: episode.id, title: "Duplicate", startTime: 0.1),
            middle,
            Chapter(trackID: episode.id, title: "Outside", startTime: 500)
        ]
        let repaired = try ChapterTimelineEditor.repairing(broken, trackID: episode.id, duration: 300)
        XCTAssertEqual(repaired, [intro, middle])
        XCTAssertThrowsError(try ChapterTimelineEditor.dividing(trackID: episode.id, duration: 300, every: 0.1, prefix: "Part"))
    }

    func testConflictsAndDirectPlayerEdits() throws {
        XCTAssertTrue(model.apply() )
        XCTAssertTrue(model.update(intro.id, title: "Applied", time: 0))
        XCTAssertTrue(model.apply())

        XCTAssertTrue(model.update(middle.id, title: "Draft Interview", time: 60))
        XCTAssertTrue(player.renameUserChapter(id: ending.id, title: "Changed Ending"))
        XCTAssertTrue(model.hasConflict)
        XCTAssertFalse(model.apply())
        XCTAssertTrue(model.apply(overwriteConflict: true))
        XCTAssertEqual(player.batchTranscriptChapters(for: episode.id).map { $0.title }, ["Applied", "Draft Interview", "Ending"])

        XCTAssertTrue(player.removeUserChapter(id: middle.id))
        XCTAssertEqual(player.batchTranscriptChapters(for: episode.id).count, 2)
        XCTAssertTrue(model.play(ending.id))
        XCTAssertEqual(engine.currentTime, 240)
        XCTAssertEqual(player.chapterPlaylists.activeEntry?.chapterID, ending.id)
    }

    func testFileTransferAndStorageFailures() throws {
        let file = directory.appendingPathComponent("chapters.xml")
        XCTAssertTrue(model.export(to: file, format: .podlove))
        let text = try XCTUnwrap(model.readImportFile(file))
        XCTAssertTrue(model.previewImport(text, format: nil, mode: .replace))
        XCTAssertFalse(model.export(to: episode.url, format: .timestamps))
        XCTAssertEqual(try Data(contentsOf: episode.url), Data([1, 2, 3]))

        let invalid = directory.appendingPathComponent("invalid.txt")
        try Data([0xFF, 0x00, 0x81]).write(to: invalid)
        XCTAssertNil(model.readImportFile(invalid))

        let saved = try Data(contentsOf: url)
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        XCTAssertTrue(model.update(intro.id, title: "Unsaved", time: 0))
        XCTAssertTrue(model.hasUnsavedDraft)
        XCTAssertFalse(model.apply())
        XCTAssertEqual(player.batchTranscriptChapters(for: episode.id), [intro, middle, ending])

        try FileManager.default.removeItem(at: url)
        try saved.write(to: url)
        XCTAssertTrue(model.retrySavingDraft())
        XCTAssertFalse(model.hasUnsavedDraft)
        XCTAssertTrue(model.apply())

        try Data("broken".utf8).write(to: url)
        model.reload()
        XCTAssertTrue(model.loadFailed)
        XCTAssertFalse(model.add(title: "Blocked", at: 100))
        XCTAssertTrue(model.recoverUnreadableData())
        XCTAssertFalse(model.loadFailed)
        XCTAssertEqual(player.batchTranscriptChapters(for: episode.id), [intro, middle, ending])
        XCTAssertEqual(try Data(contentsOf: url.appendingPathExtension("corrupt")), Data("broken".utf8))
    }

    func testExportsHandleMixedLineEndingsAndInvalidXMLCharacters() throws {
        let chapters = [
            Chapter(trackID: episode.id, title: "First\r\nSecond\rThird\u{FFFF}", startTime: 0),
            Chapter(trackID: episode.id, title: "Next", startTime: 60)
        ]
        let ffmpeg = try ChapterTimelineEditor.export(chapters, format: .ffmpeg, trackID: episode.id, duration: 300)
        let parsed = try ChapterTimelineEditor.parse(ffmpeg, format: .ffmpeg, trackID: episode.id)
        XCTAssertEqual(parsed.map { $0.title }, ["First\nSecond\nThird\u{FFFF}", "Next"])

        let xml = try ChapterTimelineEditor.export(chapters, format: .podlove, trackID: episode.id, duration: 300)
        XCTAssertFalse(xml.unicodeScalars.contains("\u{FFFF}"))
        let imported = try ChapterTimelineEditor.parse(xml, format: .podlove, trackID: episode.id)
        XCTAssertEqual(imported.count, 2)
        XCTAssertEqual(imported.first?.title.components(separatedBy: .newlines).filter { !$0.isEmpty }, ["First", "Second", "Third"])
        XCTAssertEqual(imported.last?.title, "Next")

        let huge = [Chapter(trackID: episode.id, title: "Far Away", startTime: 1_000_000_000_000_000_000_000)]
        XCTAssertThrowsError(try ChapterTimelineEditor.export(
            huge, format: .podlove, trackID: episode.id, duration: 2_000_000_000_000_000_000_000
        ))
    }

    func testChangingChaptersInvalidatesImportPreview() throws {
        XCTAssertTrue(model.previewImport("0:00 Replaced\n0:30 Added", format: .timestamps, mode: .replace))
        XCTAssertTrue(model.add(title: "Manual", at: 30))
        let before = model.chapters
        XCTAssertFalse(model.acceptImport())
        XCTAssertNil(model.importPreview)
        XCTAssertEqual(model.chapters, before)
        XCTAssertNotNil(model.errorText)
    }
}
