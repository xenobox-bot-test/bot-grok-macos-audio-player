import Foundation

public enum QuietHoursWeekday: Int, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case sunday = 1
    case monday = 2
    case tuesday = 3
    case wednesday = 4
    case thursday = 5
    case friday = 6
    case saturday = 7

    public var id: Int { rawValue }

    public var shortTitle: String {
        switch self {
        case .sunday: return "Sun"
        case .monday: return "Mon"
        case .tuesday: return "Tue"
        case .wednesday: return "Wed"
        case .thursday: return "Thu"
        case .friday: return "Fri"
        case .saturday: return "Sat"
        }
    }

    public var previousWeekday: QuietHoursWeekday {
        let previousRaw = rawValue == 1 ? 7 : rawValue - 1
        return QuietHoursWeekday(rawValue: previousRaw) ?? .saturday
    }
}

public struct QuietHoursPolicy: Codable, Equatable, Sendable {
    public static let standard = QuietHoursPolicy()
    public static let minimumAutoSleepMinutes = 5
    public static let maximumAutoSleepMinutes = 180
    public static let minimumVolumeCap: Float = 0.1
    public static let maximumVolumeCap: Float = 1.0
    public static let minimumRateCap: Float = 0.5
    public static let maximumRateCap: Float = 2.0

    public var isEnabled: Bool
    public var startMinutesFromMidnight: Int
    public var endMinutesFromMidnight: Int
    public var activeWeekdays: [QuietHoursWeekday]
    public var autoSleepMinutes: Int
    public var maxVolume: Float?
    public var maxRate: Float?
    public var snoozedUntil: Date?

    public init(
        isEnabled: Bool = false,
        startMinutesFromMidnight: Int = 23 * 60,
        endMinutesFromMidnight: Int = 7 * 60,
        activeWeekdays: [QuietHoursWeekday] = QuietHoursWeekday.allCases,
        autoSleepMinutes: Int = 30,
        maxVolume: Float? = 0.5,
        maxRate: Float? = 1.0,
        snoozedUntil: Date? = nil
    ) {
        self.isEnabled = isEnabled
        self.startMinutesFromMidnight = Self.normalizedMinuteOfDay(startMinutesFromMidnight)
        let normalizedEnd = Self.normalizedMinuteOfDay(endMinutesFromMidnight)
        if normalizedEnd == self.startMinutesFromMidnight {
            self.endMinutesFromMidnight = (self.startMinutesFromMidnight + 480) % 1440
        } else {
            self.endMinutesFromMidnight = normalizedEnd
        }
        let dedupedDays = Self.normalizedWeekdays(activeWeekdays)
        self.activeWeekdays = dedupedDays.isEmpty ? QuietHoursWeekday.allCases : dedupedDays
        self.autoSleepMinutes = Self.normalizedAutoSleepMinutes(autoSleepMinutes)
        self.maxVolume = Self.normalizedVolumeCap(maxVolume)
        self.maxRate = Self.normalizedRateCap(maxRate)
        self.snoozedUntil = snoozedUntil
    }

    public static func normalizedMinuteOfDay(_ value: Int) -> Int {
        let remainder = value % 1440
        return remainder < 0 ? remainder + 1440 : remainder
    }

    public static func normalizedWeekdays(_ days: [QuietHoursWeekday]) -> [QuietHoursWeekday] {
        let set = Set(days)
        return QuietHoursWeekday.allCases.filter { set.contains($0) }
    }

    public static func normalizedAutoSleepMinutes(_ minutes: Int) -> Int {
        if minutes <= 0 { return 0 }
        return min(max(minutes, minimumAutoSleepMinutes), maximumAutoSleepMinutes)
    }

    public static func normalizedVolumeCap(_ value: Float?) -> Float? {
        guard let value, value.isFinite else { return nil }
        return min(max(value, minimumVolumeCap), maximumVolumeCap)
    }

    public static func normalizedRateCap(_ value: Float?) -> Float? {
        guard let value, value.isFinite else { return nil }
        return min(max(value, minimumRateCap), maximumRateCap)
    }

