import XCTest
@testable import AudioPlayerCore

@MainActor
final class AudioClipTests: XCTestCase {
    private func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("audio-clip-core-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    func testClipDefaultsTitleAndNormalizesNote() {
        let trackID = UUID()
        let clip = AudioClip(trackID: trackID, title: "  \n ", start: 65, end: 130, note: "\n first line \n\n\n second line \n")
        XCTAssertEqual(clip.title, "Clip 1:05 to 2:10")
        XCTAssertEqual(clip.note, "first line\n\nsecond line")
        XCTAssertEqual(clip.duration, 65)
        XCTAssertEqual(clip.rangeText, "1:05 to 2:10")
        XCTAssertTrue(clip.contains(65))
        XCTAssertTrue(clip.contains(129.9))
        XCTAssertFalse(clip.contains(130))
        XCTAssertFalse(clip.contains(64))
        let named = AudioClip(trackID: trackID, title: " Key   idea ", start: 3700, end: 3720)
        XCTAssertEqual(named.title, "Key idea")
        XCTAssertEqual(named.rangeText, "1:01:40 to 1:02:00")
        XCTAssertNil(named.note)
    }

    func testRangeValidationAndTimeParsing() {
        XCTAssertNil(AudioClipLog.rangeError(start: 10, end: 20, trackDuration: 300))
        XCTAssertEqual(AudioClipLog.rangeError(start: 20, end: 20, trackDuration: nil), .endBeforeStart)
        XCTAssertEqual(AudioClipLog.rangeError(start: 20, end: 10, trackDuration: nil), .endBeforeStart)
        XCTAssertEqual(AudioClipLog.rangeError(start: -1, end: 10, trackDuration: nil), .endBeforeStart)
        XCTAssertEqual(AudioClipLog.rangeError(start: .nan, end: 10, trackDuration: nil), .endBeforeStart)
        XCTAssertEqual(AudioClipLog.rangeError(start: 10, end: 10.5, trackDuration: nil), .tooShort(1))
        XCTAssertEqual(AudioClipLog.rangeError(start: 10, end: 400, trackDuration: 300), .endAfterTrackEnd)
        XCTAssertNil(AudioClipLog.rangeError(start: 10, end: 300.2, trackDuration: 300))
        XCTAssertNil(AudioClipLog.rangeError(start: 10, end: 400, trackDuration: 0))

        XCTAssertEqual(try? AudioClipLog.parseTime("1:02:03").get(), 3723)
        XCTAssertEqual(try? AudioClipLog.parseTime("2:05.5").get(), 125.5)
        XCTAssertEqual(try? AudioClipLog.parseTime(" 45 ").get(), 45)
        if case .failure(let error) = AudioClipLog.parseTime("abc") {
            XCTAssertEqual(error, .invalidTime("abc"))
        } else {
            XCTFail("abc should not parse")
        }
        if case .failure(let error) = AudioClipLog.parseTime("") {
            XCTAssertEqual(error, .invalidTime(""))
        } else {
            XCTFail("empty should not parse")
        }
        XCTAssertEqual(AudioClipLog.clockWithFraction(125.5), "2:05.500")
        XCTAssertEqual(AudioClipLog.clockWithFraction(125), "2:05")
        XCTAssertEqual(AudioClipLog.durationText(42), "42 sec")
        XCTAssertEqual(AudioClipLog.durationText(120), "2 min")
        XCTAssertEqual(AudioClipLog.durationText(125), "2 min 5 sec")
    }

