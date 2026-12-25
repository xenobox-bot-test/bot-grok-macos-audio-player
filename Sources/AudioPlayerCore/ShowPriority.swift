import Foundation

public enum ShowPriorityTier: String, Codable, CaseIterable, Identifiable, Sendable, Comparable {
    case high
    case normal
    case low

    public var id: String { rawValue }

    public var rank: Int {
        switch self {
        case .high: return 0
        case .normal: return 1
        case .low: return 2
        }
    }

    public static func < (lhs: ShowPriorityTier, rhs: ShowPriorityTier) -> Bool {
        lhs.rank < rhs.rank
    }

    public var title: String {
        switch self {
        case .high: return "Must Listen"
        case .normal: return "Regular"
        case .low: return "When Free"
        }
    }
}

public enum ShowPriorityEpisodeOrder: String, Codable, CaseIterable, Identifiable, Sendable {
    case oldestFirst
    case newestFirst

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .oldestFirst: return "Oldest First"
        case .newestFirst: return "Newest First"
        }
    }
}

public enum ShowPriorityDurationBudget: String, Codable, CaseIterable, Identifiable, Sendable {
    case unlimited
    case thirtyMinutes
    case oneHour
    case twoHours
    case threeHours

    public var id: String { rawValue }

    public var seconds: TimeInterval? {
        switch self {
        case .unlimited: return nil
        case .thirtyMinutes: return 1800
        case .oneHour: return 3600
        case .twoHours: return 7200
        case .threeHours: return 10800
        }
    }

    public var title: String {
        switch self {
        case .unlimited: return "No Limit"
        case .thirtyMinutes: return "30 min"
        case .oneHour: return "1 hour"
        case .twoHours: return "2 hours"
        case .threeHours: return "3 hours"
        }
    }
}

public enum ShowPriorityTierFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case high
    case normal
    case low

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All"
        case .high: return "Must Listen"
        case .normal: return "Regular"
        case .low: return "When Free"
        }
    }
}

public struct ShowPriorityRule: Codable, Equatable, Identifiable, Sendable {
    public var id: String { showKey }
    public let showKey: String
    public var showName: String
    public var tier: ShowPriorityTier
    public var maxEpisodes: Int
    public var order: ShowPriorityEpisodeOrder

    public init(
        showKey: String,
        showName: String,
        tier: ShowPriorityTier = .normal,
        maxEpisodes: Int = 0,
        order: ShowPriorityEpisodeOrder = .oldestFirst
    ) {
        self.showKey = showKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedName = showName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.showName = trimmedName.isEmpty ? self.showKey : trimmedName
        self.tier = tier
        self.maxEpisodes = ShowPriorityLog.clampedMaxEpisodes(maxEpisodes)
        self.order = order
    }

    private enum CodingKeys: String, CodingKey {
        case showKey
        case showName
        case tier
        case maxEpisodes
        case order
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawKey = (try container.decode(String.self, forKey: .showKey)).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawKey.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .showKey, in: container, debugDescription: "Empty showKey")
        }
        showKey = rawKey
        let rawName = ((try? container.decodeIfPresent(String.self, forKey: .showName)) ?? nil)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        showName = rawName.isEmpty ? rawKey : rawName
        tier = ((try? container.decodeIfPresent(ShowPriorityTier.self, forKey: .tier)) ?? nil) ?? .normal
        let rawMax = ((try? container.decodeIfPresent(Int.self, forKey: .maxEpisodes)) ?? nil) ?? 0
        maxEpisodes = ShowPriorityLog.clampedMaxEpisodes(rawMax)
        order = ((try? container.decodeIfPresent(ShowPriorityEpisodeOrder.self, forKey: .order)) ?? nil) ?? .oldestFirst
    }
}

