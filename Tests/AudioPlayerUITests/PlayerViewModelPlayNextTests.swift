import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class PlayNextStubEngine: AudioEngine {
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
final class PlayerViewModelPlayNextTests: XCTestCase {
    private var engine: PlayNextStubEngine!
    private var tracks: [AudioTrack] = []
    private var outside: AudioTrack!
    private var model: PlayerViewModel!

    override func setUp() async throws {
        engine = PlayNextStubEngine()
        tracks = ["a", "b", "c", "d"].map { AudioTrack(url: URL(fileURLWithPath: "/lib/\($0).m4a"), title: $0.uppercased(), album: "Daily Tech", duration: 600, kind: .podcast) }
        outside = AudioTrack(url: URL(fileURLWithPath: "/lib/e.m4a"), title: "E", album: "Daily Tech", duration: 600, kind: .podcast)
        let controller = PlaybackController(
            playlist: Playlist(tracks: tracks, currentTrackID: tracks[0].id),
            engine: engine
        )
        model = PlayerViewModel(library: tracks + [outside], controller: controller)
    }

    private func queueTitles() -> [String] {
        model.queue.map(\.title)
    }

    func testPlayNextFromLibraryInsertsTrackRightAfterPlayingTrack() {
        XCTAssertTrue(model.playNextFromLibrary(trackID: outside.id))
        XCTAssertEqual(queueTitles(), ["A", "E", "B", "C", "D"])
        XCTAssertEqual(model.currentTrack?.id, tracks[0].id)
    }

    func testPlayNextMovesQueuedTrackRightAfterPlayingTrack() {
        XCTAssertTrue(model.playNextFromLibrary(trackID: tracks[3].id))
        XCTAssertEqual(queueTitles(), ["A", "D", "B", "C"])
    }

    func testPlayNextDoesNotInterruptPlayback() {
        XCTAssertTrue(model.playFromLibrary(trackID: tracks[0].id))
        XCTAssertTrue(model.isPlaying)
        XCTAssertTrue(model.playNextFromLibrary(trackID: tracks[2].id))
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.currentTrack?.id, tracks[0].id)
    }

    func testCurrentTrackCannotPlayNext() {
        XCTAssertFalse(model.canPlayNext(trackID: tracks[0].id))
        XCTAssertFalse(model.playNextFromLibrary(trackID: tracks[0].id))
        XCTAssertEqual(queueTitles(), ["A", "B", "C", "D"])
    }

    func testUnknownTrackCannotPlayNext() {
        let unknown = UUID()
        XCTAssertFalse(model.canPlayNext(trackID: unknown))
        XCTAssertFalse(model.playNextFromLibrary(trackID: unknown))
    }

    func testTrackAlreadyPlayingNextShowsPlaysNextAndIsDisabled() {
        XCTAssertTrue(model.isNextUp(trackID: tracks[1].id))
        XCTAssertEqual(model.playNextMenuTitle(for: tracks[1].id), "Plays Next")
        XCTAssertFalse(model.canPlayNext(trackID: tracks[1].id))
    }

    func testOtherTracksOfferPlayNext() {
        XCTAssertEqual(model.playNextMenuTitle(for: tracks[2].id), "Play Next")
        XCTAssertTrue(model.canPlayNext(trackID: tracks[2].id))
        XCTAssertTrue(model.canPlayNext(trackID: outside.id))
    }

    func testPlayNextUpdatesWhichTrackPlaysNext() {
        XCTAssertTrue(model.playNextFromLibrary(trackID: tracks[3].id))
        XCTAssertTrue(model.isNextUp(trackID: tracks[3].id))
        XCTAssertFalse(model.isNextUp(trackID: tracks[1].id))
        XCTAssertTrue(model.canPlayNext(trackID: tracks[1].id))
    }

    func testLatestPlayNextTakesPriorityOverEarlierPlayNext() {
        XCTAssertTrue(model.playNextFromLibrary(trackID: outside.id))
        XCTAssertTrue(model.playNextFromLibrary(trackID: tracks[3].id))
        XCTAssertEqual(queueTitles(), ["A", "D", "E", "B", "C"])
    }

    func testPlayNextBumpsRevisionSoViewsRefresh() {
        let before = model.revision
        XCTAssertTrue(model.playNextFromLibrary(trackID: tracks[2].id))
        XCTAssertGreaterThan(model.revision, before)
    }

    func testPlayNextWhileShuffledMakesTrackNextInShuffleOrder() {
        model.toggleShuffle()
        XCTAssertTrue(model.isShuffleEnabled)
        let candidates = tracks[1...].filter { !model.isNextUp(trackID: $0.id) }
        let target = candidates.last!
        XCTAssertTrue(model.playNextFromLibrary(trackID: target.id))
        XCTAssertTrue(model.isNextUp(trackID: target.id))
        model.next()
        XCTAssertEqual(model.currentTrack?.id, target.id)
    }
}

@MainActor
final class PlayerViewModelPlayNextBeforePlaybackStartsTests: XCTestCase {
    private func makeModel(tracks: [AudioTrack]) -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: tracks), engine: PlayNextStubEngine())
        return PlayerViewModel(library: tracks, controller: controller)
    }

    func testPlayNextWhileShuffledBeforePlaybackStartsPlaysChosenTrackOnNext() {
        let tracks = ["a", "b", "c", "d"].map { AudioTrack(url: URL(fileURLWithPath: "/lib/($0).m4a"), title: $0.uppercased(), album: "Daily Tech", duration: 600, kind: .podcast) }
        for _ in 0..<20 {
            let model = makeModel(tracks: tracks)
            XCTAssertNil(model.currentTrack)
            model.toggleShuffle()
            let target = tracks.first { model.canPlayNext(trackID: $0.id) }!
            XCTAssertTrue(model.playNextFromLibrary(trackID: target.id))
            XCTAssertEqual(model.playNextMenuTitle(for: target.id), "Plays Next")
            model.next()
            XCTAssertEqual(model.currentTrack?.id, target.id)
        }
    }
}
