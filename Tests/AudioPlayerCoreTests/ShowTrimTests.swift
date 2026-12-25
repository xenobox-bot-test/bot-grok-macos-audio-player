import XCTest
@testable import AudioPlayerCore

@MainActor
final class ShowTrimTests: XCTestCase {
    private func storeURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("show-trim-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("library.json")
    }

    private func podcast(_ name: String, album: String, duration: TimeInterval = 600) -> AudioTrack {
        AudioTrack(url: URL(fileURLWithPath: "/lib/\(name).m4a"), title: name, artist: "Host", album: album, duration: duration, kind: .podcast)
    }

    func testSanitizedSecondsDropNegativeInfiniteAndNaNValues() {
        XCTAssertEqual(ShowTrim.sanitized(-5), 0)
        XCTAssertEqual(ShowTrim.sanitized(.infinity), 0)
        XCTAssertEqual(ShowTrim.sanitized(.nan), 0)
        XCTAssertEqual(ShowTrim.sanitized(30), 30)
    }

    func testSettingIntroKeepsExistingOutroForSameShow() {
        var entries = ShowTrimLog.settingOutro(45, showKey: "album:daily tech", showName: "Daily Tech", in: [])
        entries = ShowTrimLog.settingIntro(30, showKey: "album:daily tech", showName: "Daily Tech", in: entries)
        XCTAssertEqual(entries.count, 1)
        XCTAssertEqual(entries[0].introSeconds, 30)
        XCTAssertEqual(entries[0].outroSeconds, 45)
    }

    func testClearingBothIntroAndOutroRemovesTheShowEntry() {
        var entries = ShowTrimLog.settingIntro(30, showKey: "album:daily tech", showName: "Daily Tech", in: [])
        entries = ShowTrimLog.settingOutro(20, showKey: "album:daily tech", showName: "Daily Tech", in: entries)
        entries = ShowTrimLog.settingIntro(0, showKey: "album:daily tech", showName: "Daily Tech", in: entries)
        XCTAssertEqual(entries.count, 1)
        entries = ShowTrimLog.settingOutro(0, showKey: "album:daily tech", showName: "Daily Tech", in: entries)
        XCTAssertTrue(entries.isEmpty)
    }

    func testNormalizationKeepsLastEntryPerShowAndDropsEmptyOrBlankEntries() {
        let entries = ShowTrimLog.normalized([
            ShowTrim(showKey: "album:a", showName: "A", introSeconds: 10, outroSeconds: 0),
            ShowTrim(showKey: "album:b", showName: "B", introSeconds: 0, outroSeconds: 0),
            ShowTrim(showKey: " ", showName: "C", introSeconds: 5, outroSeconds: 0),
            ShowTrim(showKey: "album:a", showName: "A", introSeconds: 20, outroSeconds: 5)
        ])
        XCTAssertEqual(entries.map(\.showKey), ["album:a"])
        XCTAssertEqual(entries[0].introSeconds, 20)
    }

    func testRemovingOneShowKeepsOtherShows() {
        var entries = ShowTrimLog.settingIntro(10, showKey: "album:a", showName: "A", in: [])
        entries = ShowTrimLog.settingIntro(15, showKey: "album:b", showName: "B", in: entries)
        XCTAssertEqual(ShowTrimLog.removing(showKey: "album:a", in: entries).map(\.showKey), ["album:b"])
    }

