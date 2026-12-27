import Foundation
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastActionModelTests: XCTestCase {
    private var directory: URL!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var player: PlayerViewModel!
    private var clock: Date!

    private var actions: PodcastActionModel { player.podcastActions }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("podcast-actions-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        first = AudioTrack(url: directory.appendingPathComponent("first.mp3"), title: "Learning Habits", album: "Ideas", duration: 1_200, kind: .podcast)
        second = AudioTrack(url: directory.appendingPathComponent("second.mp3"), title: "Science Weekly", album: "Weekly", duration: 900, kind: .podcast)
        player = PlayerViewModel(
            library: [first, second],
            controller: PlaybackController(playlist: Playlist(tracks: [first, second], currentTrackID: first.id), engine: StubAudioEngine())
        )
        clock = PodcastActionDay(year: 2027, month: 1, day: 31).date()
        player.currentDate = { [weak self] in self?.clock ?? Date(timeIntervalSince1970: 0) }
        actions.attach(store())
        XCTAssertTrue(player.selectQueueTrack(id: first.id))
        actions.open(player: player)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> StudyFileStore<PodcastActionState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("actions.json"))
    }

    @discardableResult
    private func add(
        _ title: String,
        track: AudioTrack? = nil,
        time: String = "1:00",
        dueOffset: Int? = nil,
        priority: PodcastActionPriority = .normal,
        repeats: PodcastActionRepeat = .never,
        steps: [PodcastActionStep] = [],
        tags: String = ""
    ) throws -> UUID {
        let episode: AudioTrack = track ?? first
        XCTAssertTrue(actions.beginNew(trackID: episode.id))
        var draft = try XCTUnwrap(actions.draft)
        draft.item.title = title
        draft.timeText = time
        draft.item.due = dueOffset.map { actions.today.adding(days: $0) }
        draft.item.priority = priority
        draft.item.repeats = repeats
        draft.item.steps = steps
        draft.tagsText = tags
        actions.draft = draft
        XCTAssertTrue(actions.saveDraft(), actions.errorText ?? "")
        return draft.id
    }

    private func item(_ id: UUID) throws -> PodcastActionItem {
        try XCTUnwrap(actions.saved.items.first { $0.id == id })
    }

    private func writeTranscript(_ lines: [(String, String)], file: String = "first.vtt") throws {
        var content = "WEBVTT\n\n"
        for (start, text) in lines {
            content += "\(start) --> 00:14:00.000\n\(text)\n\n"
        }
        try content.write(to: directory.appendingPathComponent(file), atomically: true, encoding: .utf8)
    }

    func testCaptureCurrentMomentAndQuickAddPersistTranscriptContext() throws {
        try writeTranscript([("00:01:10.000", "Remember to write down three ideas.")])
        XCTAssertTrue(player.seek(to: 75.5))
        XCTAssertTrue(actions.beginCurrent())
        var draft = try XCTUnwrap(actions.draft)
        XCTAssertEqual(draft.item.source.timestamp, 75.5)
        XCTAssertEqual(draft.item.quote, "Remember to write down three ideas.")
        draft.item.title = "  Write down ideas  "
        draft.item.notes = "  Before bed  "
        draft.tagsText = "Habits, habits, Writing, "
        draft.item.due = actions.today
        draft.item.priority = .high
        actions.draft = draft
        XCTAssertTrue(actions.saveDraft(), actions.errorText ?? "")

        let saved = try item(draft.id)
        XCTAssertEqual(saved.title, "Write down ideas")
        XCTAssertEqual(saved.notes, "Before bed")
        XCTAssertEqual(saved.tags, ["Habits", "Writing"])
        XCTAssertEqual(saved.source.timestamp, 75.5)
        XCTAssertEqual(saved.status, .todo)
        XCTAssertNil(actions.draft)

        XCTAssertTrue(actions.quickAdd("Share the episode"))
        XCTAssertFalse(actions.quickAdd("   "))
        XCTAssertFalse(actions.quickAdd("WRITE DOWN IDEAS"))
        XCTAssertEqual(actions.saved.items.count, 2)

        let reopened = PodcastActionModel()
        reopened.attach(store())
        XCTAssertEqual(reopened.saved, actions.saved)
    }

    func testInvalidDraftRemainsOpenAndBlocksOtherChanges() throws {
        let existing = try add("Existing")
        XCTAssertTrue(actions.beginNew(trackID: first.id))
        XCTAssertFalse(actions.saveDraft())
        XCTAssertFalse(actions.beginNew(trackID: second.id))
        XCTAssertFalse(actions.delete([existing]))
        actions.draft?.item.title = "New action"
        actions.draft?.timeText = "30:00"
        XCTAssertFalse(actions.saveDraft())
        actions.draft?.timeText = "invalid"
        XCTAssertFalse(actions.saveDraft())
        actions.draft?.timeText = "2:00"
        actions.draft?.item.repeats = .weekly
        XCTAssertFalse(actions.saveDraft())
        actions.draft?.item.repeats = .never
        actions.draft?.item.steps = [PodcastActionStep(title: " ")]
        XCTAssertFalse(actions.saveDraft())
        XCTAssertEqual(actions.saved.items.count, 1)
        XCTAssertNotNil(actions.draft)
        actions.cancelDraft()
        XCTAssertNil(actions.draft)
        XCTAssertFalse(actions.beginNew(trackID: UUID()))
    }

    func testEditMovesActionToAnotherEpisodeAndSavesCompletionNote() throws {
        XCTAssertTrue(actions.beginNew(trackID: first.id, timestamp: 20, quote: "Original quote"))
        actions.draft?.item.title = "Try a new routine"
        XCTAssertTrue(actions.saveDraft())
        let id = try XCTUnwrap(actions.saved.items.first?.id)

        XCTAssertTrue(actions.edit(id))
        XCTAssertTrue(actions.changeDraftEpisode(second.id))
        XCTAssertEqual(actions.draft?.item.quote, "")
        actions.draft?.timeText = "3:15"
        actions.draft?.item.title = "Try the revised routine"
        actions.draft?.status = .completed
        actions.draft?.item.completionNote = "Worked well"
        XCTAssertTrue(actions.saveDraft(), actions.errorText ?? "")

        let saved = try item(id)
        XCTAssertEqual(saved.source.trackID, second.id)
        XCTAssertEqual(saved.source.timestamp, 195)
        XCTAssertEqual(saved.status, .completed)
        XCTAssertEqual(saved.completedAt, clock)
        XCTAssertEqual(saved.completionNote, "Worked well")
        XCTAssertTrue(actions.visibleItems.isEmpty)
        actions.filter.scope = .completed
        XCTAssertEqual(actions.visibleItems.map(\.id), [id])
    }

    func testStepsCompletionAndReopeningTrackProgress() throws {
        let a = PodcastActionStep(title: "Read notes")
        let b = PodcastActionStep(title: "Practice")
        let id = try add("Practice habit", steps: [a, b])
        XCTAssertTrue(actions.toggleStep(a.id, in: id))
        XCTAssertEqual(try item(id).status, .inProgress)
        XCTAssertEqual(try item(id).completedSteps, 1)

        XCTAssertTrue(actions.toggleCompletion(id))
        XCTAssertEqual(try item(id).status, .completed)
        XCTAssertEqual(try item(id).completedAt, clock)
        XCTAssertFalse(actions.toggleStep(b.id, in: id))

        XCTAssertTrue(actions.toggleCompletion(id))
        XCTAssertEqual(try item(id).status, .todo)
        XCTAssertNil(try item(id).completedAt)
        XCTAssertEqual(try item(id).completedSteps, 1)
        XCTAssertFalse(actions.toggleStep(UUID(), in: id))
    }

    func testMonthlyRecurrencePreservesMonthEndAndDoesNotDuplicate() throws {
        let step = PodcastActionStep(title: "Review notes", done: true)
        let id = try add("Monthly review", dueOffset: 0, repeats: .monthly, steps: [step])
        XCTAssertTrue(actions.toggleCompletion(id))
        let completed = try item(id)
        let nextID = try XCTUnwrap(completed.nextOccurrenceID)
        let next = try item(nextID)
        XCTAssertEqual(next.due, PodcastActionDay(year: 2027, month: 2, day: 28))
        XCTAssertEqual(next.status, .todo)
        XCTAssertEqual(next.completedSteps, 0)
        XCTAssertEqual(next.steps.map(\.title), ["Review notes"])

        XCTAssertTrue(actions.toggleCompletion(id))
        XCTAssertTrue(actions.toggleCompletion(id))
        XCTAssertEqual(actions.saved.items.count, 2)

        XCTAssertTrue(actions.edit(nextID))
        actions.draft?.item.notes = "Updated notes"
        XCTAssertTrue(actions.saveDraft())
        XCTAssertTrue(actions.toggleCompletion(nextID))
        let thirdID = try XCTUnwrap(try item(nextID).nextOccurrenceID)
        XCTAssertEqual(try item(thirdID).due, PodcastActionDay(year: 2027, month: 3, day: 31))
    }

    func testOverdueRecurrenceSkipsMissedPeriodsAndUndoRemovesNextOccurrence() throws {
        let daily = try add("Daily walk", dueOffset: -10, repeats: .daily)
        let weekly = try add("Weekly review", dueOffset: -14, repeats: .weekly)
        let future = try add("Future review", dueOffset: 3, repeats: .weekly)
        XCTAssertTrue(actions.setStatus(.completed, for: [daily, weekly, future]))

        let dailyNext = try item(XCTUnwrap(try item(daily).nextOccurrenceID))
        let weeklyNext = try item(XCTUnwrap(try item(weekly).nextOccurrenceID))
        let futureNext = try item(XCTUnwrap(try item(future).nextOccurrenceID))
        XCTAssertEqual(dailyNext.due, actions.today.adding(days: 1))
        XCTAssertEqual(weeklyNext.due, actions.today.adding(days: 7))
        XCTAssertEqual(futureNext.due, actions.today.adding(days: 10))
        XCTAssertEqual(actions.saved.items.count, 6)

        XCTAssertTrue(actions.undo())
        XCTAssertEqual(actions.saved.items.count, 3)
        XCTAssertTrue(actions.saved.items.allSatisfy { $0.status == .todo && $0.nextOccurrenceID == nil })
        XCTAssertEqual(try store().load(), actions.saved)
    }

    func testFiltersSearchAndGroupingAcrossEpisodes() throws {
        let overdue = try add("Send notes", dueOffset: -2, priority: .low, tags: "Work")
        let today = try add("Call mentor", track: second, dueOffset: 0, priority: .urgent, tags: "People")
        let later = try add("Read article", dueOffset: 6, priority: .high, tags: "Work")
        let distant = try add("Plan trip", dueOffset: 7)
        let unscheduled = try add("Try exercise", steps: [PodcastActionStep(title: "Stretch shoulders")])
        let done = try add("Finished task", dueOffset: -1)
        XCTAssertTrue(actions.toggleCompletion(done))

        XCTAssertEqual(actions.visibleItems.map(\.id), [overdue, today, later, distant, unscheduled])
        XCTAssertEqual(actions.groups.map(\.title), ["Overdue", "Today", "Upcoming", "No Due Date"])

        actions.filter.due = .overdue
        XCTAssertEqual(actions.visibleItems.map(\.id), [overdue])
        actions.filter.due = .today
        XCTAssertEqual(actions.visibleItems.map(\.id), [today])
        actions.filter.due = .week
        XCTAssertEqual(actions.visibleItems.map(\.id), [today, later])
        actions.filter.due = .unscheduled
        XCTAssertEqual(actions.visibleItems.map(\.id), [unscheduled])

        actions.filter = PodcastActionFilter()
        actions.filter.tag = "work"
        actions.filter.episodeID = first.id
        XCTAssertEqual(actions.visibleItems.map(\.id), [overdue, later])
        actions.filter.priority = .high
        XCTAssertEqual(actions.visibleItems.map(\.id), [later])

        actions.filter = PodcastActionFilter()
        actions.filter.search = "STRETCH learning"
        XCTAssertEqual(actions.visibleItems.map(\.id), [unscheduled])

        actions.filter = PodcastActionFilter(scope: .all)
        actions.filter.grouping = .episode
        XCTAssertEqual(actions.groups.map(\.title), ["Learning Habits", "Science Weekly"])
        actions.filter.grouping = .priority
        XCTAssertEqual(actions.groups.map(\.title), ["Urgent", "High", "Normal", "Low"])
        actions.filter.grouping = .status
        XCTAssertEqual(actions.groups.map(\.title), ["To Do", "Completed"])
        actions.filter.sort = .priority
        XCTAssertEqual(actions.visibleItems.first?.id, today)
    }

    func testBulkChangesAreAtomicAndOnlyPostponeOpenActions() throws {
        let a = try add("First", dueOffset: -5)
        let b = try add("Second")
        let c = try add("Third", dueOffset: 2)
        let closed = try add("Closed", dueOffset: -1)
        XCTAssertTrue(actions.setStatus(.dismissed, for: [closed]))

        XCTAssertTrue(actions.postpone([a, b, c, closed], days: 7))
        XCTAssertEqual(try item(a).due, actions.today.adding(days: 7))
        XCTAssertEqual(try item(b).due, actions.today.adding(days: 7))
        XCTAssertEqual(try item(c).due, actions.today.adding(days: 9))
        XCTAssertEqual(try item(closed).due, actions.today.adding(days: -1))
        XCTAssertFalse(actions.postpone([closed], days: 1))
        XCTAssertFalse(actions.postpone([a], days: 0))

        let before = actions.saved
        XCTAssertFalse(actions.setStatus(.completed, for: [a, UUID()]))
        XCTAssertEqual(actions.saved, before)
        XCTAssertFalse(actions.delete([]))

        XCTAssertTrue(actions.setPriority(.urgent, for: [a, b]))
        XCTAssertEqual(try item(a).priority, .urgent)
        XCTAssertEqual(try item(b).priority, .urgent)
        XCTAssertEqual(try item(c).priority, .normal)

        actions.selection = [a, b]
        actions.filter.search = "First"
        XCTAssertEqual(actions.selectedVisible, [a])
        XCTAssertTrue(actions.delete([a, b]))
        XCTAssertTrue(actions.selection.isEmpty)
        XCTAssertTrue(actions.undo())
        XCTAssertEqual(actions.saved.items.count, 4)
    }

    func testTranscriptSuggestionsCanBeReviewedImportedAndIgnored() throws {
        try writeTranscript([
            ("00:00:10.000", "You should write a daily journal. The weather was nice."),
            ("00:00:20.000", "Remember to call your mentor! Don't forget to stretch."),
            ("00:00:30.000", "I do not recommend this. I don't suggest skipping sleep.")
        ])
        try writeTranscript([("00:00:40.000", "Try to measure your progress.")], file: "second.vtt")

        XCTAssertTrue(actions.scanTranscripts(trackID: first.id))
        XCTAssertEqual(actions.suggestions.map { $0.item.title }, ["Write a daily journal", "Call your mentor", "Stretch"])
        XCTAssertTrue(actions.scanTranscripts(trackID: nil))
        XCTAssertEqual(actions.suggestions.count, 4)

        let review = try XCTUnwrap(actions.suggestions.first)
        XCTAssertTrue(actions.reviewSuggestion(review.id))
        actions.draft?.item.priority = .high
        XCTAssertTrue(actions.saveDraft())
        XCTAssertEqual(actions.suggestions.count, 3)

        let ignored = try XCTUnwrap(actions.suggestions.last)
        actions.dismissSuggestion(ignored.id)
        let remaining = Set(actions.suggestions.map(\.id))
        XCTAssertTrue(actions.importSuggestions(remaining))
        XCTAssertEqual(actions.saved.items.count, 3)
        XCTAssertFalse(actions.importSuggestions([]))

        XCTAssertTrue(actions.scanTranscripts(trackID: nil))
        XCTAssertEqual(actions.suggestions.map { $0.item.title }, ["Measure your progress"])
        XCTAssertTrue(actions.undo())
        XCTAssertEqual(actions.saved.items.count, 1)
    }

    func testPlaybackJumpsToSourceAndReportsRemovedEpisode() throws {
        let id = try add("Listen again", track: second, time: "4:20")
        XCTAssertTrue(actions.play(id))
        XCTAssertEqual(player.currentTrack?.id, second.id)
        XCTAssertEqual(player.currentTime, 260, accuracy: 0.01)

        var state = actions.saved
        state.items[0].source.trackID = UUID()
        try store().save(state)
        actions.reload()
        XCTAssertFalse(actions.play(id))
        XCTAssertNotNil(actions.errorText)

        XCTAssertTrue(actions.edit(id))
        actions.draft?.item.title = "Keep the saved action"
        XCTAssertTrue(actions.saveDraft(), actions.errorText ?? "")
        XCTAssertEqual(try item(id).title, "Keep the saved action")
    }

    func testCorruptStorageRestoresBackupAndBlocksOverwriting() throws {
        let id = try add("First")
        XCTAssertTrue(actions.setPriority(.high, for: [id]))
        let corrupt = Data("not json".utf8)
        try corrupt.write(to: store().fileURL)
        actions.reload()
        XCTAssertTrue(actions.loadFailed)
        XCTAssertFalse(actions.beginCurrent())
        XCTAssertFalse(actions.delete([id]))
        XCTAssertFalse(actions.export(to: directory.appendingPathComponent("blocked.md")))
        XCTAssertEqual(try Data(contentsOf: store().fileURL), corrupt)

        XCTAssertTrue(actions.recover())
        XCTAssertFalse(actions.loadFailed)
        XCTAssertEqual(try item(id).priority, .normal)
        let archives = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasPrefix("actions.json.corrupt-") }
        XCTAssertEqual(archives.count, 1)
        XCTAssertFalse(actions.recover())
    }

    func testFailedSavePreservesStateAndDraft() throws {
        try add("Existing")
        XCTAssertTrue(actions.beginNew(trackID: first.id))
        actions.draft?.item.title = "Unsaved"
        let file = store().fileURL
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        let before = actions.saved
        let undoCount = actions.undoStack.count
        XCTAssertFalse(actions.saveDraft())
        XCTAssertEqual(actions.saved, before)
        XCTAssertEqual(actions.undoStack.count, undoCount)
        XCTAssertNotNil(actions.draft)
        XCTAssertNotNil(actions.errorText)
    }

    func testMarkdownExportIncludesDetailsAndRespectsFilters() throws {
        let step = PodcastActionStep(title: "Collect notes", done: true)
        let a = try add("Send *notes*", dueOffset: 0, priority: .high, repeats: .weekly, steps: [step], tags: "Work")
        let b = try add("Finished action", track: second, time: "2:00")
        XCTAssertTrue(actions.edit(a))
        actions.draft?.item.notes = "Use the summary"
        actions.draft?.item.quote = "Share what you learned"
        XCTAssertTrue(actions.saveDraft())
        XCTAssertTrue(actions.toggleCompletion(b))

        let filtered = directory.appendingPathComponent("filtered.md")
        XCTAssertTrue(actions.export(to: filtered, filteredOnly: true))
        let text = try String(contentsOf: filtered, encoding: .utf8)
        XCTAssertTrue(text.contains("- [ ] **Send \\*notes\\***"))
        XCTAssertTrue(text.contains("Priority: High"))
        XCTAssertTrue(text.contains("Due: 2027-01-31"))
        XCTAssertTrue(text.contains("Repeats: Weekly"))
        XCTAssertTrue(text.contains("Learning Habits at 1:00"))
        XCTAssertTrue(text.contains("Use the summary"))
        XCTAssertTrue(text.contains("Share what you learned"))
        XCTAssertTrue(text.contains("- [x] Collect notes"))
        XCTAssertFalse(text.contains("Finished action"))

        let all = directory.appendingPathComponent("all.md")
        XCTAssertTrue(actions.export(to: all))
        let allText = try String(contentsOf: all, encoding: .utf8)
        XCTAssertTrue(allText.contains("- [x] **Finished action**"))
        XCTAssertTrue(allText.contains("Science Weekly at 2:00"))
        XCTAssertFalse(actions.export(to: directory.appendingPathComponent("actions.txt")))
        XCTAssertFalse(actions.export(to: store().fileURL))

        let audio = AudioTrack(url: directory.appendingPathComponent("recording.md"), title: "Recording", duration: 100, kind: .podcast)
        let other = PlayerViewModel(
            library: [audio],
            controller: PlaybackController(playlist: Playlist(tracks: [audio], currentTrackID: audio.id), engine: StubAudioEngine())
        )
        other.podcastActions.attach(store())
        other.podcastActions.open(player: other)
        try Data("audio".utf8).write(to: audio.url)
        XCTAssertFalse(other.podcastActions.export(to: audio.url))
        XCTAssertEqual(try Data(contentsOf: audio.url), Data("audio".utf8))
    }

    func testDeletionRepairsFiltersAndLauncherContainsActionItems() throws {
        let id = try add("First", tags: "Work")
        actions.filter.episodeID = first.id
        actions.filter.tag = "Work"
        XCTAssertTrue(actions.delete([id]))
        XCTAssertNil(actions.filter.episodeID)
        XCTAssertNil(actions.filter.tag)

        let matches = ToolLauncher.entries.filter { $0.tool == .podcastActions }
        XCTAssertEqual(matches.count, 1)
        XCTAssertEqual(matches.first?.title, "Podcast Action Items")
    }

    func testCalendarDaysHandleDaylightSavingAndInvalidDates() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York") ?? .current
        let start = PodcastActionDay(year: 2027, month: 3, day: 13)
        let end = start.adding(days: 2, calendar: calendar)
        XCTAssertEqual(end, PodcastActionDay(year: 2027, month: 3, day: 15))
        XCTAssertEqual(start.days(until: end, calendar: calendar), 2)
        XCTAssertTrue(PodcastActionDay(year: 2028, month: 2, day: 29).isValid)
        XCTAssertFalse(PodcastActionDay(year: 2027, month: 2, day: 29).isValid)
        XCTAssertFalse(PodcastActionDay(year: 2027, month: 13, day: 1).isValid)
    }
}
