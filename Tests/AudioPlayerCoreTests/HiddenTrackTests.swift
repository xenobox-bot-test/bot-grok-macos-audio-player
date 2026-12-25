import XCTest
@testable import AudioPlayerCore

@MainActor
final class HiddenTrackTests: XCTestCase {
    private func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("hidden-track-core-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func track(_ title: String, album: String? = nil, artist: String? = nil) -> AudioTrack {
        AudioTrack(url: URL(fileURLWithPath: "/lib/\(title).mp3"), title: title, artist: artist, album: album, duration: 60)
    }

    func testHidingAndUnhidingKeepsOneRecordPerTrack() {
        let a = UUID()
        let b = UUID()
        let first = HiddenTrackLog.hiding([a, b, a], at: Date(timeIntervalSince1970: 10), in: [])
        XCTAssertEqual(first.map(\.trackID), [a, b])
        let again = HiddenTrackLog.hiding([a], at: Date(timeIntervalSince1970: 99), in: first)
        XCTAssertEqual(again, first)
        XCTAssertTrue(HiddenTrackLog.contains(b, in: again))
        XCTAssertEqual(HiddenTrackLog.ids(again), [a, b])
        XCTAssertEqual(HiddenTrackLog.unhiding([a], in: again).map(\.trackID), [b])
        XCTAssertEqual(HiddenTrackLog.normalized([HiddenTrackRecord(trackID: a), HiddenTrackRecord(trackID: a)]).count, 1)
        XCTAssertEqual(HiddenTrackLog.keeping(trackIDs: [b], in: again).map(\.trackID), [b])
    }

    func testSortingHiddenTracks() {
        let alpha = track("alpha", album: "Zeta Show")
        let beta = track("Beta", artist: "Artist B")
        let gamma = track("Gamma", album: "Alpha Show")
        let records = [
            HiddenTrackRecord(trackID: alpha.id, hiddenAt: Date(timeIntervalSince1970: 10)),
            HiddenTrackRecord(trackID: beta.id, hiddenAt: Date(timeIntervalSince1970: 30)),
            HiddenTrackRecord(trackID: gamma.id, hiddenAt: Date(timeIntervalSince1970: 20))
        ]
        let tracks = [alpha, beta, gamma]
        XCTAssertEqual(HiddenTrackLog.sorted(tracks, by: .recentlyHidden, records: records).map(\.title), ["Beta", "Gamma", "alpha"])
        XCTAssertEqual(HiddenTrackLog.sorted(tracks, by: .title, records: records).map(\.title), ["alpha", "Beta", "Gamma"])
        XCTAssertEqual(HiddenTrackLog.sorted(tracks, by: .show, records: records).map(\.title), ["Gamma", "Beta", "alpha"])
        XCTAssertEqual(HiddenTrackLog.showName(beta), "Artist B")
        XCTAssertEqual(HiddenTrackLog.showName(track("Solo")), "")
    }

    func testStatusTextsUseSingularAndPlural() {
        XCTAssertEqual(HiddenTrackLog.hiddenStatusText(count: 1), "Hid 1 track")
        XCTAssertEqual(HiddenTrackLog.hiddenStatusText(count: 3), "Hid 3 tracks")
        XCTAssertEqual(HiddenTrackLog.unhiddenStatusText(count: 1), "Unhid 1 track")
        XCTAssertEqual(HiddenTrackLog.unhiddenStatusText(count: 0), "Unhid 0 tracks")
        XCTAssertEqual(HiddenTrackSortOrder.allCases.map(\.title), ["Recently Hidden", "Title", "Show or Artist"])
    }

    func testHiddenTracksRoundTripThroughFileStore() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        let store = FileLibraryStore(fileURL: url)
        let a = track("A")
        let b = track("B")
        let records = [
            HiddenTrackRecord(trackID: a.id, hiddenAt: Date(timeIntervalSince1970: 5)),
            HiddenTrackRecord(trackID: b.id, hiddenAt: Date(timeIntervalSince1970: 6))
        ]
        store.saveLibrary([a, b])
        store.saveHiddenTracks(records)
        let reloaded = FileLibraryStore(fileURL: url)
        XCTAssertEqual(reloaded.loadHiddenTracks(), records)
        XCTAssertEqual(reloaded.loadLibrary().count, 2)
        reloaded.saveLibrary([a, b])
        XCTAssertEqual(reloaded.loadHiddenTracks(), records)

        let memory = InMemoryLibraryStore(hiddenTracks: records + [HiddenTrackRecord(trackID: a.id)])
        XCTAssertEqual(memory.loadHiddenTracks(), records)
        memory.saveHiddenTracks([records[1]])
        XCTAssertEqual(memory.loadHiddenTracks(), [records[1]])
    }

    func testOlderAndCorruptHiddenTrackDataLoadsSafely() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        let a = track("A")
        try JSONEncoder().encode([StoredTrack(a)]).write(to: url)
        XCTAssertTrue(FileLibraryStore(fileURL: url).loadHiddenTracks().isEmpty)

        let clip = AudioClip(trackID: a.id, title: "Clip", start: 0, end: 10, createdAt: Date(timeIntervalSince1970: 1))
        let snapshot = LibrarySnapshot(tracks: [a], audioClips: [clip])
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot)) as? [String: Any])
        object.removeValue(forKey: "hiddenTracks")
        try JSONSerialization.data(withJSONObject: object).write(to: url)
        let older = FileLibraryStore(fileURL: url)
        XCTAssertTrue(older.loadHiddenTracks().isEmpty)
        XCTAssertEqual(older.loadAudioClips().map(\.title), ["Clip"])

        let corrupt: [String: Any] = [
            "version": 1,
            "tracks": [],
            "hiddenTracks": [
                ["trackID": a.id.uuidString, "hiddenAt": 100],
                ["trackID": "bad"],
                "text",
                ["trackID": a.id.uuidString],
                ["hiddenAt": 5],
                ["trackID": UUID().uuidString, "hiddenAt": "bad"]
            ]
        ]
        try JSONSerialization.data(withJSONObject: corrupt).write(to: url)
        let loaded = FileLibraryStore(fileURL: url).loadHiddenTracks()
        XCTAssertEqual(loaded.count, 2)
        XCTAssertEqual(loaded[0].trackID, a.id)
        XCTAssertEqual(loaded[1].hiddenAt, Date(timeIntervalSince1970: 0))

        let wrongType: [String: Any] = ["version": 1, "tracks": [], "hiddenTracks": 7]
        try JSONSerialization.data(withJSONObject: wrongType).write(to: url)
        XCTAssertTrue(FileLibraryStore(fileURL: url).loadHiddenTracks().isEmpty)
    }
}
