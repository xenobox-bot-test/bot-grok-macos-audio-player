import XCTest
@testable import AudioPlayerCore

@MainActor
final class MenuBarPlayerTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("menu-bar-core-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testShortTitleIsKeptWhole() {
        XCTAssertEqual(MenuBarPlayerText.shortened("Daily News"), "Daily News")
        XCTAssertEqual(MenuBarPlayerText.shortened("  Daily News  "), "Daily News")
    }

    func testLongTitleIsCutWithEllipsisWithinLimit() {
        let title = "Episode 412: A Very Long Podcast Episode Title"
        let shortened = MenuBarPlayerText.shortened(title)
        XCTAssertEqual(shortened.count, MenuBarPlayerText.maximumMenuBarTitleLength)
        XCTAssertTrue(shortened.hasSuffix("…"))
        XCTAssertTrue(title.hasPrefix(String(shortened.dropLast())))
    }

    func testCutDoesNotLeaveTrailingSpaceBeforeEllipsis() {
        XCTAssertEqual(MenuBarPlayerText.shortened("Morning Show Extra", limit: 9), "Morning…")
    }

    func testTitleLimitOfOneOrLessKeepsTitle() {
        XCTAssertEqual(MenuBarPlayerText.shortened("Morning", limit: 1), "Morning")
    }

    func testMenuBarTitleOnlyAppearsWhenEnabledAndTrackExists() {
        XCTAssertNil(MenuBarPlayerText.menuBarTitle(trackTitle: "Episode", showsTitle: false))
        XCTAssertNil(MenuBarPlayerText.menuBarTitle(trackTitle: nil, showsTitle: true))
        XCTAssertNil(MenuBarPlayerText.menuBarTitle(trackTitle: "   ", showsTitle: true))
        XCTAssertEqual(MenuBarPlayerText.menuBarTitle(trackTitle: "Episode", showsTitle: true), "Episode")
    }

    func testSymbolReflectsPlaybackState() {
        XCTAssertEqual(MenuBarPlayerText.symbolName(hasTrack: false, isPlaying: false), "waveform")
        XCTAssertEqual(MenuBarPlayerText.symbolName(hasTrack: false, isPlaying: true), "waveform")
        XCTAssertEqual(MenuBarPlayerText.symbolName(hasTrack: true, isPlaying: true), "play.circle.fill")
        XCTAssertEqual(MenuBarPlayerText.symbolName(hasTrack: true, isPlaying: false), "pause.circle")
    }

    func testProgressIsClampedAndZeroWithoutDuration() {
        XCTAssertEqual(MenuBarPlayerText.progress(currentTime: 30, duration: 120), 0.25)
        XCTAssertEqual(MenuBarPlayerText.progress(currentTime: 200, duration: 120), 1)
        XCTAssertEqual(MenuBarPlayerText.progress(currentTime: -5, duration: 120), 0)
        XCTAssertEqual(MenuBarPlayerText.progress(currentTime: 30, duration: 0), 0)
        XCTAssertEqual(MenuBarPlayerText.progress(currentTime: .nan, duration: 120), 0)
    }

    func testRemainingTimeAccountsForPlaybackSpeed() {
        XCTAssertEqual(MenuBarPlayerText.remaining(currentTime: 100, duration: 400, rate: 1), 300)
        XCTAssertEqual(MenuBarPlayerText.remaining(currentTime: 100, duration: 400, rate: 2), 150)
        XCTAssertEqual(MenuBarPlayerText.remaining(currentTime: 100, duration: 400, rate: 0.5), 600)
        XCTAssertEqual(MenuBarPlayerText.remaining(currentTime: 500, duration: 400, rate: 1), 0)
        XCTAssertEqual(MenuBarPlayerText.remaining(currentTime: 10, duration: 0, rate: 1), 0)
        XCTAssertEqual(MenuBarPlayerText.remaining(currentTime: 100, duration: 400, rate: 0), 300)
    }

    func testTimeSummaryShowsElapsedAndRemainingAtSpeed() {
        XCTAssertEqual(MenuBarPlayerText.timeSummary(currentTime: 65, duration: 3725, rate: 1), "1:05 · -1:01:00")
        XCTAssertEqual(MenuBarPlayerText.timeSummary(currentTime: 65, duration: 3725, rate: 2), "1:05 · -30:30")
        XCTAssertEqual(MenuBarPlayerText.timeSummary(currentTime: 0, duration: 0, rate: 1), "0:00 · -0:00")
    }

    func testUpNextHeaderAndHiddenCountText() {
        XCTAssertEqual(MenuBarPlayerText.upNextHeader(count: 0), "Nothing up next")
        XCTAssertEqual(MenuBarPlayerText.upNextHeader(count: 1), "Up Next · 1 track")
        XCTAssertEqual(MenuBarPlayerText.upNextHeader(count: 7), "Up Next · 7 tracks")
        XCTAssertNil(MenuBarPlayerText.hiddenUpNextText(count: 5, shown: 5))
        XCTAssertEqual(MenuBarPlayerText.hiddenUpNextText(count: 6, shown: 5), "1 more in the queue")
        XCTAssertEqual(MenuBarPlayerText.hiddenUpNextText(count: 9, shown: 5), "4 more in the queue")
    }

    func testPreferencesDefaultToVisiblePlayerWithoutTitle() {
        let preferences = MenuBarPlayerPreferences()
        XCTAssertTrue(preferences.showsMenuBarPlayer)
        XCTAssertFalse(preferences.showsTitleInMenuBar)
        XCTAssertTrue(preferences.showsUpNext)
    }

    func testPreferencesDecodeMissingAndBrokenFieldsAsDefaults() throws {
        let partial = try JSONDecoder().decode(MenuBarPlayerPreferences.self, from: Data(#"{"showsMenuBarPlayer":false}"#.utf8))
        XCTAssertFalse(partial.showsMenuBarPlayer)
        XCTAssertFalse(partial.showsTitleInMenuBar)
        XCTAssertTrue(partial.showsUpNext)
        let broken = try JSONDecoder().decode(MenuBarPlayerPreferences.self, from: Data(#"{"showsUpNext":"yes","showsTitleInMenuBar":true}"#.utf8))
        XCTAssertTrue(broken.showsMenuBarPlayer)
        XCTAssertTrue(broken.showsTitleInMenuBar)
        XCTAssertTrue(broken.showsUpNext)
    }

    func testFileStoreRoundTripsPreferencesAndCreatesFolder() {
        let url = directory.appendingPathComponent("nested/menu-bar-player-preferences.json")
        let store = FileMenuBarPlayerPreferencesStore(fileURL: url)
        XCTAssertEqual(store.loadMenuBarPlayerPreferences(), MenuBarPlayerPreferences())
        let saved = MenuBarPlayerPreferences(showsMenuBarPlayer: false, showsTitleInMenuBar: true, showsUpNext: false)
        store.saveMenuBarPlayerPreferences(saved)
        XCTAssertEqual(FileMenuBarPlayerPreferencesStore(fileURL: url).loadMenuBarPlayerPreferences(), saved)
    }

    func testFileStoreFallsBackToDefaultsForUnreadableFile() throws {
        let url = directory.appendingPathComponent("menu-bar-player-preferences.json")
        try Data("not json".utf8).write(to: url)
        XCTAssertEqual(FileMenuBarPlayerPreferencesStore(fileURL: url).loadMenuBarPlayerPreferences(), MenuBarPlayerPreferences())
    }

    func testInMemoryStoreCountsSaves() {
        let store = InMemoryMenuBarPlayerPreferencesStore()
        store.saveMenuBarPlayerPreferences(MenuBarPlayerPreferences(showsTitleInMenuBar: true))
        XCTAssertTrue(store.loadMenuBarPlayerPreferences().showsTitleInMenuBar)
        XCTAssertEqual(store.saveCount, 1)
    }
}
