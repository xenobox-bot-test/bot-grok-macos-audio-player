import XCTest
@testable import AudioPlayerCore

@MainActor
final class LibraryShowGroupTests: XCTestCase {
    private func track(_ title: String, album: String? = nil, artist: String? = nil, duration: TimeInterval = 60) -> AudioTrack {
        AudioTrack(url: URL(fileURLWithPath: "/lib/\(title).m4a"), title: title, artist: artist, album: album, duration: duration, kind: .podcast)
    }

    func testGroupsCollectEpisodesOfTheSameShowInFirstAppearanceOrder() {
        let groups = LibraryShowGrouping.groups(from: [
            track("Zeta One", album: "Zeta Show"),
            track("Morning One", album: "Morning Show"),
            track("Zeta Two", album: "Zeta Show"),
            track("Morning Two", album: "Morning Show")
        ])
        XCTAssertEqual(groups.map(\.title), ["Zeta Show", "Morning Show"])
        XCTAssertEqual(groups[0].tracks.map(\.title), ["Zeta One", "Zeta Two"])
        XCTAssertEqual(groups[1].tracks.map(\.title), ["Morning One", "Morning Two"])
    }

    func testShowsThatDifferOnlyByCaseOrSpacingShareOneGroup() {
        let groups = LibraryShowGrouping.groups(from: [
            track("One", album: "Morning Show"),
            track("Two", album: "  morning show "),
            track("Three", album: "MORNING SHOW")
        ])
        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups[0].title, "Morning Show")
        XCTAssertEqual(groups[0].trackCount, 3)
    }

    func testArtistIsUsedWhenATrackHasNoAlbum() {
        let groups = LibraryShowGrouping.groups(from: [
            track("Song One", artist: "Band"),
            track("Song Two", artist: "Band"),
            track("Talk", album: "Evening Show", artist: "Host")
        ])
        XCTAssertEqual(groups.map(\.title), ["Band", "Evening Show"])
        XCTAssertEqual(groups[0].tracks.map(\.title), ["Song One", "Song Two"])
        XCTAssertEqual(groups[0].id, "artist:band")
    }

    func testTracksWithoutShowOrArtistGoIntoOneUnknownGroup() {
        let groups = LibraryShowGrouping.groups(from: [
            track("Loose One"),
            track("Known", album: "Morning Show"),
            track("Loose Two")
        ])
        XCTAssertEqual(groups.map(\.id).first, LibraryShowGrouping.unknownShowID)
        XCTAssertEqual(groups.map(\.title), [LibraryShowGrouping.unknownShowTitle, "Morning Show"])
        XCTAssertEqual(groups[0].tracks.map(\.title), ["Loose One", "Loose Two"])
    }

    func testGroupIDsAreStableAndDistinctBetweenAlbumAndArtistShows() {
        let groups = LibraryShowGrouping.groups(from: [
            track("Episode", album: "Daily"),
            track("Song", artist: "Daily")
        ])
        XCTAssertEqual(groups.map(\.id), ["album:daily", "artist:daily"])
    }

    func testEmptyInputProducesNoGroups() {
        XCTAssertTrue(LibraryShowGrouping.groups(from: []).isEmpty)
    }

    func testGroupTotalsCountTracksAndAddDurations() {
        let groups = LibraryShowGrouping.groups(from: [
            track("One", album: "Morning Show", duration: 600),
            track("Two", album: "Morning Show", duration: 1500),
            track("Solo", album: "Solo Show", duration: 30)
        ])
        XCTAssertEqual(groups[0].trackCount, 2)
        XCTAssertEqual(groups[0].totalDuration, 2100)
        XCTAssertEqual(groups[0].countText, "2 tracks")
        XCTAssertEqual(groups[1].countText, "1 track")
        XCTAssertEqual(LibraryShowGrouping.summaryText(for: groups[0]), "2 tracks, 35 min")
        XCTAssertEqual(LibraryShowGrouping.summaryText(for: groups[1]), "1 track, 30 sec")
    }

    func testDurationTextUsesHoursMinutesAndSeconds() {
        XCTAssertEqual(LibraryShowGrouping.durationText(0), "0 min")
        XCTAssertEqual(LibraryShowGrouping.durationText(.nan), "0 min")
        XCTAssertEqual(LibraryShowGrouping.durationText(45), "45 sec")
        XCTAssertEqual(LibraryShowGrouping.durationText(59.9), "59 sec")
        XCTAssertEqual(LibraryShowGrouping.durationText(60), "1 min")
        XCTAssertEqual(LibraryShowGrouping.durationText(3599), "59 min")
        XCTAssertEqual(LibraryShowGrouping.durationText(3600), "1 hr")
        XCTAssertEqual(LibraryShowGrouping.durationText(3600 * 2 + 60 * 5), "2 hr 5 min")
    }

    func testGroupingPreferenceDefaultsToOffAndRoundTripsThroughJSON() throws {
        XCTAssertFalse(PlaybackPreferences.defaults.groupsLibraryByShow)
        let encoded = try JSONEncoder().encode(PlaybackPreferences(groupsLibraryByShow: true))
        let decoded = try JSONDecoder().decode(PlaybackPreferences.self, from: encoded)
        XCTAssertTrue(decoded.groupsLibraryByShow)
        let off = try JSONDecoder().decode(PlaybackPreferences.self, from: try JSONEncoder().encode(PlaybackPreferences()))
        XCTAssertFalse(off.groupsLibraryByShow)
    }

    func testPreferencesSavedBeforeGroupingDecodeWithGroupingOff() throws {
        let legacy = Data(#"{"rate":1.5,"librarySortOrder":"titleAscending"}"#.utf8)
        let decoded = try JSONDecoder().decode(PlaybackPreferences.self, from: legacy)
        XCTAssertFalse(decoded.groupsLibraryByShow)
        XCTAssertEqual(decoded.librarySortOrder, "titleAscending")
        XCTAssertEqual(decoded.rate, 1.5)
    }

    func testUnreadableGroupingPreferenceKeepsTheOtherPreferences() throws {
        let broken = Data(#"{"rate":1.25,"groupsLibraryByShow":"yes"}"#.utf8)
        let decoded = try JSONDecoder().decode(PlaybackPreferences.self, from: broken)
        XCTAssertFalse(decoded.groupsLibraryByShow)
        XCTAssertEqual(decoded.rate, 1.25)
    }

    func testGroupingPreferenceIsSavedInThePreferencesFile() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = FilePlaybackPreferencesStore(fileURL: directory.appendingPathComponent("preferences.json"))
        store.savePreferences(PlaybackPreferences(groupsLibraryByShow: true))
        XCTAssertTrue(store.loadPreferences().groupsLibraryByShow)
    }
}
