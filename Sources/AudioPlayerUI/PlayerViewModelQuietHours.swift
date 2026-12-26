import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    private func persistQuietHoursPolicy() {
        quietHoursStore?.saveQuietHoursPolicy(quietHoursPolicy)
    }

    public var quietHoursEvaluation: QuietHoursEvaluation {
        QuietHoursEvaluator.evaluate(
            policy: quietHoursPolicy,
            at: currentDate(),
            calendar: statisticsCalendar
        )
    }

    public var isQuietHoursActive: Bool {
        quietHoursEvaluation.isActive
    }

    public var quietHoursButtonTitle: String {
        if isQuietHoursActive {
            return "Quiet Hours (Active)"
        }
        return quietHoursPolicy.isEnabled ? "Quiet Hours (On)" : "Quiet Hours"
    }

    public var quietHoursStatusSummary: String {
        let formatter = DateFormatter()
        formatter.timeStyle = .short
        formatter.dateStyle = .none
        switch quietHoursEvaluation {
        case .disabled:
            return "Off (\(QuietHoursEvaluator.windowSummary(for: quietHoursPolicy)))"
        case .inactive(let nextStart):
            if let nextStart {
                return "Scheduled \(QuietHoursEvaluator.windowSummary(for: quietHoursPolicy)) | Next at \(formatter.string(from: nextStart))"
            }
            return "Scheduled \(QuietHoursEvaluator.windowSummary(for: quietHoursPolicy))"
        case .snoozed(let until):
            return "Snoozed until \(formatter.string(from: until))"
        case .active(let windowEnd, let autoSleepMinutes, let maxVolume, let maxRate):
            var details: [String] = ["Active until \(formatter.string(from: windowEnd))"]
            if autoSleepMinutes > 0 { details.append("auto-sleep \(autoSleepMinutes)m") }
            if let maxVolume { details.append("vol \(Int((maxVolume * 100).rounded()))%") }
            if let maxRate { details.append("speed \(String(format: "%.2g×", maxRate))") }
            return details.joined(separator: " | ")
        }
    }

    public func presentQuietHours() {
        quietHoursErrorText = nil
        quietHoursStatusText = nil
        isQuietHoursPresented = true
    }

    public func closeQuietHours() {
        isQuietHoursPresented = false
    }

    public func dismissQuietHoursRecoveryWarning() {
        quietHoursRecoveryWarningText = nil
        touch()
    }

    public func setQuietHoursEnabled(_ enabled: Bool) {
        quietHoursPolicy.isEnabled = enabled
        if !enabled {
            quietHoursPolicy.snoozedUntil = nil
        }
        persistQuietHoursPolicy()
        quietHoursErrorText = nil
        quietHoursStatusText = enabled ? "Quiet hours enabled" : "Quiet hours disabled"
        touch()
    }

    @discardableResult
    public func setQuietHoursWindow(startMinutes: Int, endMinutes: Int) -> Bool {
        if let error = QuietHoursEvaluator.validateWindow(startMinutes: startMinutes, endMinutes: endMinutes) {
            quietHoursStatusText = nil
            quietHoursErrorText = error.message
            touch()
            return false
        }
        quietHoursPolicy.startMinutesFromMidnight = QuietHoursPolicy.normalizedMinuteOfDay(startMinutes)
        quietHoursPolicy.endMinutesFromMidnight = QuietHoursPolicy.normalizedMinuteOfDay(endMinutes)
        persistQuietHoursPolicy()
        quietHoursErrorText = nil
        quietHoursStatusText = "Updated quiet hours window to \(QuietHoursEvaluator.windowSummary(for: quietHoursPolicy))"
        touch()
        return true
    }

    @discardableResult
    public func toggleQuietHoursWeekday(_ weekday: QuietHoursWeekday) -> Bool {
        var set = Set(quietHoursPolicy.activeWeekdays)
        if set.contains(weekday) {
            guard set.count > 1 else {
                quietHoursStatusText = nil
                quietHoursErrorText = QuietHoursValidationError.noWeekdaysSelected.message
                touch()
                return false
            }
            set.remove(weekday)
        } else {
            set.insert(weekday)
        }
        quietHoursPolicy.activeWeekdays = QuietHoursPolicy.normalizedWeekdays(Array(set))
        persistQuietHoursPolicy()
        quietHoursErrorText = nil
        quietHoursStatusText = "Updated active weekdays"
        touch()
        return true
    }

    @discardableResult
    public func setQuietHoursAutoSleepMinutes(_ minutes: Int) -> Bool {
        if let error = QuietHoursEvaluator.validateAutoSleepMinutes(minutes) {
            quietHoursStatusText = nil
            quietHoursErrorText = error.message
            touch()
            return false
        }
        quietHoursPolicy.autoSleepMinutes = minutes
        persistQuietHoursPolicy()
        quietHoursErrorText = nil
        quietHoursStatusText = minutes == 0 ? "Auto-sleep turned off" : "Auto-sleep set to \(minutes) min"
        touch()
        return true
    }

    @discardableResult
    public func setQuietHoursMaxVolume(_ value: Float?) -> Bool {
        if let error = QuietHoursEvaluator.validateMaxVolume(value) {
            quietHoursStatusText = nil
            quietHoursErrorText = error.message
            touch()
            return false
        }
        quietHoursPolicy.maxVolume = value
        persistQuietHoursPolicy()
        quietHoursErrorText = nil
        if let value {
            quietHoursStatusText = "Max volume cap set to \(Int((value * 100).rounded()))%"
        } else {
            quietHoursStatusText = "Max volume cap removed"
        }
        touch()
        return true
    }

    @discardableResult
    public func setQuietHoursMaxRate(_ value: Float?) -> Bool {
        if let error = QuietHoursEvaluator.validateMaxRate(value) {
            quietHoursStatusText = nil
            quietHoursErrorText = error.message
            touch()
            return false
        }
        quietHoursPolicy.maxRate = value
        persistQuietHoursPolicy()
        quietHoursErrorText = nil
        if let value {
            quietHoursStatusText = "Max speed cap set to \(String(format: "%.2g×", value))"
        } else {
            quietHoursStatusText = "Max speed cap removed"
        }
        touch()
        return true
    }

    @discardableResult
    public func snoozeQuietHoursForCurrentWindow() -> Bool {
        guard case .active(let windowEnd, _, _, _) = quietHoursEvaluation else {
            quietHoursStatusText = nil
            quietHoursErrorText = "Quiet hours are not currently active"
            touch()
            return false
        }
        quietHoursPolicy.snoozedUntil = windowEnd
        persistQuietHoursPolicy()
        quietHoursErrorText = nil
        quietHoursStatusText = "Quiet hours snoozed for the rest of this window"
        touch()
        return true
    }

    public func clearQuietHoursSnooze() {
        quietHoursPolicy.snoozedUntil = nil
        persistQuietHoursPolicy()
        quietHoursErrorText = nil
        quietHoursStatusText = "Quiet hours resumed"
        touch()
    }

    @discardableResult
    public func applyQuietHoursGuardsIfNeeded() -> Bool {
        let recommendation = QuietHoursEvaluator.recommendGuards(
            policy: quietHoursPolicy,
            at: currentDate(),
            currentVolume: controller.volume,
            currentRate: controller.rate.value,
            isSleepTimerActive: controller.sleepTimer.isActive,
            calendar: statisticsCalendar
        )
        guard recommendation.hasChanges else { return false }
        var appliedParts: [String] = []
        if let clampedVolume = recommendation.clampedVolume {
            setVolume(clampedVolume)
            appliedParts.append("volume \(Int((clampedVolume * 100).rounded()))%")
        }
        if let clampedRate = recommendation.clampedRate {
            setRate(clampedRate)
            appliedParts.append("speed \(String(format: "%.2g×", clampedRate))")
        }
        if let sleepMinutes = recommendation.sleepTimerMinutesToArm {
            startSleepTimer(minutes: Double(sleepMinutes))
            appliedParts.append("sleep timer \(sleepMinutes)m")
        }
        quietHoursErrorText = nil
        quietHoursStatusText = "Applied quiet hours: \(appliedParts.joined(separator: ", "))"
        touch()
        return true
    }
}
