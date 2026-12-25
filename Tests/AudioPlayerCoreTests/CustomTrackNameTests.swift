import XCTest
@testable import AudioPlayerCore

@MainActor
final class CustomTrackNameTests: XCTestCase {
    private func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("custom-track-name-core-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func track(_ title: String, artist: String? = nil) -> AudioTrack {
        AudioTrack(url: URL(fileURLWithPath: "/lib/\(title).mp3"), title: title, artist: artist, duration: 60)
    }

    func testCleaningAndValidation() {
        XCTAssertEqual(CustomTrackNameLog.cleaned("  Morning   Show \n"), "Morning Show")
        XCTAssertEqual(CustomTrackNameLog.cleaned("a\u{200B}b"), "ab")
        XCTAssertNil(CustomTrackNameLog.cleaned("   "))
        XCTAssertNil(CustomTrackNameLog.cleaned(nil))
        XCTAssertNil(CustomTrackNameLog.validationError(title: "Fine", artist: "Also fine"))
        XCTAssertEqual(CustomTrackNameLog.validationError(title: String(repeating: "a", count: 201), artist: nil), .titleTooLong)
        XCTAssertEqual(CustomTrackNameLog.validationError(title: nil, artist: String(repeating: "b", count: 121)), .artistTooLong)
        XCTAssertEqual(CustomTrackNameError.trackMissing.message, "That track is no longer in the library")
        XCTAssertEqual(CustomTrackNameError.unchanged.message, "The custom name is already set to that")
        XCTAssertEqual(CustomTrackNameError.nothingToReset.message, "That track uses its original name")
        XCTAssertTrue(CustomTrackNameError.titleTooLong.message.contains("200"))
        XCTAssertTrue(CustomTrackNameError.artistTooLong.message.contains("120"))
    }

    func testSettingRemovingAndKeepingNames() {
        let a = UUID()
        let b = UUID()
        let first = CustomTrackNameLog.setting(trackID: a, title: "Alpha", artist: nil, at: Date(timeIntervalSince1970: 1), in: [])
        XCTAssertEqual(first.map(\.trackID), [a])
        let second = CustomTrackNameLog.setting(trackID: b, title: nil, artist: "Band", at: Date(timeIntervalSince1970: 2), in: first)
        XCTAssertEqual(second.map(\.trackID), [a, b])
        let replaced = CustomTrackNameLog.setting(trackID: a, title: "New Alpha", artist: "Singer", at: Date(timeIntervalSince1970: 3), in: second)
        XCTAssertEqual(replaced.map(\.trackID), [a, b])
        XCTAssertEqual(replaced[0].title, "New Alpha")
        XCTAssertEqual(replaced[0].artist, "Singer")
        XCTAssertEqual(CustomTrackNameLog.setting(trackID: a, title: " ", artist: "", at: Date(), in: replaced).map(\.trackID), [b])
        XCTAssertEqual(CustomTrackNameLog.removing(trackIDs: [b], from: replaced).map(\.trackID), [a])
        XCTAssertEqual(CustomTrackNameLog.keeping(trackIDs: [b], in: replaced).map(\.trackID), [b])
        let empty = CustomTrackName(trackID: a)
        XCTAssertTrue(empty.isEmpty)
        XCTAssertEqual(CustomTrackNameLog.normalized([empty, replaced[0], replaced[0]]).map(\.trackID), [a])
    }

