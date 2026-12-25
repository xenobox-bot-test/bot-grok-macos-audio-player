import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class RandomPlayStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1

    func load(url: URL) throws {
        isLoaded = true
        isPlaying = false
        duration = 600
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
final class PlayerViewModelRandomPlayTests: XCTestCase {
    private var tracks: [AudioTrack] = []
    private var model: PlayerViewModel!

    override func setUp() async throws {
        tracks = ["a", "b", "c", "d"].map {
            AudioTrack(url: URL(fileURLWithPath: "/lib/\($0).m4a"), title: $0.uppercased(), album: "Morning Show", duration: 600, kind: .podcast)
        }
        let controller = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: tracks[0].id),
            engine: RandomPlayStubEngine()
        )
        model = PlayerViewModel(library: tracks, controller: controller)
    }

    func testCandidatesSkipTheCurrentTrack() {
        XCTAssertEqual(model.currentTrack?.id, tracks[0].id)
        XCTAssertEqual(model.randomPlayCandidates.map(\.title), ["B", "C", "D"])
        XCTAssertTrue(model.canPlayRandomVisibleTrack)
        XCTAssertEqual(model.playRandomButtonTitle, "Play Random")
        XCTAssertEqual(model.playRandomHelp, "Plays one of the 3 playable tracks shown in this list")
    }

    func testChoosingAnIndexStartsThatCandidate() {
        XCTAssertTrue(model.playRandomVisibleTrack(choosingIndex: 1))
        XCTAssertEqual(model.currentTrack?.id, tracks[2].id)
        XCTAssertTrue(model.isPlaying)
    }

    func testChoosingAnIndexPastTheEndWrapsToTheFirstCandidate() {
        XCTAssertTrue(model.playRandomVisibleTrack(choosingIndex: 3))
        XCTAssertEqual(model.currentTrack?.id, tracks[1].id)
    }

    func testPlayRandomStartsATrackOtherThanTheCurrentOne() {
        for _ in 0..<20 {
            XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
            XCTAssertTrue(model.playRandomVisibleTrack())
            XCTAssertNotEqual(model.currentTrack?.id, tracks[0].id)
            XCTAssertTrue(tracks.contains { $0.id == model.currentTrack?.id })
        }
    }

    func testCandidatesFollowTheSearchAndFiltersOfTheList() {
        model.searchText = "c"
        XCTAssertEqual(model.randomPlayCandidates.map(\.title), ["C"])
        XCTAssertEqual(model.playRandomHelp, "Plays one of the 1 playable track shown in this list")
        XCTAssertTrue(model.playRandomVisibleTrack())
        XCTAssertEqual(model.currentTrack?.id, tracks[2].id)
    }

    func testSearchWithNoMatchesLeavesNothingToPlayAtRandom() {
        model.searchText = "nothing here"
        XCTAssertTrue(model.randomPlayCandidates.isEmpty)
        XCTAssertFalse(model.canPlayRandomVisibleTrack)
        XCTAssertEqual(model.playRandomHelp, "No playable tracks in this list")
        XCTAssertFalse(model.playRandomVisibleTrack())
        XCTAssertFalse(model.playRandomVisibleTrack(choosingIndex: 0))
    }

    func testDurationFilterNarrowsTheRandomChoice() {
        model.setLibraryDurationFilter(.over45Minutes)
        XCTAssertTrue(model.randomPlayCandidates.isEmpty)
        XCTAssertFalse(model.canPlayRandomVisibleTrack)
    }

    func testASingleVisibleTrackThatIsCurrentCanStillBeReplayed() {
        model.searchText = "a"
        XCTAssertEqual(model.randomPlayCandidates.map(\.title), ["A"])
        XCTAssertTrue(model.playRandomVisibleTrack())
        XCTAssertEqual(model.currentTrack?.id, tracks[0].id)
        XCTAssertTrue(model.isPlaying)
    }

    func testRandomPlayAddsALibraryTrackThatIsNotInTheQueue() {
        model.removeFromQueue(trackID: tracks[3].id)
        XCTAssertFalse(model.queue.contains { $0.id == tracks[3].id })
        model.searchText = "d"
        XCTAssertTrue(model.playRandomVisibleTrack())
        XCTAssertEqual(model.currentTrack?.id, tracks[3].id)
        XCTAssertTrue(model.queue.contains { $0.id == tracks[3].id })
    }
}
