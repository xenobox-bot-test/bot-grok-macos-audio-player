import XCTest
@testable import AudioPlayerCore

@MainActor
final class ShowSilenceSkippingTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("show-silence-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testSettingReplacesEarlierEntryForTheSameShow() {
        var entries = ShowSilenceSkippingLog.setting(true, thresholdDBFS: -40, showKey: "album:daily tech", showName: "Daily Tech", in: [])
        entries = ShowSilenceSkippingLog.setting(false, thresholdDBFS: -30, showKey: "album:daily tech", showName: "Daily Tech", in: entries)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries.first?.isEnabled, false)
        XCTAssertEqual(entries.first?.thresholdDBFS, -30)
    }

    func testSettingKeepsOtherShowsInOrder() {
        var entries = ShowSilenceSkippingLog.setting(true, thresholdDBFS: -40, showKey: "album:a", showName: "A", in: [])
        entries = ShowSilenceSkippingLog.setting(false, thresholdDBFS: -35, showKey: "album:b", showName: "B", in: entries)
        entries = ShowSilenceSkippingLog.setting(false, thresholdDBFS: -50, showKey: "album:a", showName: "A", in: entries)
        XCTAssertEqual(entries.map(\.showKey), ["album:b", "album:a"])
    }

    func testNormalizedDropsEntriesWithoutShowKeyOrName() {
        let entries = ShowSilenceSkippingLog.normalized([
            ShowSilenceSkipping(showKey: " ", showName: "A", isEnabled: true, thresholdDBFS: -40),
            ShowSilenceSkipping(showKey: "album:b", showName: "", isEnabled: true, thresholdDBFS: -40),
            ShowSilenceSkipping(showKey: "album:c", showName: "C", isEnabled: true, thresholdDBFS: -40)
        ])
        XCTAssertEqual(entries.map(\.showKey), ["album:c"])
    }

    func testRemovingDropsOnlyTheChosenShow() {
        var entries = ShowSilenceSkippingLog.setting(true, thresholdDBFS: -40, showKey: "album:a", showName: "A", in: [])
        entries = ShowSilenceSkippingLog.setting(true, thresholdDBFS: -40, showKey: "album:b", showName: "B", in: entries)
        XCTAssertEqual(ShowSilenceSkippingLog.removing(showKey: "album:a", in: entries).map(\.showKey), ["album:b"])
    }

    func testThresholdIsClampedToZeroAndNonFiniteFallsBackToDefault() {
        XCTAssertEqual(ShowSilenceSkipping(showKey: "k", showName: "K", isEnabled: true, thresholdDBFS: 5).thresholdDBFS, 0)
        XCTAssertEqual(ShowSilenceSkipping(showKey: "k", showName: "K", isEnabled: true, thresholdDBFS: .nan).thresholdDBFS, -40)
    }

    func testDecodingEntryWithoutThresholdUsesDefaultThreshold() throws {
        let data = Data(#"{"showKey":"album:a","showName":"A","isEnabled":true}"#.utf8)
        let entry = try JSONDecoder().decode(ShowSilenceSkipping.self, from: data)
        XCTAssertTrue(entry.isEnabled)
        XCTAssertEqual(entry.thresholdDBFS, -40)
    }

    func testFileStoreRoundTripsShowSilenceSettings() {
        let url = directory.appendingPathComponent("library.json")
        let store = FileLibraryStore(fileURL: url)
        store.saveShowSilenceSettings([
            ShowSilenceSkipping(showKey: "album:daily tech", showName: "Daily Tech", isEnabled: true, thresholdDBFS: -50)
        ])
        let reloaded = FileLibraryStore(fileURL: url)
        XCTAssertEqual(reloaded.loadShowSilenceSettings(), [
            ShowSilenceSkipping(showKey: "album:daily tech", showName: "Daily Tech", isEnabled: true, thresholdDBFS: -50)
        ])
    }

    func testSavingShowSilenceSettingsKeepsShowSpeeds() {
        let url = directory.appendingPathComponent("library.json")
        let store = FileLibraryStore(fileURL: url)
        store.saveShowPlaybackSpeeds([ShowPlaybackSpeed(showKey: "album:a", showName: "A", rate: 1.5)])
        store.saveShowSilenceSettings([ShowSilenceSkipping(showKey: "album:a", showName: "A", isEnabled: false, thresholdDBFS: -40)])
        XCTAssertEqual(store.loadShowPlaybackSpeeds().map(\.rate), [1.5])
        XCTAssertEqual(store.loadShowSilenceSettings().count, 1)
    }

    func testLibrarySavedBeforeShowSilenceSettingsLoadsWithNone() throws {
        let url = directory.appendingPathComponent("library.json")
        try Data(#"{"version":1,"tracks":[]}"#.utf8).write(to: url)
        XCTAssertEqual(FileLibraryStore(fileURL: url).loadShowSilenceSettings(), [])
    }

    func testInMemoryStoreNormalizesShowSilenceSettings() {
        let store = InMemoryLibraryStore()
        store.saveShowSilenceSettings([
            ShowSilenceSkipping(showKey: "album:a", showName: "A", isEnabled: true, thresholdDBFS: -40),
            ShowSilenceSkipping(showKey: "album:a", showName: "A", isEnabled: false, thresholdDBFS: -30)
        ])
        XCTAssertEqual(store.loadShowSilenceSettings().map(\.isEnabled), [false])
    }
}
