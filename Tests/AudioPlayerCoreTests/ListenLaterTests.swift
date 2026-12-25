import XCTest
@testable import AudioPlayerCore

@MainActor
final class ListenLaterTests: XCTestCase {
    private func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("listen-later-core-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func track(_ title: String, duration: TimeInterval = 60) -> AudioTrack {
        AudioTrack(url: URL(fileURLWithPath: "/lib/\(title).mp3"), title: title, duration: duration)
    }

    func testAddingRemovingAndKeepingEntries() {
        let a = UUID()
        let b = UUID()
        let c = UUID()
        let first = ListenLaterLog.adding([a, b, a], at: Date(timeIntervalSince1970: 10), to: [])
        XCTAssertEqual(first.map(\.trackID), [a, b])
        XCTAssertEqual(ListenLaterLog.adding([b, c], at: Date(timeIntervalSince1970: 20), to: first).map(\.trackID), [a, b, c])
        XCTAssertTrue(ListenLaterLog.contains(b, in: first))
        XCTAssertFalse(ListenLaterLog.contains(c, in: first))
        XCTAssertEqual(ListenLaterLog.removing([a], from: first).map(\.trackID), [b])
        XCTAssertEqual(ListenLaterLog.keeping(trackIDs: [a, c], in: first).map(\.trackID), [a])
        XCTAssertEqual(ListenLaterLog.normalized([ListenLaterEntry(trackID: b), ListenLaterEntry(trackID: b)]).count, 1)
        let many = (0..<(ListenLaterLog.maximumCount + 5)).map { _ in UUID() }
        XCTAssertEqual(ListenLaterLog.adding(many, at: Date(), to: []).count, ListenLaterLog.maximumCount)
    }

    func testMovingEntriesWithinTheList() {
        let ids = (0..<4).map { _ in UUID() }
        let entries = ids.map { ListenLaterEntry(trackID: $0) }
        XCTAssertEqual(ListenLaterLog.moving(ids[2], .up, in: entries).map(\.trackID), [ids[0], ids[2], ids[1], ids[3]])
        XCTAssertEqual(ListenLaterLog.moving(ids[1], .down, in: entries).map(\.trackID), [ids[0], ids[2], ids[1], ids[3]])
        XCTAssertEqual(ListenLaterLog.moving(ids[3], .top, in: entries).map(\.trackID), [ids[3], ids[0], ids[1], ids[2]])
        XCTAssertEqual(ListenLaterLog.moving(ids[0], .bottom, in: entries).map(\.trackID), [ids[1], ids[2], ids[3], ids[0]])
        XCTAssertFalse(ListenLaterLog.canMove(ids[0], .up, in: entries))
        XCTAssertFalse(ListenLaterLog.canMove(ids[3], .bottom, in: entries))
        XCTAssertFalse(ListenLaterLog.canMove(UUID(), .top, in: entries))
        XCTAssertEqual(ListenLaterLog.moving(ids[0], .top, in: entries), entries)
        XCTAssertEqual(ListenLaterLog.moving(fromOffsets: IndexSet(integer: 0), toOffset: 3, in: entries).map(\.trackID), [ids[1], ids[2], ids[0], ids[3]])
        XCTAssertEqual(ListenLaterLog.moving(fromOffsets: IndexSet(integer: 3), toOffset: 0, in: entries).map(\.trackID), [ids[3], ids[0], ids[1], ids[2]])
        XCTAssertEqual(ListenLaterLog.moving(fromOffsets: IndexSet(integer: 9), toOffset: 0, in: entries), entries)
    }

    func testTracksFollowListOrderAndSkipMissingTracks() {
        let a = track("A")
        let b = track("B")
        let missing = UUID()
        let entries = [ListenLaterEntry(trackID: b.id), ListenLaterEntry(trackID: missing), ListenLaterEntry(trackID: a.id)]
        XCTAssertEqual(ListenLaterLog.tracks(for: entries, known: [a, b, a]).map(\.title), ["B", "A"])
    }