    func testErrorDescriptionsAreReadable() {
        XCTAssertEqual(AudioClipError.noTrackLoaded.errorDescription, "Play a track before saving a clip")
        XCTAssertEqual(AudioClipError.startNotMarked.errorDescription, "Set the clip start first")
        XCTAssertEqual(AudioClipError.endNotMarked.errorDescription, "Set the clip end first")
        XCTAssertEqual(AudioClipError.invalidTime("abc").errorDescription, "abc is not a time like 1:23 or 1:02:03")
        XCTAssertEqual(AudioClipError.endBeforeStart.errorDescription, "The clip end must come after the clip start")
        XCTAssertEqual(AudioClipError.tooShort(1).errorDescription, "A clip must be at least 1 second long")
        XCTAssertEqual(AudioClipError.endAfterTrackEnd.errorDescription, "The clip end is past the end of the track")
        XCTAssertEqual(AudioClipError.titleTooLong(80).errorDescription, "Clip titles can be up to 80 characters")
        XCTAssertEqual(AudioClipError.duplicateRange("Intro").errorDescription, "This track already has a clip for that range named Intro")
        XCTAssertEqual(AudioClipError.tooManyClipsForTrack(100).errorDescription, "A track can have up to 100 clips")
        XCTAssertEqual(AudioClipError.notFound.errorDescription, "That clip no longer exists")
        XCTAssertEqual(AudioClipError.trackMissing.errorDescription, "The track for this clip is no longer in the library")
    }

    func testNormalizationDropsInvalidDuplicateRangesAndOverflow() {
        let track = UUID()
        let other = UUID()
        let shared = UUID()
        let clips = [
            AudioClip(id: shared, trackID: track, title: "First", start: 10, end: 20),
            AudioClip(id: shared, trackID: track, title: "Same ID", start: 30, end: 40),
            AudioClip(trackID: track, title: "Same Range", start: 10.2, end: 20.1),
            AudioClip(trackID: other, title: "Other Track Same Range", start: 10, end: 20),
            AudioClip(trackID: track, title: "Too Short", start: 50, end: 50.2),
            AudioClip(trackID: track, title: "Later", start: 60, end: 70)
        ]
        XCTAssertEqual(AudioClipLog.normalized(clips).map(\.title), ["First", "Other Track Same Range", "Later"])

        let many = (0..<120).map { AudioClip(trackID: track, title: "C\($0)", start: Double($0) * 10, end: Double($0) * 10 + 5) }
        XCTAssertEqual(AudioClipLog.normalized(many).count, AudioClipLog.maximumClipsPerTrack)
        XCTAssertEqual(AudioClipLog.keeping(trackIDs: [other], in: clips).map(\.title), ["Other Track Same Range"])
        XCTAssertEqual(AudioClipLog.clips(for: track, in: [clips[5], clips[0]]).map(\.title), ["First", "Later"])
    }

    func testSortingSearchAndExport() {
        let a = UUID()
        let b = UUID()
        let early = AudioClip(trackID: b, title: "Beta", start: 5, end: 10, note: "quote about queues", createdAt: Date(timeIntervalSince1970: 30))
        let late = AudioClip(trackID: a, title: "alpha", start: 50, end: 60, createdAt: Date(timeIntervalSince1970: 10))
        let middle = AudioClip(trackID: a, title: "Gamma", start: 20, end: 30, createdAt: Date(timeIntervalSince1970: 20))
        let clips = [early, late, middle]
        let titles = [a: "Episode A", b: "Song B"]
        XCTAssertEqual(AudioClipLog.sorted(clips, by: .trackOrder, trackOrder: [a, b], titles: titles).map(\.title), ["Gamma", "alpha", "Beta"])
        XCTAssertEqual(AudioClipLog.sorted(clips, by: .newestFirst, trackOrder: [a, b], titles: titles).map(\.title), ["Beta", "Gamma", "alpha"])
        XCTAssertEqual(AudioClipLog.sorted(clips, by: .title, trackOrder: [a, b], titles: titles).map(\.title), ["alpha", "Beta", "Gamma"])

        XCTAssertTrue(AudioClipLog.matches(early, search: "QUEUES", trackTitle: "Song B"))
        XCTAssertTrue(AudioClipLog.matches(early, search: "song", trackTitle: "Song B"))
        XCTAssertTrue(AudioClipLog.matches(late, search: "0:50 to", trackTitle: nil))
        XCTAssertFalse(AudioClipLog.matches(late, search: "beta", trackTitle: "Episode A"))
        XCTAssertTrue(AudioClipLog.matches(late, search: "  ", trackTitle: nil))

        let exported = AudioClipLog.exportText([late, early]) { titles[$0] }
        XCTAssertEqual(exported, "Episode A\talpha\t0:50\t1:00\nSong B\tBeta\t0:05\t0:10\tquote about queues")
    }

