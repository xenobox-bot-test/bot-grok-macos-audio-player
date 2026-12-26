import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class PlayedThresholdStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1
    var volume: Float = 1

    func load(url: URL) throws {
        isLoaded = true
        duration = 1000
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

private final class PlayedThresholdMemoryResumeStore: ResumePositionStore {
    var positions: [UUID: TimeInterval] = [:]

    func position(for trackID: UUID) -> TimeInterval? {
        positions[trackID]
    }

    func save(position: TimeInterval, duration: TimeInterval, for trackID: UUID) {
        positions[trackID] = position
    }

    func remove(trackID: UUID) {
        positions[trackID] = nil
    }

    func removeAll() {
        positions = [:]
    }

    var savedTrackIDs: [UUID] {
        Array(positions.keys)
    }

    var corruptionBackupURL: URL? {
        nil
    }
}

@MainActor
final class PlayerViewModelPlayedThresholdTests: XCTestCase {
    private var engine: PlayedThresholdStubEngine!
    private var store: InMemoryPlayedThresholdStore!
    private var resumeStore: PlayedThresholdMemoryResumeStore!
    private var episode: AudioTrack!
    private var song: AudioTrack!

    override func setUp() async throws {
        engine = PlayedThresholdStubEngine()
        store = InMemoryPlayedThresholdStore()
        resumeStore = PlayedThresholdMemoryResumeStore()
        episode = AudioTrack(url: URL(fileURLWithPath: "/lib/ep12.mp3"), title: "Episode 12", album: "Daily Tech", duration: 1000, kind: .podcast)
        song = AudioTrack(url: URL(fileURLWithPath: "/lib/song.mp3"), title: "Song", artist: "Band", duration: 1000, kind: .music)
    }

    private func makeModel(settings: PlayedThresholdSettings = .standard) -> PlayerViewModel {
        store = InMemoryPlayedThresholdStore(settings: settings)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [episode, song]),
            engine: engine,
            resumeStore: resumeStore
        )
        return PlayerViewModel(
            library: [episode, song],
            controller: controller,
            playedThresholdStore: store
        )
    }

    func testReachingThresholdMarksPlayedKeepsResumeAndUndoRestoresStatus() {
        let model = makeModel(settings: PlayedThresholdSettings(isEnabled: true, defaultPercent: 90))
        XCTAssertTrue(model.playFromLibrary(trackID: episode.id))
        XCTAssertEqual(model.listeningStatus(for: episode.id), .inProgress)

        XCTAssertTrue(model.seek(to: 850))
        _ = model.synchronizePlayback(elapsed: 1)
        XCTAssertEqual(model.listeningStatus(for: episode.id), .inProgress)

        XCTAssertTrue(model.seek(to: 910))
        _ = model.synchronizePlayback(elapsed: 1)
        XCTAssertEqual(model.listeningStatus(for: episode.id), .played)
        XCTAssertEqual(model.playedThresholdSettings.history.count, 1)
        XCTAssertGreaterThanOrEqual(store.saveCount, 1)

        XCTAssertTrue(model.undoPlayedThresholdMark())
        XCTAssertEqual(model.listeningStatus(for: episode.id), .inProgress)
        XCTAssertTrue(model.playedThresholdSettings.history[0].wasUndone)
        _ = model.synchronizePlayback(elapsed: 1)
        XCTAssertEqual(model.listeningStatus(for: episode.id), .inProgress)
        XCTAssertFalse(model.undoPlayedThresholdMark())
        XCTAssertEqual(model.playedThresholdErrorText, PlayedThresholdValidationError.nothingToUndo.message)
    }

    func testShowOverrideAndMusicScopeControlAutoMark() {
        let model = makeModel(settings: PlayedThresholdSettings(isEnabled: true, defaultPercent: 90))
        let key = ShowIdentity.key(for: episode) ?? ""
        XCTAssertTrue(model.setPlayedThresholdOverride(showKey: key, percent: 60))
        XCTAssertFalse(model.setPlayedThresholdOverride(showKey: "album:missing", percent: 60))
        XCTAssertFalse(model.setPlayedThresholdOverride(showKey: key, percent: 20))
        XCTAssertEqual(model.playedThresholdErrorText, PlayedThresholdValidationError.percentOutOfRange.message)

        XCTAssertTrue(model.playFromLibrary(trackID: episode.id))
        XCTAssertTrue(model.seek(to: 650))
        _ = model.refreshPlaybackProgress(elapsed: 1)
        XCTAssertEqual(model.listeningStatus(for: episode.id), .played)

        XCTAssertTrue(model.playFromLibrary(trackID: song.id))
        XCTAssertTrue(model.seek(to: 950))
        _ = model.refreshPlaybackProgress(elapsed: 1)
        XCTAssertNotEqual(model.listeningStatus(for: song.id), .played)

        model.setPlayedThresholdAppliesToMusic(true)
        XCTAssertEqual(model.listeningStatus(for: song.id), .played)
        XCTAssertTrue(model.removePlayedThresholdOverride(showKey: key))
        XCTAssertFalse(model.removePlayedThresholdOverride(showKey: key))
    }

    func testDisabledThresholdDoesNothingAndInvalidDefaultIsRejected() {
        let model = makeModel()
        XCTAssertFalse(model.setPlayedThresholdDefaultPercent(100))
        XCTAssertEqual(model.playedThresholdErrorText, PlayedThresholdValidationError.percentOutOfRange.message)
        XCTAssertTrue(model.setPlayedThresholdDefaultPercent(75))
        XCTAssertEqual(model.playedThresholdSettings.defaultPercent, 75)

        XCTAssertTrue(model.playFromLibrary(trackID: episode.id))
        XCTAssertTrue(model.seek(to: 800))
        _ = model.synchronizePlayback(elapsed: 1)
        XCTAssertNotEqual(model.listeningStatus(for: episode.id), .played)

        model.setPlayedThresholdEnabled(true)
        XCTAssertEqual(model.listeningStatus(for: episode.id), .played)
        XCTAssertEqual(model.playedThresholdButtonTitle, "Played at 75%")
        model.clearPlayedThresholdHistory()
        XCTAssertTrue(model.playedThresholdSettings.history.isEmpty)
    }

    func testUndoOfUnknownMarkAndRecoveryWarning() {
        store = InMemoryPlayedThresholdStore(simulatedRecoveryWarning: "Played threshold file was corrupted and reset.")
        let controller = PlaybackController(playlist: Playlist(tracks: [episode]), engine: engine)
        let model = PlayerViewModel(library: [episode], controller: controller, playedThresholdStore: store)
        XCTAssertEqual(model.playedThresholdRecoveryWarningText, "Played threshold file was corrupted and reset.")
        model.dismissPlayedThresholdRecoveryWarning()
        XCTAssertNil(model.playedThresholdRecoveryWarningText)
        XCTAssertFalse(model.undoPlayedThresholdMark(markID: UUID()))
        XCTAssertEqual(model.playedThresholdErrorText, PlayedThresholdValidationError.unknownMark.message)
        model.presentPlayedThreshold()
        XCTAssertTrue(model.isPlayedThresholdPresented)
        model.closePlayedThreshold()
        XCTAssertFalse(model.isPlayedThresholdPresented)
    }

    func testPlayedThresholdViewBuilds() {
        let model = makeModel(settings: PlayedThresholdSettings(isEnabled: true))
        let view = PlayedThresholdView(model: model, onClose: {})
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 620, height: 580)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, 620)
    }
}
