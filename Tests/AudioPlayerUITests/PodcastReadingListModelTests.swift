import Foundation
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastReadingListModelTests: XCTestCase {
    private var directory: URL!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var player: PlayerViewModel!

    private var reading: PodcastReadingListModel { player.podcastReadingList }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("podcast-reading-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        first = AudioTrack(url: directory.appendingPathComponent("first.mp3"), title: "Learning Habits", album: "Ideas", duration: 1_200, kind: .podcast)
        second = AudioTrack(url: directory.appendingPathComponent("second.mp3"), title: "Science Weekly", album: "Weekly", duration: 900, kind: .podcast)
        player = PlayerViewModel(
            library: [first, second],
            controller: PlaybackController(playlist: Playlist(tracks: [first, second], currentTrackID: first.id), engine: StubAudioEngine())
        )
        player.currentDate = { Date(timeIntervalSince1970: 1_800_000_000) }
        reading.attach(store())
        XCTAssertTrue(player.selectQueueTrack(id: first.id))
        reading.open(player: player)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> StudyFileStore<ReadingListState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("reading.json"))
    }

    @discardableResult
    private func add(
        _ title: String,
        author: String = "",
        kind: ReadingKind = .book,
        category: ReadingCategory = .other,
        track: AudioTrack? = nil,
        time: String = "1:00",
        quote: String = "",
        combine: Bool = false
    ) throws -> UUID {
        let episode: AudioTrack = track ?? first
        XCTAssertTrue(reading.beginNew(trackID: episode.id))
        var draft = try XCTUnwrap(reading.draft)
        draft.item.title = title
        draft.item.author = author
        draft.item.kind = kind
        draft.item.category = category
        draft.timeText = time
        let index = try XCTUnwrap(draft.mentionIndex)
        draft.item.mentions[index].recommender = "Alice"
        draft.item.mentions[index].quote = quote
        reading.draft = draft
        XCTAssertTrue(reading.saveDraft(combineExisting: combine), reading.errorText ?? "")
        return draft.item.id
    }

    private func item(_ id: UUID) throws -> ReadingItem {
        try XCTUnwrap(reading.saved.items.first { $0.id == id })
    }

    private func writeTranscript(_ lines: [(String, String)], file: String = "first.vtt") throws {
        var content = "WEBVTT\n\n"
        for (start, text) in lines {
            content += "\(start) --> 00:14:00.000\n\(text)\n\n"
        }
        try content.write(to: directory.appendingPathComponent(file), atomically: true, encoding: .utf8)
    }

    private func extract(_ text: String, state: ReadingListState = ReadingListState()) -> [ReadingSuggestion] {
        PodcastReadingExtractor.suggestions(
            cues: [TranscriptCue(id: 0, startTime: 30, endTime: 40, text: text)],
            track: first,
            state: state
        )
    }

    func testSaveCurrentMomentCapturesTranscriptAndPersists() throws {
        try writeTranscript([("00:01:10.000", "Alice: You should read this book about habits.")])
        XCTAssertTrue(player.seek(to: 75.5))
        XCTAssertTrue(reading.beginCurrent())
        var draft = try XCTUnwrap(reading.draft)
        XCTAssertEqual(draft.item.mentions.first?.source.timestamp, 75.5)
        XCTAssertEqual(draft.item.mentions.first?.recommender, "Alice")
        XCTAssertEqual(draft.item.mentions.first?.quote, "You should read this book about habits.")
        draft.item.title = "  Atomic Habits  "
        draft.item.author = " James Clear "
        draft.item.category = .personalGrowth
        draft.aliases = ["Atomic Habits", "Tiny Habits", "tiny habits"].map { ReadingAliasDraft(text: $0) }
        reading.draft = draft
        XCTAssertTrue(reading.saveDraft())

        let saved = try item(draft.item.id)
        XCTAssertEqual(saved.title, "Atomic Habits")
        XCTAssertEqual(saved.author, "James Clear")
        XCTAssertEqual(saved.aliases, ["Tiny Habits"])
        XCTAssertEqual(saved.status, .toRead)
        XCTAssertNil(reading.draft)

        let reopened = PodcastReadingListModel()
        reopened.attach(store())
        XCTAssertEqual(reopened.saved, reading.saved)
    }

    func testInvalidDraftStaysOpenWithoutSaving() throws {
        XCTAssertTrue(reading.beginNew(trackID: first.id))
        XCTAssertFalse(reading.saveDraft())
        XCTAssertFalse(reading.beginNew(trackID: second.id))
        reading.draft?.item.title = "Dune"
        reading.draft?.timeText = "30:00"
        XCTAssertFalse(reading.saveDraft())
        reading.draft?.timeText = "invalid"
        XCTAssertFalse(reading.saveDraft())
        reading.draft?.timeText = "2:00"
        reading.draft?.item.rating = 6
        XCTAssertFalse(reading.saveDraft())
        XCTAssertTrue(reading.saved.items.isEmpty)
        XCTAssertNotNil(reading.draft)
        reading.cancelDraft()
        XCTAssertNil(reading.draft)
        XCTAssertFalse(reading.beginNew(trackID: UUID()))
    }

    func testEditChangesEpisodeTimestampAndRecommendation() throws {
        let id = try add("Dune", author: "Frank Herbert")
        XCTAssertTrue(reading.edit(id))
        XCTAssertTrue(reading.changeDraftEpisode(second.id))
        reading.draft?.timeText = "3:15"
        reading.draft?.item.title = "Dune Messiah"
        reading.draft?.item.mentions[0].recommender = "Bob"
        reading.draft?.item.mentions[0].quote = "A fascinating sequel"
        XCTAssertTrue(reading.saveDraft())
        let saved = try item(id)
        XCTAssertEqual(saved.title, "Dune Messiah")
        XCTAssertEqual(saved.mentions.count, 1)
        XCTAssertEqual(saved.mentions[0].source.trackID, second.id)
        XCTAssertEqual(saved.mentions[0].source.timestamp, 195)
        XCTAssertEqual(saved.mentions[0].recommender, "Bob")
        XCTAssertEqual(saved.mentions[0].quote, "A fascinating sequel")
    }

    func testProgressStatusAndRatingStayConsistent() throws {
        let id = try add("Dune")
        XCTAssertTrue(reading.setProgress(35, for: id))
        XCTAssertEqual(try item(id).status, .reading)
        XCTAssertEqual(try item(id).progress, 35)
        XCTAssertTrue(reading.setStatus(.abandoned, for: id))
        XCTAssertEqual(try item(id).progress, 35)
        XCTAssertTrue(reading.setProgress(100, for: id))
        XCTAssertEqual(try item(id).status, .finished)
        XCTAssertTrue(reading.setProgress(80, for: id))
        XCTAssertEqual(try item(id).status, .reading)
        XCTAssertTrue(reading.setStatus(.finished, for: id))
        XCTAssertEqual(try item(id).progress, 100)
        XCTAssertTrue(reading.setStatus(.toRead, for: id))
        XCTAssertEqual(try item(id).progress, 0)
        XCTAssertFalse(reading.setProgress(101, for: id))
        XCTAssertFalse(reading.setProgress(-1, for: id))
        XCTAssertTrue(reading.setRating(4, for: id))
        XCTAssertFalse(reading.setRating(6, for: id))
        XCTAssertEqual(try item(id).rating, 4)
        XCTAssertTrue(reading.setRating(0, for: id))
        XCTAssertEqual(try item(id).rating, 0)
    }

    func testTakeawaysCanBeAddedEditedRemovedAndUndone() throws {
        let id = try add("Atomic Habits")
        XCTAssertFalse(reading.addTakeaway("   ", to: id))
        XCTAssertTrue(reading.addTakeaway("  Make habits obvious  ", to: id))
        let takeaway = try XCTUnwrap(item(id).takeaways.first)
        XCTAssertEqual(takeaway.text, "Make habits obvious")
        XCTAssertEqual(takeaway.createdAt, Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertTrue(reading.editTakeaway(takeaway.id, text: "Start with two minutes", in: id))
        XCTAssertFalse(reading.editTakeaway(takeaway.id, text: "", in: id))
        XCTAssertEqual(try item(id).takeaways.first?.text, "Start with two minutes")
        XCTAssertTrue(reading.removeTakeaway(takeaway.id, from: id))
        XCTAssertTrue(try item(id).takeaways.isEmpty)
        XCTAssertTrue(reading.undo())
        XCTAssertEqual(try item(id).takeaways.first?.text, "Start with two minutes")
        XCTAssertEqual(try store().load(), reading.saved)
    }

    func testCombinedFiltersNarrowReadingByStatusCategoryRatingAndEpisode() throws {
        let habits = try add("Atomic Habits", author: "James Clear", category: .personalGrowth)
        let dune = try add("Dune", author: "Frank Herbert", category: .fiction, track: second)
        let paper = try add("Sleep Research", kind: .paper, category: .science, track: second)
        let article = try add("City Design", kind: .article, category: .science)
        XCTAssertTrue(reading.setStatus(.finished, for: habits))
        XCTAssertTrue(reading.setRating(5, for: habits))
        XCTAssertTrue(reading.setProgress(20, for: dune))
        XCTAssertTrue(reading.setRating(3, for: dune))
        XCTAssertTrue(reading.setStatus(.abandoned, for: article))
        XCTAssertTrue(reading.setRating(4, for: paper))

        reading.filter.status = .finished
        reading.filter.category = .personalGrowth
        reading.filter.rating = .four
        reading.filter.episodeID = first.id
        XCTAssertEqual(reading.visibleItems.map(\.id), [habits])

        reading.filter = ReadingFilter()
        reading.filter.episodeID = second.id
        reading.filter.rating = .four
        XCTAssertEqual(reading.visibleItems.map(\.id), [paper])

        reading.filter = ReadingFilter()
        reading.filter.rating = .unrated
        XCTAssertEqual(reading.visibleItems.map(\.id), [article])

        reading.filter = ReadingFilter()
        reading.filter.kind = .paper
        XCTAssertEqual(reading.visibleItems.map(\.id), [paper])

        reading.filter = ReadingFilter()
        reading.filter.status = .reading
        XCTAssertEqual(reading.visibleItems.map(\.id), [dune])

        reading.filter = ReadingFilter()
        reading.filter.search = "frank herbert"
        XCTAssertEqual(reading.visibleItems.map(\.id), [dune])

        reading.filter = ReadingFilter()
        reading.filter.sort = .rating
        XCTAssertEqual(reading.visibleItems.map(\.id), [habits, paper, dune, article])
        reading.filter.sort = .title
        XCTAssertEqual(reading.visibleItems.map(\.title), ["Atomic Habits", "City Design", "Dune", "Sleep Research"])
    }

    func testExtractsBooksPapersAndArticlesWithAuthorsAndSpeakers() throws {
        let books = extract("Alice: I recommend the book \"Atomic Habits\" by James Clear.")
        XCTAssertEqual(books.count, 1)
        let book = try XCTUnwrap(books.first?.item)
        XCTAssertEqual(book.title, "Atomic Habits")
        XCTAssertEqual(book.author, "James Clear")
        XCTAssertEqual(book.kind, .book)
        XCTAssertEqual(book.category, .personalGrowth)
        XCTAssertEqual(book.mentions.first?.recommender, "Alice")
        XCTAssertEqual(book.mentions.first?.source.timestamp, 30)

        let paper = try XCTUnwrap(extract("Bob: Read the paper “Attention Is All You Need” by Ashish Vaswani.").first?.item)
        XCTAssertEqual(paper.title, "Attention Is All You Need")
        XCTAssertEqual(paper.author, "Ashish Vaswani")
        XCTAssertEqual(paper.kind, .paper)

        let article = try XCTUnwrap(extract("There is an article called \"The Future of Cities\" by Jane Smith.").first?.item)
        XCTAssertEqual(article.title, "The Future of Cities")
        XCTAssertEqual(article.author, "Jane Smith")
        XCTAssertEqual(article.kind, .article)
    }

    func testExtractsUnquotedAuthorLedAndKoreanRecommendations() throws {
        let unquoted = try XCTUnwrap(extract("I recommend the book Sapiens by Yuval Noah Harari.").first?.item)
        XCTAssertEqual(unquoted.title, "Sapiens")
        XCTAssertEqual(unquoted.author, "Yuval Noah Harari")

        let authored = try XCTUnwrap(extract("Frank Herbert wrote \"Dune\".").first?.item)
        XCTAssertEqual(authored.title, "Dune")
        XCTAssertEqual(authored.author, "Frank Herbert")

        let direct = try XCTUnwrap(extract("You should read Dune by Frank Herbert.").first?.item)
        XCTAssertEqual(direct.title, "Dune")
        XCTAssertEqual(direct.author, "Frank Herbert")

        let korean = try XCTUnwrap(extract("저는 제임스 클리어의 『아주 작은 습관의 힘』을 추천합니다.").first?.item)
        XCTAssertEqual(korean.title, "아주 작은 습관의 힘")
        XCTAssertEqual(korean.author, "제임스 클리어")
    }

    func testExtractionIgnoresUnrelatedAndNegativeMentions() {
        XCTAssertTrue(extract("Today we talked about the weather and said \"hello\".").isEmpty)
        XCTAssertTrue(extract("I don't recommend the book \"Bad Advice\" by John Smith.").isEmpty)
        let invalid = PodcastReadingExtractor.suggestions(
            cues: [TranscriptCue(id: 0, startTime: 5_000, endTime: 5_010, text: "Read the book \"Dune\".")],
            track: first,
            state: ReadingListState()
        )
        XCTAssertTrue(invalid.isEmpty)
    }

    func testTranscriptImportCombinesRecommendationsAcrossEpisodes() throws {
        try writeTranscript([
            ("00:01:00.000", "Alice: I recommend the book \"Dune\" by Frank Herbert."),
            ("00:02:00.000", "Bob: Read the paper \"Climate Models\" by Jane Smith.")
        ])
        try writeTranscript([
            ("00:03:00.000", "Carol: You should read Dune by Frank Herbert.")
        ], file: "second.vtt")
        XCTAssertTrue(reading.scanTranscripts(trackID: nil))
        XCTAssertEqual(reading.suggestions.count, 3)
        XCTAssertFalse(reading.importSuggestions([]))
        XCTAssertTrue(reading.importSuggestions(Set(reading.suggestions.map(\.id))))
        XCTAssertEqual(reading.saved.items.count, 2)
        let dune = try XCTUnwrap(reading.saved.items.first { $0.title == "Dune" })
        XCTAssertEqual(dune.mentions.map(\.recommender), ["Alice", "Carol"])
        XCTAssertEqual(Set(dune.mentions.map(\.source.trackID)), Set([first.id, second.id]))
        XCTAssertTrue(reading.scanTranscripts(trackID: nil))
        XCTAssertTrue(reading.suggestions.isEmpty)
        XCTAssertTrue(reading.undo())
        XCTAssertTrue(reading.saved.items.isEmpty)
    }

    func testReviewAndDismissSuggestionsAndRecognizeSavedAliases() throws {
        let id = try add("Atomic Habits", author: "James Clear")
        XCTAssertTrue(reading.edit(id))
        reading.draft?.aliases = [ReadingAliasDraft(text: "Tiny Changes")]
        XCTAssertTrue(reading.saveDraft())
        try writeTranscript([
            ("00:02:00.000", "Bob: I still think about Tiny Changes."),
            ("00:03:00.000", "Bob: There is a book called Deep Work.")
        ])
        XCTAssertTrue(reading.scanTranscripts(trackID: first.id))
        XCTAssertEqual(reading.suggestions.count, 2)
        let existing = try XCTUnwrap(reading.suggestions.first { $0.item.title == "Atomic Habits" })
        XCTAssertTrue(reading.reviewSuggestion(existing.id))
        XCTAssertEqual(reading.draft?.item.id, id)
        XCTAssertTrue(reading.saveDraft())
        XCTAssertEqual(try item(id).mentions.count, 2)

        XCTAssertTrue(reading.scanTranscripts(trackID: first.id))
        let remaining = try XCTUnwrap(reading.suggestions.first)
        XCTAssertEqual(remaining.item.title, "Deep Work")
        reading.dismissSuggestion(remaining.id)
        XCTAssertTrue(reading.suggestions.isEmpty)
    }

    func testMergePreservesMentionsProgressRatingAndTakeaways() throws {
        let target = try add("Atomic Habits", quote: "Small changes matter")
        let source = try add("atomic-habits", author: "James Clear", category: .personalGrowth, track: second, time: "2:00", quote: "Build better systems")
        XCTAssertEqual(reading.saved.duplicates.count, 1)
        XCTAssertTrue(reading.setProgress(60, for: source))
        XCTAssertTrue(reading.setRating(5, for: source))
        XCTAssertTrue(reading.addTakeaway("Use a consistent environment", to: source))
        XCTAssertTrue(reading.addTakeaway("Track progress", to: target))

        XCTAssertTrue(reading.merge(source, into: target))
        XCTAssertEqual(reading.saved.items.count, 1)
        let merged = try item(target)
        XCTAssertEqual(merged.author, "James Clear")
        XCTAssertEqual(merged.category, .personalGrowth)
        XCTAssertEqual(merged.progress, 60)
        XCTAssertEqual(merged.status, .reading)
        XCTAssertEqual(merged.rating, 5)
        XCTAssertEqual(merged.mentions.count, 2)
        XCTAssertEqual(merged.takeaways.map(\.text), ["Track progress", "Use a consistent environment"])
        XCTAssertTrue(reading.saved.duplicates.isEmpty)
        XCTAssertTrue(reading.undo())
        XCTAssertEqual(reading.saved.items.count, 2)
    }

    func testDuplicateSavingCanCombineOrKeepDistinctWorks() throws {
        let id = try add("Dune", author: "Frank Herbert")
        try add("DUNE", author: "Frank Herbert", track: second, combine: true)
        XCTAssertEqual(reading.saved.items.count, 1)
        XCTAssertEqual(try item(id).mentions.count, 2)

        let otherAuthor = try add("Dune", author: "Another Writer")
        let article = try add("Dune", kind: .article)
        XCTAssertEqual(reading.saved.items.count, 3)
        XCTAssertFalse(reading.merge(id, into: id))
        XCTAssertFalse(reading.merge(article, into: id))
        XCTAssertTrue(reading.merge(otherAuthor, into: id))
        XCTAssertEqual(try item(id).author, "Frank Herbert")
        XCTAssertEqual(try item(id).mentions.count, 2)
    }

    func testPlaybackJumpsToSourceAndMissingEpisodesAreUnavailable() throws {
        let id = try add("Dune", track: second, time: "4:20")
        let mention = try XCTUnwrap(item(id).mentions.first)
        XCTAssertTrue(reading.play(mention))
        XCTAssertEqual(player.currentTrack?.id, second.id)
        XCTAssertEqual(player.currentTime, 260, accuracy: 0.01)

        let missing = ReadingMention(source: PodcastGlossarySource(trackID: UUID(), episodeTitle: "Removed", show: "", timestamp: 10))
        XCTAssertFalse(reading.isAvailable(missing.source))
        XCTAssertFalse(reading.play(missing))
        XCTAssertNotNil(reading.errorText)
    }

    func testAddingAndRemovingMentionsKeepsAtLeastOneSource() throws {
        let id = try add("Dune")
        XCTAssertTrue(player.seek(to: 60))
        XCTAssertFalse(reading.addCurrentMention(to: id))
        XCTAssertTrue(player.seek(to: 120))
        XCTAssertTrue(reading.addCurrentMention(to: id))
        let mentions = try item(id).mentions
        XCTAssertEqual(mentions.count, 2)
        XCTAssertTrue(reading.removeMention(mentions[0].id, from: id))
        XCTAssertFalse(reading.removeMention(mentions[1].id, from: id))
        XCTAssertEqual(try item(id).mentions.count, 1)
    }

    func testCorruptStorageRestoresPreviousBackupAndPreservesCorruptData() throws {
        let id = try add("Dune")
        XCTAssertTrue(reading.setRating(4, for: id))
        let corrupt = Data("not json".utf8)
        try corrupt.write(to: store().fileURL)
        reading.reload()
        XCTAssertTrue(reading.loadFailed)
        XCTAssertFalse(reading.beginNew(trackID: first.id))
        XCTAssertFalse(reading.setRating(2, for: id))
        XCTAssertEqual(try Data(contentsOf: store().fileURL), corrupt)

        XCTAssertTrue(reading.recover())
        XCTAssertFalse(reading.loadFailed)
        XCTAssertEqual(try item(id).title, "Dune")
        XCTAssertEqual(try item(id).rating, 0)
        XCTAssertEqual(try Data(contentsOf: store().backupURL), corrupt)
        let archives = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasPrefix("reading.json.corrupt-") }
        XCTAssertEqual(archives.count, 1)
        XCTAssertTrue(reading.setRating(5, for: id))
    }

    func testInvalidSavedDataWithoutBackupRecoversToEmptyList() throws {
        let id = try add("Dune")
        var state = reading.saved
        state.items[try state.index(of: id)].progress = 150
        let data = try JSONEncoder().encode(state)
        try data.write(to: store().fileURL)
        reading.reload()
        XCTAssertTrue(reading.loadFailed)
        XCTAssertTrue(reading.recover())
        XCTAssertTrue(reading.saved.items.isEmpty)
        XCTAssertEqual(try Data(contentsOf: store().backupURL), data)
        XCTAssertFalse(reading.recover())
    }

    func testFailedSaveDoesNotChangeMemoryOrDiscardDraft() throws {
        try add("Dune")
        XCTAssertTrue(reading.beginNew(trackID: first.id))
        reading.draft?.item.title = "Sapiens"
        let file = store().fileURL
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        let before = reading.saved
        let undoCount = reading.undoStack.count
        XCTAssertFalse(reading.saveDraft())
        XCTAssertEqual(reading.saved, before)
        XCTAssertEqual(reading.undoStack.count, undoCount)
        XCTAssertNotNil(reading.draft)
        XCTAssertNotNil(reading.errorText)
    }

    func testExportsRespectFiltersAndEscapeContent() throws {
        let dune = try add("Dune *Saga*", author: "Frank Herbert", quote: "He said \"read it\"")
        try add("=Formula", track: second)
        XCTAssertTrue(reading.setStatus(.finished, for: dune))
        XCTAssertTrue(reading.setRating(5, for: dune))
        XCTAssertTrue(reading.addTakeaway("Think about ecology", to: dune))
        reading.filter.status = .finished

        let mdURL = directory.appendingPathComponent("reading.md")
        let csvURL = directory.appendingPathComponent("reading.csv")
        XCTAssertTrue(reading.export(to: mdURL, filteredOnly: true))
        let markdown = try String(contentsOf: mdURL, encoding: .utf8)
        XCTAssertTrue(markdown.contains("Dune \\*Saga\\*"))
        XCTAssertTrue(markdown.contains("Frank Herbert"))
        XCTAssertTrue(markdown.contains("recommended by Alice"))
        XCTAssertTrue(markdown.contains("Think about ecology"))
        XCTAssertTrue(markdown.contains("5/5"))
        XCTAssertFalse(markdown.contains("Formula"))

        XCTAssertTrue(reading.export(to: csvURL))
        let csv = try String(contentsOf: csvURL, encoding: .utf8)
        XCTAssertTrue(csv.contains("\"'=Formula\""))
        XCTAssertTrue(csv.contains("\"He said \"\"read it\"\"\""))
        XCTAssertTrue(csv.contains("\"Science Weekly\""))

        XCTAssertFalse(reading.export(to: directory.appendingPathComponent("reading.txt")))
        XCTAssertFalse(reading.export(to: store().fileURL))
    }

    func testExportDoesNotOverwriteAudioAndDeletionRepairsFilters() throws {
        let audio = AudioTrack(url: directory.appendingPathComponent("recording.csv"), title: "Recording", duration: 100, kind: .podcast)
        let other = PlayerViewModel(
            library: [audio],
            controller: PlaybackController(playlist: Playlist(tracks: [audio], currentTrackID: audio.id), engine: StubAudioEngine())
        )
        other.podcastReadingList.attach(store())
        other.podcastReadingList.open(player: other)
        try Data("audio".utf8).write(to: audio.url)
        XCTAssertFalse(other.podcastReadingList.export(to: audio.url))
        XCTAssertEqual(try Data(contentsOf: audio.url), Data("audio".utf8))

        let id = try add("Dune")
        reading.filter.episodeID = first.id
        XCTAssertTrue(reading.delete(id))
        XCTAssertNil(reading.filter.episodeID)
        XCTAssertTrue(reading.undo())
        XCTAssertEqual(reading.saved.items.map(\.id), [id])

        let matches = ToolLauncher.entries.filter { $0.tool == .podcastReadingList }
        XCTAssertEqual(matches.count, 1)
        XCTAssertEqual(matches.first?.title, "Podcast Reading List")
    }

    func testEditingMergedBookPreservesAlternativeTitlesContainingCommas() throws {
        let target = try add("Elizabeth Gilbert Memoir")
        let source = try add("Eat, Pray, Love", track: second, time: "2:00")
        XCTAssertTrue(reading.edit(source))
        reading.draft?.aliases = [ReadingAliasDraft(text: "Guns, Germs, and Steel")]
        XCTAssertTrue(reading.saveDraft())
        XCTAssertTrue(reading.merge(source, into: target))
        let expected = ["Eat, Pray, Love", "Guns, Germs, and Steel"]
        XCTAssertEqual(try item(target).aliases, expected)

        XCTAssertTrue(reading.edit(target))
        XCTAssertEqual(reading.draft?.aliases.map(\.text), expected)
        reading.draft?.item.author = "Elizabeth Gilbert"
        XCTAssertTrue(reading.saveDraft(), reading.errorText ?? "")
        XCTAssertEqual(try item(target).aliases, expected)

        let reopened = PodcastReadingListModel()
        reopened.attach(store())
        XCTAssertEqual(reopened.saved.items.first?.aliases, expected)

        try writeTranscript([
            ("00:04:00.000", "Bob: I still think about Eat, Pray, Love.")
        ])
        XCTAssertTrue(reading.scanTranscripts(trackID: first.id))
        XCTAssertEqual(reading.suggestions.map { $0.item.title }, ["Elizabeth Gilbert Memoir"])
        XCTAssertTrue(reading.importSuggestions(Set(reading.suggestions.map(\.id))))
        XCTAssertEqual(reading.saved.items.count, 1)
        XCTAssertEqual(try item(target).mentions.count, 3)
    }

    func testAlternativeTitlesCanBeAddedEditedAndRemovedIndividually() throws {
        let id = try add("Dune")
        XCTAssertTrue(reading.edit(id))
        reading.draft?.aliases = [
            ReadingAliasDraft(text: "  Dune, Book One  "),
            ReadingAliasDraft(text: "Arrakis"),
            ReadingAliasDraft(text: "   "),
            ReadingAliasDraft(text: "dune, book one")
        ]
        XCTAssertTrue(reading.saveDraft(), reading.errorText ?? "")
        XCTAssertEqual(try item(id).aliases, ["Dune, Book One", "Arrakis"])

        XCTAssertTrue(reading.edit(id))
        reading.draft?.aliases[0].text = "Dune, Volume One"
        reading.draft?.aliases.removeLast()
        XCTAssertTrue(reading.saveDraft(), reading.errorText ?? "")
        XCTAssertEqual(try item(id).aliases, ["Dune, Volume One"])

        XCTAssertTrue(reading.undo())
        XCTAssertEqual(try item(id).aliases, ["Dune, Book One", "Arrakis"])

        XCTAssertTrue(reading.edit(id))
        reading.draft?.aliases.removeAll()
        XCTAssertTrue(reading.saveDraft(), reading.errorText ?? "")
        XCTAssertEqual(try item(id).aliases, [])
    }
}
