import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class LyricsTestEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1

    func load(url: URL) throws {
        isLoaded = true
        duration = 600
        currentTime = 0
    }

    func play() -> Bool {
        isPlaying = true
        return true
    }

    func pause() {
        isPlaying = false
    }

    func stop() {
        isPlaying = false
        currentTime = 0
    }
}

final class LyricsTestReader: LyricsReading, @unchecked Sendable {
    var textsByFileName: [String: String] = [:]
    private(set) var readCount = 0

    func embeddedLyrics(at audioURL: URL) async -> String? {
        readCount += 1
        return textsByFileName[audioURL.lastPathComponent]
    }
}

@MainActor
final class PlayerViewModelLyricsTests: XCTestCase {
    private var folder: URL!
    private var first: AudioTrack!
    private var second: AudioTrack!
    private var reader: LyricsTestReader!
    private var store: InMemoryLyricsPreferencesStore!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        first = AudioTrack(url: folder.appendingPathComponent("one.mp3"), title: "Song One", duration: 600)
        second = AudioTrack(url: folder.appendingPathComponent("two.mp3"), title: "Song Two", duration: 600)
        try Data().write(to: first.url)
        try Data().write(to: second.url)
        reader = LyricsTestReader()
        store = InMemoryLyricsPreferencesStore()
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func makeModel() -> PlayerViewModel {
        let controller = PlaybackController(playlist: Playlist(tracks: [first, second], currentTrackID: first.id), engine: LyricsTestEngine())
        return PlayerViewModel(
            library: [first, second],
            controller: controller,
            lyricsPreferencesStore: store,
            lyricsReader: reader
        )
    }

