import Foundation

public struct ReviewReminderPreferences: Codable, Equatable, Sendable {
    public var enabled = false
    public var hour = 9
    public var minute = 0
    public var quietWeekdays: Set<Int> = []
    public var includeNewClips = true
    public var minimumClips = 1
    public var snoozeMinutes = 15
    public var deferWhilePlaying = false
    public var playlistID: UUID?
    public var listeningMinutes = 0
    public var quietHoursEnabled = false
    public var quietStartHour = 22
    public var quietEndHour = 7

    public init() {}

    public func validate() throws {
        guard (0...23).contains(hour), (0...59).contains(minute) else {
            throw ReviewReplayError.invalid("Choose a valid reminder time")
        }
        guard quietWeekdays.allSatisfy({ (1...7).contains($0) }), quietWeekdays.count < 7 else {
            throw ReviewReplayError.invalid("Leave at least one day available for review reminders")
        }
        guard (1...50).contains(minimumClips) else {
            throw ReviewReplayError.invalid("Remind after 1 to 50 clips are due")
        }
        guard (1...1_440).contains(snoozeMinutes) else {
            throw ReviewReplayError.invalid("Choose a snooze from 1 minute to 24 hours")
        }
        guard (0...600).contains(listeningMinutes) else {
            throw ReviewReplayError.invalid("Choose a listening limit from 0 to 600 minutes")
        }
        guard (0...23).contains(quietStartHour), (0...23).contains(quietEndHour),
              !quietHoursEnabled || quietStartHour != quietEndHour else {
            throw ReviewReplayError.invalid("Quiet hours must start and end at different times")
        }
    }

    public func isQuietHour(_ date: Date, calendar: Calendar) -> Bool {
        guard quietHoursEnabled else { return false }
        let current = calendar.component(.hour, from: date)
        if quietStartHour < quietEndHour {
            return current >= quietStartHour && current < quietEndHour
        }
        return current >= quietStartHour || current < quietEndHour
    }
}

public enum ReviewReminderAction: String, Codable, Sendable {
    case shown = "Reminder shown"
    case snoozed = "Snoozed"
    case dismissed = "Dismissed for today"
    case opened = "Opened review"
    case completed = "Due reviews cleared"
    case paused = "Paused reminders"
}

public struct ReviewReminderEvent: Codable, Equatable, Identifiable, Sendable {
    public let id: UUID
    public let date: Date
    public let action: ReviewReminderAction
    public let clipCount: Int
}

public struct ReviewReminderDelivery: Codable, Equatable, Sendable {
    public let id: UUID
    public let triggeredAt: Date
    public let day: String
}

public struct ReviewReminderSummary: Equatable, Sendable {
    public var items: [ReviewRecallItem] = []
    public var unavailable = 0
    public var excludedByLimit = 0
    public var listeningTime: TimeInterval = 0

    public init() {}

    public var newCount: Int { items.filter { $0.isNew }.count }

    public var headline: String {
        if items.isEmpty { return "No podcast clips are due for review" }
        return items.count == 1 ? "1 podcast clip is ready for review" : "\(items.count) podcast clips are ready for review"
    }
}

public struct ReviewReminderDay: Identifiable, Equatable, Sendable {
    public let id: Int
    public let date: Date
    public let reminderAt: Date?
    public let summary: ReviewReminderSummary
    public let status: String
}

public struct ReviewReminderState: StudyPersistedState {
    public private(set) var preferences = ReviewReminderPreferences()
    public private(set) var active: ReviewReminderDelivery?
    public private(set) var handledDay: String?
    public private(set) var snoozedUntil: Date?
    public private(set) var pausedUntil: Date?
    public private(set) var history: [ReviewReminderEvent] = []
    public private(set) var scheduleEffectiveAt: Date?

    public init() {}

