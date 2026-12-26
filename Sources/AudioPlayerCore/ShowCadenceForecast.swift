import Foundation

public enum ShowReleaseCadence: String, Codable, CaseIterable, Equatable, Hashable, Sendable, Identifiable {
    case daily
    case multiWeekly
    case weekly
    case biweekly
    case monthly
    case irregular
    case hiatus

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .daily: return "Daily"
        case .multiWeekly: return "Multi-Weekly"
        case .weekly: return "Weekly"
        case .biweekly: return "Bi-Weekly"
        case .monthly: return "Monthly"
        case .irregular: return "Irregular"
        case .hiatus: return "On Hiatus"
        }
    }

    public var expectedIntervalDays: Double {
        switch self {
        case .daily: return 1.5
        case .multiWeekly: return 3.5
        case .weekly: return 7.0
        case .biweekly: return 14.0
        case .monthly: return 30.0
        case .irregular: return 45.0
        case .hiatus: return 0
        }
    }

    public var episodesPerWeek: Double {
        switch self {
        case .daily: return 5.0
        case .multiWeekly: return 2.5
        case .weekly: return 1.0
        case .biweekly: return 0.5
        case .monthly: return 0.25
        case .irregular: return 0.2
        case .hiatus: return 0
        }
    }
}

public enum ShowBacklogHealth: String, Codable, CaseIterable, Equatable, Hashable, Sendable, Identifiable {
    case growing
    case keepingUp
    case overdue
    case hiatus
    case caughtUp

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .growing: return "Growing Backlog"
        case .keepingUp: return "Keeping Up"
        case .overdue: return "Silent / Overdue"
        case .hiatus: return "On Hiatus"
        case .caughtUp: return "Caught Up"
        }
    }
}

public enum ShowCadenceFilter: String, Codable, CaseIterable, Equatable, Hashable, Sendable, Identifiable {
    case all
    case growing
    case overdue
    case keepingUp
    case hiatus

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All Shows"
        case .growing: return "Growing"
        case .overdue: return "Silent"
        case .keepingUp: return "Keeping Up"
        case .hiatus: return "Hiatus"
        }
    }
}

public enum ShowCadenceSortOrder: String, Codable, CaseIterable, Equatable, Hashable, Sendable, Identifiable {
    case netDriftDescending
    case unplayedDurationDescending
    case incomingWeeklyDescending
    case nameAscending

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .netDriftDescending: return "Fastest Growing"
        case .unplayedDurationDescending: return "Largest Backlog"
        case .incomingWeeklyDescending: return "Most Weekly Minutes"
        case .nameAscending: return "Name A-Z"
        }
    }
}

public struct ShowCadenceOverride: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var showKey: String
    public var showName: String
    public var cadenceOverride: ShowReleaseCadence?
    public var isOnHiatus: Bool

    public var id: String { showKey }

    public init(
        showKey: String,
        showName: String,
        cadenceOverride: ShowReleaseCadence? = nil,
        isOnHiatus: Bool = false
    ) {
        self.showKey = showKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleaned = showName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.showName = cleaned.isEmpty ? self.showKey : cleaned
        self.cadenceOverride = cadenceOverride
        self.isOnHiatus = isOnHiatus
    }

    private enum CodingKeys: String, CodingKey {
        case showKey
        case showName
        case cadenceOverride
        case isOnHiatus
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let showKey = try container.decode(String.self, forKey: .showKey)
        let showName = try container.decodeIfPresent(String.self, forKey: .showName) ?? showKey
        let cadenceOverride = try container.decodeIfPresent(ShowReleaseCadence.self, forKey: .cadenceOverride)
        let isOnHiatus = try container.decodeIfPresent(Bool.self, forKey: .isOnHiatus) ?? false
        self.init(
            showKey: showKey,
            showName: showName,
            cadenceOverride: cadenceOverride,
            isOnHiatus: isOnHiatus
        )
    }
}

