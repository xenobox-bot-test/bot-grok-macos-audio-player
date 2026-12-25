import Foundation

public enum ListeningCalendarMetric: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case listenedTime
    case finishedEpisodes

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .listenedTime: return "Listening Time"
        case .finishedEpisodes: return "Finished Episodes"
        }
    }
}

public enum ListeningCalendarWeekStart: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case sunday
    case monday

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .sunday: return "Sunday"
        case .monday: return "Monday"
        }
    }

    public var calendarWeekday: Int {
        switch self {
        case .sunday: return 1
        case .monday: return 2
        }
    }
}

public struct ListeningCalendarPreferences: Codable, Equatable, Hashable, Sendable {
    public var metric: ListeningCalendarMetric
    public var weekStart: ListeningCalendarWeekStart

    public static let standard = ListeningCalendarPreferences(metric: .listenedTime, weekStart: .sunday)

    public init(metric: ListeningCalendarMetric = .listenedTime, weekStart: ListeningCalendarWeekStart = .sunday) {
        self.metric = metric
        self.weekStart = weekStart
    }

    private enum CodingKeys: String, CodingKey {
        case metric
        case weekStart
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let metricRaw = ((try? container.decodeIfPresent(String.self, forKey: .metric)) ?? nil) ?? ""
        let weekRaw = ((try? container.decodeIfPresent(String.self, forKey: .weekStart)) ?? nil) ?? ""
        metric = ListeningCalendarMetric(rawValue: metricRaw) ?? .listenedTime
        weekStart = ListeningCalendarWeekStart(rawValue: weekRaw) ?? .sunday
    }
}

public enum ListeningCalendarError: Error, Equatable, Sendable {
    case invalidMonth
    case futureMonth
    case dayOutsideMonth
    case futureDay
    case nothingToCopy

    public var message: String {
        switch self {
        case .invalidMonth: return "That month cannot be shown on the calendar"
        case .futureMonth: return "The calendar stops at the current month"
        case .dayOutsideMonth: return "Choose a day inside the month on screen"
        case .futureDay: return "That day has not happened yet"
        case .nothingToCopy: return "There is no listening in this month to copy"
        }
    }
}

public struct ListeningCalendarMonth: Equatable, Hashable, Sendable, Comparable {
    public var year: Int
    public var month: Int

    public init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    public init(containing date: Date, calendar: Calendar = .current) {
        let parts = calendar.dateComponents([.year, .month], from: date)
        year = parts.year ?? 1970
        month = parts.month ?? 1
    }

    public var key: String {
        String(format: "%04d-%02d", year, month)
    }

    public var isValid: Bool {
        year >= 1 && year <= 9999 && month >= 1 && month <= 12
    }

    public static func parse(_ key: String) -> ListeningCalendarMonth? {
        let parts = key.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].count == 4, parts[1].count == 2,
              parts.allSatisfy({ $0.allSatisfy(\.isNumber) }),
              let year = Int(parts[0]), let month = Int(parts[1]) else { return nil }
        let value = ListeningCalendarMonth(year: year, month: month)
        return value.isValid ? value : nil
    }

    public func adding(months: Int) -> ListeningCalendarMonth {
        let index = year * 12 + (month - 1) + months
        return ListeningCalendarMonth(year: index >= 0 ? index / 12 : (index - 11) / 12, month: ((index % 12) + 12) % 12 + 1)
    }

    public func firstDate(calendar: Calendar = .current) -> Date? {
        guard isValid else { return nil }
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = 1
        components.hour = 12
        return calendar.date(from: components)
    }

    public func dayCount(calendar: Calendar = .current) -> Int {
        guard let first = firstDate(calendar: calendar),
              let range = calendar.range(of: .day, in: .month, for: first) else { return 0 }
        return range.count
    }

    public func contains(dayKey: String) -> Bool {
        dayKey.count == 10 && dayKey.hasPrefix(key + "-")
    }

    public static func < (lhs: ListeningCalendarMonth, rhs: ListeningCalendarMonth) -> Bool {
        if lhs.year != rhs.year { return lhs.year < rhs.year }
        return lhs.month < rhs.month
    }
}

public struct ListeningCalendarCell: Identifiable, Equatable, Hashable, Sendable {
    public var dayKey: String
    public var dayNumber: Int
    public var listenedSeconds: TimeInterval
    public var finishedCount: Int
    public var intensity: Int
    public var isToday: Bool
    public var isFuture: Bool
    public var metGoal: Bool

