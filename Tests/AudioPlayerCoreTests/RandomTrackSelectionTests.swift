import XCTest
@testable import AudioPlayerCore

private struct CountingGenerator: RandomNumberGenerator {
    var state: UInt64 = 0x2545F4914F6CDD1D

    mutating func next() -> UInt64 {
        state ^= state << 13
        state ^= state >> 7
        state ^= state << 17
        return state
    }
}

final class RandomTrackSelectionTests: XCTestCase {
    private func track(_ title: String) -> AudioTrack {
        AudioTrack(url: URL(fileURLWithPath: "/lib/\(title).m4a"), title: title, duration: 600, kind: .podcast)
    }

    func testCandidatesKeepPlayableTracksInListOrder() {
        let tracks = [track("A"), track("B"), track("C")]
        XCTAssertEqual(RandomTrackSelection.candidates(from: tracks, failedIDs: [], currentID: nil).map(\.title), ["A", "B", "C"])
    }

    func testCandidatesLeaveOutFailedTracks() {
        let tracks = [track("A"), track("B"), track("C")]
        XCTAssertEqual(RandomTrackSelection.candidates(from: tracks, failedIDs: [tracks[1].id], currentID: nil).map(\.title), ["A", "C"])
    }

    func testCandidatesLeaveOutTheCurrentTrackWhenOthersCanPlay() {
        let tracks = [track("A"), track("B"), track("C")]
        XCTAssertEqual(RandomTrackSelection.candidates(from: tracks, failedIDs: [], currentID: tracks[0].id).map(\.title), ["B", "C"])
    }

    func testCandidatesKeepTheCurrentTrackWhenItIsTheOnlyPlayableOne() {
        let tracks = [track("A"), track("B")]
        XCTAssertEqual(RandomTrackSelection.candidates(from: tracks, failedIDs: [tracks[1].id], currentID: tracks[0].id).map(\.title), ["A"])
    }

    func testCandidatesCountARepeatedTrackOnce() {
        let a = track("A")
        let b = track("B")
        XCTAssertEqual(RandomTrackSelection.candidates(from: [a, b, a], failedIDs: [], currentID: nil).map(\.title), ["A", "B"])
    }

    func testCandidatesAreEmptyWhenEveryTrackFailed() {
        let tracks = [track("A"), track("B")]
        XCTAssertTrue(RandomTrackSelection.candidates(from: tracks, failedIDs: Set(tracks.map(\.id)), currentID: nil).isEmpty)
    }

    func testChoosingByIndexWrapsAroundBothEnds() {
        let tracks = [track("A"), track("B"), track("C")]
        XCTAssertEqual(RandomTrackSelection.track(in: tracks, at: 1)?.title, "B")
        XCTAssertEqual(RandomTrackSelection.track(in: tracks, at: 3)?.title, "A")
        XCTAssertEqual(RandomTrackSelection.track(in: tracks, at: 4)?.title, "B")
        XCTAssertEqual(RandomTrackSelection.track(in: tracks, at: -1)?.title, "C")
        XCTAssertNil(RandomTrackSelection.track(in: [], at: 0))
    }

    func testRandomTrackAlwaysComesFromTheCandidates() {
        let tracks = [track("A"), track("B"), track("C"), track("D")]
        var generator = CountingGenerator()
        var picked = Set<String>()
        for _ in 0..<200 {
            let choice = RandomTrackSelection.randomTrack(in: tracks, using: &generator)
            XCTAssertNotNil(choice)
            if let choice {
                XCTAssertTrue(tracks.contains(choice))
                picked.insert(choice.title)
            }
        }
        XCTAssertEqual(picked, ["A", "B", "C", "D"])
    }

    func testRandomTrackWithOneCandidateAlwaysReturnsIt() {
        let only = track("Only")
        var generator = CountingGenerator()
        XCTAssertEqual(RandomTrackSelection.randomTrack(in: [only], using: &generator), only)
    }

    func testRandomTrackFromNoCandidatesReturnsNothing() {
        var generator = CountingGenerator()
        XCTAssertNil(RandomTrackSelection.randomTrack(in: [], using: &generator))
    }
}
