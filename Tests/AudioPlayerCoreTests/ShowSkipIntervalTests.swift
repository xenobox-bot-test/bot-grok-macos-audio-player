import XCTest
@testable import AudioPlayerCore

@MainActor
final class ShowSkipIntervalTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("show-skip-interval-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    func testUnsupportedSecondsFallBackToDefaultInterval() {
        let entry = ShowSkipInterval(showKey: "album:a", showName: "A", backwardSeconds: 7, forwardSeconds: 30)
        XCTAssertEqual(entry.backwardSeconds, SkipInterval.defaultSeconds)
        XCTAssertEqual(entry.forwardSeconds, 30)
    }

    func testSettingReplacesEarlierEntryForTheSameShow() {
        let first = ShowSkipIntervalLog.setting(backwardSeconds: 30, forwardSeconds: 30, showKey: "album:a", showName: "A", in: [])
        let second = ShowSkipIntervalLog.setting(backwardSeconds: 10, forwardSeconds: 60, showKey: "album:a", showName: "A", in: first)
        XCTAssertEqual(second.count, 1)
        XCTAssertEqual(second.first?.backwardSeconds, 10)
        XCTAssertEqual(second.first?.forwardSeconds, 60)
    }

    func testSettingKeepsOtherShowsInOrder() {
        let entries = ShowSkipIntervalLog.setting(backwardSeconds: 5, forwardSeconds: 5, showKey: "album:b", showName: "B", in: [
            ShowSkipInterval(showKey: "album:a", showName: "A", backwardSeconds: 30, forwardSeconds: 30)
        ])
        XCTAssertEqual(entries.map(\.showName), ["A", "B"])
    }

    func testNormalizedDropsEntriesWithoutShowKeyOrName() {
        let entries = ShowSkipIntervalLog.normalized([
            ShowSkipInterval(showKey: " ", showName: "A", backwardSeconds: 30, forwardSeconds: 30),
            ShowSkipInterval(showKey: "album:b", showName: "", backwardSeconds: 30, forwardSeconds: 30),
            ShowSkipInterval(showKey: "album:c", showName: "C", backwardSeconds: 45, forwardSeconds: 45)
        ])
        XCTAssertEqual(entries.map(\.showName), ["C"])
    }

    func testRemovingDropsOnlyTheChosenShow() {
        let entries = [
            ShowSkipInterval(showKey: "album:a", showName: "A", backwardSeconds: 30, forwardSeconds: 30),
            ShowSkipInterval(showKey: "album:b", showName: "B", backwardSeconds: 5, forwardSeconds: 5)
        ]
        XCTAssertEqual(ShowSkipIntervalLog.removing(showKey: "album:a", in: entries).map(\.showName), ["B"])
    }

    func testDecodingEntryWithUnknownSecondsUsesDefaultInterval() throws {
        let data = Data(#"{"showKey":"album:a","showName":"A","backwardSeconds":7,"forwardSeconds":45}"#.utf8)
        let entry = try JSONDecoder().decode(ShowSkipInterval.self, from: data)
        XCTAssertEqual(entry.backwardSeconds, SkipInterval.defaultSeconds)
        XCTAssertEqual(entry.forwardSeconds, 45)
    }

    func testFileStoreRoundTripsShowSkipIntervals() {
        let url = directory.appendingPathComponent("library.json")
        let store = FileLibraryStore(fileURL: url)
        store.saveShowSkipIntervals([
            ShowSkipInterval(showKey: "album:daily tech", showName: "Daily Tech", backwardSeconds: 10, forwardSeconds: 30)
        ])
        let reloaded = FileLibraryStore(fileURL: url)
        XCTAssertEqual(reloaded.loadShowSkipIntervals(), [
            ShowSkipInterval(showKey: "album:daily tech", showName: "Daily Tech", backwardSeconds: 10, forwardSeconds: 30)
        ])
    }

    func testSavingShowSkipIntervalsKeepsShowSilenceSettings() {
        let url = directory.appendingPathComponent("library.json")
        let store = FileLibraryStore(fileURL: url)
        store.saveShowSilenceSettings([ShowSilenceSkipping(showKey: "album:a", showName: "A", isEnabled: true, thresholdDBFS: -50)])
        store.saveShowSkipIntervals([ShowSkipInterval(showKey: "album:a", showName: "A", backwardSeconds: 30, forwardSeconds: 60)])
        XCTAssertEqual(store.loadShowSilenceSettings().count, 1)
        XCTAssertEqual(store.loadShowSkipIntervals().first?.forwardSeconds, 60)
    }

    func testSavingLibraryKeepsShowSkipIntervals() {
        let url = directory.appendingPathComponent("library.json")
        let store = FileLibraryStore(fileURL: url)
        store.saveShowSkipIntervals([ShowSkipInterval(showKey: "album:a", showName: "A", backwardSeconds: 30, forwardSeconds: 60)])
        store.saveLibrary([])
        XCTAssertEqual(store.loadShowSkipIntervals().count, 1)
    }

    func testLibrarySavedBeforeShowSkipIntervalsLoadsWithNone() throws {
        let url = directory.appendingPathComponent("library.json")
        try Data(#"{"version":1,"tracks":[]}"#.utf8).write(to: url)
        XCTAssertEqual(FileLibraryStore(fileURL: url).loadShowSkipIntervals(), [])
    }

    func testInMemoryStoreNormalizesShowSkipIntervals() {
        let store = InMemoryLibraryStore()
        store.saveShowSkipIntervals([
            ShowSkipInterval(showKey: "album:a", showName: "A", backwardSeconds: 30, forwardSeconds: 30),
            ShowSkipInterval(showKey: "album:a", showName: "A", backwardSeconds: 5, forwardSeconds: 10)
        ])
        XCTAssertEqual(store.loadShowSkipIntervals().map(\.backwardSeconds), [5])
    }
}