    func testDecodingToleratesMissingAndInvalidFields() throws {
        let data = Data(#"{"showKey":"album:a","introSeconds":"bad"}"#.utf8)
        let decoded = try JSONDecoder().decode(ShowTrim.self, from: data)
        XCTAssertEqual(decoded.showKey, "album:a")
        XCTAssertEqual(decoded.showName, "")
        XCTAssertEqual(decoded.introSeconds, 0)
        XCTAssertEqual(decoded.outroSeconds, 0)
    }

    func testIntroTargetIsIntroLengthWhenItFitsBeforeOutro() {
        XCTAssertEqual(ShowTrimTiming.introTarget(introSeconds: 30, outroSeconds: 0, duration: 600), 30)
        XCTAssertEqual(ShowTrimTiming.introTarget(introSeconds: 30, outroSeconds: 60, duration: 600), 30)
    }

    func testIntroTargetIsNilWhenIntroIsZeroOrReachesPastPlayablePart() {
        XCTAssertNil(ShowTrimTiming.introTarget(introSeconds: 0, outroSeconds: 0, duration: 600))
        XCTAssertNil(ShowTrimTiming.introTarget(introSeconds: 700, outroSeconds: 0, duration: 600))
        XCTAssertNil(ShowTrimTiming.introTarget(introSeconds: 30, outroSeconds: 580, duration: 600))
        XCTAssertNil(ShowTrimTiming.introTarget(introSeconds: 30, outroSeconds: 0, duration: 0))
    }

    func testOutroStartIsDurationMinusOutroWhenPlayablePartRemains() {
        XCTAssertEqual(ShowTrimTiming.outroStart(outroSeconds: 60, introSeconds: 30, duration: 600), 540)
        XCTAssertNil(ShowTrimTiming.outroStart(outroSeconds: 0, introSeconds: 0, duration: 600))
        XCTAssertNil(ShowTrimTiming.outroStart(outroSeconds: 600, introSeconds: 0, duration: 600))
        XCTAssertNil(ShowTrimTiming.outroStart(outroSeconds: 580, introSeconds: 30, duration: 600))
    }

    func testReachedOutroOnlyAtOrAfterOutroStart() {
        XCTAssertFalse(ShowTrimTiming.reachedOutro(currentTime: 539, outroSeconds: 60, introSeconds: 0, duration: 600))
        XCTAssertTrue(ShowTrimTiming.reachedOutro(currentTime: 540, outroSeconds: 60, introSeconds: 0, duration: 600))
        XCTAssertFalse(ShowTrimTiming.reachedOutro(currentTime: 599, outroSeconds: 0, introSeconds: 0, duration: 600))
    }

    func testStartsAtBeginningAllowsSmallToleranceOnly() {
        XCTAssertTrue(ShowTrimTiming.startsAtBeginning(0))
        XCTAssertTrue(ShowTrimTiming.startsAtBeginning(0.04))
        XCTAssertFalse(ShowTrimTiming.startsAtBeginning(3))
    }

    func testFileStoreRoundTripsShowTrimsAlongsideShowSpeeds() {
        let url = storeURL()
        let store = FileLibraryStore(fileURL: url)
        store.saveLibrary([podcast("one", album: "Daily Tech")])
        store.saveShowPlaybackSpeeds([ShowPlaybackSpeed(showKey: "album:daily tech", showName: "Daily Tech", rate: 1.5)])
        store.saveShowTrims([ShowTrim(showKey: "album:daily tech", showName: "Daily Tech", introSeconds: 30, outroSeconds: 45)])
        let reopened = FileLibraryStore(fileURL: url)
        XCTAssertEqual(reopened.loadShowTrims(), [ShowTrim(showKey: "album:daily tech", showName: "Daily Tech", introSeconds: 30, outroSeconds: 45)])
        XCTAssertEqual(reopened.loadShowPlaybackSpeeds().map(\.rate), [1.5])
        XCTAssertEqual(reopened.loadLibrary().count, 1)
    }

    func testSavingLibraryAfterShowTrimsKeepsShowTrims() {
        let url = storeURL()
        let store = FileLibraryStore(fileURL: url)
        store.saveShowTrims([ShowTrim(showKey: "album:daily tech", showName: "Daily Tech", introSeconds: 30, outroSeconds: 0)])
        store.saveLibrary([podcast("one", album: "Daily Tech")])
        store.saveFavoriteTrackIDs([])
        XCTAssertEqual(FileLibraryStore(fileURL: url).loadShowTrims().map(\.introSeconds), [30])
    }

    func testLibrarySavedBeforeShowTrimsLoadsWithNoShowTrims() throws {
        let url = storeURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let legacy = #"{"version":1,"tracks":[],"sourceFolders":[],"favoriteTrackIDs":[],"showPlaybackSpeeds":[{"showKey":"album:a","showName":"A","rate":1.5}]}"#
        try Data(legacy.utf8).write(to: url)
        let store = FileLibraryStore(fileURL: url)
        XCTAssertEqual(store.loadShowTrims(), [])
        XCTAssertEqual(store.loadShowPlaybackSpeeds().count, 1)
        XCTAssertFalse(store.recoveredFromCorruption)
    }

    func testLegacyTrackArrayLibraryLoadsWithNoShowTrims() throws {
        let url = storeURL()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("[]".utf8).write(to: url)
        let store = FileLibraryStore(fileURL: url)
        XCTAssertEqual(store.loadLibrary(), [])
        XCTAssertEqual(store.loadShowTrims(), [])
        XCTAssertFalse(store.recoveredFromCorruption)
    }

    func testMalformedShowTrimsDoNotCorruptTheRestOfTheLibrary() throws {
        let url = storeURL()
        let store = FileLibraryStore(fileURL: url)
        store.saveLibrary([podcast("one", album: "Daily Tech")])
        var json = try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as! [String: Any]
        json["showTrims"] = "broken"
        try JSONSerialization.data(withJSONObject: json).write(to: url)
        let reopened = FileLibraryStore(fileURL: url)
        XCTAssertEqual(reopened.loadLibrary().count, 1)
        XCTAssertEqual(reopened.loadShowTrims(), [])
        XCTAssertFalse(reopened.recoveredFromCorruption)
    }

    func testInMemoryStoreNormalizesShowTrims() {
        let store = InMemoryLibraryStore()
        store.saveShowTrims([
            ShowTrim(showKey: "album:a", showName: "A", introSeconds: 0, outroSeconds: 0),
            ShowTrim(showKey: "album:b", showName: "B", introSeconds: 12, outroSeconds: 0)
        ])
        XCTAssertEqual(store.loadShowTrims().map(\.showKey), ["album:b"])
    }
}

@MainActor
final class PlaybackControllerShowTrimTests: XCTestCase {
    private func makeController(tracks: [AudioTrack], engine: MockAudioEngine, resumeStore: (any ResumePositionStore)? = nil) -> PlaybackController {
        let controller = PlaybackController(playlist: Playlist(tracks: tracks, currentTrackID: tracks.first?.id), engine: engine, resumeStore: resumeStore)
        controller.analyzesSilenceOnLoad = false
        return controller
    }

