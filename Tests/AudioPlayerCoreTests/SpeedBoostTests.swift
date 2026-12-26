import XCTest
@testable import AudioPlayerCore

final class SpeedBoostTests: XCTestCase {
    private let trackID = UUID()

    func testDefaultBoostRateIsDoubleSpeed() {
        XCTAssertEqual(SpeedBoostPreferences().boostRate, 2.0)
    }

    func testUnsupportedBoostRatesSnapToTheNearestOption() {
        XCTAssertEqual(SpeedBoostPreferences(boostRate: 1.6).boostRate, 1.5)
        XCTAssertEqual(SpeedBoostPreferences(boostRate: 1.7).boostRate, 1.75)
        XCTAssertEqual(SpeedBoostPreferences(boostRate: 9).boostRate, 2.0)
        XCTAssertEqual(SpeedBoostPreferences(boostRate: 0.1).boostRate, 1.25)
        XCTAssertEqual(SpeedBoostPreferences(boostRate: .nan).boostRate, 2.0)
    }

    func testMissingOrBrokenStoredChoiceDecodesToDefault() throws {
        XCTAssertEqual(try JSONDecoder().decode(SpeedBoostPreferences.self, from: Data("{}".utf8)).boostRate, 2.0)
        let stored = try JSONDecoder().decode(SpeedBoostPreferences.self, from: Data("{\"boostRate\": 1.5}".utf8))
        XCTAssertEqual(stored.boostRate, 1.5)
    }

