import XCTest
@testable import AudioPlayerCore

final class AudioTrackEdgeCaseTests: XCTestCase {
    func testFileNameWithoutExtensionBecomesTitle() {
        let track = AudioTrack(url: URL(fileURLWithPath: "/music/Interview"))
        XCTAssertEqual(track.title, "Interview")
    }

    func testOnlyLastExtensionIsRemovedFromFileName() {
        let track = AudioTrack(url: URL(fileURLWithPath: "/music/Live.Session.flac"))
        XCTAssertEqual(track.title, "Live.Session")
    }

    func testDotPrefixedFileNameIsKeptAsTitle() {
        let track = AudioTrack(url: URL(fileURLWithPath: "/music/.hidden.mp3"))
        XCTAssertEqual(track.title, ".hidden")
    }

    func testKoreanAndEmojiFileNamesArePreserved() {
        XCTAssertEqual(AudioTrack(url: URL(fileURLWithPath: "/팟캐스트/에피소드 1.m4a")).title, "에피소드 1")
        XCTAssertEqual(AudioTrack(url: URL(fileURLWithPath: "/music/🎧 Mix.wav")).title, "🎧 Mix")
    }

    func testPercentEncodedFileNameIsDecodedInTitle() {
        let url = URL(string: "file:///music/Night%20Drive.mp3")!
        XCTAssertEqual(AudioTrack(url: url).title, "Night Drive")
    }

    func testDirectoryURLWithTrailingSlashUsesDirectoryName() {
        let track = AudioTrack(url: URL(fileURLWithPath: "/music/Album", isDirectory: true))
        XCTAssertEqual(track.title, "Album")
    }

    func testWhitespaceOnlyFileNameFallsBackToUntitled() {
        let track = AudioTrack(url: URL(fileURLWithPath: "/music/   .mp3"))
        XCTAssertEqual(track.title, "Untitled")
    }

    func testTitleWithNewlinesAndTabsIsTrimmed() {
        let track = AudioTrack(url: URL(fileURLWithPath: "/a.mp3"), title: "\n\tEpisode\t\n")
        XCTAssertEqual(track.title, "Episode")
    }

    func testNewlineOnlyTitleFallsBackToFileName() {
        let track = AudioTrack(url: URL(fileURLWithPath: "/music/Fallback.mp3"), title: "\n")
        XCTAssertEqual(track.title, "Fallback")
    }

    func testArtistAndAlbumAreTrimmedAndKept() {
        let track = AudioTrack(url: URL(fileURLWithPath: "/a.mp3"), artist: "  Band ", album: "\tRecord\n")
        XCTAssertEqual(track.artist, "Band")
        XCTAssertEqual(track.album, "Record")
        XCTAssertEqual(track.displayArtist, "Band")
    }

    func testExplicitIDIsPreservedAndURLIsStored() {
        let id = UUID()
        let url = URL(fileURLWithPath: "/music/a.mp3")
        let track = AudioTrack(id: id, url: url)
        XCTAssertEqual(track.id, id)
        XCTAssertEqual(track.url, url)
    }

    func testTracksWithDifferentIDsAreNotEqual() {
        let url = URL(fileURLWithPath: "/music/a.mp3")
        XCTAssertNotEqual(AudioTrack(url: url), AudioTrack(url: url))
    }

    func testNegativeInfinityDurationBecomesZero() {
        XCTAssertEqual(AudioTrack(url: URL(fileURLWithPath: "/a.mp3"), duration: -.infinity).duration, 0)
    }
}
