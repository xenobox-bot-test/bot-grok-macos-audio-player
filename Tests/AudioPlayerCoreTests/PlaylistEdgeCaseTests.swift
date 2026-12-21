import XCTest
@testable import AudioPlayerCore

final class PlaylistEdgeCaseTests: XCTestCase {
    private func track(_ name: String, duration: TimeInterval = 60) -> AudioTrack {
        AudioTrack(url: URL(fileURLWithPath: "/lib/\(name).mp3"), duration: duration)
    }

    func testInitKeepsKnownCurrentTrack() {
        let a = track("a"), b = track("b")
        let list = Playlist(tracks: [a, b], currentTrackID: b.id)
        XCTAssertEqual(list.currentTrackID, b.id)
        XCTAssertEqual(list.currentIndex, 1)
        XCTAssertEqual(list.currentTrack, b)
    }

    func testInitKeepsFirstOccurrenceOrderWhenDuplicatesExist() {
        let a = track("a"), b = track("b")
        let list = Playlist(tracks: [b, a, b, a])
        XCTAssertEqual(list.tracks.map(\.id), [b.id, a.id])
    }

    func testInsertAtStartAndAtEnd() {
        let a = track("a"), b = track("b"), c = track("c")
        var list = Playlist(tracks: [b])
        XCTAssertTrue(list.insert(a, at: 0))
        XCTAssertTrue(list.insert(c, at: list.count))
        XCTAssertEqual(list.tracks.map(\.id), [a.id, b.id, c.id])
    }

    func testInsertIntoEmptyPlaylistAtZero() {
        let a = track("a")
        var list = Playlist()
        XCTAssertTrue(list.insert(a, at: 0))
        XCTAssertEqual(list.tracks, [a])
    }

    func testInsertDoesNotChangeCurrentTrack() {
        let a = track("a"), b = track("b"), c = track("c")
        var list = Playlist(tracks: [a, b], currentTrackID: b.id)
        list.insert(c, at: 0)
        XCTAssertEqual(list.currentTrackID, b.id)
        XCTAssertEqual(list.currentIndex, 2)
    }

    func testInsertRejectsDuplicateID() {
        let a = track("a")
        var list = Playlist(tracks: [a])
        XCTAssertFalse(list.insert(a, at: 0))
        XCTAssertEqual(list.count, 1)
    }

    func testAppendDoesNotSelectTrackAutomatically() {
        var list = Playlist()
        list.append(track("a"))
        XCTAssertNil(list.currentTrackID)
        XCTAssertNil(list.currentIndex)
    }

    func testMoveToSameIndexSucceedsWithoutChange() {
        let a = track("a"), b = track("b")
        var list = Playlist(tracks: [a, b])
        XCTAssertTrue(list.move(from: 1, to: 1))
        XCTAssertEqual(list.tracks.map(\.id), [a.id, b.id])
    }

    func testMoveLastToFirstAndFirstToLast() {
        let a = track("a"), b = track("b"), c = track("c")
        var list = Playlist(tracks: [a, b, c])
        XCTAssertTrue(list.move(from: 2, to: 0))
        XCTAssertEqual(list.tracks.map(\.id), [c.id, a.id, b.id])
        XCTAssertTrue(list.move(from: 0, to: 2))
        XCTAssertEqual(list.tracks.map(\.id), [a.id, b.id, c.id])
    }

    func testMoveRejectsDestinationEqualToCountAndNegativeIndices() {
        let a = track("a"), b = track("b")
        var list = Playlist(tracks: [a, b])
        XCTAssertFalse(list.move(from: 0, to: 2))
        XCTAssertFalse(list.move(from: 0, to: -1))
        XCTAssertFalse(list.move(from: -1, to: 0))
        XCTAssertFalse(list.move(from: 1, to: 5))
        XCTAssertEqual(list.tracks.map(\.id), [a.id, b.id])
    }

    func testMoveOnEmptyPlaylistFails() {
        var list = Playlist()
        XCTAssertFalse(list.move(from: 0, to: 0))
    }

    func testMovingCurrentTrackKeepsItSelected() {
        let a = track("a"), b = track("b"), c = track("c")
        var list = Playlist(tracks: [a, b, c], currentTrackID: b.id)
        list.move(from: 1, to: 0)
        XCTAssertEqual(list.currentTrackID, b.id)
        XCTAssertEqual(list.currentIndex, 0)
    }

    func testRemovingTrackBeforeCurrentKeepsCurrentTrack() {
        let a = track("a"), b = track("b"), c = track("c")
        var list = Playlist(tracks: [a, b, c], currentTrackID: c.id)
        XCTAssertEqual(list.remove(id: a.id), a)
        XCTAssertEqual(list.currentTrackID, c.id)
        XCTAssertEqual(list.currentIndex, 1)
    }

    func testRemovingFromPlaylistWithoutSelectionKeepsNoSelection() {
        let a = track("a"), b = track("b")
        var list = Playlist(tracks: [a, b])
        list.remove(id: a.id)
        XCTAssertNil(list.currentTrackID)
    }

    func testRemovingOnlyTrackClearsSelection() {
        let a = track("a")
        var list = Playlist(tracks: [a], currentTrackID: a.id)
        XCTAssertEqual(list.remove(id: a.id), a)
        XCTAssertTrue(list.isEmpty)
        XCTAssertNil(list.currentTrackID)
    }

    func testSingleTrackWrapsToItself() {
        let a = track("a")
        var list = Playlist(tracks: [a], currentTrackID: a.id)
        XCTAssertNil(list.selectNext())
        XCTAssertNil(list.selectPrevious())
        XCTAssertEqual(list.selectNext(wraps: true), a)
        XCTAssertEqual(list.selectPrevious(wraps: true), a)
    }

    func testSelectNextFromMiddleTrack() {
        let a = track("a"), b = track("b"), c = track("c")
        var list = Playlist(tracks: [a, b, c], currentTrackID: a.id)
        XCTAssertEqual(list.selectNext(), b)
        XCTAssertEqual(list.selectPrevious(), a)
        XCTAssertEqual(list.selectPrevious(wraps: true), c)
    }

    func testTotalDurationOfEmptyPlaylistIsZero() {
        XCTAssertEqual(Playlist().totalDuration, 0)
    }

    func testContainsReflectsRemoval() {
        let a = track("a")
        var list = Playlist(tracks: [a])
        XCTAssertTrue(list.contains(a.id))
        list.remove(id: a.id)
        XCTAssertFalse(list.contains(a.id))
    }
}
