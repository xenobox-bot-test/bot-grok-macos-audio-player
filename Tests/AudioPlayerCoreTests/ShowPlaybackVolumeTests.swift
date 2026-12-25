import XCTest
@testable import AudioPlayerCore

@MainActor
final class ShowPlaybackVolumeTests: XCTestCase {
    private func makeDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("show-volume-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func testNormalizingDropsInvalidEntriesAndKeepsLatestPerShow() {
        let entries = [
            ShowPlaybackVolume(showKey: "album:daily", showName: "Daily", volume: 0.4),
            ShowPlaybackVolume(showKey: "  ", showName: "Blank", volume: 0.5),
            ShowPlaybackVolume(showKey: "album:tech", showName: "", volume: 0.5),
            ShowPlaybackVolume(showKey: "album:daily", showName: "Daily News", volume: 0.8)
        ]
        let normalized = ShowPlaybackVolumeLog.normalized(entries)
        XCTAssertEqual(normalized.count, 1)
        XCTAssertEqual(normalized.first?.showName, "Daily News")
        XCTAssertEqual(normalized.first?.volume, 0.8)
    }

    func testVolumeIsClampedAndNonFiniteFallsBackToDefault() {
        XCTAssertEqual(ShowPlaybackVolume(showKey: "a", showName: "A", volume: 4).volume, 1)
        XCTAssertEqual(ShowPlaybackVolume(showKey: "a", showName: "A", volume: -2).volume, 0)
        XCTAssertEqual(ShowPlaybackVolume(showKey: "a", showName: "A", volume: .nan).volume, PlaybackVolume.default)
    }

    func testSettingReplacingAndRemoving() {
        var entries = ShowPlaybackVolumeLog.setting(0.3, showKey: "album:a", showName: "A", in: [])
        entries = ShowPlaybackVolumeLog.setting(0.6, showKey: "album:b", showName: "B", in: entries)
        entries = ShowPlaybackVolumeLog.setting(0.9, showKey: "album:a", showName: "A", in: entries)
        XCTAssertEqual(entries.map(\.showKey), ["album:b", "album:a"])
        XCTAssertEqual(ShowPlaybackVolumeLog.volume(forShowKey: "album:a", in: entries), 0.9)
        XCTAssertNil(ShowPlaybackVolumeLog.volume(forShowKey: "album:missing", in: entries))
        let removed = ShowPlaybackVolumeLog.removing(showKey: "album:b", in: entries)
        XCTAssertEqual(removed.map(\.showKey), ["album:a"])
    }

    func testSearchSortsByNameAndIgnoresCase() {
        let entries = [
            ShowPlaybackVolume(showKey: "album:z", showName: "zeta show", volume: 0.2),
            ShowPlaybackVolume(showKey: "album:a", showName: "Alpha", volume: 0.7),
            ShowPlaybackVolume(showKey: "album:b", showName: "Beta Daily", volume: 0.5)
        ]
        XCTAssertEqual(ShowPlaybackVolumeLog.matching(search: "", in: entries).map(\.showName), ["Alpha", "Beta Daily", "zeta show"])
        XCTAssertEqual(ShowPlaybackVolumeLog.matching(search: " daily ", in: entries).map(\.showName), ["Beta Daily"])
        XCTAssertTrue(ShowPlaybackVolumeLog.matching(search: "nothing", in: entries).isEmpty)
    }

    func testParsingPercentText() {
        XCTAssertEqual(ShowPlaybackVolumeLog.parsedPercent("45%"), 0.45)
        XCTAssertEqual(ShowPlaybackVolumeLog.parsedPercent(" 12,5 "), 0.125)
        XCTAssertEqual(ShowPlaybackVolumeLog.parsedPercent("0"), 0)
        XCTAssertEqual(ShowPlaybackVolumeLog.parsedPercent("100"), 1)
        XCTAssertNil(ShowPlaybackVolumeLog.parsedPercent("101"))
        XCTAssertNil(ShowPlaybackVolumeLog.parsedPercent("-1"))
        XCTAssertNil(ShowPlaybackVolumeLog.parsedPercent("loud"))
        XCTAssertNil(ShowPlaybackVolumeLog.parsedPercent(""))
        XCTAssertNil(ShowPlaybackVolumeLog.parsedPercent("nan"))
    }

    func testDecodingToleratesMissingAndWrongTypedFields() throws {
        let json = """
        [{"showKey":"album:a","showName":"A"},{"showName":"No key","volume":0.2},{"showKey":"album:c","showName":"C","volume":"loud"}]
        """
        let decoded = try JSONDecoder().decode([ShowPlaybackVolume].self, from: Data(json.utf8))
        XCTAssertEqual(decoded[0].volume, PlaybackVolume.default)
        XCTAssertEqual(decoded[2].volume, PlaybackVolume.default)
        XCTAssertEqual(ShowPlaybackVolumeLog.normalized(decoded).map(\.showKey), ["album:a", "album:c"])
    }

    func testFileStoreRoundTripKeepsOtherDataAndSkipsCorruptEntries() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("library.json")
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/a.mp3"), title: "A", album: "Show")
        let store = FileLibraryStore(fileURL: fileURL)
        store.saveLibrary([track])
        store.saveShowPlaybackVolumes([ShowPlaybackVolume(showKey: "album:show", showName: "Show", volume: 0.35)])

        let reloaded = FileLibraryStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.loadLibrary().map(\.id), [track.id])
        XCTAssertEqual(reloaded.loadShowPlaybackVolumes(), [ShowPlaybackVolume(showKey: "album:show", showName: "Show", volume: 0.35)])

        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fileURL)) as? [String: Any])
        object["showPlaybackVolumes"] = [
            ["showKey": "album:show", "showName": "Show", "volume": 0.35],
            "broken",
            ["showKey": "album:other", "showName": "Other", "volume": 0.6]
        ]
        try JSONSerialization.data(withJSONObject: object).write(to: fileURL)
        let recovered = FileLibraryStore(fileURL: fileURL)
        XCTAssertEqual(recovered.loadLibrary().map(\.id), [track.id])
        XCTAssertEqual(recovered.loadShowPlaybackVolumes().map(\.showKey), ["album:show", "album:other"])
    }

    func testOlderLibraryWithoutShowVolumesLoadsEmpty() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("library.json")
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/a.mp3"), title: "A")
        let store = FileLibraryStore(fileURL: fileURL)
        store.saveLibrary([track])
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fileURL)) as? [String: Any])
        object.removeValue(forKey: "showPlaybackVolumes")
        try JSONSerialization.data(withJSONObject: object).write(to: fileURL)
        XCTAssertEqual(FileLibraryStore(fileURL: fileURL).loadShowPlaybackVolumes(), [])
        XCTAssertEqual(FileLibraryStore(fileURL: fileURL).loadLibrary().count, 1)
    }

    func testInMemoryStoreNormalizesOnSave() {
        let store = InMemoryLibraryStore()
        store.saveShowPlaybackVolumes([
            ShowPlaybackVolume(showKey: "album:a", showName: "A", volume: 0.1),
            ShowPlaybackVolume(showKey: "album:a", showName: "A", volume: 0.2)
        ])
        XCTAssertEqual(store.loadShowPlaybackVolumes().map(\.volume), [0.2])
    }

    func testErrorMessages() {
        XCTAssertEqual(ShowPlaybackVolumeError.invalidVolume.message, "Volume must be a number between 0% and 100%")
        XCTAssertFalse(ShowPlaybackVolumeError.noCurrentShow.message.isEmpty)
        XCTAssertFalse(ShowPlaybackVolumeError.showNotRemembered.message.isEmpty)
    }
}
