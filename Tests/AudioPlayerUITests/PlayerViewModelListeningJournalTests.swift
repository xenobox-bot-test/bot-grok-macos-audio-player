import AppKit
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelListeningJournalTests: XCTestCase {
    private var store: InMemoryLibraryStore!
    private var daily: AudioTrack!
    private var tech: AudioTrack!
    private var clock = Date(timeIntervalSince1970: 1_798_000_000)

    override func setUp() async throws {
        daily = AudioTrack(url: URL(fileURLWithPath: "/lib/daily.mp3"), title: "Daily 1", album: "Daily News", duration: 600, kind: .podcast)
        tech = AudioTrack(url: URL(fileURLWithPath: "/lib/tech.mp3"), title: "Tech 1", album: "Tech Talk", duration: 900, kind: .podcast)
        store = InMemoryLibraryStore(tracks: [daily, tech])
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        let model = PlayerViewModel(library: [daily, tech], controller: controller, libraryStore: store)
        model.currentDate = { [unowned self] in self.clock }
        return model
    }

    private func day(_ offset: Int) -> Date {
        clock.addingTimeInterval(TimeInterval(offset) * 86400)
    }

    func testAddingEntriesLinksTracksAndPersists() throws {
        let model = makeModel()
        let id = try XCTUnwrap(model.addListeningJournalEntry(text: "  Great interview  ", day: clock, trackID: daily.id))
        XCTAssertNotNil(model.addListeningJournalEntry(text: "Yesterday note", day: day(-1), trackID: nil))
        let saved = store.loadListeningJournal()
        XCTAssertEqual(saved.count, 2)
        XCTAssertEqual(saved.first { $0.id == id }?.text, "Great interview")
        XCTAssertEqual(model.listeningJournalTrackText(try XCTUnwrap(model.listeningJournalEntry(id: id))), "About Daily 1")
        XCTAssertEqual(model.listeningJournalDayText(try XCTUnwrap(model.listeningJournalEntry(id: id))), "Today")
        XCTAssertEqual(model.todayJournalEntryCount, 1)
        XCTAssertEqual(model.listeningJournalButtonTitle, "Journal (1)")

        let relaunched = makeModel()
        XCTAssertEqual(relaunched.listeningJournal.count, 2)
        XCTAssertEqual(relaunched.visibleListeningJournalEntries.map(\.text), ["Great interview", "Yesterday note"])
    }

    func testInvalidEntriesAreRejectedWithErrors() {
        let model = makeModel()
        XCTAssertNil(model.addListeningJournalEntry(text: "   ", day: clock, trackID: nil))
        XCTAssertEqual(model.listeningJournalErrorText, ListeningJournalError.emptyText.message)
        XCTAssertNil(model.addListeningJournalEntry(text: String(repeating: "x", count: 2001), day: clock, trackID: nil))
        XCTAssertEqual(model.listeningJournalErrorText, ListeningJournalError.textTooLong.message)
        XCTAssertNil(model.addListeningJournalEntry(text: "Note", day: clock, trackID: UUID()))
        XCTAssertEqual(model.listeningJournalErrorText, ListeningJournalError.trackMissing.message)
        XCTAssertTrue(model.listeningJournal.isEmpty)
        XCTAssertTrue(store.loadListeningJournal().isEmpty)
    }

    func testEditingAndDeletingEntries() throws {
        let model = makeModel()
        let id = try XCTUnwrap(model.addListeningJournalEntry(text: "Draft", day: clock, trackID: nil))
        XCTAssertFalse(model.updateListeningJournalEntry(id: id, text: "", day: clock))
        XCTAssertEqual(model.listeningJournalErrorText, ListeningJournalError.emptyText.message)
        XCTAssertEqual(model.listeningJournalEntry(id: id)?.text, "Draft")

        XCTAssertTrue(model.updateListeningJournalEntry(id: id, text: "Final", day: day(-2)))
        XCTAssertEqual(model.listeningJournalEntry(id: id)?.text, "Final")
        XCTAssertEqual(model.listeningJournalEntry(id: id)?.dayKey, ListeningStatisticsLog.dayKey(for: day(-2)))
        XCTAssertNil(model.listeningJournalErrorText)
        XCTAssertFalse(model.updateListeningJournalEntry(id: UUID(), text: "x", day: clock))
        XCTAssertEqual(model.listeningJournalErrorText, ListeningJournalError.entryMissing.message)

        XCTAssertTrue(model.deleteListeningJournalEntry(id: id))
        XCTAssertFalse(model.deleteListeningJournalEntry(id: id))
        XCTAssertEqual(model.listeningJournalErrorText, ListeningJournalError.entryMissing.message)
        XCTAssertTrue(store.loadListeningJournal().isEmpty)
    }

    func testSearchTodayFilterAndUnlink() throws {
        let model = makeModel()
        let linked = try XCTUnwrap(model.addListeningJournalEntry(text: "Linked thought", day: clock, trackID: tech.id))
        XCTAssertNotNil(model.addListeningJournalEntry(text: "Older thought", day: day(-3), trackID: nil))

        model.listeningJournalSearchText = "tech"
        XCTAssertEqual(model.visibleListeningJournalEntries.map(\.text), ["Linked thought"])
        model.listeningJournalSearchText = "nothing"
        XCTAssertEqual(model.listeningJournalEmptyText, "No journal entries match the search")
        model.listeningJournalSearchText = ""
        model.listeningJournalShowsTodayOnly = true
        XCTAssertEqual(model.visibleListeningJournalEntries.map(\.text), ["Linked thought"])

        XCTAssertTrue(model.unlinkListeningJournalTrack(id: linked))
        XCTAssertNil(model.listeningJournalEntry(id: linked)?.trackID)
        XCTAssertFalse(model.unlinkListeningJournalTrack(id: linked))
        XCTAssertFalse(model.playListeningJournalTrack(id: linked))
        XCTAssertEqual(model.listeningJournalErrorText, ListeningJournalError.trackMissing.message)
    }

    func testPlayingLinkedTrackAndCopyingJournal() throws {
        let model = makeModel()
        let linked = try XCTUnwrap(model.addListeningJournalEntry(text: "Play me", day: clock, trackID: tech.id))
        XCTAssertTrue(model.playListeningJournalTrack(id: linked))
        XCTAssertEqual(model.currentTrack?.id, tech.id)

        let pasteboard = NSPasteboard(name: NSPasteboard.Name("journal-test-\(UUID().uuidString)"))
        XCTAssertTrue(model.copyListeningJournal(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), model.listeningJournalExportText)
        XCTAssertTrue(model.listeningJournalExportText.contains("Tech 1: Play me"))
        XCTAssertEqual(model.listeningJournalStatusText, "Copied journal")

        model.listeningJournalSearchText = "no match"
        XCTAssertFalse(model.copyListeningJournal(to: pasteboard))
        XCTAssertEqual(model.listeningJournalStatusText, "No journal entries to copy")
    }

    func testRemovedTracksAreUnlinkedWhenLibraryIsPruned() throws {
        let model = makeModel()
        let linked = try XCTUnwrap(model.addListeningJournalEntry(text: "About missing file", day: clock, trackID: daily.id))
        model.pruneMissingLibraryTracks()
        XCTAssertNil(model.listeningJournalEntry(id: linked)?.trackID)
        XCTAssertEqual(model.listeningJournal.count, 1)
        XCTAssertNil(store.loadListeningJournal().first?.trackID)
    }
}