public struct ShowCadencePreferences: Codable, Equatable, Sendable {
    public var lookbackWeeks: Int
    public var overdueMultiplier: Double
    public var sortOrder: ShowCadenceSortOrder
    public var overrides: [ShowCadenceOverride]

    public static let standard = ShowCadencePreferences()

    public init(
        lookbackWeeks: Int = 4,
        overdueMultiplier: Double = 2.0,
        sortOrder: ShowCadenceSortOrder = .netDriftDescending,
        overrides: [ShowCadenceOverride] = []
    ) {
        self.lookbackWeeks = ShowCadenceAnalyzer.clampedLookbackWeeks(lookbackWeeks)
        self.overdueMultiplier = ShowCadenceAnalyzer.clampedOverdueMultiplier(overdueMultiplier)
        self.sortOrder = sortOrder
        self.overrides = ShowCadenceAnalyzer.normalizedOverrides(overrides)
    }

    private enum CodingKeys: String, CodingKey {
        case lookbackWeeks
        case overdueMultiplier
        case sortOrder
        case overrides
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let lookbackWeeks = try container.decodeIfPresent(Int.self, forKey: .lookbackWeeks) ?? 4
        let overdueMultiplier = try container.decodeIfPresent(Double.self, forKey: .overdueMultiplier) ?? 2.0
        let sortOrder = try container.decodeIfPresent(ShowCadenceSortOrder.self, forKey: .sortOrder) ?? .netDriftDescending
        let overrides = try container.decodeIfPresent([ShowCadenceOverride].self, forKey: .overrides) ?? []
        self.init(
            lookbackWeeks: lookbackWeeks,
            overdueMultiplier: overdueMultiplier,
            sortOrder: sortOrder,
            overrides: overrides
        )
    }
}

public struct ShowCadenceTrackInput: Equatable, Sendable {
    public let trackID: UUID
    public let title: String
    public let showKey: String
    public let showName: String
    public let duration: TimeInterval
    public let playbackRate: Double
    public let status: ListeningStatus
    public let releaseDate: Date?
    public let lastPlayedAt: Date?
    public let libraryOrderIndex: Int
    public let isHidden: Bool

    public init(
        trackID: UUID,
        title: String,
        showKey: String,
        showName: String,
        duration: TimeInterval,
        playbackRate: Double = 1.0,
        status: ListeningStatus = .unplayed,
        releaseDate: Date? = nil,
        lastPlayedAt: Date? = nil,
        libraryOrderIndex: Int = 0,
        isHidden: Bool = false
    ) {
        self.trackID = trackID
        self.title = title
        self.showKey = showKey
        self.showName = showName
        self.duration = duration.isFinite ? max(0, duration) : 0
        self.playbackRate = (playbackRate.isFinite && playbackRate > 0.25) ? playbackRate : 1.0
        self.status = status
        self.releaseDate = releaseDate
        self.lastPlayedAt = lastPlayedAt
        self.libraryOrderIndex = libraryOrderIndex
        self.isHidden = isHidden
    }

    public var effectiveDuration: TimeInterval {
        duration / playbackRate
    }
}

public struct ShowCadenceEntry: Identifiable, Equatable, Sendable {
    public let showKey: String
    public let showName: String
    public let totalEpisodes: Int
    public let unplayedCount: Int
    public let unplayedEffectiveDuration: TimeInterval
    public let detectedCadence: ShowReleaseCadence
    public let effectiveCadence: ShowReleaseCadence
    public let medianIntervalDays: Double?
    public let daysSinceLatestEpisode: Int?
    public let incomingMinutesPerWeek: Double
    public let listenedMinutesPerWeek: Double
    public let netWeeklyDriftMinutes: Double
    public let projectedCatchUpDays: Int?
    public let health: ShowBacklogHealth
    public let isOnHiatus: Bool
    public let hasOverride: Bool
    public let oldestUnplayedTrackID: UUID?

    public var id: String { showKey }

