import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class QuietHoursStubEngine: AudioEngine {
    var isLoaded = false
    var isPlaying = false
    var duration: TimeInterval = 0
    var currentTime: TimeInterval = 0
    var rate: Float = 1
    var volume: Float = 1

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

@MainActor
final class PlayerViewModelQuietHoursTests: XCTestCase {
    private var engine: QuietHoursStubEngine!
    private var store: InMemoryQuietHoursStore!
    private var track: AudioTrack!

    override func setUp() async throws {
        engine = QuietHoursStubEngine()
        store = InMemoryQuietHoursStore()
        track = AudioTrack(url: URL(fileURLWithPath: "/lib/bedtime.mp3"), title: "Bedtime Show", duration: 1200, kind: .podcast)
    }

    private func makeModel(now: Date, policy: QuietHoursPolicy = .standard) -> PlayerViewModel {
        store = InMemoryQuietHoursStore(policy: policy)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [track], currentTrackID: track.id),
            engine: engine
        )
        let model = PlayerViewModel(
            library: [track],
            controller: controller,
            quietHoursStore: store
        )
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        model.statisticsCalendar = calendar
        model.currentDate = { now }
        return model
    }

    private func utcDate(hour: Int, minute: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: hour, minute: minute))!
    }

    func testApplyGuardsClampsVolumeRateAndArmsSleepTimerDuringActiveWindow() {
        let policy = QuietHoursPolicy(
            isEnabled: true,
            startMinutesFromMidnight: 22 * 60,
            endMinutesFromMidnight: 7 * 60,
            activeWeekdays: QuietHoursWeekday.allCases,
            autoSleepMinutes: 30,
            maxVolume: 0.4,
            maxRate: 1.0
        )
        let model = makeModel(now: utcDate(hour: 23, minute: 15), policy: policy)
        model.setVolume(0.9)
        model.setRate(1.75)

        XCTAssertTrue(model.isQuietHoursActive)
        XCTAssertTrue(model.applyQuietHoursGuardsIfNeeded())
        XCTAssertEqual(model.controller.volume, 0.4, accuracy: 0.001)
        XCTAssertEqual(model.controller.rate, PlaybackRate(1.0))
        XCTAssertTrue(model.controller.sleepTimer.isActive)
    }

    func testSnoozeBypassesGuardsAndCanBeCleared() {
        let policy = QuietHoursPolicy(
            isEnabled: true,
            startMinutesFromMidnight: 22 * 60,
            endMinutesFromMidnight: 7 * 60,
            activeWeekdays: QuietHoursWeekday.allCases,
            autoSleepMinutes: 20,
            maxVolume: 0.3,
            maxRate: 1.0
        )
        let model = makeModel(now: utcDate(hour: 23, minute: 0), policy: policy)
        XCTAssertTrue(model.snoozeQuietHoursForCurrentWindow())
        XCTAssertFalse(model.isQuietHoursActive)
        XCTAssertFalse(model.applyQuietHoursGuardsIfNeeded())

        model.clearQuietHoursSnooze()
        XCTAssertTrue(model.isQuietHoursActive)
    }

    func testCannotRemoveLastActiveWeekdayOrSetIdenticalStartAndEnd() {
        let policy = QuietHoursPolicy(isEnabled: true, activeWeekdays: [.saturday])
        let model = makeModel(now: utcDate(hour: 12, minute: 0), policy: policy)
        XCTAssertFalse(model.toggleQuietHoursWeekday(.saturday))
        XCTAssertEqual(model.quietHoursErrorText, QuietHoursValidationError.noWeekdaysSelected.message)

        XCTAssertFalse(model.setQuietHoursWindow(startMinutes: 600, endMinutes: 600))
        XCTAssertEqual(model.quietHoursErrorText, QuietHoursValidationError.identicalStartAndEnd.message)
    }

    func testQuietHoursViewBuilds() {
        let model = makeModel(now: utcDate(hour: 23, minute: 10), policy: QuietHoursPolicy(isEnabled: true))
        let view = QuietHoursView(model: model, onClose: {})
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(x: 0, y: 0, width: 560, height: 460)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(host.frame.width, 560)
    }
}