    func testStatusDurationAndErrorTexts() {
        XCTAssertEqual(ListenLaterLog.addedStatusText(count: 1), "Added 1 track to Listen Later")
        XCTAssertEqual(ListenLaterLog.addedStatusText(count: 3), "Added 3 tracks to Listen Later")
        XCTAssertEqual(ListenLaterLog.removedStatusText(count: 1), "Removed 1 track from Listen Later")
        XCTAssertEqual(ListenLaterLog.removedStatusText(count: 2), "Removed 2 tracks from Listen Later")
        XCTAssertEqual(ListenLaterLog.totalDurationText([track("A", duration: 600), track("B", duration: 300)]), "15 min")
        XCTAssertEqual(ListenLaterLog.totalDurationText([track("A", duration: 7200)]), "2 h")
        XCTAssertEqual(ListenLaterLog.totalDurationText([track("A", duration: 5400)]), "1 h 30 min")
        XCTAssertEqual(ListenLaterError.trackMissing.message, "That track is no longer in the library")
        XCTAssertEqual(ListenLaterError.alreadyListed.message, "That track is already in Listen Later")
        XCTAssertEqual(ListenLaterError.notListed.message, "That track is not in Listen Later")
        XCTAssertEqual(ListenLaterError.cannotMove.message, "That track cannot move any further")
        XCTAssertTrue(ListenLaterError.listFull.message.contains("500"))
    }

    func testListenLaterRoundTripsThroughFileStore() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        let store = FileLibraryStore(fileURL: url)
        let a = track("A")
        let b = track("B")
        let entries = [
            ListenLaterEntry(trackID: b.id, addedAt: Date(timeIntervalSince1970: 5)),
            ListenLaterEntry(trackID: a.id, addedAt: Date(timeIntervalSince1970: 6))
        ]
        store.saveLibrary([a, b])
        store.saveListenLater(entries)
        let reloaded = FileLibraryStore(fileURL: url)
        XCTAssertEqual(reloaded.loadListenLater(), entries)
        XCTAssertEqual(reloaded.loadLibrary().count, 2)
        reloaded.saveLibrary([a, b])
        XCTAssertEqual(reloaded.loadListenLater(), entries)
        reloaded.saveHiddenTracks([HiddenTrackRecord(trackID: a.id)])
        XCTAssertEqual(reloaded.loadListenLater(), entries)

        let memory = InMemoryLibraryStore(listenLater: entries + [ListenLaterEntry(trackID: b.id)])
        XCTAssertEqual(memory.loadListenLater(), entries)
        memory.saveListenLater([entries[1]])
        XCTAssertEqual(memory.loadListenLater(), [entries[1]])
    }

    func testOlderAndCorruptListenLaterDataLoadsSafely() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        let a = track("A")
        try JSONEncoder().encode([StoredTrack(a)]).write(to: url)
        XCTAssertTrue(FileLibraryStore(fileURL: url).loadListenLater().isEmpty)

        let snapshot = LibrarySnapshot(tracks: [a], hiddenTracks: [HiddenTrackRecord(trackID: a.id)])
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot)) as? [String: Any])
        object.removeValue(forKey: "listenLater")
        try JSONSerialization.data(withJSONObject: object).write(to: url)
        let older = FileLibraryStore(fileURL: url)
        XCTAssertTrue(older.loadListenLater().isEmpty)
        XCTAssertEqual(older.loadHiddenTracks().map(\.trackID), [a.id])

        let corrupt: [String: Any] = [
            "version": 1,
            "tracks": [],
            "listenLater": [
                ["trackID": a.id.uuidString, "addedAt": 100],
                ["trackID": "bad"],
                "text",
                ["trackID": a.id.uuidString],
                ["addedAt": 5],
                ["trackID": UUID().uuidString, "addedAt": "bad"]
            ]
        ]
        try JSONSerialization.data(withJSONObject: corrupt).write(to: url)
        let loaded = FileLibraryStore(fileURL: url).loadListenLater()
        XCTAssertEqual(loaded.count, 2)
        XCTAssertEqual(loaded[0].trackID, a.id)
        XCTAssertEqual(loaded[1].addedAt, Date(timeIntervalSince1970: 0))

        let wrongType: [String: Any] = ["version": 1, "tracks": [], "listenLater": 7]
        try JSONSerialization.data(withJSONObject: wrongType).write(to: url)
        XCTAssertTrue(FileLibraryStore(fileURL: url).loadListenLater().isEmpty)
    }
}
