import AppKit
import SwiftUI
import XCTest
import AudioPlayerCore
@testable import AudioPlayerUI

@MainActor
private final class WakeUpAlarmStubEngine: AudioEngine {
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
final class PlayerViewModelWakeUpAlarmTests: XCTestCase {
    private var engine: WakeUpAlarmStubEngine!
    private var morning: AudioTrack!
    private var evening: AudioTrack!

    override func setUp() async throws {
        engine = WakeUpAlarmStubEngine()
        morning = AudioTrack(url: URL(fileURLWithPath: "/lib/morning.mp3"), title: "Morning News", duration: 1200, kind: .podcast)
        evening = AudioTrack(url: URL(fileURLWithPath: "/lib/evening.mp3"), title: "Evening Story", duration: 900, kind: .podcast)
    }

    private func utcCalendar() -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    private func utcDate(day: Int, hour: Int, minute: Int) -> Date {
        utcCalendar().date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func makeModel(now: Date, settings: WakeUpAlarmSettings = .standard, store: InMemoryWakeUpAlarmStore? = nil) -> (PlayerViewModel, InMemoryWakeUpAlarmStore) {
        let alarmStore = store ?? InMemoryWakeUpAlarmStore(settings: settings)
        let controller = PlaybackController(
            playlist: Playlist(tracks: [morning, evening], currentTrackID: morning.id),
            engine: engine
        )
        let model = PlayerViewModel(
            library: [morning, evening],
            controller: controller,
            wakeUpAlarmStore: alarmStore
        )
        model.statisticsCalendar = utcCalendar()
        model.currentDate = { now }
        return (model, alarmStore)
    }

    func testLoadsPersistedSettingsAndRecoveryWarning() {
        let store = InMemoryWakeUpAlarmStore(
            settings: WakeUpAlarmSettings(isEnabled: true, minutesFromMidnight: 6 * 60),
            simulatedRecoveryWarning: "Wake-up alarm settings were corrupted and reset."
        )
        let (model, _) = makeModel(now: utcDate(day: 28, hour: 6, minute: 0), store: store)
        XCTAssertTrue(model.wakeUpAlarmSettings.isEnabled)
        XCTAssertEqual(model.wakeUpAlarmTimeText, "06:00")
        XCTAssertEqual(model.wakeUpAlarmRecoveryWarningText, "Wake-up alarm settings were corrupted and reset.")
        model.dismissWakeUpAlarmRecoveryWarning()
        XCTAssertNil(model.wakeUpAlarmRecoveryWarningText)
    }

    func testChangingSchedulePersistsAndClearsHandledOccurrence() {
        var settings = WakeUpAlarmSettings(isEnabled: true)
        settings.lastHandledOccurrenceID = "2026-12-28"
        let (model, store) = makeModel(now: utcDate(day: 28, hour: 6, minute: 0), settings: settings)
        model.setWakeUpAlarmTime(hour: 6, minute: 30)
        XCTAssertEqual(model.wakeUpAlarmSettings.minutesFromMidnight, 390)
        XCTAssertNil(model.wakeUpAlarmSettings.lastHandledOccurrenceID)
        XCTAssertGreaterThan(store.saveCount, 0)
        XCTAssertEqual(store.loadWakeUpAlarmSettingsWithRecovery().settings.minutesFromMidnight, 390)
        XCTAssertEqual(model.wakeUpAlarmButtonTitle, "Alarm 06:30")
    }

    func testLastActiveWeekdayCannotBeRemoved() {
        let (model, _) = makeModel(now: utcDate(day: 28, hour: 6, minute: 0), settings: WakeUpAlarmSettings(activeWeekdays: [.monday]))
        XCTAssertFalse(model.toggleWakeUpAlarmWeekday(.monday))
        XCTAssertEqual(model.wakeUpAlarmSettings.activeWeekdays, [.monday])
        XCTAssertEqual(model.wakeUpAlarmErrorText, "Keep at least one day for the alarm")
        XCTAssertTrue(model.toggleWakeUpAlarmWeekday(.wednesday))
        XCTAssertEqual(model.wakeUpAlarmSettings.activeWeekdays, [.monday, .wednesday])
        XCTAssertNil(model.wakeUpAlarmErrorText)
    }

    func testChoosingTrackOutsideLibraryIsRejected() {
        let (model, _) = makeModel(now: utcDate(day: 28, hour: 6, minute: 0))
        XCTAssertFalse(model.setWakeUpAlarmChosenTrack(trackID: UUID()))
        XCTAssertNil(model.wakeUpAlarmSettings.chosenTrackID)
        XCTAssertTrue(model.setWakeUpAlarmChosenTrack(trackID: evening.id))
        XCTAssertEqual(model.wakeUpAlarmSettings.source, .chosenTrack)
        XCTAssertEqual(model.wakeUpAlarmChosenTrackTitle, "Evening Story")
        XCTAssertEqual(model.resolveWakeUpAlarmTrack()?.id, evening.id)
    }

    func testAlarmStartsChosenTrackWithQuietFadeAtScheduledTime() {
        let settings = WakeUpAlarmSettings(isEnabled: true, source: .chosenTrack, chosenTrackID: evening.id, fadeInSeconds: 30)
        let (model, _) = makeModel(now: utcDate(day: 28, hour: 7, minute: 1), settings: settings)
        model.setVolume(0.8)
        XCTAssertTrue(model.evaluateWakeUpAlarm())
        XCTAssertTrue(model.isWakeUpAlarmRinging)
        XCTAssertTrue(model.isPlaying)
        XCTAssertEqual(model.currentTrack?.id, evening.id)
        XCTAssertEqual(model.volume, 0.05, accuracy: 0.0001)
        XCTAssertEqual(model.wakeUpAlarmSettings.lastHandledOccurrenceID, "2026-12-28")
        XCTAssertFalse(model.evaluateWakeUpAlarm())
    }

    func testFadeInReachesOriginalVolumeAfterFadeDuration() {
        let settings = WakeUpAlarmSettings(isEnabled: true, fadeInSeconds: 30)
        var now = utcDate(day: 28, hour: 7, minute: 0)
        let (model, _) = makeModel(now: now, settings: settings)
        model.setVolume(0.8)
        model.currentDate = { now }
        XCTAssertTrue(model.evaluateWakeUpAlarm())
        now = now.addingTimeInterval(15)
        _ = model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(model.volume, 0.425, accuracy: 0.001)
        now = now.addingTimeInterval(20)
        _ = model.refreshPlaybackProgress(elapsed: 0.25)
        XCTAssertEqual(model.volume, 0.8, accuracy: 0.0001)
        XCTAssertTrue(model.isWakeUpAlarmRinging)
    }

    func testSnoozePausesPlaybackAndRingsAgainWhenSnoozeEnds() {
        let settings = WakeUpAlarmSettings(isEnabled: true, fadeInSeconds: 0, snoozeMinutes: 9)
        var now = utcDate(day: 28, hour: 7, minute: 0)
        let (model, _) = makeModel(now: now, settings: settings)
        model.currentDate = { now }
        XCTAssertTrue(model.evaluateWakeUpAlarm())
        XCTAssertTrue(model.snoozeWakeUpAlarm())
        XCTAssertFalse(model.isWakeUpAlarmRinging)
        XCTAssertFalse(model.isPlaying)
        XCTAssertEqual(model.wakeUpAlarmSettings.snoozedUntil, utcDate(day: 28, hour: 7, minute: 9))
        XCTAssertTrue(model.isWakeUpAlarmSnoozed)
        now = utcDate(day: 28, hour: 7, minute: 5)
        XCTAssertFalse(model.evaluateWakeUpAlarm())
        now = utcDate(day: 28, hour: 7, minute: 9)
        XCTAssertTrue(model.evaluateWakeUpAlarm())
        XCTAssertTrue(model.isWakeUpAlarmRinging)
        XCTAssertTrue(model.isPlaying)
        XCTAssertNil(model.wakeUpAlarmSettings.snoozedUntil)
        XCTAssertTrue(model.dismissWakeUpAlarm())
        XCTAssertFalse(model.isWakeUpAlarmRinging)
        XCTAssertFalse(model.dismissWakeUpAlarm())
    }

    func testDismissDuringFadeRestoresVolumeFromBeforeAlarm() {
        let settings = WakeUpAlarmSettings(isEnabled: true, fadeInSeconds: 60)
        let (model, _) = makeModel(now: utcDate(day: 28, hour: 7, minute: 0), settings: settings)
        model.setVolume(0.7)
        XCTAssertTrue(model.ringWakeUpAlarmNow())
        XCTAssertEqual(model.volume, 0.05, accuracy: 0.0001)
        XCTAssertTrue(model.dismissWakeUpAlarm())
        XCTAssertEqual(model.volume, 0.7, accuracy: 0.0001)
        XCTAssertNil(model.wakeUpAlarmSettings.lastHandledOccurrenceID)
    }

    func testMissedAlarmIsRecordedWithoutStartingPlayback() {
        let settings = WakeUpAlarmSettings(isEnabled: true, graceMinutes: 15)
        let (model, _) = makeModel(now: utcDate(day: 28, hour: 9, minute: 0), settings: settings)
        XCTAssertFalse(model.evaluateWakeUpAlarm())
        XCTAssertFalse(model.isPlaying)
        XCTAssertFalse(model.isWakeUpAlarmRinging)
        XCTAssertEqual(model.wakeUpAlarmSettings.lastHandledOccurrenceID, "2026-12-28")
        XCTAssertEqual(model.wakeUpAlarmStatusText, "Alarm at 07:00 was missed while the player was not checking")
    }

    func testDisabledAlarmNeverRingsAndStatusDescribesNextAlarm() {
        let (model, _) = makeModel(now: utcDate(day: 26, hour: 12, minute: 0))
        XCTAssertFalse(model.evaluateWakeUpAlarm())
        XCTAssertEqual(model.wakeUpAlarmStatusSummary, "Wake-up alarm is off")
        XCTAssertEqual(model.wakeUpAlarmButtonTitle, "Alarm")
        model.setWakeUpAlarmEnabled(true)
        XCTAssertEqual(model.wakeUpAlarmNextFireDate, utcDate(day: 28, hour: 7, minute: 0))
        XCTAssertEqual(model.wakeUpAlarmStatusSummary, "Next alarm Mon at 07:00 on Weekdays")
        model.presentWakeUpAlarm()
        XCTAssertTrue(model.isWakeUpAlarmPresented)
        model.closeWakeUpAlarm()
        XCTAssertFalse(model.isWakeUpAlarmPresented)
    }

    func testCancelSnoozeStopsPendingSnoozeReturn() {
        let settings = WakeUpAlarmSettings(isEnabled: true, fadeInSeconds: 0)
        let (model, _) = makeModel(now: utcDate(day: 28, hour: 7, minute: 0), settings: settings)
        XCTAssertTrue(model.evaluateWakeUpAlarm())
        XCTAssertTrue(model.snoozeWakeUpAlarm())
        XCTAssertTrue(model.cancelWakeUpAlarmSnooze())
        XCTAssertFalse(model.isWakeUpAlarmSnoozed)
        XCTAssertFalse(model.cancelWakeUpAlarmSnooze())
    }
}