    private enum CodingKeys: String, CodingKey {
        case isEnabled
        case startMinutesFromMidnight
        case endMinutesFromMidnight
        case activeWeekdays
        case autoSleepMinutes
        case maxVolume
        case maxRate
        case snoozedUntil
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let isEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .isEnabled)) ?? false
        let start = (try? container.decodeIfPresent(Int.self, forKey: .startMinutesFromMidnight)) ?? (23 * 60)
        let end = (try? container.decodeIfPresent(Int.self, forKey: .endMinutesFromMidnight)) ?? (7 * 60)
        let days = (try? container.decodeIfPresent([QuietHoursWeekday].self, forKey: .activeWeekdays)) ?? QuietHoursWeekday.allCases
        let autoSleep = (try? container.decodeIfPresent(Int.self, forKey: .autoSleepMinutes)) ?? 30
        let maxVolume = try? container.decodeIfPresent(Float.self, forKey: .maxVolume)
        let maxRate = try? container.decodeIfPresent(Float.self, forKey: .maxRate)
        let snoozedUntil = try? container.decodeIfPresent(Date.self, forKey: .snoozedUntil)
        self.init(
            isEnabled: isEnabled,
            startMinutesFromMidnight: start,
            endMinutesFromMidnight: end,
            activeWeekdays: days,
            autoSleepMinutes: autoSleep,
            maxVolume: maxVolume,
            maxRate: maxRate,
            snoozedUntil: snoozedUntil
        )
    }
}

public enum QuietHoursValidationError: Error, Equatable, Sendable {
    case identicalStartAndEnd
    case noWeekdaysSelected
    case invalidAutoSleepMinutes
    case invalidMaxVolume
    case invalidMaxRate

    public var message: String {
        switch self {
        case .identicalStartAndEnd:
            return "Quiet hours start and end times must be different"
        case .noWeekdaysSelected:
            return "Select at least one weekday for quiet hours"
        case .invalidAutoSleepMinutes:
            return "Auto-sleep minutes must be 0 (off) or between \(QuietHoursPolicy.minimumAutoSleepMinutes) and \(QuietHoursPolicy.maximumAutoSleepMinutes)"
        case .invalidMaxVolume:
            return "Max volume cap must be between 10% and 100%"
        case .invalidMaxRate:
            return "Max playback speed cap must be between 0.5× and 2.0×"
        }
    }
}

public enum QuietHoursEvaluation: Equatable, Sendable {
    case disabled
    case inactive(nextStart: Date?)
    case snoozed(until: Date)
    case active(windowEnd: Date, autoSleepMinutes: Int, maxVolume: Float?, maxRate: Float?)

    public var isActive: Bool {
        if case .active = self { return true }
        return false
    }
}

public struct QuietHoursGuardRecommendation: Equatable, Sendable {
    public var clampedVolume: Float?
    public var clampedRate: Float?
    public var sleepTimerMinutesToArm: Int?

    public init(clampedVolume: Float? = nil, clampedRate: Float? = nil, sleepTimerMinutesToArm: Int? = nil) {
        self.clampedVolume = clampedVolume
        self.clampedRate = clampedRate
        self.sleepTimerMinutesToArm = sleepTimerMinutesToArm
    }

    public var hasChanges: Bool {
        clampedVolume != nil || clampedRate != nil || sleepTimerMinutesToArm != nil
    }
}

public struct QuietHoursStoreLoadResult: Equatable, Sendable {
    public var policy: QuietHoursPolicy
    public var recoveryWarning: String?

    public init(policy: QuietHoursPolicy, recoveryWarning: String? = nil) {
        self.policy = policy
        self.recoveryWarning = recoveryWarning
    }
}

public enum QuietHoursEvaluator {
    public static func validateWindow(startMinutes: Int, endMinutes: Int) -> QuietHoursValidationError? {
        let normalizedStart = QuietHoursPolicy.normalizedMinuteOfDay(startMinutes)
        let normalizedEnd = QuietHoursPolicy.normalizedMinuteOfDay(endMinutes)
        if normalizedStart == normalizedEnd {
            return .identicalStartAndEnd
        }
        return nil
    }

