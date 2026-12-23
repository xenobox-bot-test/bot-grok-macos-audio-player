import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelSleepTimerCustomTests: XCTestCase {
    private var directory: URL!
    private var track: AudioTrack!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("sleep-custom-ui-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("one.wav")
        try SilentWAV.data(duration: 60).write(to: url)
        track = AudioTrack(url: url, title: "one", duration: 60)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func render<V: View>(_ view: V, width: CGFloat = 1100, height: CGFloat = 720) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: width, height: height)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, width)
    }

    private func makeModel() -> PlayerViewModel {
        PlayerViewModel(library: [track], controller: PlaybackController(engine: StubAudioEngine()))
    }

    func testValidateAcceptsWholeAndFractionalMinutesWithinRange() {
        XCTAssertEqual(SleepTimerInput.validate("45"), .valid(45))
        XCTAssertEqual(SleepTimerInput.validate(" 12.5 "), .valid(12.5))
        XCTAssertEqual(SleepTimerInput.validate("1"), .valid(1))
        XCTAssertEqual(SleepTimerInput.validate("720"), .valid(720))
    }

    func testValidateRejectsEmptyTextAndNonNumbers() {
        XCTAssertEqual(SleepTimerInput.validate(""), .invalid("Enter minutes"))
        XCTAssertEqual(SleepTimerInput.validate("   "), .invalid("Enter minutes"))
        XCTAssertEqual(SleepTimerInput.validate("abc"), .invalid("Enter a number of minutes"))
        XCTAssertEqual(SleepTimerInput.validate("nan"), .invalid("Enter a number of minutes"))
        XCTAssertEqual(SleepTimerInput.validate("inf"), .invalid("Enter a number of minutes"))
    }

    func testValidateRejectsOutOfRangeMinutes() {
        XCTAssertEqual(SleepTimerInput.validate("0"), .invalid(SleepTimerInput.rangeMessage))
        XCTAssertEqual(SleepTimerInput.validate("-5"), .invalid(SleepTimerInput.rangeMessage))
        XCTAssertEqual(SleepTimerInput.validate("0.5"), .invalid(SleepTimerInput.rangeMessage))
        XCTAssertEqual(SleepTimerInput.validate("721"), .invalid(SleepTimerInput.rangeMessage))
    }

    func testCustomMinutesStartCountdownTimer() {
        let model = makeModel()
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "45"))
        XCTAssertTrue(model.sleepTimer.isActive)
        XCTAssertEqual(model.sleepTimer.mode, .countdown)
        XCTAssertEqual(model.sleepTimer.remaining, 45 * 60, accuracy: 0.001)
        XCTAssertEqual(model.sleepTimerRemainingText, "45:00")
        XCTAssertNil(model.sleepTimerInputError)
    }

    func testInvalidCustomMinutesShowErrorAndKeepRunningTimer() {
        let model = makeModel()
        model.startSleepTimer(minutes: 15)
        XCTAssertFalse(model.startCustomSleepTimer(minutesText: "soon"))
        XCTAssertEqual(model.sleepTimerInputError, "Enter a number of minutes")
        XCTAssertFalse(model.startCustomSleepTimer(minutesText: "0"))
        XCTAssertEqual(model.sleepTimerInputError, SleepTimerInput.rangeMessage)
        XCTAssertTrue(model.sleepTimer.isActive)
        XCTAssertEqual(model.sleepTimer.remaining, 15 * 60, accuracy: 0.001)
    }

    func testValidCustomMinutesClearPreviousInputError() {
        let model = makeModel()
        XCTAssertFalse(model.startCustomSleepTimer(minutesText: ""))
        XCTAssertEqual(model.sleepTimerInputError, "Enter minutes")
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "20"))
        XCTAssertNil(model.sleepTimerInputError)
        XCTAssertEqual(model.sleepTimer.remaining, 20 * 60, accuracy: 0.001)
    }

    func testClearSleepTimerInputErrorRemovesMessage() {
        let model = makeModel()
        XCTAssertFalse(model.startCustomSleepTimer(minutesText: "900"))
        XCTAssertNotNil(model.sleepTimerInputError)
        model.clearSleepTimerInputError()
        XCTAssertNil(model.sleepTimerInputError)
        XCTAssertFalse(model.sleepTimer.isActive)
    }

    func testCustomTimerCountsDownAndPausesPlaybackWhenExpired() {
        let model = makeModel()
        XCTAssertTrue(model.playFromLibrary(trackID: track.id))
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "2"))
        XCTAssertFalse(model.synchronizePlayback(elapsed: 60))
        XCTAssertEqual(model.sleepTimer.remaining, 60, accuracy: 0.001)
        XCTAssertTrue(model.synchronizePlayback(elapsed: 60))
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.state, .paused)
    }

    func testExtendButtonsAddFiveAndFifteenMinutesToCountdown() {
        let model = makeModel()
        XCTAssertFalse(model.canExtendSleepTimer)
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: "10"))
        XCTAssertTrue(model.canExtendSleepTimer)
        XCTAssertTrue(model.extendSleepTimer(byMinutes: 5))
        XCTAssertEqual(model.sleepTimer.remaining, 15 * 60, accuracy: 0.001)
        XCTAssertTrue(model.extendSleepTimer(byMinutes: 15))
        XCTAssertEqual(model.sleepTimer.remaining, 30 * 60, accuracy: 0.001)
        XCTAssertEqual(model.sleepTimerRemainingText, "30:00")
    }

    func testEndOfTrackTimerCannotBeExtended() {
        let model = makeModel()
        model.startSleepTimerAtEndOfTrack()
        XCTAssertTrue(model.sleepTimer.isActive)
        XCTAssertFalse(model.canExtendSleepTimer)
        XCTAssertFalse(model.extendSleepTimer(byMinutes: 5))
        XCTAssertEqual(model.sleepTimer.mode, .endOfTrack)
    }

    func testCancelledTimerCannotBeExtended() {
        let model = makeModel()
        model.startSleepTimer(minutes: 30)
        model.cancelSleepTimer()
        XCTAssertFalse(model.canExtendSleepTimer)
        XCTAssertFalse(model.extendSleepTimer(byMinutes: 15))
        XCTAssertFalse(model.sleepTimer.isActive)
    }

    func testCustomSleepTimerFormAndControlBarRenderWithErrorAndActiveTimer() {
        let model = makeModel()
        var text = "abc"
        let form = CustomSleepTimerForm(model: model, minutesText: .constant(text), onStarted: {})
        render(form, width: 220, height: 140)
        XCTAssertFalse(model.startCustomSleepTimer(minutesText: text))
        render(CustomSleepTimerForm(model: model, minutesText: .constant(text), onStarted: {}), width: 220, height: 140)
        text = "25"
        XCTAssertTrue(model.startCustomSleepTimer(minutesText: text))
        render(PlayerControlBar(model: model))
        render(AudioPlayerRootView(model: model), width: 420, height: 360)
        model.startSleepTimerAtEndOfTrack()
        render(AudioPlayerRootView(model: model), width: 1600, height: 900)
    }
}
