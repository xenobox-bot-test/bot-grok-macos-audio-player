import Foundation

public struct DailyListeningRecord: Codable, Equatable, Sendable, Identifiable {
    public var day: String
    public var listenedSeconds: TimeInterval
    public var completedCount: Int

    public var id: String { day }

    public init(day: String, listenedSeconds: TimeInterval = 0, completedCount: Int = 0) {
        self.day = day
        self.listenedSeconds = listenedSeconds.isFinite ? max(0, listenedSeconds) : 0
        self.completedCount = max(0, completedCount)
    }

    private enum CodingKeys: String, CodingKey {
        case day
        case listenedSeconds
        case completedCount
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let day = try container.decodeIfPresent(String.self, forKey: .day) ?? ""
        let seconds = (try? container.decodeIfPresent(TimeInterval.self, forKey: .listenedSeconds)) ?? nil
        let completed = (try? container.decodeIfPresent(Int.self, forKey: .completedCount)) ?? nil
        self.init(day: day, listenedSeconds: seconds ?? 0, completedCount: completed ?? 0)
    }
}

public struct ShowListeningRecord: Codable, Equatable, Sendable, Identifiable {
    public var showKey: String
    public var showName: String
    public var listenedSeconds: TimeInterval
    public var completedCount: Int

    public var id: String { showKey }

    public init(showKey: String, showName: String, listenedSeconds: TimeInterval = 0, completedCount: Int = 0) {
        self.showKey = showKey
        self.showName = showName
        self.listenedSeconds = listenedSeconds.isFinite ? max(0, listenedSeconds) : 0
        self.completedCount = max(0, completedCount)
    }

    private enum CodingKeys: String, CodingKey {
        case showKey
        case showName
        case listenedSeconds
        case completedCount
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let key = try container.decodeIfPresent(String.self, forKey: .showKey) ?? ""
        let name = try container.decodeIfPresent(String.self, forKey: .showName) ?? ""
        let seconds = (try? container.decodeIfPresent(TimeInterval.self, forKey: .listenedSeconds)) ?? nil
        let completed = (try? container.decodeIfPresent(Int.self, forKey: .completedCount)) ?? nil
        self.init(showKey: key, showName: name, listenedSeconds: seconds ?? 0, completedCount: completed ?? 0)
    }
}

public struct ListeningStatistics: Codable, Equatable, Sendable {
    public static let empty = ListeningStatistics()
    public static let maximumStoredDays = 730

    public var days: [DailyListeningRecord]
    public var shows: [ShowListeningRecord]
    public var completedTrackIDs: [UUID]

    public init(
        days: [DailyListeningRecord] = [],
        shows: [ShowListeningRecord] = [],
        completedTrackIDs: [UUID] = []
    ) {
        self.days = ListeningStatisticsLog.normalizedDays(days)
        self.shows = ListeningStatisticsLog.normalizedShows(shows)
        self.completedTrackIDs = FavoriteTrackIDs.deduplicated(completedTrackIDs)
    }

    private enum CodingKeys: String, CodingKey {
        case days
        case shows
        case completedTrackIDs
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let days = (try? container.decodeIfPresent([DailyListeningRecord].self, forKey: .days)) ?? nil
        let shows = (try? container.decodeIfPresent([ShowListeningRecord].self, forKey: .shows)) ?? nil
        let completed = (try? container.decodeIfPresent([UUID].self, forKey: .completedTrackIDs)) ?? nil
        self.init(days: days ?? [], shows: shows ?? [], completedTrackIDs: completed ?? [])
    }

    public var isEmpty: Bool {
        days.isEmpty && shows.isEmpty && completedTrackIDs.isEmpty
    }
}

public enum ListeningStatisticsLog {
    public static func dayKey(for date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    public static func date(forDayKey key: String, calendar: Calendar = .current) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var components = DateComponents()
        components.year = parts[0]
        components.month = parts[1]
        components.day = parts[2]
        components.hour = 12
        guard let date = calendar.date(from: components) else { return nil }
        let roundTrip = calendar.dateComponents([.year, .month, .day], from: date)
        guard roundTrip.year == parts[0], roundTrip.month == parts[1], roundTrip.day == parts[2] else { return nil }
        return date
    }

