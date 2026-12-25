import XCTest
@testable import AudioPlayerCore

@MainActor
final class AllBookmarksTests: XCTestCase {
    private let daily = AudioTrack(url: URL(fileURLWithPath: "/lib/daily.mp3"), title: "Daily 2", album: "Daily News", duration: 600, kind: .podcast)
    private let tech = AudioTrack(url: URL(fileURLWithPath: "/lib/tech.mp3"), title: "Alpha Tech", album: "Tech Talk", duration: 900, kind: .podcast)

    private func entries(_ bookmarks: [Bookmark]) -> [AllBookmarksEntry] {
        AllBookmarksLog.entries(bookmarks: bookmarks, tracks: [daily, tech]) { $0.title }
    }

    func testEntriesResolveTrackAndShowAndMarkMissingTracks() {
        let missingID = UUID()
        let list = entries([
            Bookmark(trackID: daily.id, title: "Intro", time: 30),
            Bookmark(trackID: tech.id, title: "Guest", time: 90, note: "Ask later"),
            Bookmark(trackID: missingID, title: "Gone", time: 5)
        ])
        XCTAssertEqual(list.count, 3)
        XCTAssertEqual(list[0].trackTitle, "Daily 2")
        XCTAssertEqual(list[0].showName, "Daily News")
        XCTAssertEqual(list[2].displayTrackTitle, "Missing track")
        XCTAssertFalse(list[2].isTrackAvailable)
        XCTAssertEqual(list[2].displayShowName, "No show")
    }

    func testShowOptionsCountBookmarksPerShowAndSortByName() {
        let options = AllBookmarksLog.showOptions(in: entries([
            Bookmark(trackID: tech.id, title: "A", time: 1),
            Bookmark(trackID: daily.id, title: "B", time: 2),
            Bookmark(trackID: daily.id, title: "C", time: 3),
            Bookmark(trackID: UUID(), title: "D", time: 4)
        ]))
        XCTAssertEqual(options.map(\.name), ["Daily News", "Tech Talk"])
        XCTAssertEqual(options.map(\.bookmarkCount), [2, 1])
    }

    func testFiltersBySearchShowAndNotes() {
        let list = entries([
            Bookmark(trackID: daily.id, title: "Market open", time: 10),
            Bookmark(trackID: daily.id, title: "Weather", time: 20, note: "Bring umbrella"),
            Bookmark(trackID: tech.id, title: "Sponsor", time: 30, note: "Skip")
        ])
        XCTAssertEqual(AllBookmarksLog.filtered(list, search: "UMBRELLA", showKey: nil, onlyWithNotes: false).map(\.bookmark.title), ["Weather"])
        XCTAssertEqual(AllBookmarksLog.filtered(list, search: "tech talk", showKey: nil, onlyWithNotes: false).map(\.bookmark.title), ["Sponsor"])
        XCTAssertEqual(AllBookmarksLog.filtered(list, search: "", showKey: nil, onlyWithNotes: true).count, 2)
        let dailyKey = list[0].showKey
        XCTAssertEqual(AllBookmarksLog.filtered(list, search: "", showKey: dailyKey, onlyWithNotes: true).map(\.bookmark.title), ["Weather"])
        XCTAssertTrue(AllBookmarksLog.filtered(list, search: "nothing here", showKey: nil, onlyWithNotes: false).isEmpty)
    }

    func testSortingOrders() {
        let list = entries([
            Bookmark(trackID: daily.id, title: "Zulu", time: 300),
            Bookmark(trackID: tech.id, title: "Alpha", time: 100),
            Bookmark(trackID: daily.id, title: "Mike", time: 50)
        ])
        XCTAssertEqual(AllBookmarksLog.sorted(list, by: .trackThenTime).map(\.bookmark.title), ["Alpha", "Mike", "Zulu"])
        XCTAssertEqual(AllBookmarksLog.sorted(list, by: .title).map(\.bookmark.title), ["Alpha", "Mike", "Zulu"])
        XCTAssertEqual(AllBookmarksLog.sorted(list, by: .timeInTrack).map(\.bookmark.title), ["Mike", "Alpha", "Zulu"])
        XCTAssertEqual(AllBookmarksLog.sorted(list, by: .showThenTrack).map(\.bookmark.title), ["Mike", "Zulu", "Alpha"])
    }