    public static func validateAutoSleepMinutes(_ minutes: Int) -> QuietHoursValidationError? {
        if minutes == 0 { return nil }
        if minutes < QuietHoursPolicy.minimumAutoSleepMinutes || minutes > QuietHoursPolicy.maximumAutoSleepMinutes {
            return .invalidAutoSleepMinutes
        }
        return nil
    }

    public static func validateMaxVolume(_ value: Float?) -> QuietHoursValidationError? {
        guard let value else { return nil }
        guard value.isFinite, value >= QuietHoursPolicy.minimumVolumeCap, value <= QuietHoursPolicy.maximumVolumeCap else {
            return .invalidMaxVolume
        }
        return nil
    }

    public static func validateMaxRate(_ value: Float?) -> QuietHoursValidationError? {
        guard let value else { return nil }
        guard value.isFinite, value >= QuietHoursPolicy.minimumRateCap, value <= QuietHoursPolicy.maximumRateCap else {
            return .invalidMaxRate
        }
        return nil
    }

    public static func evaluate(
        policy: QuietHoursPolicy,
        at now: Date,
        calendar: Calendar = .current
    ) -> QuietHoursEvaluation {
        guard policy.isEnabled else { return .disabled }
        if let snoozedUntil = policy.snoozedUntil, snoozedUntil > now {
            return .snoozed(until: snoozedUntil)
        }
        let activeSet = Set(policy.activeWeekdays)
        guard !activeSet.isEmpty else { return .inactive(nextStart: nil) }

        let components = calendar.dateComponents([.weekday, .hour, .minute], from: now)
        guard let rawWeekday = components.weekday,
              let weekday = QuietHoursWeekday(rawValue: rawWeekday),
              let hour = components.hour,
              let minute = components.minute else {
            return .inactive(nextStart: nil)
        }
        let minuteOfDay = hour * 60 + minute
        let start = policy.startMinutesFromMidnight
        let end = policy.endMinutesFromMidnight

        if start < end {
            if activeSet.contains(weekday), minuteOfDay >= start, minuteOfDay < end {
                let endDate = date(onDayOf: now, dayOffset: 0, minutesFromMidnight: end, calendar: calendar) ?? now
                return .active(
                    windowEnd: endDate,
                    autoSleepMinutes: policy.autoSleepMinutes,
                    maxVolume: policy.maxVolume,
                    maxRate: policy.maxRate
                )
            }
        } else {
            if minuteOfDay >= start, activeSet.contains(weekday) {
                let endDate = date(onDayOf: now, dayOffset: 1, minutesFromMidnight: end, calendar: calendar) ?? now
                return .active(
                    windowEnd: endDate,
                    autoSleepMinutes: policy.autoSleepMinutes,
                    maxVolume: policy.maxVolume,
                    maxRate: policy.maxRate
                )
            }
            if minuteOfDay < end, activeSet.contains(weekday.previousWeekday) {
                let endDate = date(onDayOf: now, dayOffset: 0, minutesFromMidnight: end, calendar: calendar) ?? now
                return .active(
                    windowEnd: endDate,
                    autoSleepMinutes: policy.autoSleepMinutes,
                    maxVolume: policy.maxVolume,
                    maxRate: policy.maxRate
                )
            }
        }

        let nextStart = nextWindowStart(for: policy, after: now, calendar: calendar)
        return .inactive(nextStart: nextStart)
    }

    public static func recommendGuards(
        policy: QuietHoursPolicy,
        at now: Date,
        currentVolume: Float,
        currentRate: Float,
        isSleepTimerActive: Bool,
        calendar: Calendar = .current
    ) -> QuietHoursGuardRecommendation {
        guard case .active(_, let autoSleepMinutes, let maxVolume, let maxRate) = evaluate(
            policy: policy,
            at: now,
            calendar: calendar
        ) else {
            return QuietHoursGuardRecommendation()
        }
        let clampedVolume = maxVolume.flatMap { currentVolume > $0 + 0.001 ? $0 : nil }
        let clampedRate = maxRate.flatMap { currentRate > $0 + 0.001 ? $0 : nil }
        let sleepToArm = (!isSleepTimerActive && autoSleepMinutes > 0) ? autoSleepMinutes : nil
        return QuietHoursGuardRecommendation(
            clampedVolume: clampedVolume,
            clampedRate: clampedRate,
            sleepTimerMinutesToArm: sleepToArm
        )
    }

