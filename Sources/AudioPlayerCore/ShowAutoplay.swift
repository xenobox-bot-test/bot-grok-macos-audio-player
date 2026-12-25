import Foundation

public enum ShowAutoplayOrder: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case series
    case oldestUnfinished
    case newestUnfinished

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .series: return "Next in Series"
        case .oldestUnfinished: return "Oldest Unplayed"
        case .newestUnfinished: return "Newest Unplayed"
        }
    }
}

public struct ShowAutoplayRule: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var showKey: String
    public var showName: String
    public var order: ShowAutoplayOrder
    public var enabledAt: Date

    public var id: String { showKey }

    public init(showKey: String, showName: String, order: ShowAutoplayOrder = .series, enabledAt: Date = Date()) {
        self.showKey = showKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.showName = showName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.order = order
        self.enabledAt = enabledAt
    }

    private enum CodingKeys: String, CodingKey {
        case showKey
        case showName
        case order
        case enabledAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let key = ((try? container.decodeIfPresent(String.self, forKey: .showKey)) ?? nil) ?? ""
        let name = ((try? container.decodeIfPresent(String.self, forKey: .showName)) ?? nil) ?? ""
        guard !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .showKey, in: container, debugDescription: "Invalid show autoplay rule")
        }
        let rawOrder = ((try? container.decodeIfPresent(String.self, forKey: .order)) ?? nil) ?? ""
        let enabledAt = ((try? container.decodeIfPresent(Date.self, forKey: .enabledAt)) ?? nil) ?? Date(timeIntervalSinceReferenceDate: 0)
        self.init(
            showKey: key,
            showName: name.isEmpty ? key : name,
            order: ShowAutoplayOrder(rawValue: rawOrder) ?? .series,
            enabledAt: enabledAt
        )
    }
}

private struct ShowAutoplaySkippedEntry: Decodable {}

public struct ShowAutoplaySettings: Codable, Equatable, Hashable, Sendable {
    public var rules: [ShowAutoplayRule]
    public var continuesAcrossFollowedShows: Bool

    public static let empty = ShowAutoplaySettings()

    public init(rules: [ShowAutoplayRule] = [], continuesAcrossFollowedShows: Bool = false) {
        self.rules = ShowAutoplayLog.normalized(rules)
        self.continuesAcrossFollowedShows = continuesAcrossFollowedShows
    }

    private enum CodingKeys: String, CodingKey {
        case rules
        case continuesAcrossFollowedShows
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        var rules: [ShowAutoplayRule] = []
        if var array = try? container.nestedUnkeyedContainer(forKey: .rules) {
            while !array.isAtEnd {
                if let rule = try? array.decode(ShowAutoplayRule.self) {
                    rules.append(rule)
                } else if (try? array.decode(ShowAutoplaySkippedEntry.self)) == nil {
                    break
                }
            }
        }
        let across = ((try? container.decodeIfPresent(Bool.self, forKey: .continuesAcrossFollowedShows)) ?? nil) ?? false
        self.init(rules: rules, continuesAcrossFollowedShows: across)
    }
}

public struct ShowAutoplayRow: Equatable, Hashable, Sendable, Identifiable {
    public var showKey: String
    public var showName: String
    public var isEnabled: Bool
    public var order: ShowAutoplayOrder
    public var isFollowed: Bool
    public var episodeCount: Int
    public var unfinishedCount: Int
    public var nextEpisodeTitle: String?

    public var id: String { showKey }

    public init(
        showKey: String,
        showName: String,
        isEnabled: Bool,
        order: ShowAutoplayOrder,
        isFollowed: Bool,
        episodeCount: Int,
        unfinishedCount: Int,
        nextEpisodeTitle: String?
    ) {
        self.showKey = showKey
        self.showName = showName
        self.isEnabled = isEnabled
        self.order = order
        self.isFollowed = isFollowed
        self.episodeCount = episodeCount
        self.unfinishedCount = unfinishedCount
        self.nextEpisodeTitle = nextEpisodeTitle
    }

    public var isMissingFromLibrary: Bool { episodeCount == 0 }
}