    private func track(_ name: String, album: String = "Daily Tech") -> AudioTrack {
        AudioTrack(url: URL(fileURLWithPath: "/lib/\(name).m4a"), title: name, artist: "Host", album: album, duration: 100, kind: .podcast)
    }

    func testPlayingTrackFromStartSkipsIntro() {
        let engine = MockAudioEngine()
        let controller = makeController(tracks: [track("one")], engine: engine)
        controller.setShowTrim(introSeconds: 20, outroSeconds: 0)
        XCTAssertTrue(controller.loadCurrentTrack())
        XCTAssertEqual(engine.currentTime, 0)
        XCTAssertTrue(controller.play())
        XCTAssertEqual(engine.currentTime, 20)
        XCTAssertEqual(controller.introSkipCount, 1)
    }

    func testTrackWithoutTrimStartsAtBeginning() {
        let engine = MockAudioEngine()
        let controller = makeController(tracks: [track("one")], engine: engine)
        controller.loadCurrentTrack()
        controller.play()
        XCTAssertEqual(engine.currentTime, 0)
        XCTAssertEqual(controller.introSkipCount, 0)
    }

    func testPausingAndResumingDoesNotSkipIntroAgain() {
        let engine = MockAudioEngine()
        let controller = makeController(tracks: [track("one")], engine: engine)
        controller.setShowTrim(introSeconds: 20, outroSeconds: 0)
        controller.loadCurrentTrack()
        controller.play()
        controller.seek(to: 5)
        controller.pause()
        controller.play()
        XCTAssertEqual(engine.currentTime, 5)
        XCTAssertEqual(controller.introSkipCount, 1)
    }

    func testSeekingIntoIntroBeforePlayingKeepsChosenPosition() {
        let engine = MockAudioEngine()
        let controller = makeController(tracks: [track("one")], engine: engine)
        controller.setShowTrim(introSeconds: 20, outroSeconds: 0)
        controller.loadCurrentTrack()
        XCTAssertTrue(controller.seek(to: 8))
        controller.play()
        XCTAssertEqual(engine.currentTime, 8)
        XCTAssertEqual(controller.introSkipCount, 0)
    }

    func testResumedTrackKeepsSavedPositionInsideIntro() {
        let engine = MockAudioEngine()
        let resume = InMemoryResumePositionStore()
        let episode = track("one")
        resume.save(position: 7, duration: 100, for: episode.id)
        let controller = makeController(tracks: [episode], engine: engine, resumeStore: resume)
        controller.setShowTrim(introSeconds: 20, outroSeconds: 0)
        controller.loadCurrentTrack()
        controller.play()
        XCTAssertEqual(engine.currentTime, 7)
    }

    func testIntroLongerThanTrackIsNotApplied() {
        let engine = MockAudioEngine()
        let controller = makeController(tracks: [track("one")], engine: engine)
        controller.setShowTrim(introSeconds: 500, outroSeconds: 0)
        controller.loadCurrentTrack()
        controller.play()
        XCTAssertEqual(engine.currentTime, 0)
        XCTAssertTrue(controller.isPlaying)
    }