private struct SkippedShowPriorityRuleEntry: Decodable {
    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue; self.intValue = nil }
        init?(intValue: Int) { self.intValue = intValue; self.stringValue = String(intValue) }
    }

    init(from decoder: Decoder) throws {
        if var unkeyed = try? decoder.unkeyedContainer() {
            while !unkeyed.isAtEnd {
                _ = try unkeyed.decode(SkippedShowPriorityRuleEntry.self)
            }
            return
        }
        if let keyed = try? decoder.container(keyedBy: AnyKey.self) {
            for key in keyed.allKeys {
                _ = try keyed.decode(SkippedShowPriorityRuleEntry.self, forKey: key)
            }
            return
        }
        _ = try decoder.singleValueContainer()
    }
}

public struct ShowPrioritySettings: Codable, Equatable, Sendable {
    public var rules: [ShowPriorityRule]
    public var durationBudget: ShowPriorityDurationBudget
    public var preferInProgressFirst: Bool

    public static let empty = ShowPrioritySettings()

    public init(
        rules: [ShowPriorityRule] = [],
        durationBudget: ShowPriorityDurationBudget = .unlimited,
        preferInProgressFirst: Bool = true
    ) {
        self.rules = ShowPriorityLog.normalized(rules)
        self.durationBudget = durationBudget
        self.preferInProgressFirst = preferInProgressFirst
    }

    private enum CodingKeys: String, CodingKey {
        case rules
        case durationBudget
        case preferInProgressFirst
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        var decodedRules: [ShowPriorityRule] = []
        if var array = try? container.nestedUnkeyedContainer(forKey: .rules) {
            while !array.isAtEnd {
                if let rule = try? array.decode(ShowPriorityRule.self) {
                    decodedRules.append(rule)
                } else if (try? array.decode(SkippedShowPriorityRuleEntry.self)) == nil {
                    break
                }
            }
        }
        rules = ShowPriorityLog.normalized(decodedRules)
        durationBudget = ((try? container.decodeIfPresent(ShowPriorityDurationBudget.self, forKey: .durationBudget)) ?? nil) ?? .unlimited
        preferInProgressFirst = ((try? container.decodeIfPresent(Bool.self, forKey: .preferInProgressFirst)) ?? nil) ?? true
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(ShowPriorityLog.normalized(rules), forKey: .rules)
        try container.encode(durationBudget, forKey: .durationBudget)
        try container.encode(preferInProgressFirst, forKey: .preferInProgressFirst)
    }
}

public struct ShowPriorityEpisodeInput: Equatable, Sendable {
    public let trackID: UUID
    public let title: String
    public let showKey: String?
    public let showName: String?
    public let duration: TimeInterval
    public let resumePosition: TimeInterval
    public let status: ListeningStatus
    public let libraryIndex: Int

    public init(
        trackID: UUID,
        title: String,
        showKey: String?,
        showName: String?,
        duration: TimeInterval,
        resumePosition: TimeInterval = 0,
        status: ListeningStatus = .unplayed,
        libraryIndex: Int
    ) {
        self.trackID = trackID
        self.title = title
        self.showKey = showKey
        self.showName = showName
        self.duration = max(0, duration)
        self.resumePosition = max(0, resumePosition)
        self.status = status
        self.libraryIndex = libraryIndex
    }

    public var remainingSeconds: TimeInterval {
        guard status != .played else { return 0 }
        return max(0, duration - min(duration, resumePosition))
    }
}

public struct ShowPriorityRow: Equatable, Identifiable, Sendable {
    public var id: String { showKey }
    public let showKey: String
    public let showName: String
    public let tier: ShowPriorityTier
    public let maxEpisodes: Int
    public let order: ShowPriorityEpisodeOrder
    public let unplayedCount: Int
    public let inProgressCount: Int
    public let remainingSeconds: TimeInterval
    public let hasCustomRule: Bool
    public let isMissingFromLibrary: Bool