    public static func normalized(_ source: Calendar) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = source.timeZone
        calendar.locale = source.locale
        return calendar
    }

    public static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let c = normalized(calendar)
        let parts = c.dateComponents([.year, .month, .day], from: date)
        return "\(parts.year ?? 0)-\(parts.month ?? 0)-\(parts.day ?? 0)"
    }

    public func time(hour: Int, minute: Int, on date: Date, calendar: Calendar) -> Date {
        let c = Self.normalized(calendar)
        var parts = c.dateComponents([.year, .month, .day], from: date)
        parts.hour = hour
        parts.minute = minute
        parts.second = 0
        return c.date(from: parts) ?? c.startOfDay(for: date)
    }

    public func scheduledTime(on date: Date, calendar: Calendar) -> Date {
        time(hour: preferences.hour, minute: preferences.minute, on: date, calendar: calendar)
    }

    public var carriesOvernight: Bool {
        preferences.quietHoursEnabled
            && preferences.quietStartHour > preferences.quietEndHour
            && preferences.hour >= preferences.quietStartHour
    }

    public func deliveryTime(on date: Date, calendar: Calendar) -> Date {
        if carriesOvernight {
            return time(hour: preferences.quietEndHour, minute: 0, on: date, calendar: calendar)
        }
        return scheduledTime(on: date, calendar: calendar)
    }

    private func isDeliveryTime(_ date: Date, calendar: Calendar) -> Bool {
        let delivery = deliveryTime(on: date, calendar: calendar)
        guard date >= delivery else { return false }
        if carriesOvernight, let scheduleEffectiveAt, scheduleEffectiveAt >= delivery {
            return false
        }
        return true
    }

    public func validate() throws {
        try preferences.validate()
        for date in [snoozedUntil, pausedUntil, active?.triggeredAt, scheduleEffectiveAt].compactMap({ $0 }) {
            try Self.requireDate(date)
        }
        guard history.count <= 20, Set(history.map { $0.id }).count == history.count else {
            throw ReviewReplayError.invalid("The saved review reminder history is invalid")
        }
        for event in history {
            try Self.requireDate(event.date)
            guard event.clipCount >= 0 else {
                throw ReviewReplayError.invalid("The saved review reminder history is invalid")
            }
        }
        if active != nil && (snoozedUntil != nil || !preferences.enabled) {
            throw ReviewReplayError.invalid("The saved review reminder state is invalid")
        }
    }

    private static func requireDate(_ date: Date) throws {
        guard date.timeIntervalSince1970.isFinite else {
            throw ReviewReplayError.invalid("The review reminder date is invalid")
        }
    }

    public func scopedItems(_ replay: ReviewReplayState, defaultSpeed: Double = 1) -> [ReviewRecallItem] {
        var items: [ReviewRecallItem]
        if let id = preferences.playlistID {
            guard let playlist = replay.playlists.first(where: { $0.id == id }) else { return [] }
            var scoped = replay
            scoped.playlists = [playlist]
            scoped.selectedID = id
            items = scoped.recallItems(defaultSpeed: defaultSpeed)
        } else {
            items = replay.recallItems(defaultSpeed: defaultSpeed)
        }
        if !preferences.includeNewClips {
            items = items.filter { !$0.isNew }
        }
        return items
    }

    public func summary(
        _ replay: ReviewReplayState,
        defaultSpeed: Double = 1,
        at date: Date,
        available: (ReviewReplayClip) -> Bool
    ) -> ReviewReminderSummary {
        let session = ReviewRecallPlanner.session(
            scopedItems(replay, defaultSpeed: defaultSpeed),
            at: date,
            minutes: preferences.listeningMinutes,
            available: available
        )
        var result = ReviewReminderSummary()
        result.items = session.items
        result.unavailable = session.unavailable
        result.excludedByLimit = session.excludedByLimit
        result.listeningTime = session.listeningTime
        return result
    }

    public func isQuiet(_ date: Date, calendar: Calendar) -> Bool {
        let c = Self.normalized(calendar)
        return preferences.quietWeekdays.contains(c.component(.weekday, from: date))
            || preferences.isQuietHour(date, calendar: c)
    }

    public func showsBanner(at date: Date, calendar: Calendar = .current, summary: ReviewReminderSummary) -> Bool {
        guard preferences.enabled, let active, !summary.items.isEmpty else { return false }
        guard active.day == Self.dayKey(date, calendar: calendar) else { return false }
        if let pausedUntil, date < pausedUntil { return false }
        return !isQuiet(date, calendar: calendar)
    }

    public mutating func configure(_ value: ReviewReminderPreferences, at date: Date, calendar: Calendar = .current) throws {
        try value.validate()
        try Self.requireDate(date)
        let previous = preferences
        preferences = value
        if value.enabled && (
            !previous.enabled
            || previous.hour != value.hour
            || previous.minute != value.minute
            || previous.quietHoursEnabled != value.quietHoursEnabled
            || previous.quietStartHour != value.quietStartHour
            || previous.quietEndHour != value.quietEndHour
        ) {
            scheduleEffectiveAt = date
        }
        if !value.enabled {
            active = nil
            snoozedUntil = nil
            pausedUntil = nil
        } else if active != nil {
            let changedTime = previous.hour != value.hour || previous.minute != value.minute
            if changedTime && !isDeliveryTime(date, calendar: calendar) {
                active = nil
                handledDay = nil
            }
        }
    }

    public mutating func evaluate(
        replay: ReviewReplayState,
        defaultSpeed: Double = 1,
        at date: Date,
        calendar: Calendar = .current,
        isPlaying: Bool = false,
        available: (ReviewReplayClip) -> Bool
    ) {
        guard date.timeIntervalSince1970.isFinite else { return }
        let today = Self.dayKey(date, calendar: calendar)
        if let active, active.day != today {
            self.active = nil
        }
        guard preferences.enabled else { return }
        if let pausedUntil {
            guard date >= pausedUntil else { return }
            self.pausedUntil = nil
        }

        let current = summary(replay, defaultSpeed: defaultSpeed, at: date, available: available)
        if active != nil {
            if current.items.isEmpty {
                active = nil
                handledDay = today
                record(.completed, at: date, count: 0)
            }
            return
        }

        guard !isQuiet(date, calendar: calendar) else { return }
        if let snoozedUntil {
            guard date >= snoozedUntil else { return }
            if current.items.isEmpty {
                self.snoozedUntil = nil
                handledDay = today
                return
            }
            guard !(preferences.deferWhilePlaying && isPlaying) else { return }
            trigger(current, at: date, today: today)
            return
        }

        guard handledDay != today,
              isDeliveryTime(date, calendar: calendar),
              current.items.count >= preferences.minimumClips,
              !(preferences.deferWhilePlaying && isPlaying) else { return }
        trigger(current, at: date, today: today)
    }

    public mutating func snooze(minutes: Int, at date: Date, calendar: Calendar = .current, count: Int) throws {
        try Self.requireDate(date)
        guard (1...1_440).contains(minutes) else {
            throw ReviewReplayError.invalid("Choose a snooze from 1 minute to 24 hours")
        }
        guard preferences.enabled, active != nil else {
            throw ReviewReplayError.invalid("There is no active review reminder to snooze")
        }
        active = nil
        handledDay = Self.dayKey(date, calendar: calendar)
        snoozedUntil = date.addingTimeInterval(Double(minutes) * 60)
        record(.snoozed, at: date, count: max(0, count))
    }

    public mutating func snoozeUntilTomorrow(at date: Date, calendar: Calendar = .current, count: Int) throws {
        try Self.requireDate(date)
        guard preferences.enabled, active != nil else {
            throw ReviewReplayError.invalid("There is no active review reminder to snooze")
        }
        let c = Self.normalized(calendar)
        let today = c.startOfDay(for: date)
        guard let tomorrow = c.date(byAdding: .day, value: 1, to: today) else {
            throw ReviewReplayError.invalid("The next review day could not be calculated")
        }
        active = nil
        handledDay = Self.dayKey(date, calendar: c)
        snoozedUntil = deliveryTime(on: tomorrow, calendar: c)
        record(.snoozed, at: date, count: max(0, count))
    }

    public mutating func cancelSnooze(at date: Date) throws {
        try Self.requireDate(date)
        guard snoozedUntil != nil else {
            throw ReviewReplayError.invalid("There is no snoozed review reminder")
        }
        snoozedUntil = date
    }

    public mutating func dismiss(at date: Date, calendar: Calendar = .current, count: Int, openingReview: Bool = false) throws {
        try Self.requireDate(date)
        guard active != nil || snoozedUntil != nil else {
            throw ReviewReplayError.invalid("There is no review reminder to dismiss")
        }
        active = nil
        snoozedUntil = nil
        handledDay = Self.dayKey(date, calendar: calendar)
        record(openingReview ? .opened : .dismissed, at: date, count: max(0, count))
    }

    public mutating func pause(days: Int, at date: Date, calendar: Calendar = .current, count: Int) throws {
        try Self.requireDate(date)
        guard preferences.enabled else {
            throw ReviewReplayError.invalid("Turn on review reminders before pausing them")
        }
        guard (1...30).contains(days) else {
            throw ReviewReplayError.invalid("Pause review reminders for 1 to 30 days")
        }
        let c = Self.normalized(calendar)
        guard let end = c.date(byAdding: .day, value: days, to: c.startOfDay(for: date)) else {
            throw ReviewReplayError.invalid("The pause end date could not be calculated")
        }
        active = nil
        snoozedUntil = nil
        handledDay = Self.dayKey(date, calendar: c)
        pausedUntil = end
        record(.paused, at: date, count: max(0, count))
    }

    public mutating func resume() throws {
        guard pausedUntil != nil else {
            throw ReviewReplayError.invalid("Review reminders are not paused")
        }
        pausedUntil = nil
        handledDay = nil
    }

    public mutating func rearmToday() throws {
        guard preferences.enabled, active == nil, snoozedUntil == nil, pausedUntil == nil else {
            throw ReviewReplayError.invalid("Resume or finish the current reminder before resetting today")
        }
        handledDay = nil
    }

    public mutating func clearHistory() {
        history = []
    }

    public func nextReminder(
        replay: ReviewReplayState,
        defaultSpeed: Double = 1,
        at date: Date,
        calendar: Calendar = .current,
        available: (ReviewReplayClip) -> Bool
    ) -> Date? {
        guard preferences.enabled, active == nil, date.timeIntervalSince1970.isFinite else { return nil }
        let c = Self.normalized(calendar)
        let candidates = candidateDates(replay, defaultSpeed: defaultSpeed, from: date, days: 45, calendar: c)
        for candidate in candidates {
            if canTrigger(at: candidate, calendar: c) {
                let value = summary(replay, defaultSpeed: defaultSpeed, at: candidate, available: available)
                if meetsThreshold(value) { return candidate }
            }
        }
        return nil
    }

    public func forecast(
        replay: ReviewReplayState,
        defaultSpeed: Double = 1,
        at date: Date,
        calendar: Calendar = .current,
        available: (ReviewReplayClip) -> Bool
    ) -> [ReviewReminderDay] {
        guard date.timeIntervalSince1970.isFinite else { return [] }
        let c = Self.normalized(calendar)
        let today = c.startOfDay(for: date)
        let candidates = candidateDates(replay, defaultSpeed: defaultSpeed, from: date, days: 7, calendar: c)
        var result: [ReviewReminderDay] = []
        for offset in 0..<7 {
            guard let day = c.date(byAdding: .day, value: offset, to: today) else { continue }
            var found: Date?
            var foundSummary: ReviewReminderSummary?
            if preferences.enabled {
                for candidate in candidates where c.isDate(candidate, inSameDayAs: day) {
                    guard canTrigger(at: candidate, calendar: c) else { continue }
                    let value = summary(replay, defaultSpeed: defaultSpeed, at: candidate, available: available)
                    if meetsThreshold(value) {
                        found = candidate
                        foundSummary = value
                        break
                    }
                }
            }
            let scheduled = deliveryTime(on: day, calendar: c)
            let reference = found ?? max(date, scheduled)
            let value = foundSummary ?? summary(replay, defaultSpeed: defaultSpeed, at: reference, available: available)
            let status: String
            if !preferences.enabled {
                status = "Off"
            } else if preferences.quietWeekdays.contains(c.component(.weekday, from: day)) {
                status = "Quiet day"
            } else if let pausedUntil, pausedUntil >= (c.date(byAdding: .day, value: 1, to: day) ?? day), pausedUntil > date {
                status = "Paused"
            } else if offset == 0, let active, active.day == Self.dayKey(date, calendar: c) {
                status = showsBanner(at: date, calendar: c, summary: summary(replay, defaultSpeed: defaultSpeed, at: date, available: available))
                    ? "Showing now" : "Reminder pending"
            } else if found != nil {
                status = "Scheduled"
            } else if offset == 0, handledDay == Self.dayKey(date, calendar: c), snoozedUntil == nil {
                status = "Done for today"
            } else if let snoozedUntil, snoozedUntil > date, offset == 0 {
                status = "Snoozed"
            } else {
                status = "No reminder"
            }
            result.append(ReviewReminderDay(id: offset, date: day, reminderAt: found, summary: value, status: status))
        }
        return result
    }

    private func meetsThreshold(_ summary: ReviewReminderSummary) -> Bool {
        if snoozedUntil != nil { return !summary.items.isEmpty }
        return summary.items.count >= preferences.minimumClips
    }

    private func canTrigger(at date: Date, calendar: Calendar) -> Bool {
        guard preferences.enabled, active == nil else { return false }
        if let pausedUntil, date < pausedUntil { return false }
        if isQuiet(date, calendar: calendar) { return false }
        if let snoozedUntil { return date >= snoozedUntil }
        guard handledDay != Self.dayKey(date, calendar: calendar) else { return false }
        return isDeliveryTime(date, calendar: calendar)
    }

    private func candidateDates(
        _ replay: ReviewReplayState,
        defaultSpeed: Double,
        from date: Date,
        days: Int,
        calendar: Calendar
    ) -> [Date] {
        var result = Set<Date>([date])
        let today = calendar.startOfDay(for: date)
        for offset in 0..<days {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            result.insert(day)
            result.insert(scheduledTime(on: day, calendar: calendar))
            if preferences.quietHoursEnabled {
                result.insert(time(hour: preferences.quietEndHour, minute: 0, on: day, calendar: calendar))
            }
        }
        if let snoozedUntil { result.insert(snoozedUntil) }
        if let pausedUntil { result.insert(pausedUntil) }
        for item in scopedItems(replay, defaultSpeed: defaultSpeed) where !item.isSuspended {
            if let due = item.schedule?.dueAt { result.insert(due) }
        }
        let end = calendar.date(byAdding: .day, value: days, to: today) ?? date.addingTimeInterval(Double(days) * 86_400)
        return result.filter { $0 >= date && $0 < end }.sorted()
    }

    private mutating func trigger(_ summary: ReviewReminderSummary, at date: Date, today: String) {
        active = ReviewReminderDelivery(id: UUID(), triggeredAt: date, day: today)
        handledDay = today
        snoozedUntil = nil
        record(.shown, at: date, count: summary.items.count)
    }

    private mutating func record(_ action: ReviewReminderAction, at date: Date, count: Int) {
        history.insert(ReviewReminderEvent(id: UUID(), date: date, action: action, clipCount: count), at: 0)
        if history.count > 20 {
            history.removeLast(history.count - 20)
        }
    }
}