    public var id: String { dayKey }

    public var hasListening: Bool { listenedSeconds > 0 || finishedCount > 0 }

    public init(
        dayKey: String,
        dayNumber: Int,
        listenedSeconds: TimeInterval,
        finishedCount: Int,
        intensity: Int,
        isToday: Bool,
        isFuture: Bool,
        metGoal: Bool
    ) {
        self.dayKey = dayKey
        self.dayNumber = dayNumber
        self.listenedSeconds = listenedSeconds
        self.finishedCount = finishedCount
        self.intensity = min(max(intensity, 0), ListeningCalendarLog.maximumIntensity)
        self.isToday = isToday
        self.isFuture = isFuture
        self.metGoal = metGoal
    }
}

public enum ListeningCalendarLog {
    public static let maximumIntensity = 4

    public static func metricValue(of record: DailyListeningRecord?, metric: ListeningCalendarMetric) -> Double {
        guard let record else { return 0 }
        switch metric {
        case .listenedTime: return max(0, record.listenedSeconds)
        case .finishedEpisodes: return Double(max(0, record.completedCount))
        }
    }

    public static func intensity(value: Double, peak: Double) -> Int {
        guard value > 0, peak > 0, value.isFinite, peak.isFinite else { return 0 }
        let ratio = min(value / peak, 1)
        if ratio <= 0.25 { return 1 }
        if ratio <= 0.5 { return 2 }
        if ratio <= 0.75 { return 3 }
        return 4
    }

    public static func leadingBlankCount(for month: ListeningCalendarMonth, weekStart: ListeningCalendarWeekStart, calendar: Calendar = .current) -> Int {
        guard let first = month.firstDate(calendar: calendar) else { return 0 }
        let weekday = calendar.component(.weekday, from: first)
        return ((weekday - weekStart.calendarWeekday) % 7 + 7) % 7
    }

    public static func weekdaySymbols(weekStart: ListeningCalendarWeekStart, calendar: Calendar = .current) -> [String] {
        let symbols = calendar.shortStandaloneWeekdaySymbols
        guard symbols.count == 7 else { return symbols }
        let offset = weekStart.calendarWeekday - 1
        return (0..<7).map { symbols[($0 + offset) % 7] }
    }

    public static func cells(
        for month: ListeningCalendarMonth,
        in statistics: ListeningStatistics,
        metric: ListeningCalendarMetric,
        goalMinutes: Int,
        today: Date,
        calendar: Calendar = .current
    ) -> [ListeningCalendarCell] {
        let count = month.dayCount(calendar: calendar)
        guard count > 0 else { return [] }
        let todayKey = ListeningStatisticsLog.dayKey(for: today, calendar: calendar)
        let records: [DailyListeningRecord?] = (1...count).map { day in
            ListeningStatisticsLog.record(forDayKey: String(format: "%@-%02d", month.key, day), in: statistics)
        }
        let peak = records.map { metricValue(of: $0, metric: metric) }.max() ?? 0
        return (1...count).map { day in
            let key = String(format: "%@-%02d", month.key, day)
            let record = records[day - 1]
            let seconds = record?.listenedSeconds ?? 0
            return ListeningCalendarCell(
                dayKey: key,
                dayNumber: day,
                listenedSeconds: seconds,
                finishedCount: record?.completedCount ?? 0,
                intensity: intensity(value: metricValue(of: record, metric: metric), peak: peak),
                isToday: key == todayKey,
                isFuture: key > todayKey,
                metGoal: DailyListeningGoal.isEnabled(goalMinutes) && DailyListeningGoal.isReached(listenedSeconds: seconds, goalMinutes: goalMinutes)
            )
        }
    }

    public static func weeks(cells: [ListeningCalendarCell], leadingBlanks: Int) -> [[ListeningCalendarCell?]] {
        var flat: [ListeningCalendarCell?] = Array(repeating: nil, count: max(0, leadingBlanks)) + cells.map { Optional($0) }
        while flat.count % 7 != 0 { flat.append(nil) }
        return stride(from: 0, to: flat.count, by: 7).map { Array(flat[$0..<($0 + 7)]) }
    }