    public init(
        showKey: String,
        showName: String,
        tier: ShowPriorityTier,
        maxEpisodes: Int,
        order: ShowPriorityEpisodeOrder,
        unplayedCount: Int,
        inProgressCount: Int,
        remainingSeconds: TimeInterval,
        hasCustomRule: Bool,
        isMissingFromLibrary: Bool
    ) {
        self.showKey = showKey
        self.showName = showName
        self.tier = tier
        self.maxEpisodes = maxEpisodes
        self.order = order
        self.unplayedCount = unplayedCount
        self.inProgressCount = inProgressCount
        self.remainingSeconds = remainingSeconds
        self.hasCustomRule = hasCustomRule
        self.isMissingFromLibrary = isMissingFromLibrary
    }
}

public struct ShowPriorityPlannedEpisode: Equatable, Identifiable, Sendable {
    public var id: UUID { trackID }
    public let trackID: UUID
    public let title: String
    public let showKey: String
    public let showName: String
    public let tier: ShowPriorityTier
    public let remainingSeconds: TimeInterval
    public let status: ListeningStatus

    public init(
        trackID: UUID,
        title: String,
        showKey: String,
        showName: String,
        tier: ShowPriorityTier,
        remainingSeconds: TimeInterval,
        status: ListeningStatus
    ) {
        self.trackID = trackID
        self.title = title
        self.showKey = showKey
        self.showName = showName
        self.tier = tier
        self.remainingSeconds = remainingSeconds
        self.status = status
    }
}

public struct ShowPriorityQueuePlan: Equatable, Sendable {
    public let episodes: [ShowPriorityPlannedEpisode]
    public let totalRemainingSeconds: TimeInterval
    public let countsByTier: [ShowPriorityTier: Int]
    public let skippedByBudgetCount: Int

    public init(
        episodes: [ShowPriorityPlannedEpisode],
        totalRemainingSeconds: TimeInterval,
        countsByTier: [ShowPriorityTier: Int],
        skippedByBudgetCount: Int
    ) {
        self.episodes = episodes
        self.totalRemainingSeconds = totalRemainingSeconds
        self.countsByTier = countsByTier
        self.skippedByBudgetCount = skippedByBudgetCount
    }

    public static let empty = ShowPriorityQueuePlan(
        episodes: [],
        totalRemainingSeconds: 0,
        countsByTier: [:],
        skippedByBudgetCount: 0
    )
}

public enum ShowPriorityLog {
    public static let maximumEpisodesPerShow = 20
    public static let episodeCapChoices = [0, 1, 2, 3, 5, 10]

    public static func clampedMaxEpisodes(_ value: Int) -> Int {
        min(max(0, value), maximumEpisodesPerShow)
    }

    public static func isDefaultRule(_ rule: ShowPriorityRule) -> Bool {
        rule.tier == .normal && rule.maxEpisodes == 0 && rule.order == .oldestFirst
    }

    public static func normalized(_ rules: [ShowPriorityRule]) -> [ShowPriorityRule] {
        var seen = Set<String>()
        var result: [ShowPriorityRule] = []
        for rule in rules {
            let key = rule.showKey.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, seen.insert(key).inserted else { continue }
            result.append(ShowPriorityRule(
                showKey: key,
                showName: rule.showName,
                tier: rule.tier,
                maxEpisodes: rule.maxEpisodes,
                order: rule.order
            ))
        }
        return result
    }

    public static func rule(for showKey: String, in settings: ShowPrioritySettings) -> ShowPriorityRule? {
        settings.rules.first { $0.showKey == showKey }
    }

    public static func upserting(_ rule: ShowPriorityRule, in rules: [ShowPriorityRule]) -> [ShowPriorityRule] {
        let cleaned = ShowPriorityRule(
            showKey: rule.showKey,
            showName: rule.showName,
            tier: rule.tier,
            maxEpisodes: rule.maxEpisodes,
            order: rule.order
        )
        guard !cleaned.showKey.isEmpty else { return normalized(rules) }
        var filtered = rules.filter { $0.showKey != cleaned.showKey }
        if !isDefaultRule(cleaned) {
            filtered.append(cleaned)
        }
        return normalized(filtered)
    }

    public static func removing(_ showKey: String, in rules: [ShowPriorityRule]) -> [ShowPriorityRule] {
        normalized(rules.filter { $0.showKey != showKey })
    }

