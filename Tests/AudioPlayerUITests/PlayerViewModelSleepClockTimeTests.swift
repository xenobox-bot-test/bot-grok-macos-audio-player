import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
final class PlayerViewModelSleepClockTimeTests: XCTestCase {
    private var directory: URL!
    private var track: AudioTrack!
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("sleep-clock-ui-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("one.wav")
        try SilentWAV.data(duration: 60).write(to: url)
        track = AudioTrack(url: url, title: "one", duration: 60)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func makeModel() -> PlayerViewModel {
        PlayerViewModel(library: [track], controller: PlaybackController(engine: StubAudioEngine()))
    }

    private func date(hour: Int, minute: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: hour, minute: minute, second: 0))!
    }

    func testStopAtLaterTimeTodayStartsClockSleepTimer() {
        let model = makeModel()
        XCTAssertTrue(model.startSleepTimerAtClockTime(text: "23:30", now: date(hour: 22, minute: 0), calendar: calendar))
        XCTAssertTrue(model.sleepTimer.isActive)
        XCTAssertEqual(model.sleepTimer.mode, .clockTime)
        XCTAssertEqual(model.sleepTimer.remaining, 90 * 60, accuracy: 0.001)
        XCTAssertEqual(model.sleepTimerRemainingText, "Until 23:30 · 1:30:00")
        XCTAssertNil(model.sleepClockTimeInputError)
        XCTAssertEqual(model.lastSleepClockTimeText, "23:30")
        XCTAssertTrue(model.canExtendSleepTimer)
    }

    func testStopAtTimeAlreadyPassedShowsTomorrow() {
        let model = makeModel()
        XCTAssertTrue(model.startSleepTimerAtClockTime(text: "11:30 PM", now: date(hour: 23, minute: 45), calendar: calendar))
        XCTAssertEqual(model.sleepTimer.clockTime, SleepClockTime(hour: 23, minute: 30))
        XCTAssertEqual(model.sleepTimer.remaining, 23 * 3600 + 45 * 60, accuracy: 0.001)
        XCTAssertEqual(model.sleepTimerRemainingText, "Until tomorrow 23:30 · 23:45:00")
        XCTAssertEqual(model.lastSleepClockTimeText, "23:30")
    }

    func testInvalidClockTimeShowsErrorAndKeepsRunningTimer() {
        let model = makeModel()
        model.startSleepTimer(minutes: 15)
        XCTAssertFalse(model.startSleepTimerAtClockTime(text: "soon", now: date(hour: 22, minute: 0), calendar: calendar))
        XCTAssertEqual(model.sleepClockTimeInputError, SleepClockTimeInput.invalidMessage)
        XCTAssertFalse(model.startSleepTimerAtClockTime(text: "", now: date(hour: 22, minute: 0), calendar: calendar))
        XCTAssertEqual(model.sleepClockTimeInputError, SleepClockTimeInput.emptyMessage)
        XCTAssertTrue(model.sleepTimer.isActive)
        XCTAssertEqual(model.sleepTimer.mode, .countdown)
        XCTAssertEqual(model.sleepTimer.remaining, 15 * 60, accuracy: 0.001)
    }

    func testValidClockTimeClearsPreviousInputError() {
        let model = makeModel()
        XCTAssertFalse(model.startSleepTimerAtClockTime(text: "25:00", now: date(hour: 22, minute: 0), calendar: calendar))
        XCTAssertNotNil(model.sleepClockTimeInputError)
        XCTAssertTrue(model.startSleepTimerAtClockTime(text: "23:00", now: date(hour: 22, minute: 0), calendar: calendar))
        XCTAssertNil(model.sleepClockTimeInputError)
    }

    func testClockSleepTimerCountsDownThroughPlaybackRefresh() {
        let model = makeModel()
        XCTAssertTrue(model.startSleepTimerAtClockTime(text: "22:01", now: date(hour: 22, minute: 0), calendar: calendar))
        XCTAssertEqual(model.sleepTimer.remaining, 60, accuracy: 0.001)
        XCTAssertFalse(model.refreshPlaybackProgress(elapsed: 15))
        XCTAssertEqual(model.sleepTimerRemainingText, "Until 22:01 · 0:45")
        XCTAssertTrue(model.refreshPlaybackProgress(elapsed: 45))
        XCTAssertFalse(model.sleepTimer.isActive)
    }

    func testExtendingClockSleepTimerShowsPlainCountdown() {
        let model = makeModel()
        XCTAssertTrue(model.startSleepTimerAtClockTime(text: "23:30", now: date(hour: 23, minute: 0), calendar: calendar))
        XCTAssertTrue(model.extendSleepTimer(byMinutes: 5))
        XCTAssertEqual(model.sleepTimer.mode, .countdown)
        XCTAssertEqual(model.sleepTimerRemainingText, "35:00")
    }

    func testCancelClearsClockSleepTimer() {
        let model = makeModel()
        XCTAssertTrue(model.startSleepTimerAtClockTime(text: "23:30", now: date(hour: 23, minute: 0), calendar: calendar))
        model.cancelSleepTimer()
        XCTAssertFalse(model.sleepTimer.isActive)
        XCTAssertNil(model.sleepTimerRemainingText)
    }

    func testClockSleepTimerFormRenders() {
        let model = makeModel()
        let host = NSHostingView(rootView: ClockSleepTimerForm(model: model, timeText: .constant("23:30"), onStarted: {}))
        host.frame = NSRect(x: 0, y: 0, width: 280, height: 160)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, 280)
        let bar = NSHostingView(rootView: PlayerControlBar(model: model))
        bar.frame = NSRect(x: 0, y: 0, width: 1100, height: 120)
        bar.layoutSubtreeIfNeeded()
        XCTAssertEqual(bar.frame.width, 1100)
    }
}
