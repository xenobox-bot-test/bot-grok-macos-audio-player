import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class BookmarkToursTests: XCTestCase {
    private var directory: URL!
    private var daily: AudioTrack!
    private var tech: AudioTrack!
    private var weather: Bookmark!
    private var market: Bookmark!
    private var guest: Bookmark!
    private var orphan: Bookmark!
    private var player: PlayerViewModel!
    private var tours: BookmarkTourModel!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("bookmark-tours-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        daily = AudioTrack(url: directory.appendingPathComponent("daily.mp3"), title: "Daily", album: "Daily News", duration: 600, kind: .podcast)
        tech = AudioTrack(url: directory.appendingPathComponent("tech.mp3"), title: "Tech", album: "Tech Talk", duration: 900, kind: .podcast)
        weather = Bookmark(trackID: daily.id, title: "Weather", time: 65, note: "Bring umbrella")
        market = Bookmark(trackID: daily.id, title: "Market open", time: 120)
        guest = Bookmark(trackID: tech.id, title: "Guest", time: 3)
        orphan = Bookmark(trackID: UUID(), title: "Gone", time: 10)
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        player = PlayerViewModel(
            library: [daily, tech],
            controller: controller,
            bookmarks: [weather, market, guest, orphan],
            libraryStore: InMemoryLibraryStore(tracks: [daily, tech])
        )
        tours = player.bookmarkTours
        tours.attach(store())
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func store() -> MiniPlayerJSONFileStore<BookmarkTourState> {
        MiniPlayerJSONFileStore(fileURL: directory.appendingPathComponent("bookmark-tours.json"))
    }

    private func create(_ ids: [UUID]? = nil, name: String = "Morning review") throws -> UUID {
        try XCTUnwrap(
            tours.create(name: name, bookmarkIDs: ids ?? [weather.id, market.id, guest.id], player: player),
            tours.errorText ?? ""
        )
    }

    private func tour(_ id: UUID) throws -> BookmarkTour {
        try XCTUnwrap(tours.saved.tour(id))
    }

    func testCreatesReordersAndPersistsTourProgress() throws {
        let id = try create(name: "  Morning   review ")
        XCTAssertEqual(try tour(id).name, "Morning review")
        XCTAssertTrue(tours.update(id) { try $0.move(guest.id, by: -1) })
        XCTAssertEqual(try tour(id).items.map { $0.bookmarkID }, [weather.id, guest.id, market.id])

        XCTAssertTrue(tours.play(guest.id, in: id, player: player), tours.errorText ?? "")
        XCTAssertEqual(player.currentTrack?.id, tech.id)
        XCTAssertEqual(player.currentTime, 3, accuracy: 0.001)
        XCTAssertTrue(player.isPlaying)

        XCTAssertTrue(tours.update(id) { try $0.setReflection("  Listen again  ", for: guest.id, expected: "") })
        XCTAssertTrue(tours.update(id) { try $0.setStatus(.reviewed, for: guest.id) })
        XCTAssertEqual(try tour(id).currentBookmarkID, market.id)

        let reloaded = BookmarkTourModel()
        reloaded.attach(store())
        XCTAssertEqual(reloaded.saved, tours.saved)
        XCTAssertEqual(reloaded.saved.selectedTourID, id)
        XCTAssertEqual(try XCTUnwrap(reloaded.saved.tour(id)).reviewedCount, 1)

        XCTAssertTrue(reloaded.update(id) { $0.leadIn = 10 })
        XCTAssertTrue(reloaded.resume(id, player: player), reloaded.errorText ?? "")
        XCTAssertEqual(player.currentTrack?.id, daily.id)
        XCTAssertEqual(player.currentTime, 110, accuracy: 0.001)

        XCTAssertTrue(reloaded.play(guest.id, in: id, player: player))
        XCTAssertEqual(player.currentTime, 0, accuracy: 0.001)

        XCTAssertTrue(reloaded.update(id) { $0.restart() })
        let restarted = try XCTUnwrap(reloaded.saved.tour(id))
        XCTAssertEqual(restarted.pendingCount, 3)
        XCTAssertEqual(restarted.currentBookmarkID, weather.id)
        XCTAssertEqual(restarted.items[1].reflection, "Listen again")
    }

    func testResumeSkipsUnavailableStopsAndCleanupKeepsBookmarks() throws {
        let id = try create([orphan.id, weather.id, market.id])
        XCTAssertFalse(tours.play(orphan.id, in: id, player: player))
        XCTAssertEqual(tours.errorText, "The episode for this bookmark is no longer in the library")

        XCTAssertTrue(player.removeBookmark(id: weather.id))
        let stops = tours.stops(for: try tour(id), player: player)
        XCTAssertEqual(stops[1].problem, "This bookmark was deleted")
        XCTAssertEqual(stops[1].title, "Weather")

        XCTAssertTrue(tours.resume(id, player: player), tours.errorText ?? "")
        XCTAssertEqual(try tour(id).currentBookmarkID, market.id)
        XCTAssertTrue(tours.removeUnavailable(from: id, player: player))
        XCTAssertEqual(try tour(id).items.map { $0.bookmarkID }, [market.id])

        XCTAssertTrue(tours.update(id) { try $0.setStatus(.skipped, for: market.id) })
        XCTAssertTrue(try tour(id).isComplete)
        XCTAssertFalse(tours.resume(id, player: player))

        XCTAssertTrue(tours.add(bookmarkIDs: [guest.id], to: id, player: player))
        XCTAssertFalse(try tour(id).isComplete)
        XCTAssertTrue(tours.change(nil) { try $0.delete(id) })
        XCTAssertTrue(tours.saved.tours.isEmpty)
        XCTAssertNotNil(player.bookmarkStore.bookmark(id: market.id))
    }

    func testInvalidChangesLeaveSavedToursUnchanged() throws {
        let id = try create()
        let before = tours.saved
        XCTAssertNil(tours.create(name: "morning REVIEW", bookmarkIDs: [weather.id], player: player))
        XCTAssertNil(tours.create(name: "", bookmarkIDs: [weather.id], player: player))
        XCTAssertNil(tours.create(name: "Empty", bookmarkIDs: [], player: player))
        XCTAssertNil(tours.create(name: "Missing", bookmarkIDs: [UUID()], player: player))
        XCTAssertNil(tours.create(name: "Duplicate", bookmarkIDs: [weather.id, weather.id], player: player))
        XCTAssertFalse(tours.add(bookmarkIDs: [weather.id], to: id, player: player))
        XCTAssertFalse(tours.update(id) { try $0.move(weather.id, by: -1) })
        XCTAssertFalse(tours.update(id) { $0.leadIn = 31 })
        XCTAssertFalse(tours.update(id) {
            try $0.setReflection(String(repeating: "a", count: 1001), for: weather.id, expected: "")
        })
        XCTAssertFalse(tours.update(id) {
            try $0.setReflection("New", for: weather.id, expected: "Outdated")
        })
        XCTAssertEqual(tours.saved, before)
        XCTAssertEqual(try store().load(), before)
    }

    func testFailedWriteAndCorruptedFileRecovery() throws {
        let id = try create()
        let before = tours.saved
        let url = store().fileURL
        let data = try Data(contentsOf: url)
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)

        XCTAssertFalse(tours.play(guest.id, in: id, player: player))
        XCTAssertEqual(tours.saved, before)
        XCTAssertNotNil(tours.errorText)

        try FileManager.default.removeItem(at: url)
        try data.write(to: url)
        tours.reload()
        XCTAssertEqual(tours.saved, before)

        let corrupt = Data("not json".utf8)
        try corrupt.write(to: url)
        tours.reload()
        XCTAssertTrue(tours.loadFailed)
        XCTAssertNil(tours.create(name: "Blocked", bookmarkIDs: [weather.id], player: player))
        XCTAssertEqual(try Data(contentsOf: url), corrupt)

        XCTAssertTrue(tours.recover(), tours.errorText ?? "")
        XCTAssertFalse(tours.loadFailed)
        XCTAssertTrue(tours.saved.tours.isEmpty)
        let backups = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("bookmark-tours-unreadable-") }
        XCTAssertEqual(backups.count, 1)
        XCTAssertEqual(try Data(contentsOf: try XCTUnwrap(backups.first)), corrupt)
    }

    func testFilteringAndExportUseSavedFilterAndNoteChoice() throws {
        let id = try create()
        XCTAssertTrue(tours.update(id) { try $0.setReflection("Personal observation", for: weather.id, expected: "") })
        XCTAssertTrue(tours.update(id) { try $0.setStatus(.reviewed, for: weather.id) })
        XCTAssertTrue(tours.update(id) { $0.filter = .reviewed })
        tours.attach(store())
        XCTAssertEqual(try tour(id).filter, .reviewed)

        let output = directory.appendingPathComponent("tour.md")
        XCTAssertTrue(tours.export(id, to: output, search: "umbrella", includeNotes: true, player: player))
        let markdown = try String(contentsOf: output, encoding: .utf8)
        XCTAssertTrue(markdown.contains("Weather"))
        XCTAssertTrue(markdown.contains("Bring umbrella"))
        XCTAssertTrue(markdown.contains("Personal observation"))
        XCTAssertFalse(markdown.contains("Market open"))

        XCTAssertFalse(tours.export(id, to: output, search: "No match", includeNotes: true, player: player))
        XCTAssertEqual(try String(contentsOf: output, encoding: .utf8), markdown)
        XCTAssertFalse(tours.export(id, to: directory.appendingPathComponent("tour.txt"), search: "", includeNotes: true, player: player))

        XCTAssertTrue(tours.export(id, to: output, search: "", includeNotes: false, player: player))
        let hidden = try String(contentsOf: output, encoding: .utf8)
        XCTAssertFalse(hidden.contains("Bring umbrella"))
        XCTAssertFalse(hidden.contains("Personal observation"))

        let view = NSHostingView(rootView: BookmarkToursView(player: player, tours: tours, onClose: {}))
        view.frame = NSRect(x: 0, y: 0, width: 900, height: 700)
        view.layoutSubtreeIfNeeded()
    }

    func testRemovingCurrentStopChoosesFollowingStop() throws {
        let id = try create()
        XCTAssertTrue(tours.update(id) { try $0.remove([weather.id]) })
        XCTAssertEqual(try tour(id).currentBookmarkID, market.id)
        XCTAssertTrue(tours.update(id) { try $0.remove([market.id, guest.id]) })
        XCTAssertNil(try tour(id).currentBookmarkID)
        XCTAssertTrue(tours.add(bookmarkIDs: [guest.id], to: id, player: player))
        XCTAssertEqual(try tour(id).currentBookmarkID, guest.id)
    }
}
