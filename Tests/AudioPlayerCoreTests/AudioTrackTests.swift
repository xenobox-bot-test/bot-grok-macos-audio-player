import XCTest
@testable import AudioPlayerCore

final class AudioTrackTests: XCTestCase {
    func testExplicitTitleIsTrimmedAndKept() {
        let track = AudioTrack(url: URL(fileURLWithPath: "/music/file.mp3"), title: "  Night Drive  ")
        XCTAssertEqual(track.title, "Night Drive")
    }

    func testMissingTitleFallsBackToFileNameWithoutExtension() {
        let track = AudioTrack(url: URL(fileURLWithPath: "/music/Episode 12.m4a"))
        XCTAssertEqual(track.title, "Episode 12")
    }

    func testBlankTitleFallsBackToFileName() {
        let track = AudioTrack(url: URL(fileURLWithPath: "/music/Intro.wav"), title: "   ")
        XCTAssertEqual(track.title, "Intro")
    }

    func testBlankArtistAndAlbumBecomeNilAndDisplayUnknownArtist() {
        let track = AudioTrack(url: URL(fileURLWithPath: "/a.mp3"), artist: " ", album: "")
        XCTAssertNil(track.artist)
        XCTAssertNil(track.album)
        XCTAssertEqual(track.displayArtist, "Unknown Artist")
    }

    func testNegativeAndNonFiniteDurationsBecomeZero() {
        XCTAssertEqual(AudioTrack(url: URL(fileURLWithPath: "/a.mp3"), duration: -5).duration, 0)
        XCTAssertEqual(AudioTrack(url: URL(fileURLWithPath: "/a.mp3"), duration: .infinity).duration, 0)
        XCTAssertEqual(AudioTrack(url: URL(fileURLWithPath: "/a.mp3"), duration: .nan).duration, 0)
        XCTAssertEqual(AudioTrack(url: URL(fileURLWithPath: "/a.mp3"), duration: 42.5).duration, 42.5)
    }
}