    func testNextTrackOfTrimmedShowSkipsItsIntroWhenAutoplayed() {
        let engine = MockAudioEngine()
        let controller = makeController(tracks: [track("one"), track("two")], engine: engine)
        controller.setShowTrim(introSeconds: 15, outroSeconds: 0)
        controller.loadCurrentTrack()
        controller.play()
        XCTAssertEqual(engine.currentTime, 15)
        XCTAssertEqual(controller.next(), .moved(controller.queue[1]))
        XCTAssertTrue(controller.isPlaying)
        XCTAssertEqual(engine.currentTime, 15)
        XCTAssertEqual(controller.introSkipCount, 2)
    }

    func testPlaybackReachingOutroFinishesTrackAndMovesToNext() {
        let engine = MockAudioEngine()
        let controller = makeController(tracks: [track("one"), track("two")], engine: engine)
        controller.setRepeatMode(.all)
        controller.setShowTrim(introSeconds: 0, outroSeconds: 10)
        controller.loadCurrentTrack()
        controller.play()
        engine.currentTime = 85
        controller.tick(elapsed: 0.25)
        XCTAssertEqual(controller.currentTrack?.title, "one")
        engine.currentTime = 90
        controller.tick(elapsed: 0.25)
        XCTAssertEqual(controller.outroSkipCount, 1)
        XCTAssertEqual(controller.finishedPlaybackCount, 1)
        XCTAssertEqual(controller.currentTrack?.title, "two")
    }

    func testOutroDoesNotFinishTrackWhilePaused() {
        let engine = MockAudioEngine()
        let controller = makeController(tracks: [track("one"), track("two")], engine: engine)
        controller.setShowTrim(introSeconds: 0, outroSeconds: 10)
        controller.loadCurrentTrack()
        controller.play()
        controller.pause()
        engine.currentTime = 95
        controller.tick(elapsed: 0.25)
        XCTAssertEqual(controller.outroSkipCount, 0)
        XCTAssertEqual(controller.currentTrack?.title, "one")
    }

    func testOutroLongerThanTrackIsIgnored() {
        let engine = MockAudioEngine()
        let controller = makeController(tracks: [track("one")], engine: engine)
        controller.setShowTrim(introSeconds: 0, outroSeconds: 150)
        controller.loadCurrentTrack()
        controller.play()
        engine.currentTime = 50
        controller.tick(elapsed: 0.25)
        XCTAssertEqual(controller.outroSkipCount, 0)
        XCTAssertTrue(controller.isPlaying)
    }

    func testActiveSegmentLoopKeepsLoopingInsideOutro() {
        let engine = MockAudioEngine()
        let controller = makeController(tracks: [track("one")], engine: engine)
        controller.setShowTrim(introSeconds: 0, outroSeconds: 10)
        controller.loadCurrentTrack()
        controller.play()
        engine.currentTime = 92
        controller.markSegmentLoopStart()
        engine.currentTime = 97
        controller.markSegmentLoopEnd()
        XCTAssertTrue(controller.segmentLoop.isActive)
        engine.currentTime = 96
        controller.tick(elapsed: 0.25)
        XCTAssertEqual(controller.outroSkipCount, 0)
        XCTAssertTrue(controller.isPlaying)
    }

    func testRepeatOneReplaysTrimmedTrackFromAfterIntro() {
        let engine = MockAudioEngine()
        let controller = makeController(tracks: [track("one")], engine: engine)
        controller.setRepeatMode(.one)
        controller.setShowTrim(introSeconds: 12, outroSeconds: 10)
        controller.loadCurrentTrack()
        controller.play()
        XCTAssertEqual(engine.currentTime, 12)
        engine.currentTime = 91
        controller.tick(elapsed: 0.25)
        XCTAssertEqual(controller.outroSkipCount, 1)
        XCTAssertTrue(controller.isPlaying)
        XCTAssertEqual(engine.currentTime, 12)
    }

    func testSeekingIntoOutroWhilePlayingKeepsChosenPositionOnNextTick() {
        let engine = MockAudioEngine()
        let controller = makeController(tracks: [track("one"), track("two")], engine: engine)
        controller.setShowTrim(introSeconds: 0, outroSeconds: 30)
        controller.loadCurrentTrack()
        controller.play()
        XCTAssertTrue(controller.seek(to: 80))
        controller.tick(elapsed: 0.25)
        XCTAssertEqual(controller.currentTrack?.title, "one")
        XCTAssertEqual(engine.currentTime, 80)
        XCTAssertEqual(controller.outroSkipCount, 0)
        XCTAssertTrue(controller.isPlaying)
    }

