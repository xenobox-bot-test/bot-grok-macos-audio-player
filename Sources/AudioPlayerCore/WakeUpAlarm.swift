import Foundation

public enum WakeUpAlarmWeekday: Int, Codable, CaseIterable, Identifiable, Hashable, Sendable {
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
}

public enum WakeUpAlarmSource: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case currentTrack
    case mostRecentlyPlayed
    case chosenTrack

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .currentTrack: return "Current Track"
        case .mostRecentlyPlayed: return "Most Recently Played"
        case .chosenTrack: return "Chosen Track"
        }
    }
}

public struct WakeUpAlarmSettings: Codable, Equatable, Sendable {
    public static let standard = WakeUpAlarmSettings()
    public static let minimumSnoozeMinutes = 1
    public static let maximumSnoozeMinutes = 60
    public static let maximumFadeInSeconds = 120
    public static let minimumGraceMinutes = 1
    public static let maximumGraceMinutes = 60
    public static let fadeInStartVolume: Float = 0.05

    public var isEnabled: Bool
    public var minutesFromMidnight: Int
    public var activeWeekdays: [WakeUpAlarmWeekday]
    public var source: WakeUpAlarmSource
    public var chosenTrackID: UUID?
    public var fadeInSeconds: Int
    public var snoozeMinutes: Int
    public var graceMinutes: Int
    public var lastHandledOccurrenceID: String?
    public var snoozedUntil: Date?
    public var snoozeOccurrenceID: String?

    public init(
        isEnabled: Bool = false,
        minutesFromMidnight: Int = 7 * 60,
        activeWeekdays: [WakeUpAlarmWeekday] = [.monday, .tuesday, .wednesday, .thursday, .friday],
        source: WakeUpAlarmSource = .currentTrack,
        chosenTrackID: UUID? = nil,
        fadeInSeconds: Int = 30,
        snoozeMinutes: Int = 9,
        graceMinutes: Int = 15,
        lastHandledOccurrenceID: String? = nil,
        snoozedUntil: Date? = nil,
        snoozeOccurrenceID: String? = nil
    ) {
        self.isEnabled = isEnabled
        self.minutesFromMidnight = Self.normalizedMinuteOfDay(minutesFromMidnight)
        let days = Self.normalizedWeekdays(activeWeekdays)
        self.activeWeekdays = days.isEmpty ? WakeUpAlarmWeekday.allCases : days
        self.source = source
        self.chosenTrackID = chosenTrackID
        self.fadeInSeconds = Self.normalizedFadeInSeconds(fadeInSeconds)
        self.snoozeMinutes = Self.normalizedSnoozeMinutes(snoozeMinutes)
        self.graceMinutes = Self.normalizedGraceMinutes(graceMinutes)
        self.lastHandledOccurrenceID = lastHandledOccurrenceID
        self.snoozedUntil = snoozedUntil
        self.snoozeOccurrenceID = snoozedUntil == nil ? nil : snoozeOccurrenceID
    }

    public static func normalizedMinuteOfDay(_ value: Int) -> Int {
        let remainder = value % 1440
        return remainder < 0 ? remainder + 1440 : remainder
    }

    public static func normalizedWeekdays(_ days: [WakeUpAlarmWeekday]) -> [WakeUpAlarmWeekday] {
        let set = Set(days)
        return WakeUpAlarmWeekday.allCases.filter { set.contains($0) }
    }

    public static func normalizedFadeInSeconds(_ seconds: Int) -> Int {
        min(max(seconds, 0), maximumFadeInSeconds)
    }

    public static func normalizedSnoozeMinutes(_ minutes: Int) -> Int {
        min(max(minutes, minimumSnoozeMinutes), maximumSnoozeMinutes)
    }

