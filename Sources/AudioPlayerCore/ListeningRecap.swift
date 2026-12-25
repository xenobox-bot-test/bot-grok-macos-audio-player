import Foundation

public enum ListeningRecapPeriod: String, Codable, CaseIterable, Identifiable, Sendable {
    case last7Days
    case last30Days
    case thisMonth
    case allTime

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .last7Days: return "Last 7 Days"
        case .last30Days: return "Last 30 Days"
        case .thisMonth: return "This Month"
        case .allTime: return "All Time"
        }
    }
}

public enum ListeningRecapTimeOfDay: String, CaseIterable, Identifiable, Sendable {
    case morning
    case afternoon
    case evening
    case lateNight

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .morning: return "Morning"
        case .afternoon: return "Afternoon"
        case .evening: return "Evening"
        case .lateNight: return "Late Night"
        }
    }

    public static func bucket(forHour hour: Int) -> ListeningRecapTimeOfDay {
        switch hour {
        case 5..<12: return .morning
        case 12..<17: return .afternoon
        case 17..<22: return .evening
        default: return .lateNight
        }
    }
}

public struct ListeningRecapPreferences: Codable, Equatable, Sendable {
    public var period: ListeningRecapPeriod
    public var topShowLimit: Int
    public var includeHighlightsInExport: Bool

    public static let standard = ListeningRecapPreferences()

    public init(
        period: ListeningRecapPeriod = .last30Days,
        topShowLimit: Int = 5,
        includeHighlightsInExport: Bool = true
    ) {
        self.period = period
        self.topShowLimit = ListeningRecapBuilder.clampedTopShowLimit(topShowLimit)
        self.includeHighlightsInExport = includeHighlightsInExport
    }

    private enum CodingKeys: String, CodingKey {
        case period
        case topShowLimit
        case includeHighlightsInExport
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        period = ((try? container.decodeIfPresent(ListeningRecapPeriod.self, forKey: .period)) ?? nil) ?? .last30Days
        let rawLimit = ((try? container.decodeIfPresent(Int.self, forKey: .topShowLimit)) ?? nil) ?? 5
        topShowLimit = ListeningRecapBuilder.clampedTopShowLimit(rawLimit)
        includeHighlightsInExport = ((try? container.decodeIfPresent(Bool.self, forKey: .includeHighlightsInExport)) ?? nil) ?? true
    }
}

public struct ListeningRecapTrackInput: Equatable, Sendable {
    public let trackID: UUID
    public let title: String
    public let showKey: String?
    public let showName: String?
    public let duration: TimeInterval
    public let playCount: Int
    public let lastPlayedAt: Date
    public let status: ListeningStatus
    public let rating: Int?
    public let bookmarkCount: Int

    public init(
        trackID: UUID,
        title: String,
        showKey: String?,
        showName: String?,
        duration: TimeInterval,
        playCount: Int,
        lastPlayedAt: Date,
        status: ListeningStatus = .unplayed,
        rating: Int? = nil,
        bookmarkCount: Int = 0
    ) {
        self.trackID = trackID
        self.title = title
        self.showKey = showKey
        self.showName = showName
        self.duration = max(0, duration)
        self.playCount = max(1, playCount)
        self.lastPlayedAt = lastPlayedAt
        self.status = status
        self.rating = rating
        self.bookmarkCount = max(0, bookmarkCount)
    }
}

public struct ListeningRecapShowRank: Equatable, Identifiable, Sendable {
    public var id: String { showKey }
    public let showKey: String
    public let showName: String
    public let episodeCount: Int
    public let totalPlays: Int
    public let estimatedSeconds: TimeInterval
    public let shareFraction: Double

    public init(
        showKey: String,
        showName: String,
        episodeCount: Int,
        totalPlays: Int,
        estimatedSeconds: TimeInterval,
        shareFraction: Double
    ) {
        self.showKey = showKey
        self.showName = showName
        self.episodeCount = episodeCount
        self.totalPlays = totalPlays
        self.estimatedSeconds = estimatedSeconds
        self.shareFraction = shareFraction
    }
}