    public static func nextWindowStart(
        for policy: QuietHoursPolicy,
        after now: Date,
        calendar: Calendar = .current
    ) -> Date? {
        let activeSet = Set(policy.activeWeekdays)
        guard !activeSet.isEmpty else { return nil }
        for offset in 0...7 {
            guard let candidate = date(
                onDayOf: now,
                dayOffset: offset,
                minutesFromMidnight: policy.startMinutesFromMidnight,
                calendar: calendar
            ) else { continue }
            guard candidate > now else { continue }
            let rawWeekday = calendar.component(.weekday, from: candidate)
            if let weekday = QuietHoursWeekday(rawValue: rawWeekday), activeSet.contains(weekday) {
                return candidate
            }
        }
        return nil
    }

    private static func date(
        onDayOf base: Date,
        dayOffset: Int,
        minutesFromMidnight: Int,
        calendar: Calendar
    ) -> Date? {
        let startOfBase = calendar.startOfDay(for: base)
        guard let targetDay = calendar.date(byAdding: .day, value: dayOffset, to: startOfBase) else {
            return nil
        }
        let hour = minutesFromMidnight / 60
        let minute = minutesFromMidnight % 60
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: targetDay)
    }

    public static func formatMinutes(_ minutes: Int) -> String {
        let normalized = QuietHoursPolicy.normalizedMinuteOfDay(minutes)
        return String(format: "%02d:%02d", normalized / 60, normalized % 60)
    }

    public static func windowSummary(for policy: QuietHoursPolicy) -> String {
        let start = formatMinutes(policy.startMinutesFromMidnight)
        let end = formatMinutes(policy.endMinutesFromMidnight)
        return "\(start)–\(end)"
    }
}

public protocol QuietHoursStore: AnyObject {
    func loadQuietHoursPolicyWithRecovery() -> QuietHoursStoreLoadResult
    func saveQuietHoursPolicy(_ policy: QuietHoursPolicy)
}

public final class InMemoryQuietHoursStore: QuietHoursStore {
    private var policy: QuietHoursPolicy
    public var simulatedRecoveryWarning: String?
    public private(set) var saveCount = 0

    public init(policy: QuietHoursPolicy = .standard, simulatedRecoveryWarning: String? = nil) {
        self.policy = policy
        self.simulatedRecoveryWarning = simulatedRecoveryWarning
    }

    public func loadQuietHoursPolicyWithRecovery() -> QuietHoursStoreLoadResult {
        QuietHoursStoreLoadResult(policy: policy, recoveryWarning: simulatedRecoveryWarning)
    }

    public func saveQuietHoursPolicy(_ policy: QuietHoursPolicy) {
        self.policy = policy
        saveCount += 1
    }
}

public final class FileQuietHoursStore: QuietHoursStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadQuietHoursPolicyWithRecovery() -> QuietHoursStoreLoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return QuietHoursStoreLoadResult(policy: .standard)
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            return QuietHoursStoreLoadResult(
                policy: .standard,
                recoveryWarning: "Could not read quiet hours schedule. Using default settings."
            )
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode(QuietHoursPolicy.self, from: data) {
            return QuietHoursStoreLoadResult(policy: decoded)
        }
        let backup = CorruptStoreBackup.preserveCorruptedFile(at: fileURL)
        try? FileManager.default.removeItem(at: fileURL)
        let warning: String
        if let backup {
            warning = "Quiet hours schedule was corrupted and backed up to \(backup.lastPathComponent)."
        } else {
            warning = "Quiet hours schedule was corrupted and reset."
        }
        return QuietHoursStoreLoadResult(policy: .standard, recoveryWarning: warning)
    }

    public func saveQuietHoursPolicy(_ policy: QuietHoursPolicy) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(policy) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