    public static func normalizedGraceMinutes(_ minutes: Int) -> Int {
        min(max(minutes, minimumGraceMinutes), maximumGraceMinutes)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let isEnabled = (try? container.decodeIfPresent(Bool.self, forKey: .isEnabled)) ?? false
        let minutes = (try? container.decodeIfPresent(Int.self, forKey: .minutesFromMidnight)) ?? (7 * 60)
        let days = (try? container.decodeIfPresent([WakeUpAlarmWeekday].self, forKey: .activeWeekdays))
            ?? [.monday, .tuesday, .wednesday, .thursday, .friday]
        let source = (try? container.decodeIfPresent(WakeUpAlarmSource.self, forKey: .source)) ?? .currentTrack
        let chosen = try? container.decodeIfPresent(UUID.self, forKey: .chosenTrackID)
        let fade = (try? container.decodeIfPresent(Int.self, forKey: .fadeInSeconds)) ?? 30
        let snooze = (try? container.decodeIfPresent(Int.self, forKey: .snoozeMinutes)) ?? 9
        let grace = (try? container.decodeIfPresent(Int.self, forKey: .graceMinutes)) ?? 15
        let handled = try? container.decodeIfPresent(String.self, forKey: .lastHandledOccurrenceID)
        let snoozedUntil = try? container.decodeIfPresent(Date.self, forKey: .snoozedUntil)
        let snoozeOccurrence = try? container.decodeIfPresent(String.self, forKey: .snoozeOccurrenceID)
        self.init(
            isEnabled: isEnabled,
            minutesFromMidnight: minutes,
            activeWeekdays: days,
            source: source,
            chosenTrackID: chosen,
            fadeInSeconds: fade,
            snoozeMinutes: snooze,
            graceMinutes: grace,
            lastHandledOccurrenceID: handled,
            snoozedUntil: snoozedUntil,
            snoozeOccurrenceID: snoozeOccurrence
        )
    }
}

public struct WakeUpAlarmOccurrence: Equatable, Sendable {
    public var id: String
    public var date: Date
    public var weekday: WakeUpAlarmWeekday

    public init(id: String, date: Date, weekday: WakeUpAlarmWeekday) {
        self.id = id
        self.date = date
        self.weekday = weekday
    }
}

public enum WakeUpAlarmDecision: Equatable, Sendable {
    case idle
    case ring(occurrenceID: String, isSnoozeReturn: Bool)
    case missed(occurrenceID: String)
}

public enum WakeUpAlarmScheduler {
    public static func occurrenceID(for date: Date, calendar: Calendar) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", components.year ?? 0, components.month ?? 0, components.day ?? 0)
    }

    public static func occurrence(on day: Date, settings: WakeUpAlarmSettings, calendar: Calendar) -> WakeUpAlarmOccurrence? {
        let startOfDay = calendar.startOfDay(for: day)
        let weekdayValue = calendar.component(.weekday, from: startOfDay)
        guard let weekday = WakeUpAlarmWeekday(rawValue: weekdayValue),
              settings.activeWeekdays.contains(weekday) else {
            return nil
        }
        let hour = settings.minutesFromMidnight / 60
        let minute = settings.minutesFromMidnight % 60
        guard let fireDate = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: startOfDay) else {
            return nil
        }
        return WakeUpAlarmOccurrence(id: occurrenceID(for: startOfDay, calendar: calendar), date: fireDate, weekday: weekday)
    }

    public static func nextOccurrence(
        after now: Date,
        settings: WakeUpAlarmSettings,
        calendar: Calendar
    ) -> WakeUpAlarmOccurrence? {
        guard settings.isEnabled else { return nil }
        let startOfToday = calendar.startOfDay(for: now)
        for offset in 0...7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: startOfToday) else { continue }
            guard let occurrence = occurrence(on: day, settings: settings, calendar: calendar) else { continue }
            if occurrence.date > now {
                return occurrence
            }
        }
        return nil
    }

    public static func decision(
        settings: WakeUpAlarmSettings,
        isRinging: Bool,
        at now: Date,
        calendar: Calendar
    ) -> WakeUpAlarmDecision {
        guard settings.isEnabled, !isRinging else { return .idle }
        if let snoozedUntil = settings.snoozedUntil {
            if now >= snoozedUntil {
                return .ring(occurrenceID: settings.snoozeOccurrenceID ?? occurrenceID(for: now, calendar: calendar), isSnoozeReturn: true)
            }
            return .idle
        }
        guard let today = occurrence(on: now, settings: settings, calendar: calendar) else { return .idle }
        guard now >= today.date else { return .idle }
        guard settings.lastHandledOccurrenceID != today.id else { return .idle }
        let graceEnd = today.date.addingTimeInterval(TimeInterval(settings.graceMinutes * 60))
        if now <= graceEnd {
            return .ring(occurrenceID: today.id, isSnoozeReturn: false)
        }
        return .missed(occurrenceID: today.id)
    }

    public static func fadeInVolume(
        elapsed: TimeInterval,
        fadeInSeconds: Int,
        targetVolume: Float
    ) -> Float {
        let target = min(max(targetVolume, 0), 1)
        guard fadeInSeconds > 0 else { return target }
        let start = min(WakeUpAlarmSettings.fadeInStartVolume, target)
        let progress = Float(min(max(elapsed / TimeInterval(fadeInSeconds), 0), 1))
        return start + (target - start) * progress
    }

    public static func formatMinutes(_ minutes: Int) -> String {
        let normalized = WakeUpAlarmSettings.normalizedMinuteOfDay(minutes)
        return String(format: "%02d:%02d", normalized / 60, normalized % 60)
    }

    public static func weekdaySummary(for settings: WakeUpAlarmSettings) -> String {
        if settings.activeWeekdays.count == WakeUpAlarmWeekday.allCases.count {
            return "Every day"
        }
        if settings.activeWeekdays == [.monday, .tuesday, .wednesday, .thursday, .friday] {
            return "Weekdays"
        }
        if settings.activeWeekdays == [.sunday, .saturday] {
            return "Weekends"
        }
        return settings.activeWeekdays.map(\.shortTitle).joined(separator: " ")
    }
}