    func testDisplayNamesSearchAndSorting() {
        let alpha = track("alpha", artist: "Zed")
        let beta = track("Beta")
        let gamma = track("Gamma")
        let names = [
            CustomTrackName(trackID: alpha.id, title: "Zulu", renamedAt: Date(timeIntervalSince1970: 10)),
            CustomTrackName(trackID: beta.id, artist: "Renamed Band", renamedAt: Date(timeIntervalSince1970: 30)),
            CustomTrackName(trackID: gamma.id, title: "Middle", renamedAt: Date(timeIntervalSince1970: 20))
        ]
        XCTAssertEqual(CustomTrackNameLog.displayTitle(for: alpha, in: names), "Zulu")
        XCTAssertEqual(CustomTrackNameLog.displayTitle(for: beta, in: names), "Beta")
        XCTAssertEqual(CustomTrackNameLog.displayArtist(for: beta, in: names), "Renamed Band")
        XCTAssertEqual(CustomTrackNameLog.displayArtist(for: alpha, in: names), "Zed")
        XCTAssertTrue(CustomTrackNameLog.matchesSearch("zulu", track: alpha, in: names))
        XCTAssertTrue(CustomTrackNameLog.matchesSearch("renamed", track: beta, in: names))
        XCTAssertFalse(CustomTrackNameLog.matchesSearch("alpha", track: alpha, in: names))
        XCTAssertFalse(CustomTrackNameLog.matchesSearch("", track: alpha, in: names))
        XCTAssertFalse(CustomTrackNameLog.matchesSearch("zulu", track: gamma, in: names))
        let tracks = [alpha, beta, gamma]
        XCTAssertEqual(CustomTrackNameLog.sorted(tracks, by: .recentlyRenamed, names: names).map(\.title), ["Beta", "Gamma", "alpha"])
        XCTAssertEqual(CustomTrackNameLog.sorted(tracks, by: .customTitle, names: names).map(\.title), ["Beta", "Gamma", "alpha"])
        XCTAssertEqual(CustomTrackNameLog.sorted(tracks, by: .originalTitle, names: names).map(\.title), ["alpha", "Beta", "Gamma"])
        XCTAssertEqual(CustomTrackNameLog.sortedByDisplayTitle(tracks, ascending: true, names: names).map(\.title), ["Beta", "Gamma", "alpha"])
        XCTAssertEqual(CustomTrackNameLog.sortedByDisplayTitle(tracks, ascending: false, names: names).map(\.title), ["alpha", "Gamma", "Beta"])
    }

    func testCustomTrackNamesRoundTripThroughFileStore() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        let store = FileLibraryStore(fileURL: url)
        let a = track("A")
        let b = track("B")
        let names = [
            CustomTrackName(trackID: a.id, title: "First", artist: "One", renamedAt: Date(timeIntervalSince1970: 5)),
            CustomTrackName(trackID: b.id, artist: "Two", renamedAt: Date(timeIntervalSince1970: 6))
        ]
        store.saveLibrary([a, b])
        store.saveCustomTrackNames(names)
        let reloaded = FileLibraryStore(fileURL: url)
        XCTAssertEqual(reloaded.loadCustomTrackNames(), names)
        XCTAssertEqual(reloaded.loadLibrary().count, 2)
        reloaded.saveListenLater([ListenLaterEntry(trackID: a.id)])
        XCTAssertEqual(reloaded.loadCustomTrackNames(), names)

        let memory = InMemoryLibraryStore(customTrackNames: names + [CustomTrackName(trackID: a.id, title: "Dup")])
        XCTAssertEqual(memory.loadCustomTrackNames(), names)
        memory.saveCustomTrackNames([names[1]])
        XCTAssertEqual(memory.loadCustomTrackNames(), [names[1]])
    }

    func testOlderAndCorruptCustomTrackNameDataLoadsSafely() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        let a = track("A")
        try JSONEncoder().encode([StoredTrack(a)]).write(to: url)
        XCTAssertTrue(FileLibraryStore(fileURL: url).loadCustomTrackNames().isEmpty)

        let snapshot = LibrarySnapshot(tracks: [a], listenLater: [ListenLaterEntry(trackID: a.id)])
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot)) as? [String: Any])
        object.removeValue(forKey: "customTrackNames")
        try JSONSerialization.data(withJSONObject: object).write(to: url)
        let older = FileLibraryStore(fileURL: url)
        XCTAssertTrue(older.loadCustomTrackNames().isEmpty)
        XCTAssertEqual(older.loadListenLater().map(\.trackID), [a.id])

        let corrupt: [String: Any] = [
            "version": 1,
            "tracks": [],
            "customTrackNames": [
                ["trackID": a.id.uuidString, "title": "Kept", "renamedAt": 100],
                ["trackID": "bad", "title": "Bad"],
                "text",
                ["trackID": a.id.uuidString, "title": "Duplicate"],
                ["trackID": UUID().uuidString],
                ["trackID": UUID().uuidString, "artist": "Artist Only"]
            ]
        ]
        try JSONSerialization.data(withJSONObject: corrupt).write(to: url)
        let loaded = FileLibraryStore(fileURL: url).loadCustomTrackNames()
        XCTAssertEqual(loaded.count, 2)
        XCTAssertEqual(loaded[0].title, "Kept")
        XCTAssertEqual(loaded[1].artist, "Artist Only")
        XCTAssertEqual(loaded[1].renamedAt, Date(timeIntervalSince1970: 0))

        let wrongType: [String: Any] = ["version": 1, "tracks": [], "customTrackNames": 7]
        try JSONSerialization.data(withJSONObject: wrongType).write(to: url)
        XCTAssertTrue(FileLibraryStore(fileURL: url).loadCustomTrackNames().isEmpty)
    }
}