public struct ListeningRecapHighlight: Equatable, Identifiable, Sendable {
    public var id: UUID { trackID }
    public let trackID: UUID
    public let title: String
    public let showName: String?
    public let rating: Int?
    public let bookmarkCount: Int
    public let playCount: Int

    public init(
        trackID: UUID,
        title: String,
        showName: String?,
        rating: Int?,
        bookmarkCount: Int,
        playCount: Int
    ) {
        self.trackID = trackID
        self.title = title
        self.showName = showName
        self.rating = rating
        self.bookmarkCount = bookmarkCount
        self.playCount = playCount
    }
}

public struct ListeningRecapReport: Equatable, Sendable {
    public let period: ListeningRecapPeriod
    public let uniqueEpisodesCount: Int
    public let completedEpisodesCount: Int
    public let totalPlays: Int
    public let estimatedListeningSeconds: TimeInterval
    public let averageEpisodeSeconds: TimeInterval
    public let completionRate: Double
    public let activeDayCount: Int
    public let busiestWeekdayName: String?
    public let preferredTimeOfDay: ListeningRecapTimeOfDay?
    public let topShows: [ListeningRecapShowRank]
    public let highlights: [ListeningRecapHighlight]

    public init(
        period: ListeningRecapPeriod,
        uniqueEpisodesCount: Int,
        completedEpisodesCount: Int,
        totalPlays: Int,
        estimatedListeningSeconds: TimeInterval,
        averageEpisodeSeconds: TimeInterval,
        completionRate: Double,
        activeDayCount: Int,
        busiestWeekdayName: String?,
        preferredTimeOfDay: ListeningRecapTimeOfDay?,
        topShows: [ListeningRecapShowRank],
        highlights: [ListeningRecapHighlight]
    ) {
        self.period = period
        self.uniqueEpisodesCount = uniqueEpisodesCount
        self.completedEpisodesCount = completedEpisodesCount
        self.totalPlays = totalPlays
        self.estimatedListeningSeconds = estimatedListeningSeconds
        self.averageEpisodeSeconds = averageEpisodeSeconds
        self.completionRate = completionRate
        self.activeDayCount = activeDayCount
        self.busiestWeekdayName = busiestWeekdayName
        self.preferredTimeOfDay = preferredTimeOfDay
        self.topShows = topShows
        self.highlights = highlights
    }

    public static let empty = ListeningRecapReport(
        period: .last30Days,
        uniqueEpisodesCount: 0,
        completedEpisodesCount: 0,
        totalPlays: 0,
        estimatedListeningSeconds: 0,
        averageEpisodeSeconds: 0,
        completionRate: 0,
        activeDayCount: 0,
        busiestWeekdayName: nil,
        preferredTimeOfDay: nil,
        topShows: [],
        highlights: []
    )
}

public enum ListeningRecapBuilder {
    public static let minimumTopShowLimit = 1
    public static let maximumTopShowLimit = 20
    public static let topShowLimitChoices = [3, 5, 10, 20]

    public static func clampedTopShowLimit(_ value: Int) -> Int {
        min(max(minimumTopShowLimit, value), maximumTopShowLimit)
    }

    public static func includes(
        date: Date,
        in period: ListeningRecapPeriod,
        now: Date,
        calendar: Calendar = .current
    ) -> Bool {
        switch period {
        case .allTime:
            return true
        case .last7Days:
            guard let start = calendar.date(byAdding: .day, value: -7, to: now) else { return true }
            return date >= start && date <= now
        case .last30Days:
            guard let start = calendar.date(byAdding: .day, value: -30, to: now) else { return true }
            return date >= start && date <= now
        case .thisMonth:
            let nowComponents = calendar.dateComponents([.year, .month], from: now)
            let dateComponents = calendar.dateComponents([.year, .month], from: date)
            return nowComponents.year == dateComponents.year && nowComponents.month == dateComponents.month && date <= now
        }
    }

