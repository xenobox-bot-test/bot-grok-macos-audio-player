import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class UpNextTimeLeftStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1

    func load(url: URL) throws {
        isLoaded = true
        isPlaying = false
        let durations: [String: TimeInterval] = ["a": 1800, "b": 600, "c": 1200, "d": 300]
        duration = durations[url.deletingPathExtension().lastPathComponent] ?? 600
        currentTime = 0
    }

    func play() -> Bool {
        guard isLoaded else { return false }
        isPlaying = true
        return true
    }

    func pause() { isPlaying = false }

    func stop() {
        isPlaying = false
        currentTime = 0
    }
}

@MainActor
final class PlayerViewModelUpNextTimeLeftTests: XCTestCase {
    private var engine: UpNextTimeLeftStubEngine!
    private var tracks: [AudioTrack] = []
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = UpNextTimeLeftStubEngine()
        let durations: [TimeInterval] = [1800, 600, 1200, 300]
        tracks = zip(["a", "b", "c", "d"], durations).map { name, duration in
            AudioTrack(url: URL(fileURLWithPath: "/lib/\(name).m4a"), title: name.uppercased(), album: "Daily Tech", duration: duration, kind: .podcast)
        }
        model = makeModel(currentIndex: 0)
    }

    private func makeModel(currentIndex: Int?) -> PlayerViewModel {
        let controller = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: currentIndex.map { tracks[$0].id }),
            engine: engine
        )
        return PlayerViewModel(library: tracks, controller: controller)
    }

    func testSummaryAddsTimeLeftForTheCurrentTrackAndUpcomingTracks() {
        XCTAssertEqual(model.upNextCount, 3)
        XCTAssertEqual(model.upNextTimeLeft.mediaSeconds, 1800 + 600 + 1200 + 300)
        XCTAssertEqual(model.upNextSummaryWithTimeLeftText, "3 tracks up next, 1 hr 5 min left")
    }

    func testSeekingForwardReducesTheTimeLeft() {
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
        XCTAssertTrue(model.seek(to: 600))
        XCTAssertEqual(model.upNextTimeLeft.currentTrackRemaining, 1200)
        XCTAssertEqual(model.upNextSummaryWithTimeLeftText, "3 tracks up next, 55 min left")
    }

    func testMovingToTheNextTrackDropsTheFinishedTrackFromTheTimeLeft() {
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[1].id))
        XCTAssertEqual(model.currentTrack?.id, tracks[1].id)
        XCTAssertEqual(model.upNextSummaryWithTimeLeftText, "2 tracks up next, 35 min left")
    }

    func testFasterSpeedShowsListeningTimeAtThatSpeed() {
        model.setRate(2)
        XCTAssertEqual(model.upNextSummaryWithTimeLeftText, "3 tracks up next, 32 min 30 sec left at 2.0x")
        XCTAssertEqual(
            model.upNextTimeLeftDetailText,
            "30 min left in the current track, 35 min in 3 upcoming tracks, about 32 min 30 sec of listening at 2.0x"
        )
    }

    func testLastTrackInTheQueueCountsOnlyItsOwnRemainder() {
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[3].id))
        XCTAssertEqual(model.upNextCount, 0)
        XCTAssertEqual(model.upNextSummaryWithTimeLeftText, "Nothing up next, 5 min left")
    }

    func testClearingUpNextLeavesOnlyTheCurrentTrackRemainder() {
        XCTAssertGreaterThan(model.clearUpNext(), 0)
        XCTAssertEqual(model.upNextSummaryWithTimeLeftText, "Nothing up next, 30 min left")
    }

    func testQueueWithoutACurrentTrackCountsEveryQueuedTrack() {
        let fresh = makeModel(currentIndex: nil)
        if fresh.currentTrack == nil {
            XCTAssertEqual(fresh.upNextTimeLeft.currentTrackRemaining, 0)
            XCTAssertEqual(fresh.upNextTimeLeft.mediaSeconds, fresh.upNextTracks.reduce(0) { $0 + $1.duration })
        } else {
            XCTAssertEqual(fresh.upNextTimeLeft.mediaSeconds, 3900)
        }
    }

    func testEmptyQueueHasNoTimeLeftSuffix() {
        for track in tracks {
            model.removeFromQueue(trackID: track.id)
        }
        XCTAssertTrue(model.queue.isEmpty)
        XCTAssertEqual(model.upNextSummaryWithTimeLeftText, "Nothing up next")
        XCTAssertNil(model.upNextTimeLeftDetailText)
    }

    func testDetailTextDescribesCurrentAndUpcomingParts() {
        XCTAssertEqual(model.upNextTimeLeftDetailText, "30 min left in the current track, 35 min in 3 upcoming tracks")
    }
}
