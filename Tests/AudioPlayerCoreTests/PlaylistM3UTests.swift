import XCTest
@testable import AudioPlayerCore

final class PlaylistM3UTests: XCTestCase {
    private let episodeOne = AudioTrack(url: URL(fileURLWithPath: "/lib/Daily Show/one.m4a"), title: "Episode One", album: "Daily Show", duration: 600.4, kind: .podcast)
    private let episodeTwo = AudioTrack(url: URL(fileURLWithPath: "/lib/Daily Show/two.m4a"), title: "Episode Two", album: "Daily Show", duration: 300, kind: .podcast)
    private let song = AudioTrack(url: URL(fileURLWithPath: "/lib/three.mp3"), title: "Song Three", artist: "Band", duration: 200, kind: .music)

    func testExportWritesHeaderPlaylistNameExtendedInfoAndPaths() {
        let text = PlaylistM3U.export(name: "Morning", tracks: [episodeOne, song])
        XCTAssertEqual(text, """
        #EXTM3U
        #PLAYLIST:Morning
        #EXTINF:600,Daily Show - Episode One
        /lib/Daily Show/one.m4a
        #EXTINF:200,Band - Song Three
        /lib/three.mp3

        """)
    }

    func testExportOfEmptyPlaylistKeepsHeaderAndName() {
        XCTAssertEqual(PlaylistM3U.export(name: "Empty", tracks: []), "#EXTM3U\n#PLAYLIST:Empty\n")
    }

    func testExportedPlaylistParsesBackToTheSamePathsAndTitles() {
        let document = PlaylistM3U.parse(PlaylistM3U.export(name: "Morning", tracks: [episodeOne, episodeTwo, song]))
        XCTAssertEqual(document.name, "Morning")
        XCTAssertEqual(document.entries.map(\.location), [episodeOne.url.path, episodeTwo.url.path, song.url.path])
        XCTAssertEqual(document.entries.map(\.title), ["Daily Show - Episode One", "Daily Show - Episode Two", "Band - Song Three"])
        XCTAssertEqual(document.entries.map(\.durationSeconds), [600, 300, 200])
    }

    func testParseReadsPlainM3UWithoutExtendedInfo() {
        let document = PlaylistM3U.parse("/music/a.mp3\r\n\r\n/music/b.mp3\r\n")
        XCTAssertNil(document.name)
        XCTAssertEqual(document.entries, [PlaylistM3UEntry(location: "/music/a.mp3"), PlaylistM3UEntry(location: "/music/b.mp3")])
    }

    func testParseSkipsByteOrderMarkCommentsAndUnknownDirectives() {
        let document = PlaylistM3U.parse("\u{FEFF}#EXTM3U\n#EXTGRP:News\n#playlist:Evening News\n#EXTINF:12.6,Host - Title\nshow/title.mp3\n")
        XCTAssertEqual(document.name, "Evening News")
        XCTAssertEqual(document.entries, [PlaylistM3UEntry(location: "show/title.mp3", title: "Host - Title", durationSeconds: 13)])
    }

    func testParseTreatsUnknownDurationAsMissing() {
        let document = PlaylistM3U.parse("#EXTINF:-1,Stream\n/lib/three.mp3\n")
        XCTAssertNil(document.entries.first?.durationSeconds)
        XCTAssertEqual(document.entries.first?.title, "Stream")
    }

    func testExtendedInfoAppliesOnlyToTheNextEntry() {
        let document = PlaylistM3U.parse("#EXTINF:10,First\n/a.mp3\n/b.mp3\n")
        XCTAssertEqual(document.entries.map(\.title), ["First", nil])
    }

    func testFileURLResolvesRelativeWindowsAndFileURLLocations() {
        let base = URL(fileURLWithPath: "/lists", isDirectory: true)
        XCTAssertEqual(PlaylistM3U.fileURL(for: "Daily Show/one.m4a", relativeTo: base)?.path, "/lists/Daily Show/one.m4a")
        XCTAssertEqual(PlaylistM3U.fileURL(for: "Daily Show\\\\two.m4a", relativeTo: base)?.path, "/lists/Daily Show/two.m4a")
        XCTAssertEqual(PlaylistM3U.fileURL(for: "file:///lib/Daily%20Show/one.m4a", relativeTo: nil)?.path, "/lib/Daily Show/one.m4a")
        XCTAssertEqual(PlaylistM3U.fileURL(for: "/lib/../lib/three.mp3", relativeTo: nil)?.path, "/lib/three.mp3")
        XCTAssertNil(PlaylistM3U.fileURL(for: "relative.mp3", relativeTo: nil))
        XCTAssertNil(PlaylistM3U.fileURL(for: "https://example.com/a.mp3", relativeTo: base))
    }