public enum ShowAutoplayOutcome: Equatable, Sendable {
    case play(trackID: UUID, title: String, showKey: String, showName: String, continuesAnotherShow: Bool)
    case showFinished(showName: String)
    case notEnabled
}

public enum ShowAutoplayLog {
    public static func normalized(_ rules: [ShowAutoplayRule]) -> [ShowAutoplayRule] {
        var seen = Set<String>()
        var result: [ShowAutoplayRule] = []
        for rule in rules where !rule.showKey.isEmpty && seen.insert(rule.showKey).inserted {
            result.append(rule)
        }
        return result
    }

    public static func rule(for showKey: String, in settings: ShowAutoplaySettings) -> ShowAutoplayRule? {
        settings.rules.first { $0.showKey == showKey }
    }

    public static func isEnabled(_ showKey: String, in settings: ShowAutoplaySettings) -> Bool {
        rule(for: showKey, in: settings) != nil
    }

    public static func enabling(_ rule: ShowAutoplayRule, in rules: [ShowAutoplayRule]) -> [ShowAutoplayRule] {
        var result = normalized(rules).filter { $0.showKey != rule.showKey }
        result.append(rule)
        return result
    }

    public static func disabling(_ showKey: String, in rules: [ShowAutoplayRule]) -> [ShowAutoplayRule] {
        normalized(rules).filter { $0.showKey != showKey }
    }

    public static func settingOrder(_ order: ShowAutoplayOrder, for showKey: String, in rules: [ShowAutoplayRule]) -> [ShowAutoplayRule] {
        normalized(rules).map { rule in
            guard rule.showKey == showKey else { return rule }
            var updated = rule
            updated.order = order
            return updated
        }
    }

    public static func newestFirst(_ episodes: [FollowedShowEpisodeInput]) -> [FollowedShowEpisodeInput] {
        Array(FollowedShowLog.seriesSorted(episodes).reversed())
    }

    public static func nextEpisode(
        after finishedID: UUID?,
        in episodes: [FollowedShowEpisodeInput],
        order: ShowAutoplayOrder
    ) -> FollowedShowEpisodeInput? {
        let unfinished = episodes.filter { $0.status != .played && $0.trackID != finishedID }
        switch order {
        case .oldestUnfinished:
            return FollowedShowLog.seriesSorted(unfinished).first
        case .newestUnfinished:
            return newestFirst(unfinished).first
        case .series:
            let ordered = FollowedShowLog.seriesSorted(episodes)
            guard let finishedID, let index = ordered.firstIndex(where: { $0.trackID == finishedID }) else {
                return FollowedShowLog.nextEpisode(in: unfinished)
            }
            let later = ordered[(index + 1)...].filter { $0.status != .played }
            if let started = later.first(where: { $0.status == .inProgress }) {
                return started
            }
            if let next = later.first {
                return next
            }
            return FollowedShowLog.nextEpisode(in: Array(ordered[..<index]).filter { $0.status != .played })
        }
    }

    public static func nextFollowedShow(
        after showName: String,
        excluding showKey: String,
        followed: [FollowedShow],
        episodes: [FollowedShowEpisodeInput]
    ) -> FollowedShowRow? {
        let candidates = FollowedShowLog.rows(followed: followed, episodes: episodes)
            .filter { $0.showKey != showKey && $0.nextEpisodeID != nil }
            .sorted { lhs, rhs in
                let comparison = lhs.showName.localizedCaseInsensitiveCompare(rhs.showName)
                if comparison != .orderedSame { return comparison == .orderedAscending }
                return lhs.showKey < rhs.showKey
            }
        guard !candidates.isEmpty else { return nil }
        if let later = candidates.first(where: { $0.showName.localizedCaseInsensitiveCompare(showName) == .orderedDescending }) {
            return later
        }
        return candidates.first
    }