    func testSummaryAndMarkdownExport() {
        let list = AllBookmarksLog.sorted(entries([
            Bookmark(trackID: daily.id, title: "Weather", time: 65, note: "Bring\numbrella"),
            Bookmark(trackID: daily.id, title: "Market open", time: 3725),
            Bookmark(trackID: tech.id, title: "Guest", time: 0)
        ]), by: .trackThenTime)
        XCTAssertEqual(AllBookmarksLog.summaryText(shownCount: 3, totalCount: 3, trackCount: 2), "3 bookmarks in 2 tracks")
        XCTAssertEqual(AllBookmarksLog.summaryText(shownCount: 1, totalCount: 3, trackCount: 2), "Showing 1 of 3 bookmarks in 2 tracks")
        XCTAssertEqual(AllBookmarksLog.summaryText(shownCount: 1, totalCount: 1, trackCount: 1), "1 bookmark in 1 track")
        XCTAssertEqual(
            AllBookmarksLog.markdown(for: list),
            """
            # Bookmarks

            ## Alpha Tech (Tech Talk)
            - 0:00 Guest

            ## Daily 2 (Daily News)
            - 1:05 Weather: Bring umbrella
            - 1:02:05 Market open
            """
        )
        XCTAssertEqual(AllBookmarksLog.markdown(for: []), "")
        XCTAssertEqual(AllBookmarksLog.copiedStatusText(count: 1), "Copied 1 bookmark as Markdown")
        XCTAssertEqual(AllBookmarksLog.deletedStatusText(count: 4), "Deleted 4 bookmarks")
    }

    func testPreferencesFallBackWhenStoredValuesAreBroken() throws {
        let broken = try JSONDecoder().decode(AllBookmarksPreferences.self, from: Data("{\"sort\": \"sideways\", \"showsOnlyWithNotes\": \"yes\"}".utf8))
        XCTAssertEqual(broken, .standard)
        let saved = try JSONDecoder().decode(AllBookmarksPreferences.self, from: Data("{\"sort\": \"title\", \"showsOnlyWithNotes\": true}".utf8))
        XCTAssertEqual(saved, AllBookmarksPreferences(sort: .title, showsOnlyWithNotes: true))
    }

    func testStoresPersistBookmarkBrowserChoicesWithoutLosingWeeklyTarget() {
        let memory = InMemoryLibraryStore()
        memory.saveWeeklyListeningTargetPreferences(WeeklyListeningTargetPreferences(targetMinutes: 240))
        memory.saveAllBookmarksPreferences(AllBookmarksPreferences(sort: .showThenTrack, showsOnlyWithNotes: true))
        XCTAssertEqual(memory.loadAllBookmarksPreferences().sort, .showThenTrack)
        XCTAssertEqual(memory.loadWeeklyListeningTargetPreferences().targetMinutes, 240)

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("all-bookmarks-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = FileLibraryStore(fileURL: directory.appendingPathComponent("library.json"))
        XCTAssertEqual(file.loadAllBookmarksPreferences(), .standard)
        file.saveWeeklyListeningTargetPreferences(WeeklyListeningTargetPreferences(targetMinutes: 90))
        file.saveAllBookmarksPreferences(AllBookmarksPreferences(sort: .timeInTrack, showsOnlyWithNotes: true))
        let reloaded = FileLibraryStore(fileURL: directory.appendingPathComponent("library.json"))
        XCTAssertEqual(reloaded.loadAllBookmarksPreferences(), AllBookmarksPreferences(sort: .timeInTrack, showsOnlyWithNotes: true))
        XCTAssertEqual(reloaded.loadWeeklyListeningTargetPreferences().targetMinutes, 90)
    }
}