    public static func build(
        inputs: [ListeningRecapTrackInput],
        preferences: ListeningRecapPreferences,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> ListeningRecapReport {
        let filtered = inputs.filter {
            includes(date: $0.lastPlayedAt, in: preferences.period, now: now, calendar: calendar)
        }
        guard !filtered.isEmpty else {
            return ListeningRecapReport(
                period: preferences.period,
                uniqueEpisodesCount: 0,
                completedEpisodesCount: 0,
                totalPlays: 0,
                estimatedListeningSeconds: 0,
                averageEpisodeSeconds: 0,
                completionRate: 0,
                activeDayCount: 0,
                busiestWeekdayName: nil,
                preferredTimeOfDay: nil,
                topShows: [],
                highlights: []
            )
        }

        let uniqueEpisodesCount = filtered.count
        let completedEpisodesCount = filtered.filter { $0.status == .played }.count
        let totalPlays = filtered.reduce(0) { $0 + $1.playCount }
        let estimatedListeningSeconds = filtered.reduce(0.0) { $0 + ($1.duration * Double($1.playCount)) }
        let averageEpisodeSeconds = filtered.reduce(0.0) { $0 + $1.duration } / Double(uniqueEpisodesCount)
        let completionRate = Double(completedEpisodesCount) / Double(uniqueEpisodesCount)

        var activeDays = Set<Date>()
        var weekdayPlays: [Int: Int] = [:]
        var timeOfDayPlays: [ListeningRecapTimeOfDay: Int] = [:]

        for item in filtered {
            activeDays.insert(calendar.startOfDay(for: item.lastPlayedAt))
            let weekday = calendar.component(.weekday, from: item.lastPlayedAt)
            weekdayPlays[weekday, default: 0] += item.playCount
            let hour = calendar.component(.hour, from: item.lastPlayedAt)
            let bucket = ListeningRecapTimeOfDay.bucket(forHour: hour)
            timeOfDayPlays[bucket, default: 0] += item.playCount
        }

        let busiestWeekdayName: String? = weekdayPlays.max { lhs, rhs in
            if lhs.value != rhs.value { return lhs.value < rhs.value }
            return lhs.key > rhs.key
        }.flatMap { pair in
            let symbols = calendar.weekdaySymbols
            let index = pair.key - 1
            guard symbols.indices.contains(index) else { return nil }
            return symbols[index]
        }

        let preferredTimeOfDay: ListeningRecapTimeOfDay? = timeOfDayPlays.max { lhs, rhs in
            if lhs.value != rhs.value { return lhs.value < rhs.value }
            return lhs.key.rawValue > rhs.key.rawValue
        }?.key

        var showTotals: [String: (name: String, episodes: Int, plays: Int, seconds: TimeInterval)] = [:]
        for item in filtered {
            guard let key = item.showKey, !key.isEmpty else { continue }
            let rawName = item.showName?.trimmingCharacters(in: .whitespacesAndNewlines)
            let displayName = (rawName?.isEmpty == false) ? rawName! : key
            let addedSeconds = item.duration * Double(item.playCount)
            if var existing = showTotals[key] {
                existing.episodes += 1
                existing.plays += item.playCount
                existing.seconds += addedSeconds
                showTotals[key] = existing
            } else {
                showTotals[key] = (displayName, 1, item.playCount, addedSeconds)
            }
        }

        let totalShowSeconds = showTotals.values.reduce(0.0) { $0 + $1.seconds }
        let rankedShows = showTotals.map { key, value -> ListeningRecapShowRank in
            let share = totalShowSeconds > 0 ? (value.seconds / totalShowSeconds) : 0
            return ListeningRecapShowRank(
                showKey: key,
                showName: value.name,
                episodeCount: value.episodes,
                totalPlays: value.plays,
                estimatedSeconds: value.seconds,
                shareFraction: share
            )
        }.sorted { lhs, rhs in
            if lhs.estimatedSeconds != rhs.estimatedSeconds {
                return lhs.estimatedSeconds > rhs.estimatedSeconds
            }
            if lhs.totalPlays != rhs.totalPlays {
                return lhs.totalPlays > rhs.totalPlays
            }
            return lhs.showName.localizedCaseInsensitiveCompare(rhs.showName) == .orderedAscending
        }

        let topShows = Array(rankedShows.prefix(clampedTopShowLimit(preferences.topShowLimit)))

        let highlights = filtered
            .filter { ($0.rating ?? 0) >= 4 || $0.bookmarkCount > 0 || $0.playCount >= 2 }
            .sorted { lhs, rhs in
                let lhsScore = (lhs.rating ?? 0) * 10 + lhs.bookmarkCount * 3 + lhs.playCount
                let rhsScore = (rhs.rating ?? 0) * 10 + rhs.bookmarkCount * 3 + rhs.playCount
                if lhsScore != rhsScore {
                    return lhsScore > rhsScore
                }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
            .prefix(5)
            .map { item in
                ListeningRecapHighlight(
                    trackID: item.trackID,
                    title: item.title,
                    showName: item.showName,
                    rating: item.rating,
                    bookmarkCount: item.bookmarkCount,
                    playCount: item.playCount
                )
            }

        return ListeningRecapReport(
            period: preferences.period,
            uniqueEpisodesCount: uniqueEpisodesCount,
            completedEpisodesCount: completedEpisodesCount,
            totalPlays: totalPlays,
            estimatedListeningSeconds: estimatedListeningSeconds,
            averageEpisodeSeconds: averageEpisodeSeconds,
            completionRate: completionRate,
            activeDayCount: activeDays.count,
            busiestWeekdayName: busiestWeekdayName,
            preferredTimeOfDay: preferredTimeOfDay,
            topShows: topShows,
            highlights: Array(highlights)
        )
    }

    public static func formatDuration(_ seconds: TimeInterval) -> String {
        let totalMinutes = Int(max(0, seconds) / 60)
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 && minutes > 0 {
            return "\(hours)h \(minutes)m"
        }
        if hours > 0 {
            return "\(hours)h"
        }
        return "\(minutes)m"
    }

    public static func summaryText(report: ListeningRecapReport) -> String {
        guard report.uniqueEpisodesCount > 0 else {
            return "No listening activity in \(report.period.title.lowercased())"
        }
        let word = report.uniqueEpisodesCount == 1 ? "episode" : "episodes"
        let percent = Int((report.completionRate * 100).rounded())
        return "\(report.uniqueEpisodesCount) \(word) · \(formatDuration(report.estimatedListeningSeconds)) · \(percent)% completed"
    }

    public static func exportMarkdown(
        report: ListeningRecapReport,
        includeHighlights: Bool
    ) -> String {
        var lines: [String] = []
        lines.append("# Listening Recap (\(report.period.title))")
        guard report.uniqueEpisodesCount > 0 else {
            lines.append("")
            lines.append("No listening activity recorded for this period.")
            return lines.joined(separator: "\n")
        }
        let percent = Int((report.completionRate * 100).rounded())
        lines.append("")
        lines.append("- Episodes played: \(report.uniqueEpisodesCount) (\(report.totalPlays) total plays)")
        lines.append("- Estimated time: \(formatDuration(report.estimatedListeningSeconds)) (avg \(formatDuration(report.averageEpisodeSeconds))/episode)")
        lines.append("- Completed: \(report.completedEpisodesCount)/\(report.uniqueEpisodesCount) (\(percent)%)")
        lines.append("- Active days: \(report.activeDayCount)")
        if let day = report.busiestWeekdayName {
            lines.append("- Busiest day: \(day)")
        }
        if let tod = report.preferredTimeOfDay {
            lines.append("- Preferred time: \(tod.title)")
        }
        if !report.topShows.isEmpty {
            lines.append("")
            lines.append("## Top Shows")
            for (index, show) in report.topShows.enumerated() {
                let share = Int((show.shareFraction * 100).rounded())
                lines.append("\(index + 1). \(show.showName) — \(formatDuration(show.estimatedSeconds)) (\(show.episodeCount) ep, \(share)%)")
            }
        }
        if includeHighlights && !report.highlights.isEmpty {
            lines.append("")
            lines.append("## Highlights")
            for highlight in report.highlights {
                var details: [String] = []
                if let show = highlight.showName { details.append(show) }
                if let rating = highlight.rating { details.append("\(rating)/5") }
                if highlight.bookmarkCount > 0 { details.append("\(highlight.bookmarkCount) bookmarks") }
                if highlight.playCount >= 2 { details.append("\(highlight.playCount) plays") }
                let suffix = details.isEmpty ? "" : " (\(details.joined(separator: ", ")))"
                lines.append("- \(highlight.title)\(suffix)")
            }
        }
        return lines.joined(separator: "\n")
    }
}