    func testFileStoreRoundTripsAndFallsBackWhenUnreadable() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathComponent("boost.json")
        let store = FileSpeedBoostPreferencesStore(fileURL: url)
        XCTAssertEqual(store.loadSpeedBoostPreferences(), SpeedBoostPreferences())
        store.saveSpeedBoostPreferences(SpeedBoostPreferences(boostRate: 1.25))
        XCTAssertEqual(store.loadSpeedBoostPreferences().boostRate, 1.25)
        try Data("not json".utf8).write(to: url)
        XCTAssertEqual(store.loadSpeedBoostPreferences(), SpeedBoostPreferences())
    }

    func testHoldingWhilePlayingStartsBoostFromTheCurrentRate() {
        let start = SpeedBoostPolicy.start(session: nil, isPlaying: true, currentRate: PlaybackRate(1.25), boostRate: 2.0, trackID: trackID)
        XCTAssertEqual(start, .start(SpeedBoostSession(restoreRate: PlaybackRate(1.25), appliedBoostRate: PlaybackRate(2.0), trackID: trackID)))
    }

    func testHoldingWhilePausedDoesNotStartBoost() {
        XCTAssertEqual(SpeedBoostPolicy.start(session: nil, isPlaying: false, currentRate: .normal, boostRate: 2.0, trackID: trackID), .notPlaying)
    }

    func testHoldingWhenAlreadyAtOrFasterThanBoostDoesNothing() {
        XCTAssertEqual(SpeedBoostPolicy.start(session: nil, isPlaying: true, currentRate: PlaybackRate(2.0), boostRate: 2.0, trackID: trackID), .alreadyAtOrAboveBoost(PlaybackRate(2.0)))
        XCTAssertEqual(SpeedBoostPolicy.start(session: nil, isPlaying: true, currentRate: PlaybackRate(1.75), boostRate: 1.5, trackID: trackID), .alreadyAtOrAboveBoost(PlaybackRate(1.75)))
    }

    func testRepeatedPressWhileHeldKeepsTheOriginalSession() {
        let session = SpeedBoostSession(restoreRate: .normal, appliedBoostRate: PlaybackRate(2.0), trackID: trackID)
        XCTAssertEqual(SpeedBoostPolicy.start(session: session, isPlaying: true, currentRate: PlaybackRate(2.0), boostRate: 2.0, trackID: trackID), .alreadyBoosting)
    }

    func testReleasingRestoresTheRateUsedBeforeHolding() {
        let session = SpeedBoostSession(restoreRate: PlaybackRate(1.5), appliedBoostRate: PlaybackRate(2.0), trackID: trackID)
        XCTAssertEqual(SpeedBoostPolicy.release(session: session, currentRate: PlaybackRate(2.0), currentTrackID: trackID), .restore(PlaybackRate(1.5)))
    }

    func testReleasingKeepsTheBoostSpeedWhenTheListenerChoseItAgainWhileHolding() {
        let session = SpeedBoostSession(restoreRate: .normal, appliedBoostRate: PlaybackRate(2.0), trackID: trackID, listenerChangedRate: true)
        XCTAssertEqual(SpeedBoostPolicy.release(session: session, currentRate: PlaybackRate(2.0), currentTrackID: trackID), .keepCurrentRate)
    }

    func testTrackChangeStillAppliesTheNewTrackSpeedAfterTheListenerChangedSpeedWhileHolding() {
        let session = SpeedBoostSession(restoreRate: .normal, appliedBoostRate: PlaybackRate(2.0), trackID: trackID, listenerChangedRate: true)
        XCTAssertEqual(SpeedBoostPolicy.release(session: session, currentRate: PlaybackRate(2.0), currentTrackID: UUID()), .applySpeedForCurrentTrack)
    }

    func testReleasingKeepsASpeedTheListenerChoseWhileHolding() {
        let session = SpeedBoostSession(restoreRate: .normal, appliedBoostRate: PlaybackRate(2.0), trackID: trackID)
        XCTAssertEqual(SpeedBoostPolicy.release(session: session, currentRate: PlaybackRate(0.75), currentTrackID: trackID), .keepCurrentRate)
    }

    func testTrackChangeWhileHoldingAppliesTheNewTrackSpeedOnlyIfStillBoosted() {
        let session = SpeedBoostSession(restoreRate: .normal, appliedBoostRate: PlaybackRate(2.0), trackID: trackID)
        let next = UUID()
        XCTAssertEqual(SpeedBoostPolicy.release(session: session, currentRate: PlaybackRate(2.0), currentTrackID: next), .applySpeedForCurrentTrack)
        XCTAssertEqual(SpeedBoostPolicy.release(session: session, currentRate: PlaybackRate(1.25), currentTrackID: next), .keepCurrentRate)
    }

    func testHeldBoostEndsWhenPlaybackStopsOrTheTrackChanges() {
        let session = SpeedBoostSession(restoreRate: .normal, appliedBoostRate: PlaybackRate(2.0), trackID: trackID)
        XCTAssertFalse(SpeedBoostPolicy.shouldEndWhileHeld(session: session, isPlaying: true, currentTrackID: trackID))
        XCTAssertTrue(SpeedBoostPolicy.shouldEndWhileHeld(session: session, isPlaying: false, currentTrackID: trackID))
        XCTAssertTrue(SpeedBoostPolicy.shouldEndWhileHeld(session: session, isPlaying: true, currentTrackID: UUID()))
    }

    func testChangingBoostChoiceWhileHeldAppliesOnlyFasterChoices() {
        let session = SpeedBoostSession(restoreRate: PlaybackRate(1.5), appliedBoostRate: PlaybackRate(2.0), trackID: trackID)
        XCTAssertEqual(SpeedBoostPolicy.boostRateAfterChangingChoice(session: session, newBoostRate: 1.75), PlaybackRate(1.75))
        XCTAssertNil(SpeedBoostPolicy.boostRateAfterChangingChoice(session: session, newBoostRate: 1.5))
        XCTAssertNil(SpeedBoostPolicy.boostRateAfterChangingChoice(session: session, newBoostRate: 1.25))
    }

    func testStatusMessagesNameTheBoostAndRestoreSpeeds() {
        XCTAssertEqual(SpeedBoostPolicy.rateLabel(PlaybackRate(2.0)), "2.0×")
        XCTAssertEqual(SpeedBoostPolicy.rateLabel(PlaybackRate(1.25)), "1.25×")
        XCTAssertEqual(
            SpeedBoostPolicy.activeStatus(boostRate: PlaybackRate(2.0), restoreRate: PlaybackRate(1.5)),
            "Speeding up to 2.0× while held. Release to return to 1.5×."
        )
        XCTAssertEqual(SpeedBoostPolicy.restoredStatus(restoreRate: PlaybackRate(1.5)), "Back to 1.5×.")
        XCTAssertEqual(SpeedBoostPolicy.alreadyFastStatus(currentRate: PlaybackRate(2.0)), "Already playing at 2.0×.")
    }
}
