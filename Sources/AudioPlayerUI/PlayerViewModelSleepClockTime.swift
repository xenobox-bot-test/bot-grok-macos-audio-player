import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var lastSleepClockTimeText: String { storedLastSleepClockTimeText }

    @discardableResult
    public func startSleepTimerAtClockTime(text: String, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        switch SleepClockTimeInput.parse(text) {
        case .valid(let time):
            guard let seconds = SleepClockTimeInput.secondsUntilNextOccurrence(of: time, after: now, calendar: calendar) else {
                sleepClockTimeInputError = SleepClockTimeInput.invalidMessage
                touch()
                return false
            }
            let tomorrow = SleepClockTimeInput.stopsTomorrow(time, after: now, calendar: calendar)
            sleepClockTimeInputError = nil
            controller.startSleepTimerAtClockTime(time, remaining: seconds, stopsTomorrow: tomorrow)
            storedLastSleepClockTimeText = time.label
            touch()
            return true
        case .invalid(let message):
            sleepClockTimeInputError = message
            touch()
            return false
        }
    }

    public func clearSleepClockTimeInputError() {
        guard sleepClockTimeInputError != nil else { return }
        sleepClockTimeInputError = nil
        touch()
    }

    public var sleepClockTimeStatusText: String? {
        guard controller.sleepTimer.isActive,
              controller.sleepTimer.mode == .clockTime,
              let time = controller.sleepTimer.clockTime
        else { return nil }
        let prefix = controller.sleepTimer.clockTimeIsTomorrow ? "Until tomorrow" : "Until"
        return "\(prefix) \(time.label) · \(TimeFormatting.clock(controller.sleepTimer.remaining.rounded(.up)))"
    }
}
