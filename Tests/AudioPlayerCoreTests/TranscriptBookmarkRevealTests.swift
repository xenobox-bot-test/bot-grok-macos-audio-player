import XCTest
@testable import AudioPlayerCore

final class TranscriptBookmarkRevealTests: XCTestCase {
    private let cues = [
        TranscriptCue(id: 0, startTime: 1, endTime: 4, text: "Welcome back to the show"),
        TranscriptCue(id: 1, startTime: 6, endTime: 9, text: "Today we talk about sleep"),
        TranscriptCue(id: 2, startTime: 12, endTime: 15, text: "Sleep helps memory")
    ]

    func testBookmarkAtALineStartRevealsThatLine() {
        XCTAssertEqual(TranscriptBookmarkReveal.cue(forBookmarkTime: 6, in: cues)?.id, 1)
    }

    func testBookmarkInsideALineRevealsTheLineBeingSpoken() {
        XCTAssertEqual(TranscriptBookmarkReveal.cue(forBookmarkTime: 13.5, in: cues)?.id, 2)
    }

    func testBookmarkInAGapBetweenLinesHasNoTranscriptLine() {
        XCTAssertNil(TranscriptBookmarkReveal.cue(forBookmarkTime: 5, in: cues))
    }

    func testBookmarkBeforeTheFirstLineHasNoTranscriptLine() {
        XCTAssertNil(TranscriptBookmarkReveal.cue(forBookmarkTime: 0, in: cues))
    }

    func testBookmarkAtALineEndBelongsToTheNextLineOnlyWhenItStartsThere() {
        XCTAssertNil(TranscriptBookmarkReveal.cue(forBookmarkTime: 9, in: cues))
        XCTAssertNil(TranscriptBookmarkReveal.cue(forBookmarkTime: 20, in: cues))
    }

    func testNonFiniteBookmarkTimeHasNoTranscriptLine() {
        XCTAssertNil(TranscriptBookmarkReveal.cue(forBookmarkTime: .nan, in: cues))
    }

    func testEmptyTranscriptHasNoLineForAnyBookmark() {
        XCTAssertNil(TranscriptBookmarkReveal.cue(forBookmarkTime: 3, in: []))
    }

    func testSearchHidesALineOnlyWhenTheQueryIsMissingFromIt() {
        XCTAssertTrue(TranscriptBookmarkReveal.searchHides(cues[0], query: "sleep"))
        XCTAssertFalse(TranscriptBookmarkReveal.searchHides(cues[1], query: "SLEEP"))
        XCTAssertFalse(TranscriptBookmarkReveal.searchHides(cues[0], query: "   "))
    }
}
