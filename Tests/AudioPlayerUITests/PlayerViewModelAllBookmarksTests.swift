import AppKit
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelAllBookmarksTests: XCTestCase {
    private var store: InMemoryLibraryStore!
    private var daily: AudioTrack!
    private var tech: AudioTrack!
    private var weather: Bookmark!
    private var market: Bookmark!
    private var guest: Bookmark!
    private var orphan: Bookmark!

    override func setUp() async throws {
        daily = AudioTrack(url: URL(fileURLWithPath: "/lib/daily.mp3"), title: "Daily 2", album: "Daily News", duration: 600, kind: .podcast)
        tech = AudioTrack(url: URL(fileURLWithPath: "/lib/tech.mp3"), title: "Alpha Tech", album: "Tech Talk", duration: 900, kind: .podcast)
        weather = Bookmark(trackID: daily.id, title: "Weather", time: 65, note: "Bring umbrella")
        market = Bookmark(trackID: daily.id, title: "Market open", time: 120)
        guest = Bookmark(trackID: tech.id, title: "Guest", time: 40)
        orphan = Bookmark(trackID: UUID(), title: "Gone", time: 10)
        store = InMemoryLibraryStore(tracks: [daily, tech])
    }

    private func makeModel(bookmarks: [Bookmark]? = nil) -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: StubAudioEngine())
        controller.analyzesSilenceOnLoad = false
        return PlayerViewModel(
            library: [daily, tech],
            controller: controller,
            bookmarks: bookmarks ?? [weather, market, guest, orphan],
            libraryStore: store
        )
    }

    func testBrowserListsSearchesFiltersAndSortsBookmarks() {
        let model = makeModel()
        XCTAssertEqual(model.allBookmarksButtonTitle, "All Bookmarks (4)")
        XCTAssertEqual(model.allBookmarksSummaryText, "4 bookmarks in 3 tracks")
        XCTAssertEqual(model.visibleAllBookmarksEntries.map(\.bookmark.title), ["Guest", "Weather", "Market open", "Gone"])

        model.allBookmarksSearchText = "umbrella"
        XCTAssertEqual(model.visibleAllBookmarksEntries.map(\.bookmark.title), ["Weather"])
        XCTAssertEqual(model.allBookmarksSummaryText, "Showing 1 of 4 bookmarks in 3 tracks")
        model.allBookmarksSearchText = "zzz"
        XCTAssertTrue(model.visibleAllBookmarksEntries.isEmpty)
        XCTAssertEqual(model.allBookmarksEmptyText, "No bookmarks match the search")
        model.allBookmarksSearchText = ""

        let techKey = model.allBookmarksShowOptions.first { $0.name == "Tech Talk" }?.key
        XCTAssertTrue(model.selectAllBookmarksShow(techKey))
        XCTAssertEqual(model.visibleAllBookmarksEntries.map(\.bookmark.title), ["Guest"])
        XCTAssertEqual(model.allBookmarksShowFilterTitle, "Tech Talk")
        XCTAssertFalse(model.selectAllBookmarksShow("not-a-show"))
        XCTAssertEqual(model.allBookmarksErrorText, AllBookmarksError.showMissing.message)
        XCTAssertTrue(model.selectAllBookmarksShow(nil))

        model.setAllBookmarksShowsOnlyWithNotes(true)
        XCTAssertEqual(model.visibleAllBookmarksEntries.map(\.bookmark.title), ["Weather"])
        XCTAssertTrue(store.loadAllBookmarksPreferences().showsOnlyWithNotes)

        XCTAssertTrue(model.setAllBookmarksSort(.timeInTrack))
        XCTAssertEqual(store.loadAllBookmarksPreferences().sort, .timeInTrack)
        XCTAssertTrue(model.clearAllBookmarksFilters())
        XCTAssertFalse(model.allBookmarksShowsOnlyWithNotes)
        XCTAssertEqual(model.visibleAllBookmarksEntries.map(\.bookmark.title), ["Gone", "Guest", "Weather", "Market open"])
        XCTAssertFalse(model.clearAllBookmarksFilters())

        let relaunched = makeModel()
        XCTAssertEqual(relaunched.allBookmarksSort, .timeInTrack)
    }

    func testEmptyLibraryOfBookmarksHasEmptyStates() {
        let model = makeModel(bookmarks: [])
        XCTAssertEqual(model.allBookmarksButtonTitle, "All Bookmarks")
        XCTAssertEqual(model.allBookmarksEmptyText, "No bookmarks yet. Add bookmarks while an episode plays to find them here")
        XCTAssertFalse(model.canCopyVisibleAllBookmarks)
        XCTAssertFalse(model.requestDeleteVisibleAllBookmarks())
        XCTAssertEqual(model.allBookmarksErrorText, AllBookmarksError.nothingToDelete.message)
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("all-bookmarks-empty-\(UUID().uuidString)"))
        XCTAssertFalse(model.copyVisibleAllBookmarksAsMarkdown(to: pasteboard))
        XCTAssertEqual(model.allBookmarksErrorText, AllBookmarksError.nothingToCopy.message)
    }

    func testPlayingBookmarkLoadsItsTrackAndSeeks() {
        let model = makeModel()
        XCTAssertTrue(model.playAllBookmarksEntry(id: guest.id))
        XCTAssertEqual(model.currentTrack?.id, tech.id)
        XCTAssertEqual(model.currentTime, 40, accuracy: 0.001)
        XCTAssertEqual(model.allBookmarksStatusText, "Playing Alpha Tech from 0:40")

        XCTAssertTrue(model.playAllBookmarksEntry(id: weather.id))
        XCTAssertEqual(model.currentTrack?.id, daily.id)
        XCTAssertEqual(model.currentTime, 65, accuracy: 0.001)

        XCTAssertFalse(model.playAllBookmarksEntry(id: orphan.id))
        XCTAssertEqual(model.allBookmarksErrorText, AllBookmarksError.trackMissing.message)
        XCTAssertFalse(model.playAllBookmarksEntry(id: UUID()))
        XCTAssertEqual(model.allBookmarksErrorText, AllBookmarksError.bookmarkMissing.message)
    }

    func testDeletingOneAndShownBookmarks() {
        let model = makeModel()
        XCTAssertTrue(model.deleteAllBookmarksEntry(id: market.id))
        XCTAssertEqual(model.allBookmarksStatusText, "Deleted Market open")
        XCTAssertFalse(model.deleteAllBookmarksEntry(id: market.id))
        XCTAssertEqual(model.allBookmarksErrorText, AllBookmarksError.bookmarkMissing.message)

        model.allBookmarksSearchText = "guest"
        XCTAssertEqual(model.deleteVisibleAllBookmarksTitle, "Delete 1 Shown Bookmark")
        XCTAssertTrue(model.requestDeleteVisibleAllBookmarks())
        XCTAssertTrue(model.isAllBookmarksDeleteConfirmationPresented)
        XCTAssertEqual(model.confirmDeleteVisibleAllBookmarks(), 1)
        XCTAssertFalse(model.isAllBookmarksDeleteConfirmationPresented)
        XCTAssertEqual(model.allBookmarksStatusText, "Deleted 1 bookmark")

        model.allBookmarksSearchText = ""
        XCTAssertEqual(model.deleteVisibleAllBookmarksTitle, "Delete All Bookmarks")
        XCTAssertEqual(model.confirmDeleteVisibleAllBookmarks(), 2)
        XCTAssertTrue(model.bookmarkStore.bookmarks.isEmpty)
        XCTAssertEqual(model.confirmDeleteVisibleAllBookmarks(), 0)
    }

    func testCopyingVisibleBookmarksWritesMarkdown() {
        let model = makeModel(bookmarks: [weather, guest])
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("all-bookmarks-\(UUID().uuidString)"))
        XCTAssertTrue(model.copyVisibleAllBookmarksAsMarkdown(to: pasteboard))
        XCTAssertEqual(pasteboard.string(forType: .string), model.allBookmarksMarkdownText)
        XCTAssertTrue(model.allBookmarksMarkdownText.contains("## Daily 2 (Daily News)"))
        XCTAssertTrue(model.allBookmarksMarkdownText.contains("- 1:05 Weather: Bring umbrella"))
        XCTAssertEqual(model.allBookmarksStatusText, "Copied 2 bookmarks as Markdown")

        model.presentAllBookmarks()
        XCTAssertTrue(model.isAllBookmarksPresented)
        XCTAssertNil(model.allBookmarksStatusText)
        model.closeAllBookmarks()
        XCTAssertFalse(model.isAllBookmarksPresented)
    }
}
