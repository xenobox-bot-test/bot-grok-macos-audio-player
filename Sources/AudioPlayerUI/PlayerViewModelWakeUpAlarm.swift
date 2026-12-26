import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    private func persistWakeUpAlarmSettings() {
        wakeUpAlarmStore?.saveWakeUpAlarmSettings(wakeUpAlarmSettings)
    }

    private func updateWakeUpAlarmSettings(_ transform: (inout WakeUpAlarmSettings) -> Void) {
        var updated = wakeUpAlarmSettings
        transform(&updated)
        guard updated != wakeUpAlarmSettings else { return }
        wakeUpAlarmSettings = updated
        persistWakeUpAlarmSettings()
    }

    private func updateWakeUpAlarmSchedule(_ transform: (inout WakeUpAlarmSettings) -> Void) {
        updateWakeUpAlarmSettings { settings in
            transform(&settings)
            settings.lastHandledOccurrenceID = nil
            settings.snoozedUntil = nil
            settings.snoozeOccurrenceID = nil
        }
    }

    public var wakeUpAlarmButtonTitle: String {
        wakeUpAlarmSettings.isEnabled ? "Alarm \(WakeUpAlarmScheduler.formatMinutes(wakeUpAlarmSettings.minutesFromMidnight))" : "Alarm"
    }

    public var wakeUpAlarmTimeText: String {
        WakeUpAlarmScheduler.formatMinutes(wakeUpAlarmSettings.minutesFromMidnight)
    }

    public var isWakeUpAlarmRinging: Bool {
        wakeUpAlarmRingingOccurrenceID != nil
    }

    public var isWakeUpAlarmSnoozed: Bool {
        wakeUpAlarmSettings.snoozedUntil != nil
    }

    public var wakeUpAlarmChosenTrackTitle: String? {
        guard let id = wakeUpAlarmSettings.chosenTrackID else { return nil }
        return library.first(where: { $0.id == id })?.title ?? controller.queue.first(where: { $0.id == id })?.title
    }

    public var wakeUpAlarmNextFireDate: Date? {
        if let snoozedUntil = wakeUpAlarmSettings.snoozedUntil, wakeUpAlarmSettings.isEnabled {
            return snoozedUntil
        }
        return WakeUpAlarmScheduler.nextOccurrence(
            after: currentDate(),
            settings: wakeUpAlarmSettings,
            calendar: statisticsCalendar
        )?.date
    }

    public var wakeUpAlarmStatusSummary: String {
        let settings = wakeUpAlarmSettings
        if isWakeUpAlarmRinging {
            return "Alarm is ringing"
        }
        guard settings.isEnabled else { return "Wake-up alarm is off" }
        let days = WakeUpAlarmScheduler.weekdaySummary(for: settings)
        if let snoozedUntil = settings.snoozedUntil {
            return "Snoozed until \(wakeUpAlarmClockText(snoozedUntil))"
        }
        if let next = wakeUpAlarmNextFireDate {
            return "Next alarm \(wakeUpAlarmDayAndClockText(next)) at \(wakeUpAlarmTimeText) on \(days)"
        }
        return "Alarm at \(wakeUpAlarmTimeText) on \(days)"
    }

    private func wakeUpAlarmClockText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = statisticsCalendar
        formatter.timeZone = statisticsCalendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    private func wakeUpAlarmDayAndClockText(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = statisticsCalendar
        formatter.timeZone = statisticsCalendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE"
        return formatter.string(from: date)
    }

    public func presentWakeUpAlarm() {
        isWakeUpAlarmPresented = true
    }

    public func closeWakeUpAlarm() {
        isWakeUpAlarmPresented = false
    }

    public func dismissWakeUpAlarmRecoveryWarning() {
        wakeUpAlarmRecoveryWarningText = nil
    }

    public func setWakeUpAlarmEnabled(_ enabled: Bool) {
        if !enabled, isWakeUpAlarmRinging {
            dismissWakeUpAlarm()
        }
        updateWakeUpAlarmSchedule { $0.isEnabled = enabled }
        wakeUpAlarmErrorText = nil
        wakeUpAlarmStatusText = enabled ? "Wake-up alarm turned on" : "Wake-up alarm turned off"
    }

    public func setWakeUpAlarmTime(hour: Int, minute: Int) {
        let clampedHour = min(max(hour, 0), 23)
        let clampedMinute = min(max(minute, 0), 59)
        updateWakeUpAlarmSchedule { $0.minutesFromMidnight = clampedHour * 60 + clampedMinute }
        wakeUpAlarmStatusText = "Alarm time set to \(wakeUpAlarmTimeText)"
    }

    @discardableResult
    public func toggleWakeUpAlarmWeekday(_ day: WakeUpAlarmWeekday) -> Bool {
        if wakeUpAlarmSettings.activeWeekdays.contains(day), wakeUpAlarmSettings.activeWeekdays.count == 1 {
            wakeUpAlarmErrorText = "Keep at least one day for the alarm"
            return false
        }
        updateWakeUpAlarmSchedule { settings in
            if settings.activeWeekdays.contains(day) {
                settings.activeWeekdays.removeAll { $0 == day }
            } else {
                settings.activeWeekdays = WakeUpAlarmSettings.normalizedWeekdays(settings.activeWeekdays + [day])
            }
        }
        wakeUpAlarmErrorText = nil
        return true
    }

    public func setWakeUpAlarmWeekdays(_ days: [WakeUpAlarmWeekday]) {
        guard !days.isEmpty else {
            wakeUpAlarmErrorText = "Keep at least one day for the alarm"
            return
        }
        updateWakeUpAlarmSchedule { $0.activeWeekdays = WakeUpAlarmSettings.normalizedWeekdays(days) }
        wakeUpAlarmErrorText = nil
    }

    public func setWakeUpAlarmSource(_ source: WakeUpAlarmSource) {
        updateWakeUpAlarmSettings { $0.source = source }
        wakeUpAlarmErrorText = nil
    }

    @discardableResult
    public func setWakeUpAlarmChosenTrack(trackID: UUID?) -> Bool {
        if let trackID, !library.contains(where: { $0.id == trackID }) {
            wakeUpAlarmErrorText = "That track is not in the library"
            return false
        }
        updateWakeUpAlarmSettings { settings in
            settings.chosenTrackID = trackID
            if trackID != nil {
                settings.source = .chosenTrack
            }
        }
        wakeUpAlarmErrorText = nil
        wakeUpAlarmStatusText = trackID == nil ? "Chosen alarm track cleared" : "Alarm will play \(wakeUpAlarmChosenTrackTitle ?? "the chosen track")"
        return true
    }

    public func setWakeUpAlarmFadeInSeconds(_ seconds: Int) {
        updateWakeUpAlarmSettings { $0.fadeInSeconds = WakeUpAlarmSettings.normalizedFadeInSeconds(seconds) }
    }

    public func setWakeUpAlarmSnoozeMinutes(_ minutes: Int) {
        updateWakeUpAlarmSettings { $0.snoozeMinutes = WakeUpAlarmSettings.normalizedSnoozeMinutes(minutes) }
    }

    public func setWakeUpAlarmGraceMinutes(_ minutes: Int) {
        updateWakeUpAlarmSettings { $0.graceMinutes = WakeUpAlarmSettings.normalizedGraceMinutes(minutes) }
    }

    public func resolveWakeUpAlarmTrack() -> AudioTrack? {
        switch wakeUpAlarmSettings.source {
        case .currentTrack:
            return currentTrack ?? library.first
        case .mostRecentlyPlayed:
            return mostRecentlyPlayedTrack ?? currentTrack ?? library.first
        case .chosenTrack:
            if let id = wakeUpAlarmSettings.chosenTrackID,
               let track = library.first(where: { $0.id == id }) ?? controller.queue.first(where: { $0.id == id }) {
                return track
            }
            return currentTrack ?? library.first
        }
    }

    @discardableResult
    public func evaluateWakeUpAlarm() -> Bool {
        let now = currentDate()
        if isWakeUpAlarmRinging {
            advanceWakeUpAlarmFadeIn(at: now)
            return false
        }
        let decision = WakeUpAlarmScheduler.decision(
            settings: wakeUpAlarmSettings,
            isRinging: false,
            at: now,
            calendar: statisticsCalendar
        )
        switch decision {
        case .idle:
            return false
        case .missed(let occurrenceID):
            updateWakeUpAlarmSettings { $0.lastHandledOccurrenceID = occurrenceID }
            wakeUpAlarmStatusText = "Alarm at \(wakeUpAlarmTimeText) was missed while the player was not checking"
            return false
        case .ring(let occurrenceID, let isSnoozeReturn):
            return startWakeUpAlarmRinging(occurrenceID: occurrenceID, isSnoozeReturn: isSnoozeReturn, at: now, marksOccurrenceHandled: true)
        }
    }

    @discardableResult
    private func startWakeUpAlarmRinging(occurrenceID: String, isSnoozeReturn: Bool, at now: Date, marksOccurrenceHandled: Bool) -> Bool {
        updateWakeUpAlarmSettings { settings in
            if marksOccurrenceHandled {
                settings.lastHandledOccurrenceID = occurrenceID
            }
            settings.snoozedUntil = nil
            settings.snoozeOccurrenceID = nil
        }
        guard let track = resolveWakeUpAlarmTrack() else {
            wakeUpAlarmErrorText = "No track is available for the wake-up alarm"
            return false
        }
        let volumeBefore = controller.volume
        if currentTrack?.id != track.id || !controller.isPlaying {
            guard playFromLibrary(trackID: track.id) else {
                wakeUpAlarmErrorText = "Could not start \(track.title) for the wake-up alarm"
                return false
            }
        }
        wakeUpAlarmVolumeBeforeRinging = volumeBefore
        wakeUpAlarmRingingStartedAt = now
        wakeUpAlarmRingingOccurrenceID = occurrenceID
        let startVolume = WakeUpAlarmScheduler.fadeInVolume(
            elapsed: 0,
            fadeInSeconds: wakeUpAlarmSettings.fadeInSeconds,
            targetVolume: volumeBefore
        )
        controller.setVolume(startVolume)
        wakeUpAlarmErrorText = nil
        wakeUpAlarmStatusText = isSnoozeReturn ? "Snooze ended, playing \(track.title)" : "Wake-up alarm playing \(track.title)"
        touch()
        return true
    }

    private func advanceWakeUpAlarmFadeIn(at now: Date) {
        guard let startedAt = wakeUpAlarmRingingStartedAt, let target = wakeUpAlarmVolumeBeforeRinging else { return }
        let volume = WakeUpAlarmScheduler.fadeInVolume(
            elapsed: now.timeIntervalSince(startedAt),
            fadeInSeconds: wakeUpAlarmSettings.fadeInSeconds,
            targetVolume: target
        )
        if abs(controller.volume - volume) > 0.0001 {
            controller.setVolume(volume)
            touch()
        }
    }

    private func finishWakeUpAlarmRinging(restoreVolume: Bool) {
        if restoreVolume, let volume = wakeUpAlarmVolumeBeforeRinging {
            controller.setVolume(volume)
        }
        wakeUpAlarmRingingOccurrenceID = nil
        wakeUpAlarmRingingStartedAt = nil
        wakeUpAlarmVolumeBeforeRinging = nil
    }

    @discardableResult
    public func dismissWakeUpAlarm() -> Bool {
        guard isWakeUpAlarmRinging else { return false }
        finishWakeUpAlarmRinging(restoreVolume: true)
        wakeUpAlarmStatusText = "Wake-up alarm dismissed"
        touch()
        return true
    }

    @discardableResult
    public func snoozeWakeUpAlarm() -> Bool {
        guard isWakeUpAlarmRinging, let occurrenceID = wakeUpAlarmRingingOccurrenceID else { return false }
        finishWakeUpAlarmRinging(restoreVolume: true)
        _ = controller.pause()
        let until = currentDate().addingTimeInterval(TimeInterval(wakeUpAlarmSettings.snoozeMinutes * 60))
        updateWakeUpAlarmSettings { settings in
            settings.snoozedUntil = until
            settings.snoozeOccurrenceID = occurrenceID
        }
        wakeUpAlarmStatusText = "Snoozed for \(wakeUpAlarmSettings.snoozeMinutes) minutes"
        touch()
        return true
    }

    @discardableResult
    public func cancelWakeUpAlarmSnooze() -> Bool {
        guard wakeUpAlarmSettings.snoozedUntil != nil else { return false }
        updateWakeUpAlarmSettings { settings in
            settings.snoozedUntil = nil
            settings.snoozeOccurrenceID = nil
        }
        wakeUpAlarmStatusText = "Snooze cancelled"
        return true
    }

    @discardableResult
    public func ringWakeUpAlarmNow() -> Bool {
        if isWakeUpAlarmRinging { return false }
        let occurrenceID = WakeUpAlarmScheduler.occurrenceID(for: currentDate(), calendar: statisticsCalendar)
        return startWakeUpAlarmRinging(occurrenceID: occurrenceID, isSnoozeReturn: false, at: currentDate(), marksOccurrenceHandled: false)
    }
}
