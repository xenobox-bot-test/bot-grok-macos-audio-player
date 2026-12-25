import XCTest
@testable import AudioPlayerCore

@MainActor
final class ResumeRewindTests: XCTestCase {
    private func makeController(resume: TimeInterval? = nil, duration: TimeInterval = 600) -> (PlaybackController, MockAudioEngine, AudioTrack, InMemoryResumePositionStore) {
        let track = AudioTrack(url: URL(fileURLWithPath: "/lib/episode.m4a"), title: "Episode", duration: duration, kind: .podcast)
        let engine = MockAudioEngine()
        engine.durationsByURL[track.url] = duration
        let store = InMemoryResumePositionStore(positions: resume.map { [track.id: $0] } ?? [:])
        let controller = PlaybackController(playlist: Playlist(tracks: [track], currentTrackID: track.id), engine: engine, resumeStore: store)
        controller.analyzesSilenceOnLoad = false
        return (controller, engine, track, store)
    }

    func testPresetsAndNormalization() {
        XCTAssertEqual(ResumeRewind.presets, [0, 5, 10, 15, 30])
        XCTAssertEqual(ResumeRewind.normalized(15), 15)
        XCTAssertEqual(ResumeRewind.normalized(7), 0)
        XCTAssertEqual(ResumeRewind.normalized(nil), 0)
        XCTAssertEqual(ResumeRewind.label(for: 0), "Off")
        XCTAssertEqual(ResumeRewind.label(for: 30), "30s")
    }

    func testRewoundTimeStepsBackAndClampsAtTrackStart() {
        XCTAssertEqual(ResumeRewind.rewoundTime(from: 300, seconds: 10, introSeconds: 0, outroSeconds: 0, duration: 600), 290)
        XCTAssertEqual(ResumeRewind.rewoundTime(from: 4, seconds: 10, introSeconds: 0, outroSeconds: 0, duration: 600), 0)
        XCTAssertEqual(ResumeRewind.rewoundTime(from: 300, seconds: 0, introSeconds: 0, outroSeconds: 0, duration: 600), 300)
        XCTAssertEqual(ResumeRewind.rewoundTime(from: 0, seconds: 10, introSeconds: 0, outroSeconds: 0, duration: 600), 0)
    }

    func testRewoundTimeClampsAtIntroSkipButNotWhenPausedInsideIntro() {
        XCTAssertEqual(ResumeRewind.rewoundTime(from: 34, seconds: 10, introSeconds: 30, outroSeconds: 0, duration: 600), 30)
        XCTAssertEqual(ResumeRewind.rewoundTime(from: 20, seconds: 10, introSeconds: 30, outroSeconds: 0, duration: 600), 10)
    }

    func testResumingAfterPauseStepsBackByConfiguredSeconds() {
        let (controller, engine, _, _) = makeController()
        controller.setResumeRewind(seconds: 10)
        XCTAssertTrue(controller.loadCurrentTrack())
        XCTAssertTrue(controller.play())
        engine.currentTime = 300
        XCTAssertTrue(controller.pause())
        XCTAssertTrue(controller.play())
        XCTAssertEqual(engine.currentTime, 290)
        XCTAssertEqual(controller.resumeRewindCount, 1)
        XCTAssertEqual(controller.lastResumeRewindSeconds, 10)
        XCTAssertTrue(controller.isPlaying)
    }

    func testResumeRewindIsOffByDefault() {
        let (controller, engine, _, _) = makeController()
        XCTAssertTrue(controller.loadCurrentTrack())
        XCTAssertTrue(controller.play())
        engine.currentTime = 300
        XCTAssertTrue(controller.pause())
        XCTAssertTrue(controller.play())
        XCTAssertEqual(engine.currentTime, 300)
        XCTAssertEqual(controller.resumeRewindCount, 0)
    }

    func testStartingFromSavedProgressStepsBack() {
        let (controller, engine, track, store) = makeController(resume: 200)
        controller.setResumeRewind(seconds: 15)
        XCTAssertTrue(controller.loadCurrentTrack())
        XCTAssertEqual(engine.currentTime, 200)
        XCTAssertTrue(controller.play())
        XCTAssertEqual(engine.currentTime, 185)
        XCTAssertEqual(store.position(for: track.id), 185)
    }

    func testResumeRewindDoesNotGoBeforeShowIntro() {
        let (controller, engine, _, _) = makeController()
        controller.setResumeRewind(seconds: 30)
        XCTAssertTrue(controller.loadCurrentTrack())
        controller.setShowTrim(introSeconds: 60, outroSeconds: 0)
        XCTAssertTrue(controller.play())
        engine.currentTime = 70
        XCTAssertTrue(controller.pause())
        XCTAssertTrue(controller.play())
        XCTAssertEqual(engine.currentTime, 60)
    }

    func testResumeRewindClampsAtTrackStart() {
        let (controller, engine, _, _) = makeController()
        controller.setResumeRewind(seconds: 30)
        XCTAssertTrue(controller.loadCurrentTrack())
        XCTAssertTrue(controller.play())
        engine.currentTime = 12
        XCTAssertTrue(controller.pause())
        XCTAssertTrue(controller.play())
        XCTAssertEqual(engine.currentTime, 0)
    }

    func testPlayWhileAlreadyPlayingDoesNotRewind() {
        let (controller, engine, _, _) = makeController()
        controller.setResumeRewind(seconds: 10)
        XCTAssertTrue(controller.loadCurrentTrack())
        XCTAssertTrue(controller.play())
        engine.currentTime = 300
        XCTAssertTrue(controller.play())
        XCTAssertEqual(engine.currentTime, 300)
    }

    func testPositionChosenInsideOutroIsKeptOnResume() {
        let (controller, engine, _, _) = makeController()
        controller.setResumeRewind(seconds: 10)
        XCTAssertTrue(controller.loadCurrentTrack())
        controller.setShowTrim(introSeconds: 0, outroSeconds: 30)
        XCTAssertTrue(controller.play())
        XCTAssertTrue(controller.seek(to: 580))
        XCTAssertTrue(controller.pause())
        XCTAssertTrue(controller.play())
        XCTAssertEqual(engine.currentTime, 580)
    }

    func testUnknownResumeRewindValueTurnsItOff() {
        let (controller, _, _, _) = makeController()
        controller.setResumeRewind(seconds: 15)
        XCTAssertEqual(controller.resumeRewindSeconds, 15)
        controller.setResumeRewind(seconds: 12)
        XCTAssertEqual(controller.resumeRewindSeconds, 0)
    }

    func testPreferencesRoundTripAndLegacyDecodeForResumeRewind() throws {
        let preferences = PlaybackPreferences(resumeRewindSeconds: 15)
        let data = try JSONEncoder().encode(preferences)
        XCTAssertEqual(try JSONDecoder().decode(PlaybackPreferences.self, from: data).resumeRewindSeconds, 15)
        let legacy = Data(#"{"rate":1.5}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(PlaybackPreferences.self, from: legacy).resumeRewindSeconds, 0)
        let invalid = Data(#"{"resumeRewindSeconds":9}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(PlaybackPreferences.self, from: invalid).resumeRewindSeconds, 0)
    }
}
