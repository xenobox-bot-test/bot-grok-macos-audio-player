import Foundation
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PodcastTimelineModelTests: XCTestCase {
    private var directory: URL!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var player: PlayerViewModel!

    private var timelines: PodcastTimelineModel { player.podcastTimelines }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("podcast-timelines-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        first = AudioTrack(url: directory.appendingPathComponent("first.mp3"), title: "Space Race", album: "History", duration: 1_200, kind: .podcast)
        second = AudioTrack(url: directory.appendingPathComponent("second.mp3"), title: "Ancient Rome", album: "Weekly", duration: 900, kind: .podcast)
        player = PlayerViewModel(
            library: [first, second],
            controller: PlaybackController(playlist: Playlist(tracks: [first, second], currentTrackID: first.id), engine: StubAudioEngine())
        )
        player.currentDate = { Date(timeIntervalSince1970: 1_800_000_000) }
        timelines.attach(store())
        XCTAssertTrue(player.selectQueueTrack(id: first.id))
        timelines.open(player: player)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> StudyFileStore<PodcastTimelineState> {
        StudyFileStore(fileURL: directory.appendingPathComponent("timelines.json"))
    }

    @discardableResult
    private func add(_ title: String, _ start: String, end: String = "", kind: PodcastTimelineKind = .event, people: String = "", track: AudioTrack? = nil, time: String = "1:00", notes: String = "") throws -> UUID {
        let episode = track ?? first!
        XCTAssertTrue(timelines.beginEntry(trackID: episode.id, kind: kind))
        timelines.draft?.title = title
        timelines.draft?.notes = notes
        let id = try XCTUnwrap(timelines.draft?.id)
        XCTAssertTrue(timelines.saveDraft(startText: start, endText: end, peopleText: people, trackID: episode.id, timeText: time), timelines.errorText ?? "")
        return id
    }

    private func entry(_ id: UUID) throws -> PodcastTimelineEntry {
        try XCTUnwrap(timelines.selected?.entries.first { $0.id == id })
    }

    func testHistoricalDatesParseAndRejectInvalidDays() throws {
        XCTAssertEqual(try PodcastHistoricalDate.parse("1969-07-20").text, "1969-07-20")
        XCTAssertEqual(try PodcastHistoricalDate.parse("July 20, 1969").text, "1969-07-20")
        XCTAssertEqual(try PodcastHistoricalDate.parse("20 July 1969").text, "1969-07-20")
        XCTAssertEqual(try PodcastHistoricalDate.parse("July 1969").text, "1969-07")
        XCTAssertEqual(try PodcastHistoricalDate.parse("44 BC").year, -44)
        XCTAssertEqual(try PodcastHistoricalDate.parse("기원전 44년").year, -44)
        XCTAssertEqual(try PodcastHistoricalDate.parse("1969년 7월 20일").text, "1969-07-20")
        XCTAssertTrue(try PodcastHistoricalDate.parse("1960s").isDecade)
        XCTAssertEqual(try PodcastHistoricalDate.parse("2000-02-29").day, 29)
        for invalid in ["", "0", "0 BCE", "1900-02-29", "1969-02-29", "1969-13", "1969-00", "1965s", "yesterday", "10000", "기원전 44년 3월"] {
            XCTAssertThrowsError(try PodcastHistoricalDate.parse(invalid), invalid)
        }
        XCTAssertEqual(PodcastHistoricalDate.centuryTitle(try PodcastHistoricalDate.parse("2000").century), "20th century")
        XCTAssertEqual(PodcastHistoricalDate.centuryTitle(try PodcastHistoricalDate.parse("2001").century), "21st century")
        XCTAssertEqual(PodcastHistoricalDate.centuryTitle(try PodcastHistoricalDate.parse("44 BCE").century), "1st century BCE")
    }

    func testCreateRenameDeleteAndUndoTimelines() throws {
        XCTAssertFalse(timelines.create(title: "  "))
        XCTAssertTrue(timelines.create(title: "  Space Exploration  "))
        let id = try XCTUnwrap(timelines.selectedID)
        XCTAssertEqual(timelines.selected?.title, "Space Exploration")
        XCTAssertEqual(timelines.selected?.createdAt, Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertFalse(timelines.create(title: "space   exploration"))
        XCTAssertTrue(timelines.editDetails(title: "History of Spaceflight", summary: "Across several shows"))
        try add("Moon landing", "1969")
        XCTAssertTrue(timelines.create(title: "Ancient history"))
        timelines.select(id)
        XCTAssertTrue(timelines.deleteSelected())
        XCTAssertEqual(timelines.saved.timelines.map { $0.title }, ["Ancient history"])
        XCTAssertTrue(timelines.undo())
        XCTAssertEqual(timelines.saved.timelines.first { $0.id == id }?.entries.count, 1)
        XCTAssertEqual(try store().load(), timelines.saved)
    }

    func testChronologicalOrderAcrossEpisodesAndPersistence() throws {
        XCTAssertTrue(timelines.create(title: "World history"))
        XCTAssertTrue(player.seek(to: 75))
        XCTAssertTrue(timelines.beginEntry(trackID: first.id))
        XCTAssertEqual(timelines.draft?.source.timestamp, 75)
        timelines.cancelDraft()

        try add("Moon landing", "1969-07-20", people: "Neil Armstrong, neil armstrong, Buzz Aldrin")
        try add("Unknown discovery", "")
        try add("Caesar assassinated", "44 BCE", track: second)
        try add("Roman republic", "509 BCE", end: "27 BCE", kind: .period, track: second)
        try add("Sputnik launched", "1957")

        XCTAssertEqual(timelines.visibleEntries.map { $0.title }, [
            "Roman republic", "Caesar assassinated", "Sputnik launched", "Moon landing", "Unknown discovery"
        ])
        XCTAssertEqual(timelines.visibleEntries[3].people, ["Neil Armstrong", "Buzz Aldrin"])
        timelines.filter.newestFirst = true
        XCTAssertEqual(timelines.visibleEntries.map { $0.title }, [
            "Moon landing", "Sputnik launched", "Caesar assassinated", "Roman republic", "Unknown discovery"
        ])
        let timeline = try XCTUnwrap(timelines.selected)
        XCTAssertEqual(timeline.groups(PodcastTimelineFilter()).last?.title, "Undated")

        let reopened = PodcastTimelineModel()
        reopened.attach(store())
        XCTAssertEqual(reopened.saved, timelines.saved)
    }

    func testFiltersByPersonEraEpisodeAndKind() throws {
        XCTAssertTrue(timelines.create(title: "Space Exploration"))
        try add("Neil Armstrong", "1930", end: "2012", kind: .person)
        try add("Moon landing", "1969-07-20", people: "Neil Armstrong")
        try add("Apollo program", "1961", end: "1972", kind: .period, track: second)
        try add("Caesar assassinated", "44 BCE", people: "Julius Caesar", track: second)
        try add("Unknown event", "")

        timelines.filter.person = "neil armstrong"
        XCTAssertEqual(timelines.visibleEntries.map { $0.title }, ["Neil Armstrong", "Moon landing"])
        timelines.filter.episodeID = second.id
        XCTAssertTrue(timelines.visibleEntries.isEmpty)

        timelines.filter = PodcastTimelineFilter()
        XCTAssertTrue(timelines.addEra(name: "Moon missions", start: "1968", end: "1970"))
        let era = try XCTUnwrap(timelines.selected?.eras.first)
        timelines.filter.eraID = era.id
        XCTAssertEqual(timelines.visibleEntries.map { $0.title }, ["Neil Armstrong", "Apollo program", "Moon landing"])
        timelines.filter.kind = .period
        XCTAssertEqual(timelines.visibleEntries.map { $0.title }, ["Apollo program"])

        XCTAssertFalse(timelines.addEra(name: "moon missions", start: "1960", end: "1970"))
        XCTAssertFalse(timelines.addEra(name: "Reversed", start: "1970", end: "1960"))
        XCTAssertFalse(timelines.addEra(name: "Monthly", start: "1960-01", end: "1970"))
        XCTAssertTrue(timelines.deleteEra(era.id))
        XCTAssertNil(timelines.filter.eraID)

        timelines.filter = PodcastTimelineFilter()
        timelines.filter.eraID = PodcastTimelineEra.standard.first?.id
        XCTAssertEqual(timelines.visibleEntries.map { $0.title }, ["Caesar assassinated"])
        timelines.filter = PodcastTimelineFilter()
        timelines.filter.search = "ANCIENT ROME"
        XCTAssertEqual(timelines.visibleEntries.count, 2)
    }

    func testCompatibleDatesDoNotConflict() throws {
        XCTAssertTrue(timelines.create(title: "Space Exploration"))
        try add("Moon landing", "1969")
        try add("Moon landing", "1969-07-20", track: second)
        try add("Moon landing", "1960s", time: "2:00")
        try add("Moon landing", "", time: "3:00")
        try add("Different event", "1970", time: "4:00")
        XCTAssertTrue(try XCTUnwrap(timelines.selected).conflicts.isEmpty)
    }

    func testConflictResolutionPreservesSourcesAndCanBeUndone() throws {
        XCTAssertTrue(timelines.create(title: "Space Exploration"))
        let a = try add("Moon landing", "1969", notes: "First account")
        let b = try add("  MOON   landing ", "1970", track: second, time: "2:00", notes: "Second account")
        let timeline = try XCTUnwrap(timelines.selected)
        let conflict = try XCTUnwrap(timeline.conflicts.first)
        XCTAssertEqual(Set(conflict.entries.map { $0.id }), Set([a, b]))
        timelines.filter.conflictsOnly = true
        XCTAssertEqual(timelines.visibleEntries.count, 2)

        XCTAssertTrue(timelines.resolveConflict(key: conflict.key, using: a))
        XCTAssertTrue(try XCTUnwrap(timelines.selected).conflicts.isEmpty)
        XCTAssertEqual(try entry(b).start?.text, "1969")
        XCTAssertEqual(try entry(b).source.trackID, second.id)
        XCTAssertEqual(try entry(b).notes, "Second account")
        XCTAssertTrue(timelines.undo())
        XCTAssertEqual(try entry(b).start?.text, "1970")
        XCTAssertEqual(try XCTUnwrap(timelines.selected).conflicts.count, 1)
    }

    func testKeepingSeparateEventsPersistsUntilAccountsChange() throws {
        XCTAssertTrue(timelines.create(title: "Space Exploration"))
        let a = try add("Apollo program", "1961", end: "1972", kind: .period)
        try add("Apollo program", "1961", end: "1975", kind: .period, track: second)
        let key = try XCTUnwrap(timelines.selected?.conflicts.first?.key)
        XCTAssertTrue(timelines.keepSeparate(key: key))
        XCTAssertTrue(try XCTUnwrap(timelines.selected).conflicts.isEmpty)
        timelines.reload()
        XCTAssertTrue(try XCTUnwrap(timelines.selected).conflicts.isEmpty)

        XCTAssertTrue(timelines.editEntry(a))
        XCTAssertTrue(timelines.saveDraft(startText: "1960", endText: "1972", peopleText: "", trackID: first.id, timeText: "1:00"))
        XCTAssertEqual(try XCTUnwrap(timelines.selected).conflicts.count, 1)
    }

    func testInvalidDraftsAndDuplicateEntriesAreNotSaved() throws {
        XCTAssertFalse(timelines.beginEntry(trackID: first.id))
        XCTAssertTrue(timelines.create(title: "Space Exploration"))
        XCTAssertTrue(timelines.beginEntry(trackID: second.id, kind: .period))
        XCTAssertEqual(timelines.draft?.source.timestamp, 0)
        timelines.draft?.title = "Apollo program"
        XCTAssertFalse(timelines.create(title: "Blocked"))
        XCTAssertFalse(timelines.saveDraft(startText: "1961", endText: "", peopleText: "", trackID: second.id, timeText: "0:00"))
        XCTAssertFalse(timelines.saveDraft(startText: "1972", endText: "1961", peopleText: "", trackID: second.id, timeText: "0:00"))
        XCTAssertFalse(timelines.saveDraft(startText: "", endText: "1961", peopleText: "", trackID: second.id, timeText: "0:00"))
        XCTAssertFalse(timelines.saveDraft(startText: "1961", endText: "1972", peopleText: "", trackID: second.id, timeText: "20:00"))
        XCTAssertNotNil(timelines.draft)
        XCTAssertTrue(player.seek(to: 40))
        XCTAssertTrue(timelines.useCurrentMoment())
        XCTAssertEqual(timelines.draft?.source.trackID, first.id)
        XCTAssertEqual(timelines.draft?.source.timestamp, 40)
        timelines.cancelDraft()

        try add("Moon landing", "1969")
        XCTAssertTrue(timelines.beginEntry(trackID: first.id))
        timelines.draft?.title = "MOON LANDING"
        XCTAssertFalse(timelines.saveDraft(startText: "1969", endText: "", peopleText: "", trackID: first.id, timeText: "1:00"))
        timelines.cancelDraft()
        XCTAssertEqual(timelines.selected?.entries.count, 1)
    }

    func testTranscriptSuggestionsAndBatchImportAcrossEpisodes() throws {
        let one = """
        WEBVTT

        00:00:20.000 --> 00:00:25.000
        Neil Armstrong landed on July 20, 1969

        00:00:05.000 --> 00:00:09.000
        Sputnik launched in 1957

        00:00:30.000 --> 00:00:35.000
        No date is mentioned here

        00:30:00.000 --> 00:30:05.000
        Beyond the end in 1980

        """
        let two = """
        WEBVTT

        00:00:10.000 --> 00:00:15.000
        Caesar died in 44 BCE

        """
        try one.write(to: directory.appendingPathComponent("first.vtt"), atomically: true, encoding: .utf8)
        try two.write(to: directory.appendingPathComponent("second.vtt"), atomically: true, encoding: .utf8)
        XCTAssertTrue(timelines.create(title: "History"))
        try add("Armstrong interview", "", people: "Neil Armstrong", time: "10:00")
        XCTAssertTrue(timelines.scanTranscripts(trackID: first.id))
        XCTAssertEqual(timelines.suggestions.map { $0.entry.start?.text ?? "" }, ["1957", "1969-07-20"])
        XCTAssertEqual(timelines.suggestions.last?.entry.people, ["Neil Armstrong"])

        XCTAssertTrue(timelines.scanTranscripts(trackID: nil))
        XCTAssertEqual(timelines.suggestions.count, 3)
        let chosen = Set(timelines.suggestions.filter { $0.entry.source.trackID == first.id }.map { $0.id })
        XCTAssertTrue(timelines.importSuggestions(chosen))
        XCTAssertEqual(timelines.suggestions.count, 1)
        let remaining = try XCTUnwrap(timelines.suggestions.first)
        XCTAssertTrue(timelines.reviewSuggestion(remaining.id))
        timelines.draft?.title = "Death of Caesar"
        XCTAssertTrue(timelines.saveDraft(startText: "44 BCE", endText: "", peopleText: "Julius Caesar", trackID: second.id, timeText: "0:10"))
        XCTAssertTrue(timelines.suggestions.isEmpty)
        XCTAssertTrue(timelines.scanTranscripts(trackID: nil))
        XCTAssertTrue(timelines.suggestions.isEmpty)
        XCTAssertFalse(timelines.importSuggestions([]))
    }

    func testDateExtractionPrefersSpecificDatesAndIgnoresInvalidOnes() {
        let dates = PodcastTimelineExtractor.detectedDates(in: "In 1969-07-20 and the 1970s, then 1969년 8월. Invalid 2001-02-30. Population 123456.")
        XCTAssertEqual(dates.map { $0.date.text }, ["1969-07-20", "1970s", "1969-08"])
        let multiple = PodcastTimelineExtractor.detectedDates(in: "From 1957 to 1969, and again in 1957.")
        XCTAssertEqual(multiple.map { $0.date.text }, ["1957", "1969"])
    }

    func testPlaybackFollowsFilteredChronologyAndRejectsMissingSources() throws {
        XCTAssertTrue(timelines.create(title: "History"))
        let later = try add("Later", "1969", time: "1:30")
        let earlier = try add("Earlier", "1957", track: second, time: "2:15")
        XCTAssertTrue(timelines.playNext(after: nil))
        XCTAssertEqual(player.currentTrack?.id, second.id)
        XCTAssertEqual(player.currentTime, 135, accuracy: 0.01)
        XCTAssertEqual(timelines.lastPlayedID, earlier)
        XCTAssertTrue(timelines.playNext(after: timelines.lastPlayedID))
        XCTAssertEqual(player.currentTrack?.id, first.id)
        XCTAssertEqual(player.currentTime, 90, accuracy: 0.01)
        XCTAssertEqual(timelines.lastPlayedID, later)
        XCTAssertFalse(timelines.playNext(after: later))

        let missing = PodcastGlossarySource(trackID: UUID(), episodeTitle: "Missing", show: "", timestamp: 0)
        XCTAssertFalse(timelines.play(missing))
        XCTAssertNotNil(timelines.errorText)
    }

    func testExportsRespectFiltersAndProtectSavedData() throws {
        XCTAssertTrue(timelines.create(title: "Space *history*"))
        try add("=Moon landing", "1969", people: "Neil Armstrong", notes: "Said \"hello\"")
        try add("=Moon landing", "1970", track: second)
        try add("Sputnik", "1957", track: second, time: "2:00")

        let markdownURL = directory.appendingPathComponent("timeline.md")
        XCTAssertTrue(timelines.exportSelected(to: markdownURL))
        let markdown = try String(contentsOf: markdownURL, encoding: .utf8)
        XCTAssertTrue(markdown.contains("# Space \\*history\\*"))
        XCTAssertTrue(markdown.contains("## 20th century"))
        XCTAssertTrue(markdown.contains("## Conflicting dates"))
        XCTAssertTrue(markdown.contains("Ancient Rome at 2:00"))

        timelines.filter.episodeID = first.id
        let csvURL = directory.appendingPathComponent("timeline.csv")
        XCTAssertTrue(timelines.exportSelected(to: csvURL, filteredOnly: true))
        let csv = try String(contentsOf: csvURL, encoding: .utf8)
        XCTAssertTrue(csv.contains("\"'=Moon landing\""))
        XCTAssertTrue(csv.contains("\"Said \"\"hello\"\"\""))
        XCTAssertFalse(csv.contains("Sputnik"))
        XCTAssertEqual(csv.split(separator: "\n").count, 2)

        XCTAssertFalse(timelines.exportSelected(to: directory.appendingPathComponent("timeline.txt")))
        XCTAssertFalse(timelines.exportSelected(to: store().fileURL))
        let protectedURL = directory.appendingPathComponent("protected.md")
        let protectedStore = StudyFileStore<PodcastTimelineState>(fileURL: protectedURL)
        try protectedStore.save(timelines.saved)
        timelines.attach(protectedStore)
        XCTAssertFalse(timelines.exportSelected(to: protectedURL))
        XCTAssertEqual(try protectedStore.load(), timelines.saved)
    }

    func testCorruptStorageBlocksChangesAndRecoveryKeepsBackup() throws {
        XCTAssertTrue(timelines.create(title: "History"))
        let corrupt = Data("not json".utf8)
        try corrupt.write(to: store().fileURL)
        timelines.reload()
        XCTAssertTrue(timelines.loadFailed)
        XCTAssertFalse(timelines.create(title: "Another timeline"))
        XCTAssertEqual(try Data(contentsOf: store().fileURL), corrupt)
        XCTAssertTrue(timelines.recover())
        XCTAssertFalse(timelines.loadFailed)
        XCTAssertTrue(timelines.saved.timelines.isEmpty)
        XCTAssertEqual(try Data(contentsOf: store().backupURL), corrupt)
        XCTAssertTrue(timelines.create(title: "Another timeline"))
    }

    func testFailedSaveDoesNotChangeMemoryOrDiscardDraft() throws {
        XCTAssertTrue(timelines.create(title: "History"))
        XCTAssertTrue(timelines.beginEntry(trackID: first.id))
        timelines.draft?.title = "Moon landing"
        let file = store().fileURL
        try FileManager.default.removeItem(at: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        let before = timelines.saved
        XCTAssertFalse(timelines.saveDraft(startText: "1969", endText: "", peopleText: "", trackID: first.id, timeText: "0:10"))
        XCTAssertEqual(timelines.saved, before)
        XCTAssertNotNil(timelines.draft)
        XCTAssertNotNil(timelines.errorText)
    }

    func testDeletingEntryClearsUnavailableFiltersAndLauncherFindsTimeline() throws {
        XCTAssertTrue(timelines.create(title: "History"))
        let id = try add("Moon landing", "1969", people: "Neil Armstrong")
        timelines.filter.person = "Neil Armstrong"
        timelines.filter.episodeID = first.id
        XCTAssertTrue(timelines.deleteEntry(id))
        XCTAssertNil(timelines.filter.person)
        XCTAssertNil(timelines.filter.episodeID)
        XCTAssertTrue(timelines.undo())
        XCTAssertEqual(timelines.selected?.entries.count, 1)
        let matches = ToolLauncher.entries.filter { $0.tool == .podcastTimelines }
        XCTAssertEqual(matches.count, 1)
        XCTAssertEqual(matches.first?.title, "Podcast Timeline")
    }
}