    public init(
        showKey: String,
        showName: String,
        totalEpisodes: Int,
        unplayedCount: Int,
        unplayedEffectiveDuration: TimeInterval,
        detectedCadence: ShowReleaseCadence,
        effectiveCadence: ShowReleaseCadence,
        medianIntervalDays: Double?,
        daysSinceLatestEpisode: Int?,
        incomingMinutesPerWeek: Double,
        listenedMinutesPerWeek: Double,
        netWeeklyDriftMinutes: Double,
        projectedCatchUpDays: Int?,
        health: ShowBacklogHealth,
        isOnHiatus: Bool,
        hasOverride: Bool,
        oldestUnplayedTrackID: UUID?
    ) {
        self.showKey = showKey
        self.showName = showName
        self.totalEpisodes = max(0, totalEpisodes)
        self.unplayedCount = max(0, unplayedCount)
        self.unplayedEffectiveDuration = unplayedEffectiveDuration.isFinite ? max(0, unplayedEffectiveDuration) : 0
        self.detectedCadence = detectedCadence
        self.effectiveCadence = effectiveCadence
        self.medianIntervalDays = medianIntervalDays
        self.daysSinceLatestEpisode = daysSinceLatestEpisode
        self.incomingMinutesPerWeek = incomingMinutesPerWeek.isFinite ? max(0, incomingMinutesPerWeek) : 0
        self.listenedMinutesPerWeek = listenedMinutesPerWeek.isFinite ? max(0, listenedMinutesPerWeek) : 0
        self.netWeeklyDriftMinutes = netWeeklyDriftMinutes.isFinite ? netWeeklyDriftMinutes : 0
        self.projectedCatchUpDays = projectedCatchUpDays
        self.health = health
        self.isOnHiatus = isOnHiatus
        self.hasOverride = hasOverride
        self.oldestUnplayedTrackID = oldestUnplayedTrackID
    }
}

public struct ShowCadenceReport: Equatable, Sendable {
    public let evaluatedAt: Date
    public let entries: [ShowCadenceEntry]
    public let totalIncomingMinutesPerWeek: Double
    public let totalListenedMinutesPerWeek: Double
    public let totalUnplayedDuration: TimeInterval
    public let growingShowCount: Int
    public let overdueShowCount: Int

    public static let empty = ShowCadenceReport(
        evaluatedAt: Date(timeIntervalSince1970: 0),
        entries: [],
        totalIncomingMinutesPerWeek: 0,
        totalListenedMinutesPerWeek: 0,
        totalUnplayedDuration: 0,
        growingShowCount: 0,
        overdueShowCount: 0
    )

    public init(
        evaluatedAt: Date,
        entries: [ShowCadenceEntry],
        totalIncomingMinutesPerWeek: Double,
        totalListenedMinutesPerWeek: Double,
        totalUnplayedDuration: TimeInterval,
        growingShowCount: Int,
        overdueShowCount: Int
    ) {
        self.evaluatedAt = evaluatedAt
        self.entries = entries
        self.totalIncomingMinutesPerWeek = totalIncomingMinutesPerWeek.isFinite ? max(0, totalIncomingMinutesPerWeek) : 0
        self.totalListenedMinutesPerWeek = totalListenedMinutesPerWeek.isFinite ? max(0, totalListenedMinutesPerWeek) : 0
        self.totalUnplayedDuration = totalUnplayedDuration.isFinite ? max(0, totalUnplayedDuration) : 0
        self.growingShowCount = max(0, growingShowCount)
        self.overdueShowCount = max(0, overdueShowCount)
    }

    public var netWeeklyDriftMinutes: Double {
        totalIncomingMinutesPerWeek - totalListenedMinutesPerWeek
    }
}

public enum ShowCadenceAnalyzer {
    public static let minimumLookbackWeeks = 1
    public static let maximumLookbackWeeks = 12
    public static let minimumOverdueMultiplier = 1.5
    public static let maximumOverdueMultiplier = 4.0

    public static func clampedLookbackWeeks(_ value: Int) -> Int {
        min(maximumLookbackWeeks, max(minimumLookbackWeeks, value))
    }