    public static func monthRecords(_ month: ListeningCalendarMonth, in statistics: ListeningStatistics) -> [DailyListeningRecord] {
        statistics.days.filter { month.contains(dayKey: $0.day) }
    }

    public static func busiestDay(_ month: ListeningCalendarMonth, in statistics: ListeningStatistics, metric: ListeningCalendarMetric) -> DailyListeningRecord? {
        monthRecords(month, in: statistics)
            .filter { metricValue(of: $0, metric: metric) > 0 }
            .sorted { lhs, rhs in
                let left = metricValue(of: lhs, metric: metric)
                let right = metricValue(of: rhs, metric: metric)
                if left != right { return left > right }
                return lhs.day < rhs.day
            }
            .first
    }

    public static func monthTitle(_ month: ListeningCalendarMonth, calendar: Calendar = .current) -> String {
        guard let first = month.firstDate(calendar: calendar) else { return month.key }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = calendar.locale ?? Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "LLLL yyyy"
        return formatter.string(from: first)
    }

    public static func dayTitle(_ dayKey: String, calendar: Calendar = .current) -> String {
        guard let date = ListeningStatisticsLog.date(forDayKey: dayKey, calendar: calendar) else { return dayKey }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = calendar.locale ?? Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "EEEE, MMMM d, yyyy"
        return formatter.string(from: date)
    }

    public static func monthSummaryText(_ month: ListeningCalendarMonth, in statistics: ListeningStatistics, goalMinutes: Int) -> String {
        let records = monthRecords(month, in: statistics)
        let active = records.filter { $0.listenedSeconds > 0 || $0.completedCount > 0 }
        guard !active.isEmpty else { return "No listening recorded this month" }
        let seconds = records.reduce(0) { $0 + $1.listenedSeconds }
        let finished = records.reduce(0) { $0 + $1.completedCount }
        let days = active.count == 1 ? "1 day" : "\(active.count) days"
        var text = "\(ListeningStatisticsFormatting.durationText(seconds)) on \(days), \(ListeningStatisticsFormatting.completedText(finished)) finished"
        if DailyListeningGoal.isEnabled(goalMinutes) {
            let met = records.filter { DailyListeningGoal.isReached(listenedSeconds: $0.listenedSeconds, goalMinutes: goalMinutes) }.count
            text += ", goal met on \(met == 1 ? "1 day" : "\(met) days")"
        }
        return text
    }

    public static func dayDetailText(_ cell: ListeningCalendarCell, goalMinutes: Int) -> String {
        if cell.isFuture { return "This day has not happened yet" }
        guard cell.hasListening else { return "No listening recorded" }
        var text = "\(ListeningStatisticsFormatting.durationText(cell.listenedSeconds)), \(ListeningStatisticsFormatting.completedText(cell.finishedCount)) finished"
        if DailyListeningGoal.isEnabled(goalMinutes) {
            text += cell.metGoal ? ", daily goal met" : ", daily goal not met"
        }
        return text
    }

    public static func exportText(
        _ month: ListeningCalendarMonth,
        in statistics: ListeningStatistics,
        goalMinutes: Int,
        calendar: Calendar = .current
    ) -> String {
        let records = monthRecords(month, in: statistics)
            .filter { $0.listenedSeconds > 0 || $0.completedCount > 0 }
            .sorted { $0.day < $1.day }
        guard !records.isEmpty else { return "" }
        var lines = [monthTitle(month, calendar: calendar), monthSummaryText(month, in: statistics, goalMinutes: goalMinutes)]
        for record in records {
            lines.append("\(record.day): \(ListeningStatisticsFormatting.durationText(record.listenedSeconds)), \(ListeningStatisticsFormatting.completedText(record.completedCount)) finished")
        }
        return lines.joined(separator: "\n")
    }
}

enum LibrarySnapshotListeningCalendarKeys: String, CodingKey {
    case listeningCalendarPreferences
}

extension LibrarySnapshot {
    static func decodeListeningCalendarPreferences(from decoder: Decoder) -> ListeningCalendarPreferences {
        guard let container = try? decoder.container(keyedBy: LibrarySnapshotListeningCalendarKeys.self),
              let value = try? container.decodeIfPresent(ListeningCalendarPreferences.self, forKey: .listeningCalendarPreferences) else {
            return .standard
        }
        return value
    }
}