    public static func rows(
        settings: ShowPrioritySettings,
        episodes: [ShowPriorityEpisodeInput]
    ) -> [ShowPriorityRow] {
        var grouped: [String: (name: String, episodes: [ShowPriorityEpisodeInput])] = [:]
        for episode in episodes {
            guard let key = episode.showKey, !key.isEmpty else { continue }
            let name = episode.showName?.trimmingCharacters(in: .whitespacesAndNewlines)
            let displayName = (name?.isEmpty == false) ? name! : key
            if var existing = grouped[key] {
                existing.episodes.append(episode)
                grouped[key] = existing
            } else {
                grouped[key] = (displayName, [episode])
            }
        }

        let rulesByKey = Dictionary(uniqueKeysWithValues: normalized(settings.rules).map { ($0.showKey, $0) })
        let allKeys = Set(grouped.keys).union(rulesByKey.keys)
        var result: [ShowPriorityRow] = []

        for key in allKeys {
            let group = grouped[key]
            let rule = rulesByKey[key]
            let showName = group?.name ?? rule?.showName ?? key
            let eps = group?.episodes ?? []
            let unplayed = eps.filter { $0.status == .unplayed }.count
            let inProgress = eps.filter { $0.status == .inProgress }.count
            let remaining = eps.filter { $0.status != .played }.reduce(0) { $0 + $1.remainingSeconds }
            result.append(ShowPriorityRow(
                showKey: key,
                showName: showName,
                tier: rule?.tier ?? .normal,
                maxEpisodes: rule?.maxEpisodes ?? 0,
                order: rule?.order ?? .oldestFirst,
                unplayedCount: unplayed,
                inProgressCount: inProgress,
                remainingSeconds: remaining,
                hasCustomRule: rule != nil,
                isMissingFromLibrary: group == nil
            ))
        }

        return result.sorted { lhs, rhs in
            if lhs.tier != rhs.tier {
                return lhs.tier < rhs.tier
            }
            let cmp = lhs.showName.localizedCaseInsensitiveCompare(rhs.showName)
            if cmp != .orderedSame {
                return cmp == .orderedAscending
            }
            return lhs.showKey < rhs.showKey
        }
    }

