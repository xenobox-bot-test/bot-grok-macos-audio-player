import XCTest
@testable import AudioPlayerCore

final class PlaylistTests: XCTestCase {
    private func track(_ name: String, duration: TimeInterval = 60) -> AudioTrack {
        AudioTrack(url: URL(fileURLWithPath: "/lib/\(name).mp3"), duration: duration)
    }

    func testInitDropsDuplicateIDsAndUnknownCurrentTrack() {
        let a = track("a")
        let list = Playlist(tracks: [a, a], currentTrackID: UUID())
        XCTAssertEqual(list.count, 1)
        XCTAssertNil(list.currentTrackID)
    }

    func testAppendRejectsDuplicateTrack() {
        let a = track("a")
        var list = Playlist()
        XCTAssertTrue(list.append(a))
        XCTAssertFalse(list.append(a))
        XCTAssertEqual(list.count, 1)
    }

    func testInsertAtBoundsAndRejectsOutOfRange() {
        let a = track("a"), b = track("b"), c = track("c")
        var list = Playlist(tracks: [a, c])
        XCTAssertTrue(list.insert(b, at: 1))
        XCTAssertEqual(list.tracks.map(\.id), [a.id, b.id, c.id])
        XCTAssertFalse(list.insert(track("d"), at: 9))
        XCTAssertFalse(list.insert(track("e"), at: -1))
    }

    func testTotalDurationSumsTracks() {
        let list = Playlist(tracks: [track("a", duration: 10), track("b", duration: 2.5)])
        XCTAssertEqual(list.totalDuration, 12.5)
    }

    func testRemovingCurrentTrackSelectsFollowingTrack() {
        let a = track("a"), b = track("b"), c = track("c")
        var list = Playlist(tracks: [a, b, c], currentTrackID: b.id)
        XCTAssertEqual(list.remove(id: b.id), b)
        XCTAssertEqual(list.currentTrackID, c.id)
    }

    func testRemovingCurrentLastTrackSelectsNewLastTrack() {
        let a = track("a"), b = track("b")
        var list = Playlist(tracks: [a, b], currentTrackID: b.id)
        list.remove(id: b.id)
        XCTAssertEqual(list.currentTrackID, a.id)
        list.remove(id: a.id)
        XCTAssertNil(list.currentTrackID)
        XCTAssertTrue(list.isEmpty)
    }

    func testRemovingNonCurrentTrackKeepsSelection() {
        let a = track("a"), b = track("b")
        var list = Playlist(tracks: [a, b], currentTrackID: b.id)
        list.remove(id: a.id)
        XCTAssertEqual(list.currentTrackID, b.id)
        XCTAssertNil(list.remove(id: UUID()))
    }

    func testMoveReordersAndKeepsCurrentTrack() {
        let a = track("a"), b = track("b"), c = track("c")
        var list = Playlist(tracks: [a, b, c], currentTrackID: a.id)
        XCTAssertTrue(list.move(from: 0, to: 2))
        XCTAssertEqual(list.tracks.map(\.id), [b.id, c.id, a.id])
        XCTAssertEqual(list.currentIndex, 2)
        XCTAssertFalse(list.move(from: 5, to: 0))
    }

    func testSelectRejectsUnknownTrack() {
        let a = track("a")
        var list = Playlist(tracks: [a])
        XCTAssertFalse(list.select(id: UUID()))
        XCTAssertTrue(list.select(id: a.id))
        XCTAssertEqual(list.currentTrack, a)
    }

    func testSelectNextStopsAtEndUnlessWrapping() {
        let a = track("a"), b = track("b")
        var list = Playlist(tracks: [a, b])
        XCTAssertEqual(list.selectNext(), a)
        XCTAssertEqual(list.selectNext(), b)
        XCTAssertNil(list.selectNext())
        XCTAssertEqual(list.currentTrackID, b.id)
        XCTAssertEqual(list.selectNext(wraps: true), a)
    }

    func testSelectPreviousStopsAtStartUnlessWrapping() {
        let a = track("a"), b = track("b")
        var list = Playlist(tracks: [a, b])
        XCTAssertEqual(list.selectPrevious(), b)
        XCTAssertEqual(list.selectPrevious(), a)
        XCTAssertNil(list.selectPrevious())
        XCTAssertEqual(list.selectPrevious(wraps: true), b)
    }

    func testNavigationOnEmptyPlaylistReturnsNil() {
        var list = Playlist()
        XCTAssertNil(list.selectNext())
        XCTAssertNil(list.selectPrevious())
    }

    func testRemoveAllClearsTracksAndSelection() {
        let a = track("a")
        var list = Playlist(tracks: [a], currentTrackID: a.id)
        list.removeAll()
        XCTAssertTrue(list.isEmpty)
        XCTAssertNil(list.currentTrackID)
    }
}