    public static func clampedOverdueMultiplier(_ value: Double) -> Double {
        guard value.isFinite else { return 2.0 }
        return min(maximumOverdueMultiplier, max(minimumOverdueMultiplier, value))
    }

    public static func normalizedOverrides(_ overrides: [ShowCadenceOverride]) -> [ShowCadenceOverride] {
        var byKey: [String: ShowCadenceOverride] = [:]
        var order: [String] = []
        for item in overrides {
            let key = item.showKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty else { continue }
            if byKey[key] == nil {
                order.append(key)
            }
            byKey[key] = ShowCadenceOverride(
                showKey: key,
                showName: item.showName,
                cadenceOverride: item.cadenceOverride,
                isOnHiatus: item.isOnHiatus
            )
        }
        return order.compactMap { byKey[$0] }
    }

    public static func upsertOverride(_ override: ShowCadenceOverride, in preferences: ShowCadencePreferences) -> ShowCadencePreferences {
        var updated = preferences
        var items = preferences.overrides.filter { $0.showKey != override.showKey }
        items.append(override)
        updated.overrides = normalizedOverrides(items)
        return updated
    }

    public static func removeOverride(showKey: String, in preferences: ShowCadencePreferences) -> ShowCadencePreferences {
        var updated = preferences
        updated.overrides = preferences.overrides.filter { $0.showKey != showKey }
        return updated
    }

    public static func classifyCadence(medianIntervalDays: Double?) -> ShowReleaseCadence {
        guard let days = medianIntervalDays, days.isFinite, days >= 0 else {
            return .irregular
        }
        if days <= 1.8 { return .daily }
        if days <= 4.5 { return .multiWeekly }
        if days <= 10.0 { return .weekly }
        if days <= 20.0 { return .biweekly }
        if days <= 40.0 { return .monthly }
        return .irregular
    }

