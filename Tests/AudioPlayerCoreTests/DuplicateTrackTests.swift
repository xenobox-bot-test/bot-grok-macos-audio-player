import XCTest
@testable import AudioPlayerCore

@MainActor
final class DuplicateTrackTests: XCTestCase {
    private func track(_ path: String, title: String, duration: TimeInterval = 600, album: String? = "Show") -> AudioTrack {
        AudioTrack(url: URL(fileURLWithPath: path), title: title, album: album, duration: duration, kind: .podcast)
    }

    private func makeDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("duplicates-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func testSameFilePathGroupsCopiesAndKeepsLibraryOrder() {
        let first = track("/lib/a.mp3", title: "Episode 1")
        let other = track("/lib/b.mp3", title: "Episode 2")
        let copy = track("/lib/./a.mp3", title: "Episode 1 copy")
        let groups = DuplicateTrackLog.groups(in: [first, other, copy])
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups.first?.match, .sameFile)
        XCTAssertEqual(groups.first?.tracks.map(\.id), [first.id, copy.id])
        XCTAssertEqual(groups.first?.keeper?.id, first.id)
        XCTAssertEqual(groups.first?.extras.map(\.id), [copy.id])
    }

    func testSameTitleAndLengthGroupsDifferentFilesCaseInsensitively() {
        let first = track("/lib/one/Episode.mp3", title: "Morning News", duration: 600.2)
        let second = track("/lib/two/episode-copy.m4a", title: "morning news", duration: 599.8)
        let differentLength = track("/lib/three/episode.mp3", title: "Morning News", duration: 640)
        let groups = DuplicateTrackLog.groups(in: [first, second, differentLength])
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups.first?.match, .sameTitleAndLength)
        XCTAssertEqual(groups.first?.tracks.map(\.id), [first.id, second.id])
    }

    func testTracksAlreadyGroupedByFileAreNotRepeatedInTitleGroups() {
        let first = track("/lib/a.mp3", title: "Same")
        let copy = track("/lib/a.mp3", title: "Same")
        let elsewhere = track("/other/a.mp3", title: "Same")
        let groups = DuplicateTrackLog.groups(in: [first, copy, elsewhere])
        XCTAssertEqual(groups.map(\.match), [.sameFile])
    }

    func testZeroLengthTracksAreNotMatchedByTitle() {
        let first = track("/lib/a.mp3", title: "Unknown", duration: 0)
        let second = track("/lib/b.mp3", title: "Unknown", duration: 0)
        XCTAssertTrue(DuplicateTrackLog.groups(in: [first, second]).isEmpty)
    }

    func testIgnoredGroupsAreHiddenUnlessRequested() {
        let first = track("/lib/a.mp3", title: "A")
        let copy = track("/lib/a.mp3", title: "A")
        let groups = DuplicateTrackLog.groups(in: [first, copy])
        let id = groups[0].id
        XCTAssertTrue(DuplicateTrackLog.visibleGroups(in: [first, copy], ignored: [id], includeIgnored: false).isEmpty)
        XCTAssertEqual(DuplicateTrackLog.visibleGroups(in: [first, copy], ignored: [id], includeIgnored: true).count, 1)
        XCTAssertEqual(DuplicateTrackLog.normalizedIgnored([" ", id, id, " x "]), [id, "x"])
    }

    func testSearchMatchesTitleShowAndFileName() {
        let first = track("/downloads/daily-42.mp3", title: "Daily 42", album: "Daily News")
        let copy = track("/backup/daily-42.mp3", title: "Daily 42", album: "Daily News")
        let other = track("/lib/tech.mp3", title: "Tech", album: "Tech Talk")
        let otherCopy = track("/lib/tech.mp3", title: "Tech", album: "Tech Talk")
        let groups = DuplicateTrackLog.groups(in: [first, copy, other, otherCopy])
        XCTAssertEqual(groups.count, 2)
        XCTAssertEqual(DuplicateTrackLog.matching(search: "backup", in: groups).count, 1)
        XCTAssertEqual(DuplicateTrackLog.matching(search: "tech talk", in: groups).count, 1)
        XCTAssertEqual(DuplicateTrackLog.matching(search: "  ", in: groups).count, 2)
        XCTAssertEqual(DuplicateTrackLog.extraCount(in: groups), 2)
        XCTAssertEqual(DuplicateTrackLog.summaryText(groupCount: 2, extraCount: 2), "2 duplicate groups, 2 extra copies")
        XCTAssertEqual(DuplicateTrackLog.summaryText(groupCount: 0, extraCount: 0), "No duplicates")
    }

    func testFileStoreRoundTripAndCorruptIgnoredEntries() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let fileURL = directory.appendingPathComponent("library.json")
        let first = track("/lib/a.mp3", title: "A")
        let store = FileLibraryStore(fileURL: fileURL)
        store.saveLibrary([first])
        store.saveShowPlaybackVolumes([ShowPlaybackVolume(showKey: "album:show", showName: "Show", volume: 0.5)])
        store.saveIgnoredDuplicateGroupIDs(["file:/lib/a.mp3", "file:/lib/a.mp3"])
        let reloaded = FileLibraryStore(fileURL: fileURL)
        XCTAssertEqual(reloaded.loadIgnoredDuplicateGroupIDs(), ["file:/lib/a.mp3"])
        XCTAssertEqual(reloaded.loadShowPlaybackVolumes().count, 1)

        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: fileURL)) as? [String: Any])
        object["ignoredDuplicateGroupIDs"] = ["file:/lib/a.mp3", 7, ["nested": true], "title:a|1"]
        try JSONSerialization.data(withJSONObject: object).write(to: fileURL)
        let recovered = FileLibraryStore(fileURL: fileURL)
        XCTAssertEqual(recovered.loadIgnoredDuplicateGroupIDs(), ["file:/lib/a.mp3", "title:a|1"])
        XCTAssertEqual(recovered.loadLibrary().map(\.id), [first.id])

        object.removeValue(forKey: "ignoredDuplicateGroupIDs")
        try JSONSerialization.data(withJSONObject: object).write(to: fileURL)
        XCTAssertEqual(FileLibraryStore(fileURL: fileURL).loadIgnoredDuplicateGroupIDs(), [])
    }

    func testErrorMessages() {
        XCTAssertEqual(DuplicateTrackError.keeperCannotBeHidden.message, "The kept copy cannot be hidden")
        XCTAssertFalse(DuplicateTrackError.groupMissing.message.isEmpty)
        XCTAssertFalse(DuplicateTrackError.trackNotInGroup.message.isEmpty)
        XCTAssertFalse(DuplicateTrackError.nothingToHide.message.isEmpty)
    }
}
