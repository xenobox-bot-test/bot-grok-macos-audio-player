import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class BookmarkTourFollowUpsTests: XCTestCase {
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

    private func followUp(
        _ id: UUID,
        name: String = "Second listen",
        options: BookmarkTourFollowUpOptions = BookmarkTourFollowUpOptions(),
        play: Bool = false
    ) throws -> UUID? {
        let source = try tour(id)
        let plan = try XCTUnwrap(tours.followUpPlan(for: id, options: options, player: player))
        return tours.createFollowUp(
            from: source,
            name: name,
            options: options,
            expectedIDs: plan.selected.map { $0.id },
            playImmediately: play,
            player: player
        )
    }

    func testFollowUpCollectsPendingSkippedAndMarkedStopsAndPlays() throws {
        let id = try create([weather.id, market.id, guest.id, orphan.id])
        XCTAssertTrue(tours.update(id) {
            $0.leadIn = 10
            $0.filter = .reviewed
            try $0.setReflection("Check the forecast", for: weather.id, expected: "")
            try $0.setStatus(.reviewed, for: weather.id)
            try $0.setListenAgain(true, for: weather.id)
            try $0.setStatus(.skipped, for: market.id)
            try $0.setReflection("Guest details", for: guest.id, expected: "")
        })
        let original = try tour(id)
        let plan = try XCTUnwrap(tours.followUpPlan(for: id, options: BookmarkTourFollowUpOptions(), player: player))
        XCTAssertEqual(plan.selected.map { $0.id }, [weather.id, market.id, guest.id])
        XCTAssertEqual(plan.unavailable.map { $0.id }, [orphan.id])

        let nextID = try XCTUnwrap(try followUp(id, play: true), tours.errorText ?? "")
        let next = try tour(nextID)
        XCTAssertEqual(next.items.map { $0.bookmarkID }, [weather.id, market.id, guest.id])
        XCTAssertEqual(next.items.map { $0.status }, [.pending, .pending, .pending])
        XCTAssertEqual(next.items.map { $0.reflection }, ["Check the forecast", "", "Guest details"])
        XCTAssertTrue(next.items.allSatisfy { $0.listenAgain == nil })
        XCTAssertEqual(next.followUpOf, id)
        XCTAssertEqual(next.leadIn, 10)
        XCTAssertEqual(next.filter, .all)
        XCTAssertEqual(try tour(id), original)
        XCTAssertEqual(tours.saved.selectedTourID, nextID)
        XCTAssertEqual(player.currentTrack?.id, daily.id)
        XCTAssertEqual(player.currentTime, 55, accuracy: 0.001)
        XCTAssertTrue(player.isPlaying)

        let reloaded = BookmarkTourModel()
        reloaded.attach(store())
        XCTAssertEqual(reloaded.saved, tours.saved)
        XCTAssertTrue(reloaded.selectRelatedTour(id))
        XCTAssertEqual(reloaded.saved.selectedTourID, id)
        XCTAssertTrue(reloaded.selectRelatedTour(nextID))
        XCTAssertTrue(reloaded.update(nextID) { try $0.setStatus(.reviewed, for: weather.id) })
        XCTAssertTrue(reloaded.resume(nextID, player: player), reloaded.errorText ?? "")
        XCTAssertEqual(player.currentTime, 110, accuracy: 0.001)
        XCTAssertEqual(reloaded.saved.tour(id), original)
    }

    func testFollowUpChoicesControlSelectionOrderAndNotes() throws {
        let id = try create([market.id, guest.id, weather.id])
        XCTAssertTrue(tours.update(id) {
            try $0.setStatus(.skipped, for: guest.id)
            try $0.setStatus(.reviewed, for: weather.id)
            try $0.setListenAgain(true, for: weather.id)
            try $0.setReflection("Private note", for: market.id, expected: "")
        })

        var options = BookmarkTourFollowUpOptions()
        options.includeSkipped = false
        options.order = .episode
        options.copyNotes = false
        let grouped = try XCTUnwrap(tours.followUpPlan(for: id, options: options, player: player))
        XCTAssertEqual(grouped.selected.map { $0.id }, [weather.id, market.id])

        options.excluded = [weather.id]
        let nextID = try XCTUnwrap(try followUp(id, options: options))
        XCTAssertEqual(try tour(nextID).items.map { $0.id }, [market.id])
        XCTAssertEqual(try tour(nextID).items.first?.reflection, "")
        XCTAssertFalse(player.isPlaying)

        options = BookmarkTourFollowUpOptions()
        options.includePending = false
        options.includeListenAgain = false
        XCTAssertEqual(
            tours.followUpPlan(for: id, options: options, player: player)?.selected.map { $0.id },
            [guest.id]
        )

        XCTAssertTrue(tours.update(id) { try $0.setListenAgain(false, for: weather.id) })
        options.includeSkipped = false
        options.includeListenAgain = true
        let before = tours.saved
        XCTAssertNil(try followUp(id, name: "Nothing left", options: options))
        XCTAssertEqual(tours.errorText, "Choose at least one available stop for the follow-up tour")
        XCTAssertEqual(tours.saved, before)
    }

    func testStalePreviewAndInvalidNamesDoNotCreateFollowUp() throws {
        let id = try create()
        let source = try tour(id)
        let options = BookmarkTourFollowUpOptions()
        let expected = source.items.map { $0.id }

        XCTAssertNil(try followUp(id, name: "MORNING review"))
        XCTAssertNil(try followUp(id, name: "   "))
        XCTAssertNil(try followUp(id, name: String(repeating: "a", count: 81)))

        XCTAssertTrue(tours.update(id) { try $0.setStatus(.reviewed, for: weather.id) })
        var before = tours.saved
        XCTAssertNil(tours.createFollowUp(
            from: source, name: "Stale", options: options,
            expectedIDs: expected, playImmediately: true, player: player
        ))
        XCTAssertEqual(tours.errorText, "The original tour changed. Refresh the preview before creating the follow-up")
        XCTAssertEqual(tours.saved, before)
        XCTAssertFalse(player.isPlaying)

        let refreshed = try tour(id)
        XCTAssertTrue(player.removeBookmark(id: market.id))
        XCTAssertNil(tours.createFollowUp(
            from: refreshed, name: "Deleted bookmark", options: options,
            expectedIDs: [market.id, guest.id], playImmediately: true, player: player
        ))
        XCTAssertEqual(tours.errorText, "Some bookmarks changed or became unavailable. Refresh the preview before creating the follow-up")
        XCTAssertEqual(tours.saved, before)
        XCTAssertFalse(player.isPlaying)

        before = tours.saved
        XCTAssertFalse(tours.update(id) { $0.followUpOf = id })
        XCTAssertFalse(tours.update(id) { try $0.setListenAgain(true, for: UUID()) })
        XCTAssertEqual(tours.saved, before)

        XCTAssertTrue(tours.change(nil) { try $0.delete(id) })
        XCTAssertNil(tours.createFollowUp(
            from: refreshed, name: "Deleted tour", options: options,
            expectedIDs: [guest.id], playImmediately: false, player: player
        ))
        XCTAssertTrue(tours.saved.tours.isEmpty)
        XCTAssertFalse(tours.selectRelatedTour(id))
    }

    func testSuggestedNamesAndDeletingOriginalTour() throws {
        let longName = String(repeating: "a", count: 80)
        let id = try create(name: longName)
        let firstName = tours.saved.suggestedFollowUpName(for: try tour(id))
        XCTAssertEqual(firstName.count, 80)
        XCTAssertTrue(firstName.hasSuffix(" follow-up"))
        let first = try XCTUnwrap(try followUp(id, name: firstName))
        let secondName = tours.saved.suggestedFollowUpName(for: try tour(id))
        XCTAssertEqual(secondName.count, 80)
        XCTAssertTrue(secondName.hasSuffix(" follow-up 2"))

        XCTAssertTrue(tours.change(nil) { try $0.delete(id) })
        tours.reload()
        XCTAssertFalse(tours.loadFailed)
        XCTAssertEqual(try tour(first).items.count, 3)
        XCTAssertTrue(tours.resume(first, player: player), tours.errorText ?? "")

        let view = NSHostingView(rootView: BookmarkTourFollowUpView(
            player: player, tours: tours, source: try tour(first), onCreated: {}
        ))
        view.frame = NSRect(x: 0, y: 0, width: 720, height: 560)
        view.layoutSubtreeIfNeeded()
    }

    func testFollowUpSaveFailurePreservesStateAndDoesNotPlay() throws {
        let id = try create()
        let before = tours.saved
        let url = store().fileURL
        let data = try Data(contentsOf: url)
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)

        XCTAssertNil(try followUp(id, play: true))
        XCTAssertEqual(tours.saved, before)
        XCTAssertNotNil(tours.errorText)
        XCTAssertFalse(player.isPlaying)

        try FileManager.default.removeItem(at: url)
        try data.write(to: url)
        tours.reload()
        XCTAssertNotNil(try followUp(id))

        try Data("broken".utf8).write(to: url)
        tours.reload()
        XCTAssertTrue(tours.loadFailed)
        XCTAssertNil(try followUp(id, name: "Blocked", play: true))
        XCTAssertEqual(try Data(contentsOf: url), Data("broken".utf8))
    }

    func testLoadsToursSavedBeforeFollowUpsAndEnforcesTourLimit() throws {
        let id = try create()
        let data = try JSONEncoder().encode(tours.saved)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let savedTours = try XCTUnwrap(object["tours"] as? [[String: Any]])
        XCTAssertNil(savedTours[0]["followUpOf"])
        try data.write(to: store().fileURL)
        tours.reload()
        XCTAssertFalse(tours.loadFailed)
        XCTAssertNil(try tour(id).followUpOf)
        XCTAssertNil(try tour(id).items[0].listenAgain)

        XCTAssertTrue(tours.change(nil) { state in
            for index in 2...50 {
                try state.create(name: "Tour " + String(index), bookmarks: [weather], at: Date())
            }
        })
        let before = tours.saved
        XCTAssertNil(try followUp(id, play: true))
        XCTAssertEqual(tours.errorText, "You can save up to 50 bookmark tours")
        XCTAssertEqual(tours.saved, before)
        XCTAssertFalse(player.isPlaying)
    }
}