    func testSeekingIntoOutroWhilePausedThenPlayingKeepsChosenPosition() {
        let engine = MockAudioEngine()
        let controller = makeController(tracks: [track("one"), track("two")], engine: engine)
        controller.setShowTrim(introSeconds: 0, outroSeconds: 30)
        controller.loadCurrentTrack()
        controller.play()
        controller.pause()
        XCTAssertTrue(controller.seek(to: 85))
        controller.play()
        controller.tick(elapsed: 0.25)
        XCTAssertEqual(controller.currentTrack?.title, "one")
        XCTAssertEqual(engine.currentTime, 85)
        XCTAssertEqual(controller.outroSkipCount, 0)
    }

    func testSkippingForwardIntoOutroKeepsChosenPosition() {
        let engine = MockAudioEngine()
        let controller = makeController(tracks: [track("one"), track("two")], engine: engine)
        controller.setShowTrim(introSeconds: 0, outroSeconds: 30)
        controller.loadCurrentTrack()
        controller.play()
        engine.currentTime = 60
        XCTAssertTrue(controller.skip(by: 25))
        controller.tick(elapsed: 0.25)
        XCTAssertEqual(controller.currentTrack?.title, "one")
        XCTAssertEqual(engine.currentTime, 85)
        XCTAssertEqual(controller.outroSkipCount, 0)
    }

    func testSeekingBackBeforeOutroRestoresOutroSkip() {
        let engine = MockAudioEngine()
        let controller = makeController(tracks: [track("one"), track("two")], engine: engine)
        controller.setRepeatMode(.all)
        controller.setShowTrim(introSeconds: 0, outroSeconds: 30)
        controller.loadCurrentTrack()
        controller.play()
        XCTAssertTrue(controller.seek(to: 85))
        controller.tick(elapsed: 0.25)
        XCTAssertTrue(controller.seek(to: 40))
        engine.currentTime = 70
        controller.tick(elapsed: 0.25)
        XCTAssertEqual(controller.outroSkipCount, 1)
        XCTAssertEqual(controller.currentTrack?.title, "two")
    }

    func testResumedPositionInsideOutroDoesNotFinishTrackOnPlay() {
        let engine = MockAudioEngine()
        let resume = InMemoryResumePositionStore()
        let episode = track("one")
        resume.save(position: 82, duration: 100, for: episode.id)
        let controller = makeController(tracks: [episode, track("two")], engine: engine, resumeStore: resume)
        controller.setShowTrim(introSeconds: 0, outroSeconds: 30)
        controller.loadCurrentTrack()
        XCTAssertEqual(engine.currentTime, 82)
        controller.play()
        controller.tick(elapsed: 0.25)
        XCTAssertEqual(controller.currentTrack?.title, "one")
        XCTAssertEqual(engine.currentTime, 82)
        XCTAssertEqual(controller.outroSkipCount, 0)
        XCTAssertTrue(controller.isPlaying)
    }

    func testChosenOutroPositionHoldDoesNotCarryToNextTrack() {
        let engine = MockAudioEngine()
        let controller = makeController(tracks: [track("one"), track("two")], engine: engine)
        controller.setRepeatMode(.all)
        controller.setShowTrim(introSeconds: 0, outroSeconds: 30)
        controller.loadCurrentTrack()
        controller.play()
        XCTAssertTrue(controller.seek(to: 85))
        XCTAssertEqual(controller.next(), .moved(controller.queue[1]))
        XCTAssertTrue(controller.isPlaying)
        engine.currentTime = 75
        controller.tick(elapsed: 0.25)
        XCTAssertEqual(controller.outroSkipCount, 1)
        XCTAssertEqual(controller.currentTrack?.title, "one")
    }

    func testNaturalPlaybackIntoOutroStillFinishesAfterSeekBeforeOutro() {
        let engine = MockAudioEngine()
        let controller = makeController(tracks: [track("one"), track("two")], engine: engine)
        controller.setRepeatMode(.all)
        controller.setShowTrim(introSeconds: 10, outroSeconds: 30)
        controller.loadCurrentTrack()
        controller.play()
        XCTAssertTrue(controller.seek(to: 50))
        engine.currentTime = 70
        controller.tick(elapsed: 0.25)
        XCTAssertEqual(controller.outroSkipCount, 1)
        XCTAssertEqual(controller.currentTrack?.title, "two")
    }
}