    public static func analyze(
        inputs: [ShowCadenceTrackInput],
        preferences: ShowCadencePreferences,
        now: Date = Date()
    ) -> ShowCadenceReport {
        let visible = inputs.filter { !$0.isHidden }
        let overrideByShow = Dictionary(uniqueKeysWithValues: preferences.overrides.map { ($0.showKey, $0) })

        var grouped: [String: [ShowCadenceTrackInput]] = [:]
        var showNames: [String: String] = [:]
        var showOrder: [String] = []

        for input in visible {
            if grouped[input.showKey] == nil {
                showOrder.append(input.showKey)
                showNames[input.showKey] = input.showName
            }
            grouped[input.showKey, default: []].append(input)
        }

        let lookbackWindow = TimeInterval(preferences.lookbackWeeks * 7 * 86_400)
        let lookbackStart = now.addingTimeInterval(-lookbackWindow)
        let weeksDouble = Double(preferences.lookbackWeeks)

        var entries: [ShowCadenceEntry] = []
        var totalIncoming = 0.0
        var totalListened = 0.0
        var totalUnplayedDuration: TimeInterval = 0
        var growingCount = 0
        var overdueCount = 0

        for showKey in showOrder {
            let items = grouped[showKey] ?? []
            let showName = showNames[showKey] ?? showKey
            let override = overrideByShow[showKey]

            let datedReleases = items.compactMap(\.releaseDate).sorted()
            let medianInterval = computeMedianIntervalDays(dates: datedReleases)
            let detected = classifyCadence(medianIntervalDays: medianInterval)

            let isOnHiatus = (override?.isOnHiatus ?? false) || (override?.cadenceOverride == .hiatus)
            let effective: ShowReleaseCadence
            if isOnHiatus {
                effective = .hiatus
            } else if let custom = override?.cadenceOverride {
                effective = custom
            } else {
                effective = detected
            }

            let daysSinceLatest: Int?
            if let latest = datedReleases.last {
                let elapsed = max(0, now.timeIntervalSince(latest))
                daysSinceLatest = Int(floor(elapsed / 86_400))
            } else {
                daysSinceLatest = nil
            }

            let averageEffectiveMinutes: Double
            if !items.isEmpty {
                let totalEffSeconds = items.reduce(0.0) { $0 + $1.effectiveDuration }
                averageEffectiveMinutes = (totalEffSeconds / Double(items.count)) / 60.0
            } else {
                averageEffectiveMinutes = 0
            }

            let incomingPerWeek = effective == .hiatus ? 0 : (averageEffectiveMinutes * effective.episodesPerWeek)

            let listenedSecondsInWindow = items.reduce(0.0) { partial, item in
                guard item.status == .played, let playedAt = item.lastPlayedAt, playedAt >= lookbackStart else {
                    return partial
                }
                return partial + item.effectiveDuration
            }
            let listenedPerWeek = (listenedSecondsInWindow / 60.0) / weeksDouble
            let netDrift = incomingPerWeek - listenedPerWeek

            let unplayedItems = items.filter { $0.status != .played }
            let unplayedDuration = unplayedItems.reduce(0.0) { $0 + $1.effectiveDuration }

            let oldestUnplayed = unplayedItems.min { lhs, rhs in
                if let lDate = lhs.releaseDate, let rDate = rhs.releaseDate, lDate != rDate {
                    return lDate < rDate
                }
                return lhs.libraryOrderIndex < rhs.libraryOrderIndex
            }

            let projectedCatchUpDays: Int?
            if unplayedDuration > 0 && netDrift < -0.5 {
                let unplayedMinutes = unplayedDuration / 60.0
                let weeksNeeded = unplayedMinutes / abs(netDrift)
                projectedCatchUpDays = max(1, Int(ceil(weeksNeeded * 7.0)))
            } else {
                projectedCatchUpDays = nil
            }

            let isOverdue: Bool
            if !isOnHiatus,
               effective.expectedIntervalDays > 0,
               let sinceLatest = daysSinceLatest {
                let threshold = Int(ceil(effective.expectedIntervalDays * preferences.overdueMultiplier))
                isOverdue = sinceLatest >= threshold
            } else {
                isOverdue = false
            }

            let health: ShowBacklogHealth
            if isOnHiatus {
                health = .hiatus
            } else if isOverdue {
                health = .overdue
            } else if unplayedItems.isEmpty {
                health = .caughtUp
            } else if netDrift > 1.0 {
                health = .growing
            } else {
                health = .keepingUp
            }

            if health == .growing { growingCount += 1 }
            if health == .overdue { overdueCount += 1 }
            totalIncoming += incomingPerWeek
            totalListened += listenedPerWeek
            totalUnplayedDuration += unplayedDuration

            entries.append(
                ShowCadenceEntry(
                    showKey: showKey,
                    showName: showName,
                    totalEpisodes: items.count,
                    unplayedCount: unplayedItems.count,
                    unplayedEffectiveDuration: unplayedDuration,
                    detectedCadence: detected,
                    effectiveCadence: effective,
                    medianIntervalDays: medianInterval,
                    daysSinceLatestEpisode: daysSinceLatest,
                    incomingMinutesPerWeek: incomingPerWeek,
                    listenedMinutesPerWeek: listenedPerWeek,
                    netWeeklyDriftMinutes: netDrift,
                    projectedCatchUpDays: projectedCatchUpDays,
                    health: health,
                    isOnHiatus: isOnHiatus,
                    hasOverride: override != nil,
                    oldestUnplayedTrackID: oldestUnplayed?.trackID
                )
            )
        }

        return ShowCadenceReport(
            evaluatedAt: now,
            entries: sortedEntries(entries, by: preferences.sortOrder),
            totalIncomingMinutesPerWeek: totalIncoming,
            totalListenedMinutesPerWeek: totalListened,
            totalUnplayedDuration: totalUnplayedDuration,
            growingShowCount: growingCount,
            overdueShowCount: overdueCount
        )
    }