    public static func normalizedDays(_ days: [DailyListeningRecord]) -> [DailyListeningRecord] {
        var merged: [String: DailyListeningRecord] = [:]
        for record in days {
            let key = record.day.trimmingCharacters(in: .whitespacesAndNewlines)
            guard key.count == 10 else { continue }
            if var existing = merged[key] {
                existing.listenedSeconds += record.listenedSeconds
                existing.completedCount += record.completedCount
                merged[key] = existing
            } else {
                merged[key] = DailyListeningRecord(day: key, listenedSeconds: record.listenedSeconds, completedCount: record.completedCount)
            }
        }
        let sorted = merged.values
            .filter { $0.listenedSeconds > 0 || $0.completedCount > 0 }
            .sorted { $0.day < $1.day }
        return Array(sorted.suffix(ListeningStatistics.maximumStoredDays))
    }

    public static func normalizedShows(_ shows: [ShowListeningRecord]) -> [ShowListeningRecord] {
        var merged: [String: ShowListeningRecord] = [:]
        var order: [String] = []
        for record in shows {
            let key = record.showKey.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = record.showName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, !name.isEmpty else { continue }
            if var existing = merged[key] {
                existing.listenedSeconds += record.listenedSeconds
                existing.completedCount += record.completedCount
                existing.showName = name
                merged[key] = existing
            } else {
                merged[key] = ShowListeningRecord(showKey: key, showName: name, listenedSeconds: record.listenedSeconds, completedCount: record.completedCount)
                order.append(key)
            }
        }
        return order.compactMap { merged[$0] }.filter { $0.listenedSeconds > 0 || $0.completedCount > 0 }
    }

    public static func addingListeningTime(
        _ seconds: TimeInterval,
        on date: Date,
        showKey: String?,
        showName: String?,
        to statistics: ListeningStatistics,
        calendar: Calendar = .current
    ) -> ListeningStatistics {
        guard seconds.isFinite, seconds > 0 else { return statistics }
        var updated = statistics
        let key = dayKey(for: date, calendar: calendar)
        if let index = updated.days.firstIndex(where: { $0.day == key }) {
            updated.days[index].listenedSeconds += seconds
        } else {
            updated.days.append(DailyListeningRecord(day: key, listenedSeconds: seconds))
        }
        if let showKey, let showName, !showKey.isEmpty, !showName.isEmpty {
            if let index = updated.shows.firstIndex(where: { $0.showKey == showKey }) {
                updated.shows[index].listenedSeconds += seconds
                updated.shows[index].showName = showName
            } else {
                updated.shows.append(ShowListeningRecord(showKey: showKey, showName: showName, listenedSeconds: seconds))
            }
        }
        return ListeningStatistics(days: updated.days, shows: updated.shows, completedTrackIDs: updated.completedTrackIDs)
    }

    public static func recordingCompletion(
        of trackID: UUID,
        on date: Date,
        showKey: String?,
        showName: String?,
        in statistics: ListeningStatistics,
        calendar: Calendar = .current
    ) -> ListeningStatistics {
        var updated = statistics
        let key = dayKey(for: date, calendar: calendar)
        if let index = updated.days.firstIndex(where: { $0.day == key }) {
            updated.days[index].completedCount += 1
        } else {
            updated.days.append(DailyListeningRecord(day: key, completedCount: 1))
        }
        if let showKey, let showName, !showKey.isEmpty, !showName.isEmpty {
            if let index = updated.shows.firstIndex(where: { $0.showKey == showKey }) {
                updated.shows[index].completedCount += 1
            } else {
                updated.shows.append(ShowListeningRecord(showKey: showKey, showName: showName, completedCount: 1))
            }
        }
        if !updated.completedTrackIDs.contains(trackID) {
            updated.completedTrackIDs.append(trackID)
        }
        return ListeningStatistics(days: updated.days, shows: updated.shows, completedTrackIDs: updated.completedTrackIDs)
    }

    public static func totalListenedSeconds(in statistics: ListeningStatistics) -> TimeInterval {
        statistics.days.reduce(0) { $0 + $1.listenedSeconds }
    }

    public static func totalCompletedCount(in statistics: ListeningStatistics) -> Int {
        statistics.days.reduce(0) { $0 + $1.completedCount }
    }

    public static func record(forDayKey key: String, in statistics: ListeningStatistics) -> DailyListeningRecord? {
        statistics.days.first { $0.day == key }
    }

    public static func listenedSeconds(on date: Date, in statistics: ListeningStatistics, calendar: Calendar = .current) -> TimeInterval {
        record(forDayKey: dayKey(for: date, calendar: calendar), in: statistics)?.listenedSeconds ?? 0
    }