    func testClipsRoundTripThroughFileStore() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        let store = FileLibraryStore(fileURL: url)
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/a.mp3"), title: "A", duration: 300)
        let clips = [
            AudioClip(trackID: track.id, title: "Intro", start: 0, end: 30, note: "hello", createdAt: Date(timeIntervalSince1970: 100)),
            AudioClip(trackID: track.id, title: "Outro", start: 250, end: 299, createdAt: Date(timeIntervalSince1970: 200))
        ]
        store.saveLibrary([track])
        store.saveAudioClips(clips)
        let reloaded = FileLibraryStore(fileURL: url)
        XCTAssertEqual(reloaded.loadAudioClips(), clips)
        XCTAssertEqual(reloaded.loadLibrary().map(\.title), ["A"])
        reloaded.saveLibrary([track])
        XCTAssertEqual(reloaded.loadAudioClips(), clips)

        let memory = InMemoryLibraryStore(audioClips: clips)
        XCTAssertEqual(memory.loadAudioClips(), clips)
        memory.saveAudioClips([clips[1]])
        XCTAssertEqual(memory.loadAudioClips(), [clips[1]])
    }

    func testOlderAndCorruptClipDataLoadsSafely() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("library.json")
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/a.mp3"), title: "A", duration: 300)
        try JSONEncoder().encode([StoredTrack(track)]).write(to: url)
        XCTAssertTrue(FileLibraryStore(fileURL: url).loadAudioClips().isEmpty)

        let snapshot = LibrarySnapshot(tracks: [track], savedLibrarySearches: [SavedLibrarySearch(name: "Swift", criteria: SavedLibrarySearchCriteria(searchText: "swift"))])
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(snapshot)) as? [String: Any])
        object.removeValue(forKey: "audioClips")
        try JSONSerialization.data(withJSONObject: object).write(to: url)
        let older = FileLibraryStore(fileURL: url)
        XCTAssertTrue(older.loadAudioClips().isEmpty)
        XCTAssertEqual(older.loadSavedLibrarySearches().map(\.name), ["Swift"])

        let corrupt: [String: Any] = [
            "version": 1,
            "tracks": [],
            "audioClips": [
                ["id": UUID().uuidString, "trackID": track.id.uuidString, "title": "Good", "start": 10, "end": 20],
                ["trackID": track.id.uuidString, "start": 30, "end": 10],
                ["trackID": "not-a-uuid", "start": 1, "end": 5],
                ["start": 1, "end": 5],
                "text",
                ["trackID": track.id.uuidString, "start": 40, "end": 50, "createdAt": "bad"]
            ]
        ]
        try JSONSerialization.data(withJSONObject: corrupt).write(to: url)
        let loaded = FileLibraryStore(fileURL: url).loadAudioClips()
        XCTAssertEqual(loaded.map(\.title), ["Good", "Clip 0:40 to 0:50"])
        XCTAssertEqual(loaded[1].createdAt, Date(timeIntervalSince1970: 0))

        let wrongType: [String: Any] = ["version": 1, "tracks": [], "audioClips": ["broken": true]]
        try JSONSerialization.data(withJSONObject: wrongType).write(to: url)
        XCTAssertTrue(FileLibraryStore(fileURL: url).loadAudioClips().isEmpty)
    }
}