public struct WakeUpAlarmStoreLoadResult: Equatable, Sendable {
    public var settings: WakeUpAlarmSettings
    public var recoveryWarning: String?

    public init(settings: WakeUpAlarmSettings, recoveryWarning: String? = nil) {
        self.settings = settings
        self.recoveryWarning = recoveryWarning
    }
}

public protocol WakeUpAlarmStore: AnyObject {
    func loadWakeUpAlarmSettingsWithRecovery() -> WakeUpAlarmStoreLoadResult
    func saveWakeUpAlarmSettings(_ settings: WakeUpAlarmSettings)
}

public final class InMemoryWakeUpAlarmStore: WakeUpAlarmStore {
    private var settings: WakeUpAlarmSettings
    public var simulatedRecoveryWarning: String?
    public private(set) var saveCount = 0

    public init(settings: WakeUpAlarmSettings = .standard, simulatedRecoveryWarning: String? = nil) {
        self.settings = settings
        self.simulatedRecoveryWarning = simulatedRecoveryWarning
    }

    public func loadWakeUpAlarmSettingsWithRecovery() -> WakeUpAlarmStoreLoadResult {
        WakeUpAlarmStoreLoadResult(settings: settings, recoveryWarning: simulatedRecoveryWarning)
    }

    public func saveWakeUpAlarmSettings(_ settings: WakeUpAlarmSettings) {
        self.settings = settings
        saveCount += 1
    }
}

public final class FileWakeUpAlarmStore: WakeUpAlarmStore {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func loadWakeUpAlarmSettingsWithRecovery() -> WakeUpAlarmStoreLoadResult {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return WakeUpAlarmStoreLoadResult(settings: .standard)
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            return WakeUpAlarmStoreLoadResult(
                settings: .standard,
                recoveryWarning: "Could not read wake-up alarm settings. Using default settings."
            )
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode(WakeUpAlarmSettings.self, from: data) {
            return WakeUpAlarmStoreLoadResult(settings: decoded)
        }
        let backup = CorruptStoreBackup.preserveCorruptedFile(at: fileURL)
        try? FileManager.default.removeItem(at: fileURL)
        let warning: String
        if let backup {
            warning = "Wake-up alarm settings were corrupted and backed up to \(backup.lastPathComponent)."
        } else {
            warning = "Wake-up alarm settings were corrupted and reset."
        }
        return WakeUpAlarmStoreLoadResult(settings: .standard, recoveryWarning: warning)
    }

    public func saveWakeUpAlarmSettings(_ settings: WakeUpAlarmSettings) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(settings) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