    public static func outcome(
        finishedTrackID: UUID,
        finishedShowKey: String?,
        settings: ShowAutoplaySettings,
        followed: [FollowedShow],
        episodes inputs: [FollowedShowEpisodeInput]
    ) -> ShowAutoplayOutcome {
        guard let finishedShowKey, let rule = rule(for: finishedShowKey, in: settings) else { return .notEnabled }
        let buckets = FollowedShowLog.episodesByShow(inputs)
        let showEpisodes = buckets[finishedShowKey] ?? []
        let storedFollowedName = followed.first(where: { $0.showKey == finishedShowKey })?.showName
        let showName = showEpisodes.compactMap(\.showName).first ?? storedFollowedName ?? rule.showName
        if let next = nextEpisode(after: finishedTrackID, in: showEpisodes, order: rule.order) {
            return .play(
                trackID: next.trackID,
                title: next.title,
                showKey: finishedShowKey,
                showName: showName,
                continuesAnotherShow: false
            )
        }
        if settings.continuesAcrossFollowedShows,
           let pick = nextFollowedShow(after: showName, excluding: finishedShowKey, followed: followed, episodes: inputs),
           let id = pick.nextEpisodeID {
            return .play(
                trackID: id,
                title: pick.nextEpisodeTitle ?? pick.showName,
                showKey: pick.showKey,
                showName: pick.showName,
                continuesAnotherShow: true
            )
        }
        return .showFinished(showName: showName)
    }

    public static func rows(
        settings: ShowAutoplaySettings,
        followed: [FollowedShow],
        episodes inputs: [FollowedShowEpisodeInput]
    ) -> [ShowAutoplayRow] {
        let buckets = FollowedShowLog.episodesByShow(inputs)
        let normalizedFollowed = FollowedShowLog.normalized(followed)
        let followedKeys = Set(normalizedFollowed.map(\.showKey))
        var keys = Set(buckets.keys)
        for rule in settings.rules { keys.insert(rule.showKey) }
        return keys.map { key in
            let episodes = buckets[key] ?? []
            let rule = rule(for: key, in: settings)
            let storedName = rule?.showName ?? normalizedFollowed.first(where: { $0.showKey == key })?.showName
            let name = episodes.compactMap(\.showName).first ?? storedName ?? key
            let next = nextEpisode(after: nil, in: episodes, order: rule?.order ?? .series)
            return ShowAutoplayRow(
                showKey: key,
                showName: name,
                isEnabled: rule != nil,
                order: rule?.order ?? .series,
                isFollowed: followedKeys.contains(key),
                episodeCount: episodes.count,
                unfinishedCount: episodes.filter { $0.status != .played }.count,
                nextEpisodeTitle: next?.title
            )
        }
        .sorted { lhs, rhs in
            if lhs.isEnabled != rhs.isEnabled { return lhs.isEnabled }
            let comparison = lhs.showName.localizedCaseInsensitiveCompare(rhs.showName)
            if comparison != .orderedSame { return comparison == .orderedAscending }
            return lhs.showKey < rhs.showKey
        }
    }

    public static func matching(_ rows: [ShowAutoplayRow], search: String) -> [ShowAutoplayRow] {
        let query = FollowedShowLog.searchKey(search)
        guard !query.isEmpty else { return rows }
        return rows.filter { FollowedShowLog.searchKey($0.showName).contains(query) }
    }

    public static func summaryText(rows: [ShowAutoplayRow]) -> String {
        let enabled = rows.filter(\.isEnabled).count
        if enabled == 0 { return "No shows autoplay yet" }
        return enabled == 1 ? "1 show autoplays" : "\(enabled) shows autoplay"
    }

    public static func detailText(for row: ShowAutoplayRow) -> String {
        if row.isMissingFromLibrary { return "No episodes in the library" }
        let episodes = row.episodeCount == 1 ? "1 episode" : "\(row.episodeCount) episodes"
        let unfinished = "\(row.unfinishedCount) unplayed"
        guard row.isEnabled else { return "\(episodes), \(unfinished)" }
        if let next = row.nextEpisodeTitle {
            return "\(episodes), \(unfinished), \(row.order.title) plays \(next)"
        }
        return "\(episodes), \(unfinished), caught up"
    }
}
