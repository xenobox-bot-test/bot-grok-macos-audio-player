import XCTest
@testable import AudioPlayerCore

private struct ScriptedGenerator: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return state
    }
}

private struct ConstantGenerator: RandomNumberGenerator {
    mutating func next() -> UInt64 { 0 }
}

final class UpNextShuffleTests: XCTestCase {
    private let ids = (0..<6).map { _ in UUID() }

    func testShuffleKeepsTheSameTracks() {
        var generator = ScriptedGenerator(state: 7)
        let shuffled = UpNextShuffle.shuffledIDs(ids, using: &generator)
        XCTAssertEqual(shuffled.count, ids.count)
        XCTAssertEqual(Set(shuffled), Set(ids))
    }

    func testShuffleAlwaysChangesTheOrderWhenThereAreTwoOrMoreTracks() {
        for seed in 0..<200 {
            var generator = ScriptedGenerator(state: UInt64(seed))
            XCTAssertNotEqual(UpNextShuffle.shuffledIDs(ids, using: &generator), ids, "seed \(seed)")
        }
        let pair = Array(ids.prefix(2))
        for seed in 0..<50 {
            var generator = ScriptedGenerator(state: UInt64(seed))
            XCTAssertEqual(UpNextShuffle.shuffledIDs(pair, using: &generator), Array(pair.reversed()), "seed \(seed)")
        }
    }

    func testShuffleFallsBackToRotatingWhenRandomOrderNeverChanges() {
        var generator = ConstantGenerator()
        let shuffled = UpNextShuffle.shuffledIDs(ids, using: &generator)
        XCTAssertNotEqual(shuffled, ids)
        XCTAssertEqual(Set(shuffled), Set(ids))
    }

    func testShuffleLeavesFewerThanTwoTracksAlone() {
        var generator = ScriptedGenerator(state: 3)
        XCTAssertEqual(UpNextShuffle.shuffledIDs([], using: &generator), [])
        let single = [ids[0]]
        XCTAssertEqual(UpNextShuffle.shuffledIDs(single, using: &generator), single)
    }

    func testSystemShuffleChangesTheOrderAndKeepsTheTracks() {
        let shuffled = UpNextShuffle.shuffledIDs(ids)
        XCTAssertNotEqual(shuffled, ids)
        XCTAssertEqual(Set(shuffled), Set(ids))
    }

    func testStatusAndHelpTexts() {
        XCTAssertEqual(UpNextShuffle.shuffledText(count: 1), "Shuffled Up Next (1 track)")
        XCTAssertEqual(UpNextShuffle.shuffledText(count: 4), "Shuffled Up Next (4 tracks)")
        XCTAssertEqual(UpNextShuffle.buttonHelp(upcomingCount: 1), "Up Next needs at least two tracks to shuffle")
        XCTAssertEqual(UpNextShuffle.buttonHelp(upcomingCount: 4), "Shuffle the 4 tracks in Up Next without changing the track playing")
        XCTAssertEqual(UpNextShuffle.restoredText, "Restored the Up Next order from before the shuffle")
    }
}