    public static func filteredEntries(
        in report: ShowCadenceReport,
        filter: ShowCadenceFilter,
        searchText: String,
        sortOrder: ShowCadenceSortOrder
    ) -> [ShowCadenceEntry] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let matching = report.entries.filter { entry in
            switch filter {
            case .all:
                break
            case .growing:
                if entry.health != .growing { return false }
            case .overdue:
                if entry.health != .overdue { return false }
            case .keepingUp:
                if entry.health != .keepingUp && entry.health != .caughtUp { return false }
            case .hiatus:
                if entry.health != .hiatus { return false }
            }
            guard !query.isEmpty else { return true }
            return entry.showName.lowercased().contains(query)
                || entry.effectiveCadence.title.lowercased().contains(query)
        }
        return sortedEntries(matching, by: sortOrder)
    }

    public static func summaryText(report: ShowCadenceReport) -> String {
        if report.entries.isEmpty {
            return "No shows available for cadence forecast"
        }
        let incoming = Int(report.totalIncomingMinutesPerWeek.rounded())
        let listened = Int(report.totalListenedMinutesPerWeek.rounded())
        return "+\(incoming)m/wk incoming vs \(listened)m/wk listened — \(report.growingShowCount) growing, \(report.overdueShowCount) silent"
    }

    public static func exportMarkdown(
        report: ShowCadenceReport,
        preferences: ShowCadencePreferences
    ) -> String {
        var lines: [String] = [
            "# Show Cadence & Backlog Forecast",
            "",
            "- Lookback window: \(preferences.lookbackWeeks) week\(preferences.lookbackWeeks == 1 ? "" : "s")",
            "- Incoming per week: \(Int(report.totalIncomingMinutesPerWeek.rounded())) min",
            "- Listened per week: \(Int(report.totalListenedMinutesPerWeek.rounded())) min",
            "- Growing shows: \(report.growingShowCount), Silent/Overdue: \(report.overdueShowCount)",
            ""
        ]
        if !report.entries.isEmpty {
            lines.append("## Shows")
            for entry in report.entries {
                let drift = Int(entry.netWeeklyDriftMinutes.rounded())
                let driftPrefix = drift >= 0 ? "+\(drift)" : "\(drift)"
                let catchUp = entry.projectedCatchUpDays.map { ", catch up in ~\($0)d" } ?? ""
                lines.append("- \(entry.showName) [\(entry.effectiveCadence.title) / \(entry.health.title)]: \(entry.unplayedCount) unplayed, \(driftPrefix)m/wk\(catchUp)")
            }
        }
        return lines.joined(separator: "\n")
    }

    private static func computeMedianIntervalDays(dates: [Date]) -> Double? {
        guard dates.count >= 2 else { return nil }
        var gaps: [Double] = []
        for idx in 1..<dates.count {
            let gapDays = max(0, dates[idx].timeIntervalSince(dates[idx - 1]) / 86_400.0)
            if gapDays > 0 {
                gaps.append(gapDays)
            }
        }
        guard !gaps.isEmpty else { return nil }
        gaps.sort()
        let mid = gaps.count / 2
        if gaps.count % 2 == 1 {
            return gaps[mid]
        }
        return (gaps[mid - 1] + gaps[mid]) / 2.0
    }

    private static func sortedEntries(_ entries: [ShowCadenceEntry], by order: ShowCadenceSortOrder) -> [ShowCadenceEntry] {
        entries.sorted { lhs, rhs in
            switch order {
            case .netDriftDescending:
                if lhs.netWeeklyDriftMinutes != rhs.netWeeklyDriftMinutes {
                    return lhs.netWeeklyDriftMinutes > rhs.netWeeklyDriftMinutes
                }
            case .unplayedDurationDescending:
                if lhs.unplayedEffectiveDuration != rhs.unplayedEffectiveDuration {
                    return lhs.unplayedEffectiveDuration > rhs.unplayedEffectiveDuration
                }
            case .incomingWeeklyDescending:
                if lhs.incomingMinutesPerWeek != rhs.incomingMinutesPerWeek {
                    return lhs.incomingMinutesPerWeek > rhs.incomingMinutesPerWeek
                }
            case .nameAscending:
                break
            }
            return lhs.showName.localizedCaseInsensitiveCompare(rhs.showName) == .orderedAscending
        }
    }
}
