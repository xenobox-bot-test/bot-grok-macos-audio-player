import XCTest
@testable import AudioPlayerCore

final class MiniPlayerClipShareTests: XCTestCase {
    func testPlainTimestampCitationNamesTheShowEpisodeTimeAndChapter() {
        let text = MiniPlayerClipShare.timestampCitation(
            show: "Daily Show",
            episode: "Episode 12",
            time: 83,
            chapterTitle: "Interview",
            style: .plain
        )
        XCTAssertEqual(text, "Daily Show — Episode 12 @ 1:23 (Interview)")
    }

    func testMarkdownTimestampCitationBoldsTheTitleAndMarksTheTime() {
        let text = MiniPlayerClipShare.timestampCitation(
            show: "Daily Show",
            episode: "Episode 12",
            time: 3723,
            chapterTitle: nil,
            style: .markdown
        )
        XCTAssertEqual(text, "**Daily Show — Episode 12** @ `1:02:03`")
    }

    func testCitationLeavesOutAShowThatRepeatsTheEpisodeTitle() {
        XCTAssertEqual(MiniPlayerClipShare.citationTitle(show: "Episode 12", episode: "Episode 12"), "Episode 12")
        XCTAssertEqual(MiniPlayerClipShare.citationTitle(show: nil, episode: "Episode 12"), "Episode 12")
        XCTAssertEqual(MiniPlayerClipShare.showName(album: "  ", artist: "Host"), "Host")
        XCTAssertNil(MiniPlayerClipShare.showName(album: nil, artist: nil))
    }

    func testClipCitationUsesADashBetweenStartAndEnd() {
        let range = MiniPlayerClipRange(start: 60, end: 90)
        XCTAssertEqual(
            MiniPlayerClipShare.clipCitation(show: "Daily Show", episode: "Episode 12", range: range, style: .plain),
            "Daily Show — Episode 12 1:00–1:30"
        )
        XCTAssertEqual(
            MiniPlayerClipShare.clipCitation(show: nil, episode: "Episode 12", range: range, style: .markdown),
            "**Episode 12** `1:00–1:30`"
        )
    }

    func testLastThirtySecondsStopsAtTheStartOfTheEpisode() {
        XCTAssertEqual(
            MiniPlayerClipShare.lastSecondsRange(currentTime: 100, seconds: 30, duration: 300),
            MiniPlayerClipRange(start: 70, end: 100)
        )
        XCTAssertEqual(
            MiniPlayerClipShare.lastSecondsRange(currentTime: 12, seconds: 30, duration: 300),
            MiniPlayerClipRange(start: 0, end: 12)
        )
        XCTAssertNil(MiniPlayerClipShare.lastSecondsRange(currentTime: 0.4, seconds: 30, duration: 300))
    }

    func testFifteenSecondsAroundNowStaysInsideTheEpisode() {
        XCTAssertEqual(
            MiniPlayerClipShare.aroundRange(currentTime: 100, seconds: 15, duration: 300),
            MiniPlayerClipRange(start: 85, end: 115)
        )
        XCTAssertEqual(
            MiniPlayerClipShare.aroundRange(currentTime: 5, seconds: 15, duration: 300),
            MiniPlayerClipRange(start: 0, end: 20)
        )
        XCTAssertEqual(
            MiniPlayerClipShare.aroundRange(currentTime: 295, seconds: 15, duration: 300),
            MiniPlayerClipRange(start: 280, end: 300)
        )
    }

    func testLoopRangeNeedsBothMarksOnTheCurrentTrack() {
        let track = UUID()
        XCTAssertEqual(
            MiniPlayerClipShare.loopRange(start: 30, end: 75, loopTrackID: track, currentTrackID: track, duration: 300),
            MiniPlayerClipRange(start: 30, end: 75)
        )
        XCTAssertNil(MiniPlayerClipShare.loopRange(start: 30, end: nil, loopTrackID: track, currentTrackID: track, duration: 300))
        XCTAssertNil(MiniPlayerClipShare.loopRange(start: 30, end: 75, loopTrackID: UUID(), currentTrackID: track, duration: 300))
    }

    func testChapterRangeRunsFromTheCurrentChapterToTheNextOne() {
        let track = UUID()
        let chapters = [
            Chapter(trackID: track, title: "Intro", startTime: 0),
            Chapter(trackID: track, title: "Interview", startTime: 60),
            Chapter(trackID: track, title: "Outro", startTime: 180)
        ]
        XCTAssertEqual(
            MiniPlayerClipShare.chapterRange(chapters: chapters, trackID: track, at: 90, duration: 300),
            MiniPlayerClipRange(start: 60, end: 180, label: "Interview")
        )
        XCTAssertEqual(
            MiniPlayerClipShare.chapterRange(chapters: chapters, trackID: track, at: 250, duration: 300),
            MiniPlayerClipRange(start: 180, end: 300, label: "Outro")
        )
        XCTAssertNil(MiniPlayerClipShare.chapterRange(chapters: [], trackID: track, at: 90, duration: 300))
    }

    func testPreviewAndBadgeDescribeTheChosenWindow() {
        let range = MiniPlayerClipRange(start: 70, end: 100)
        XCTAssertEqual(MiniPlayerClipShare.previewText(range), "1:10–1:40, 30 sec")
        XCTAssertEqual(MiniPlayerClipShare.previewText(nil), "No clip window")
        XCTAssertEqual(MiniPlayerClipShare.badgeText(savedCount: 0, range: nil), "Clip")
        XCTAssertEqual(MiniPlayerClipShare.badgeText(savedCount: 2, range: nil), "2 Clips")
        XCTAssertEqual(MiniPlayerClipShare.badgeText(savedCount: 2, range: range), "1:10–1:40")
    }
}