    private func writeSidecar(_ text: String, named name: String) throws {
        try text.write(to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }

    func testLoadsSidecarLyricsAndHighlightsTheLineAtTheCurrentTime() async throws {
        try writeSidecar("[00:05.00]First\n[00:10.00]Second\n[00:20.00]Third", named: "one.lrc")
        let model = makeModel()
        XCTAssertTrue(model.isCurrentTrackLyricsLoading)
        await model.refreshLyricsForCurrentTrack()
        XCTAssertFalse(model.isCurrentTrackLyricsLoading)
        XCTAssertNil(model.lyricsPanelStatusText)
        XCTAssertEqual(model.currentLyricLines.map(\.text), ["First", "Second", "Third"])
        XCTAssertEqual(model.lyricsSourceText, "one.lrc, 3 lines, synced")
        XCTAssertNil(model.activeLyricLineID)
        model.togglePlayPause()
        model.seek(to: 12)
        XCTAssertEqual(model.activeLyricLineText, "Second")
    }

    func testFallsBackToEmbeddedLyricsAndReportsMissingLyrics() async {
        reader.textsByFileName["one.mp3"] = "Plain embedded line"
        let model = makeModel()
        await model.refreshLyricsForCurrentTrack()
        XCTAssertEqual(model.currentTrackLyrics.source, .embedded)
        XCTAssertFalse(model.currentTrackLyricsAreSynchronized)
        XCTAssertNil(model.activeLyricLineID)
        XCTAssertFalse(model.canAdjustLyricsOffset)
        model.next()
        await model.refreshLyricsForCurrentTrack()
        XCTAssertEqual(model.currentTrackLyrics.status, .missing)
        XCTAssertEqual(model.lyricsPanelStatusText, "No lyrics found. Put two.lrc next to the audio file, then reload")
    }

    func testClickingASyncedLineSeeksWithOffsetsApplied() async throws {
        try writeSidecar("[offset:1000]\n[00:30.00]Chorus", named: "one.lrc")
        let model = makeModel()
        await model.refreshLyricsForCurrentTrack()
        let line = try XCTUnwrap(model.currentLyricLines.first)
        model.togglePlayPause()
        XCTAssertTrue(model.seek(toLyricLine: line))
        XCTAssertEqual(model.currentTime, 29, accuracy: 0.01)
        model.makeLyricsEarlier()
        XCTAssertEqual(model.lyricsUserOffset, 0.5, accuracy: 0.001)
        XCTAssertTrue(model.seek(toLyricLine: line))
        XCTAssertEqual(model.currentTime, 28.5, accuracy: 0.01)
        model.seek(to: 28.5)
        XCTAssertEqual(model.activeLyricLineText, "Chorus")
    }

    func testNextAndPreviousLineButtonsMoveBetweenLines() async throws {
        try writeSidecar("[00:05.00]A\n[00:10.00]B\n[00:20.00]C", named: "one.lrc")
        let model = makeModel()
        await model.refreshLyricsForCurrentTrack()
        XCTAssertFalse(model.canJumpToPreviousLyricLine)
        model.togglePlayPause()
        XCTAssertTrue(model.jumpToNextLyricLine())
        XCTAssertEqual(model.currentTime, 5, accuracy: 0.01)
        XCTAssertTrue(model.jumpToNextLyricLine())
        XCTAssertEqual(model.currentTime, 10, accuracy: 0.01)
        model.seek(to: 15)
        XCTAssertTrue(model.jumpToPreviousLyricLine())
        XCTAssertEqual(model.currentTime, 10, accuracy: 0.01)
        XCTAssertTrue(model.jumpToPreviousLyricLine())
        XCTAssertEqual(model.currentTime, 5, accuracy: 0.01)
    }

    func testOffsetIsSavedPerTrackAndRestoredForThatTrackOnly() async throws {
        try writeSidecar("[00:05.00]A", named: "one.lrc")
        try writeSidecar("[00:05.00]B", named: "two.lrc")
        let model = makeModel()
        await model.refreshLyricsForCurrentTrack()
        model.makeLyricsLater()
        model.makeLyricsLater()
        XCTAssertEqual(model.lyricsOffsetText, "1.0 s later")
        XCTAssertEqual(store.loadLyricsPreferences().offsetsByTrackPath[first.url.standardizedFileURL.path], -1)
        model.next()
        await model.refreshLyricsForCurrentTrack()
        XCTAssertEqual(model.lyricsUserOffset, 0)
        let reopened = makeModel()
        await reopened.refreshLyricsForCurrentTrack()
        XCTAssertEqual(reopened.lyricsUserOffset, -1, accuracy: 0.001)
        reopened.resetLyricsOffset()
        XCTAssertEqual(reopened.lyricsOffsetText, "In sync")
        XCTAssertTrue(store.loadLyricsPreferences().offsetsByTrackPath.isEmpty)
    }

    func testOffsetStopsAtTheLimit() async throws {
        try writeSidecar("[00:05.00]A", named: "one.lrc")
        let model = makeModel()
        await model.refreshLyricsForCurrentTrack()
        for _ in 0..<25 { model.makeLyricsEarlier() }
        XCTAssertEqual(model.lyricsUserOffset, 10, accuracy: 0.001)
        XCTAssertFalse(model.canMakeLyricsEarlier)
        XCTAssertTrue(model.canMakeLyricsLater)
    }

    func testPanelVisibilityAndFollowPreferenceAreSaved() {
        let model = makeModel()
        XCTAssertFalse(model.isLyricsPanelPresented)
        model.toggleLyricsPanel()
        XCTAssertTrue(model.isLyricsPanelPresented)
        model.toggleFollowsLyricsPlayback()
        XCTAssertFalse(model.followsLyricsPlayback)
        XCTAssertEqual(model.lyricsFollowButtonTitle, "Follow Playback")
        let saved = store.loadLyricsPreferences()
        XCTAssertTrue(saved.isPanelPresented)
        XCTAssertFalse(saved.followsPlayback)
        let reopened = makeModel()
        XCTAssertTrue(reopened.isLyricsPanelPresented)
        XCTAssertFalse(reopened.followsLyricsPlayback)
        reopened.setLyricsPanelPresented(false)
        XCTAssertEqual(reopened.lyricsToggleHelp, "Show Lyrics")
    }

    func testSearchFiltersVisibleLinesAndReloadPicksUpANewSidecar() async throws {
        let model = makeModel()
        await model.refreshLyricsForCurrentTrack()
        XCTAssertEqual(model.currentTrackLyrics.status, .missing)
        try writeSidecar("[00:01.00]Morning sun\n[00:02.00]Evening rain", named: "one.lrc")
        await model.reloadLyricsForCurrentTrack()
        XCTAssertEqual(model.currentLyricLines.count, 2)
        model.lyricsSearchText = "rain"
        XCTAssertEqual(model.visibleLyricLines.map(\.text), ["Evening rain"])
        XCTAssertEqual(model.lyricsSearchSummaryText, "1 matching line")
        model.lyricsSearchText = "zzz"
        XCTAssertEqual(model.lyricsSearchSummaryText, "No lines match")
        model.clearLyricsSearch()
        XCTAssertEqual(model.visibleLyricLines.count, 2)
        XCTAssertNil(model.lyricsSearchSummaryText)
    }

    func testStaleLoadForAPreviousTrackDoesNotReplaceTheCurrentTrackLyrics() async throws {
        try writeSidecar("[00:01.00]One", named: "one.lrc")
        try writeSidecar("[00:01.00]Two", named: "two.lrc")
        let model = makeModel()
        async let stale: Void = model.refreshLyricsForCurrentTrack()
        model.next()
        await model.refreshLyricsForCurrentTrack()
        await stale
        XCTAssertEqual(model.currentLyricLines.map(\.text), ["Two"])
    }

    func testCopyLyricsPutsPlainLinesOnThePasteboard() async throws {
        try writeSidecar("[00:01.00]One\n[00:02.00]Two", named: "one.lrc")
        let model = makeModel()
        XCTAssertFalse(model.canCopyLyrics)
        await model.refreshLyricsForCurrentTrack()
        XCTAssertTrue(model.canCopyLyrics)
        XCTAssertTrue(model.copyLyrics())
        XCTAssertEqual(NSPasteboard.general.string(forType: .string), "One\nTwo")
        XCTAssertEqual(model.lyricsCopyStatus, "Copied lyrics")
    }

    func testNoCurrentTrackShowsPromptAndDisablesActions() async {
        let controller = PlaybackController(playlist: Playlist(tracks: []), engine: LyricsTestEngine())
        let model = PlayerViewModel(library: [], controller: controller, lyricsReader: reader)
        await model.refreshLyricsForCurrentTrack()
        XCTAssertEqual(model.lyricsPanelStatusText, "Play a track to see its lyrics")
        XCTAssertFalse(model.canCopyLyrics)
        XCTAssertFalse(model.canJumpToNextLyricLine)
        XCTAssertFalse(model.canAdjustLyricsOffset)
    }
}