    public static func matching(
        _ rows: [ShowPriorityRow],
        filter: ShowPriorityTierFilter,
        search: String
    ) -> [ShowPriorityRow] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return rows.filter { row in
            switch filter {
            case .all:
                break
            case .high:
                guard row.tier == .high else { return false }
            case .normal:
                guard row.tier == .normal else { return false }
            case .low:
                guard row.tier == .low else { return false }
            }
            guard !query.isEmpty else { return true }
            return row.showName.localizedCaseInsensitiveContains(query)
        }
    }

    public static func buildQueuePlan(
        settings: ShowPrioritySettings,
        episodes: [ShowPriorityEpisodeInput]
    ) -> ShowPriorityQueuePlan {
        var grouped: [String: (name: String, episodes: [ShowPriorityEpisodeInput])] = [:]
        for episode in episodes {
            guard episode.status != .played, let key = episode.showKey, !key.isEmpty else { continue }
            let rawName = episode.showName?.trimmingCharacters(in: .whitespacesAndNewlines)
            let displayName = (rawName?.isEmpty == false) ? rawName! : key
            if var existing = grouped[key] {
                existing.episodes.append(episode)
                grouped[key] = existing
            } else {
                grouped[key] = (displayName, [episode])
            }
        }

        let rulesByKey = Dictionary(uniqueKeysWithValues: normalized(settings.rules).map { ($0.showKey, $0) })
        let sortedKeys = grouped.keys.sorted { lhsKey, rhsKey in
            let lhsTier = rulesByKey[lhsKey]?.tier ?? .normal
            let rhsTier = rulesByKey[rhsKey]?.tier ?? .normal
            if lhsTier != rhsTier {
                return lhsTier < rhsTier
            }
            let lhsName = grouped[lhsKey]?.name ?? lhsKey
            let rhsName = grouped[rhsKey]?.name ?? rhsKey
            let cmp = lhsName.localizedCaseInsensitiveCompare(rhsName)
            if cmp != .orderedSame {
                return cmp == .orderedAscending
            }
            return lhsKey < rhsKey
        }

        let budget = settings.durationBudget.seconds
        var usedSeconds: TimeInterval = 0
        var planned: [ShowPriorityPlannedEpisode] = []
        var countsByTier: [ShowPriorityTier: Int] = [:]
        var skippedByBudgetCount = 0

        for key in sortedKeys {
            guard let group = grouped[key] else { continue }
            let rule = rulesByKey[key]
            let tier = rule?.tier ?? .normal
            let order = rule?.order ?? .oldestFirst
            let maxEpisodes = rule?.maxEpisodes ?? 0

            let orderedEpisodes = group.episodes.sorted { lhs, rhs in
                if settings.preferInProgressFirst && lhs.status != rhs.status {
                    return lhs.status == .inProgress
                }
                switch order {
                case .oldestFirst:
                    return lhs.libraryIndex < rhs.libraryIndex
                case .newestFirst:
                    return lhs.libraryIndex > rhs.libraryIndex
                }
            }

            let capped = maxEpisodes > 0 ? Array(orderedEpisodes.prefix(maxEpisodes)) : orderedEpisodes
            for ep in capped {
                if let budget {
                    if usedSeconds + ep.remainingSeconds > budget {
                        skippedByBudgetCount += 1
                        continue
                    }
                }
                usedSeconds += ep.remainingSeconds
                planned.append(ShowPriorityPlannedEpisode(
                    trackID: ep.trackID,
                    title: ep.title,
                    showKey: key,
                    showName: group.name,
                    tier: tier,
                    remainingSeconds: ep.remainingSeconds,
                    status: ep.status
                ))
                countsByTier[tier, default: 0] += 1
            }
        }

        return ShowPriorityQueuePlan(
            episodes: planned,
            totalRemainingSeconds: usedSeconds,
            countsByTier: countsByTier,
            skippedByBudgetCount: skippedByBudgetCount
        )
    }

    public static func capTitle(_ cap: Int) -> String {
        switch cap {
        case ...0: return "All"
        case 1: return "1 ep"
        default: return "\(cap) eps"
        }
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

    public static func rowDetailText(for row: ShowPriorityRow) -> String {
        if row.isMissingFromLibrary {
            return "Not currently in library"
        }
        let unfinished = row.unplayedCount + row.inProgressCount
        if unfinished == 0 {
            return "Caught up"
        }
        let word = unfinished == 1 ? "episode" : "episodes"
        var text = "\(unfinished) unfinished \(word) · \(formatDuration(row.remainingSeconds))"
        if row.inProgressCount > 0 {
            text += " (\(row.inProgressCount) in progress)"
        }
        return text
    }

    public static func summaryText(plan: ShowPriorityQueuePlan) -> String {
        guard !plan.episodes.isEmpty else {
            return "No unfinished episodes match the priority queue"
        }
        let count = plan.episodes.count
        let word = count == 1 ? "episode" : "episodes"
        var parts = ["\(count) \(word) · \(formatDuration(plan.totalRemainingSeconds))"]
        let high = plan.countsByTier[.high, default: 0]
        let normal = plan.countsByTier[.normal, default: 0]
        let low = plan.countsByTier[.low, default: 0]
        var tierParts: [String] = []
        if high > 0 { tierParts.append("\(high) must-listen") }
        if normal > 0 { tierParts.append("\(normal) regular") }
        if low > 0 { tierParts.append("\(low) when-free") }
        if !tierParts.isEmpty {
            parts.append(tierParts.joined(separator: ", "))
        }
        if plan.skippedByBudgetCount > 0 {
            parts.append("\(plan.skippedByBudgetCount) trimmed by budget")
        }
        return parts.joined(separator: " — ")
    }
}