    func testMatchFindsTracksByAbsoluteRelativeAndFileURLPaths() {
        let entries = [
            PlaylistM3UEntry(location: "/lib/three.mp3"),
            PlaylistM3UEntry(location: "Daily Show/one.m4a"),
            PlaylistM3UEntry(location: "file:///lib/Daily%20Show/two.m4a")
        ]
        let match = PlaylistM3U.match(entries, library: [episodeOne, episodeTwo, song], relativeTo: URL(fileURLWithPath: "/lib", isDirectory: true))
        XCTAssertEqual(match.trackIDs, [song.id, episodeOne.id, episodeTwo.id])
        XCTAssertTrue(match.unmatchedLocations.isEmpty)
    }

    func testMatchFallsBackToAUniqueFileNameWhenTheFolderDiffers() {
        let match = PlaylistM3U.match([PlaylistM3UEntry(location: "D:\\\\Podcasts\\\\THREE.MP3")], library: [episodeOne, song], relativeTo: nil)
        XCTAssertEqual(match.trackIDs, [song.id])
    }

    func testMatchDoesNotGuessWhenSeveralLibraryFilesShareAName() {
        let other = AudioTrack(url: URL(fileURLWithPath: "/other/three.mp3"), title: "Other Three")
        let match = PlaylistM3U.match([PlaylistM3UEntry(location: "/missing/three.mp3")], library: [song, other], relativeTo: nil)
        XCTAssertTrue(match.trackIDs.isEmpty)
        XCTAssertEqual(match.unmatchedLocations, ["/missing/three.mp3"])
    }

    func testMatchPrefersTheExactPathWhenFileNamesRepeat() {
        let other = AudioTrack(url: URL(fileURLWithPath: "/other/three.mp3"), title: "Other Three")
        let match = PlaylistM3U.match([PlaylistM3UEntry(location: "/other/three.mp3")], library: [song, other], relativeTo: nil)
        XCTAssertEqual(match.trackIDs, [other.id])
    }

    func testMatchKeepsPlaylistOrderAndCountsDuplicatesAndMissingFiles() {
        let entries = [
            PlaylistM3UEntry(location: song.url.path),
            PlaylistM3UEntry(location: "/gone/missing.mp3"),
            PlaylistM3UEntry(location: episodeOne.url.path),
            PlaylistM3UEntry(location: song.url.path)
        ]
        let match = PlaylistM3U.match(entries, library: [episodeOne, episodeTwo, song], relativeTo: nil)
        XCTAssertEqual(match.trackIDs, [song.id, episodeOne.id])
        XCTAssertEqual(match.unmatchedLocations, ["/gone/missing.mp3"])
        XCTAssertEqual(match.duplicateCount, 1)
    }

    func testSuggestedFileNameReplacesCharactersThatAreNotAllowedInFileNames() {
        XCTAssertEqual(PlaylistM3U.suggestedFileName(for: "Commute: News/Talk"), "Commute- News-Talk.m3u8")
        XCTAssertEqual(PlaylistM3U.suggestedFileName(for: "   "), "Playlist.m3u8")
    }

    func testFallbackPlaylistNameUsesTheFileNameWithoutExtension() {
        XCTAssertEqual(PlaylistM3U.fallbackPlaylistName(for: URL(fileURLWithPath: "/lists/Road Trip.m3u")), "Road Trip")
        XCTAssertEqual(PlaylistM3U.fallbackPlaylistName(for: URL(fileURLWithPath: "/lists/.m3u")), "Imported Playlist")
    }

    func testAvailableNameAddsTheLowestFreeNumberWhenTheNameIsTaken() {
        let existing = [UserPlaylist(name: "Morning"), UserPlaylist(name: "morning 2")]
        XCTAssertEqual(PlaylistM3U.availableName(preferred: "Evening", existing: existing), "Evening")
        XCTAssertEqual(PlaylistM3U.availableName(preferred: "MORNING", existing: existing), "MORNING 3")
    }

    func testImportStatusTextDescribesAddedMissingAndDuplicateTracks() {
        XCTAssertEqual(PlaylistM3U.importStatusText(playlistName: "Morning", addedCount: 1, unmatchedCount: 0, duplicateCount: 0), "Imported Morning with 1 track")
        XCTAssertEqual(
            PlaylistM3U.importStatusText(playlistName: "Morning", addedCount: 3, unmatchedCount: 2, duplicateCount: 1),
            "Imported Morning with 3 tracks, 2 files not in the library, 1 duplicate skipped"
        )
    }
}