    public static func listenedSeconds(
        inLast dayCount: Int,
        endingOn date: Date,
        in statistics: ListeningStatistics,
        calendar: Calendar = .current
    ) -> TimeInterval {
        guard dayCount > 0 else { return 0 }
        let keys = Set(recentDayKeys(count: dayCount, endingOn: date, calendar: calendar))
        return statistics.days.filter { keys.contains($0.day) }.reduce(0) { $0 + $1.listenedSeconds }
    }

    public static func recentDayKeys(count: Int, endingOn date: Date, calendar: Calendar = .current) -> [String] {
        guard count > 0 else { return [] }
        let start = calendar.startOfDay(for: date)
        return (0..<count).reversed().compactMap { offset in
            calendar.date(byAdding: .day, value: -offset, to: start).map { dayKey(for: $0, calendar: calendar) }
        }
    }

    public static func recentDays(
        count: Int,
        endingOn date: Date,
        in statistics: ListeningStatistics,
        calendar: Calendar = .current
    ) -> [DailyListeningRecord] {
        recentDayKeys(count: count, endingOn: date, calendar: calendar).map { key in
            record(forDayKey: key, in: statistics) ?? DailyListeningRecord(day: key)
        }
    }

    public static func activeDayCount(in statistics: ListeningStatistics) -> Int {
        statistics.days.filter { $0.listenedSeconds > 0 }.count
    }

    public static func currentStreak(endingOn date: Date, in statistics: ListeningStatistics, calendar: Calendar = .current) -> Int {
        let active = Set(statistics.days.filter { $0.listenedSeconds > 0 }.map(\.day))
        var cursor = calendar.startOfDay(for: date)
        if !active.contains(dayKey(for: cursor, calendar: calendar)) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: cursor) else { return 0 }
            cursor = yesterday
        }
        var streak = 0
        while active.contains(dayKey(for: cursor, calendar: calendar)) {
            streak += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: cursor) else { break }
            cursor = previous
        }
        return streak
    }

    public static func longestStreak(in statistics: ListeningStatistics, calendar: Calendar = .current) -> Int {
        let dates = statistics.days
            .filter { $0.listenedSeconds > 0 }
            .compactMap { date(forDayKey: $0.day, calendar: calendar) }
            .map { calendar.startOfDay(for: $0) }
            .sorted()
        var longest = 0
        var run = 0
        var previous: Date?
        for day in dates {
            if let previous, let next = calendar.date(byAdding: .day, value: 1, to: previous), calendar.isDate(next, inSameDayAs: day) {
                run += 1
            } else {
                run = 1
            }
            longest = max(longest, run)
            previous = day
        }
        return longest
    }

    public static func topShows(limit: Int, in statistics: ListeningStatistics) -> [ShowListeningRecord] {
        guard limit > 0 else { return [] }
        let indexed = Array(statistics.shows.enumerated())
        let sorted = indexed.sorted { lhs, rhs in
            if lhs.element.listenedSeconds != rhs.element.listenedSeconds {
                return lhs.element.listenedSeconds > rhs.element.listenedSeconds
            }
            if lhs.element.completedCount != rhs.element.completedCount {
                return lhs.element.completedCount > rhs.element.completedCount
            }
            return lhs.offset < rhs.offset
        }.map(\.element)
        return Array(sorted.prefix(limit))
    }
}

public enum ListeningStatisticsFormatting {
    public static func durationText(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite else { return "0 min" }
        guard seconds >= 1 else { return seconds > 0 ? "Less than 1 min" : "0 min" }
        let totalMinutes = Int(seconds / 60)
        if totalMinutes < 1 { return "Less than 1 min" }
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours == 0 { return "\(minutes) min" }
        if minutes == 0 { return hours == 1 ? "1 hr" : "\(hours) hr" }
        return "\(hours) hr \(minutes) min"
    }

    public static func completedText(_ count: Int) -> String {
        count == 1 ? "1 episode" : "\(max(0, count)) episodes"
    }

    public static func streakText(_ days: Int) -> String {
        days == 1 ? "1 day" : "\(max(0, days)) days"
    }

    public static func weekdayLabel(forDayKey key: String, calendar: Calendar = .current) -> String {
        guard let date = ListeningStatisticsLog.date(forDayKey: key, calendar: calendar) else { return key }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "EEE"
        return formatter.string(from: date)
    }
}
