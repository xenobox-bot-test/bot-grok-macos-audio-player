import XCTest
@testable import AudioPlayerCore

@MainActor
final class SavedQueuePlaylistTests: XCTestCase {
    private let first = AudioTrack(url: URL(fileURLWithPath: "/lib/one.m4a"), title: "One")
    private let second = AudioTrack(url: URL(fileURLWithPath: "/lib/two.m4a"), title: "Two")
    private let third = AudioTrack(url: URL(fileURLWithPath: "/lib/three.m4a"), title: "Three")

    func testSuggestedNameStartsAtQueueAndUsesTheLowestFreeNumber() {
        XCTAssertEqual(SavedQueuePlaylist.suggestedName(existing: []), "Queue")
        XCTAssertEqual(SavedQueuePlaylist.suggestedName(existing: [UserPlaylist(name: "queue")]), "Queue 2")
        XCTAssertEqual(SavedQueuePlaylist.suggestedName(existing: [UserPlaylist(name: "Queue"), UserPlaylist(name: "Queue 2")]), "Queue 3")
    }

    func testPlanKeepsPlaylistOrderWhenThePlayingTrackIsInThePlaylist() {
        let plan = SavedQueuePlaylist.plan(playlistTracks: [second, first], currentTrack: first)
        XCTAssertEqual(plan.tracks.map(\.id), [second.id, first.id])
        XCTAssertFalse(plan.keptCurrentTrackOutsidePlaylist)
    }

    func testPlanPutsThePlayingTrackFirstWhenItIsNotInThePlaylist() {
        let plan = SavedQueuePlaylist.plan(playlistTracks: [second, first, second], currentTrack: third)
        XCTAssertEqual(plan.tracks.map(\.id), [third.id, second.id, first.id])
        XCTAssertTrue(plan.keptCurrentTrackOutsidePlaylist)
    }

    func testPlanWithoutAPlayingTrackUsesThePlaylistOnly() {
        let plan = SavedQueuePlaylist.plan(playlistTracks: [first], currentTrack: nil)
        XCTAssertEqual(plan.tracks.map(\.id), [first.id])
        XCTAssertFalse(plan.keptCurrentTrackOutsidePlaylist)
    }

    func testStatusTexts() {
        XCTAssertEqual(SavedQueuePlaylist.savedStatusText(name: "Queue", trackCount: 1), "Saved the queue as Queue with 1 track")
        XCTAssertEqual(SavedQueuePlaylist.restoredStatusText(name: "Queue", playlistTrackCount: 3, keptCurrentTrackOutsidePlaylist: false), "Loaded Queue into the queue with 3 tracks")
        XCTAssertEqual(SavedQueuePlaylist.restoredStatusText(name: "Queue", playlistTrackCount: 3, keptCurrentTrackOutsidePlaylist: true), "Loaded Queue into the queue with 3 tracks, keeping the playing track first")
        XCTAssertEqual(SavedQueuePlaylist.appendedStatusText(name: "Queue", addedCount: 2, alreadyQueuedCount: 1), "Added 2 tracks from Queue to the end of the queue, 1 already queued")
        XCTAssertEqual(SavedQueuePlaylist.appendedStatusText(name: "Queue", addedCount: 0, alreadyQueuedCount: 2), "Every track in Queue is already in the queue")
    }

    func testControllerReplaceQueueKeepsThePlayingTrackSelected() {
        let controller = PlaybackController(playlist: Playlist(tracks: [first, second], currentTrackID: first.id), engine: SavedQueueTestEngine())
        XCTAssertTrue(controller.replaceQueue(with: [first, third], keepingCurrent: first.id))
        XCTAssertEqual(controller.queue.map(\.id), [first.id, third.id])
        XCTAssertEqual(controller.currentTrack?.id, first.id)
        XCTAssertFalse(controller.replaceQueue(with: [first, third], keepingCurrent: first.id))
    }
}

@MainActor
private final class SavedQueueTestEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1
    var pan: Float = 0

    func load(url: URL) throws { isLoaded = true }
    func play() -> Bool { isPlaying = true; return true }
    func pause() { isPlaying = false }
    func stop() { isPlaying = false }
}
