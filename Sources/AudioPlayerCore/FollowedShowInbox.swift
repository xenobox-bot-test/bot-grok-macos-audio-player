import Foundation

public struct FollowedShowInboxEntry: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var trackID: UUID
    public var showKey: String
    public var discoveredAt: Date

    public var id: UUID { trackID }

    public init(trackID: UUID, showKey: String, discoveredAt: Date) {
        self.trackID = trackID
        self.showKey = showKey
        self.discoveredAt = discoveredAt
    }

    private enum CodingKeys: String, CodingKey {
        case trackID
        case showKey
        case discoveredAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard let trackID = try? container.decode(UUID.self, forKey: .trackID),
              let showKey = (try? container.decodeIfPresent(String.self, forKey: .showKey)) ?? nil,
              !showKey.isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .trackID, in: container, debugDescription: "Invalid inbox entry")
        }
        self.trackID = trackID
        self.showKey = showKey
        self.discoveredAt = ((try? container.decodeIfPresent(Date.self, forKey: .discoveredAt)) ?? nil) ?? Date(timeIntervalSinceReferenceDate: 0)
    }
}

public enum FollowedShowInboxSort: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case newestFirst
    case showName
    case episodeOrder

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .newestFirst: return "Newest First"
        case .showName: return "Show Name"
        case .episodeOrder: return "Episode Order"
        }
    }
}

public struct FollowedShowInboxPreferences: Codable, Equatable, Hashable, Sendable {
    public var sort: FollowedShowInboxSort
    public var showFilter: String?

    public static let standard = FollowedShowInboxPreferences(sort: .newestFirst, showFilter: nil)

    public init(sort: FollowedShowInboxSort = .newestFirst, showFilter: String? = nil) {
        self.sort = sort
        self.showFilter = showFilter.flatMap { $0.isEmpty ? nil : $0 }
    }

    private enum CodingKeys: String, CodingKey {
        case sort
        case showFilter
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawSort = (try? container.decodeIfPresent(String.self, forKey: .sort)) ?? nil
        let filter = (try? container.decodeIfPresent(String.self, forKey: .showFilter)) ?? nil
        self.init(sort: rawSort.flatMap(FollowedShowInboxSort.init(rawValue:)) ?? .newestFirst, showFilter: filter)
    }
}

public struct FollowedShowInboxState: Codable, Equatable, Sendable {
    public var hasBaseline: Bool
    public var knownTrackIDs: [UUID]
    public var entries: [FollowedShowInboxEntry]
    public var preferences: FollowedShowInboxPreferences

    public static let empty = FollowedShowInboxState()

    public init(
        hasBaseline: Bool = false,
        knownTrackIDs: [UUID] = [],
        entries: [FollowedShowInboxEntry] = [],
        preferences: FollowedShowInboxPreferences = .standard
    ) {
        self.hasBaseline = hasBaseline
        self.knownTrackIDs = FollowedShowInboxLog.deduplicated(knownTrackIDs)
        self.entries = FollowedShowInboxLog.normalized(entries)
        self.preferences = preferences
    }

    private enum CodingKeys: String, CodingKey {
        case hasBaseline
        case knownTrackIDs
        case entries
        case preferences
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let hasBaseline = ((try? container.decodeIfPresent(Bool.self, forKey: .hasBaseline)) ?? nil) ?? false
        let known = ((try? container.decodeIfPresent([UUID].self, forKey: .knownTrackIDs)) ?? nil) ?? []
        var entries: [FollowedShowInboxEntry] = []
        if var array = try? container.nestedUnkeyedContainer(forKey: .entries) {
            while !array.isAtEnd {
                if let entry = try? array.decode(FollowedShowInboxEntry.self) {
                    entries.append(entry)
                } else if (try? array.decode(SkippedFollowedShowInboxValue.self)) == nil {
                    break
                }
            }
        }
        let preferences = ((try? container.decodeIfPresent(FollowedShowInboxPreferences.self, forKey: .preferences)) ?? nil) ?? .standard
        self.init(hasBaseline: hasBaseline, knownTrackIDs: known, entries: entries, preferences: preferences)
    }
}

private struct SkippedFollowedShowInboxValue: Decodable {
    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int?
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { self.intValue = intValue; self.stringValue = String(intValue) }
    }

    init(from decoder: Decoder) throws {
        if var unkeyed = try? decoder.unkeyedContainer() {
            while !unkeyed.isAtEnd {
                _ = try unkeyed.decode(SkippedFollowedShowInboxValue.self)
            }
            return
        }
        if let keyed = try? decoder.container(keyedBy: AnyKey.self) {
            for key in keyed.allKeys {
                _ = try keyed.decode(SkippedFollowedShowInboxValue.self, forKey: key)
            }
            return
        }
        _ = try decoder.singleValueContainer()
    }
}

public struct FollowedShowInboxEpisode: Equatable, Sendable {
    public var trackID: UUID
    public var title: String
    public var showKey: String?
    public var showName: String?
    public var duration: TimeInterval
    public var status: ListeningStatus
    public var libraryIndex: Int
    public var isHidden: Bool

    public init(
        trackID: UUID,
        title: String,
        showKey: String?,
        showName: String?,
        duration: TimeInterval,
        status: ListeningStatus,
        libraryIndex: Int,
        isHidden: Bool = false
    ) {
        self.trackID = trackID
        self.title = title
        self.showKey = showKey
        self.showName = showName
        self.duration = duration.isFinite ? max(0, duration) : 0
        self.status = status
        self.libraryIndex = libraryIndex
        self.isHidden = isHidden
    }
}

public struct FollowedShowInboxRow: Equatable, Hashable, Sendable, Identifiable {
    public var trackID: UUID
    public var title: String
    public var showKey: String
    public var showName: String
    public var duration: TimeInterval
    public var status: ListeningStatus
    public var discoveredAt: Date
    public var libraryIndex: Int

    public var id: UUID { trackID }

    public init(
        trackID: UUID,
        title: String,
        showKey: String,
        showName: String,
        duration: TimeInterval,
        status: ListeningStatus,
        discoveredAt: Date,
        libraryIndex: Int
    ) {
        self.trackID = trackID
        self.title = title
        self.showKey = showKey
        self.showName = showName
        self.duration = duration
        self.status = status
        self.discoveredAt = discoveredAt
        self.libraryIndex = libraryIndex
    }
}

public struct FollowedShowInboxShowFilter: Equatable, Hashable, Sendable, Identifiable {
    public var showKey: String
    public var showName: String
    public var newCount: Int

    public var id: String { showKey }

    public init(showKey: String, showName: String, newCount: Int) {
        self.showKey = showKey
        self.showName = showName
        self.newCount = newCount
    }

    public var title: String {
        "\(showName) (\(newCount))"
    }
}

public enum FollowedShowInboxError: Error, Equatable, Sendable {
    case noFollowedShows
    case nothingNew
    case episodeNotNew
    case couldNotPlay

    public var message: String {
        switch self {
        case .noFollowedShows: return "Follow a show to collect its new episodes here"
        case .nothingNew: return "No new episodes from followed shows"
        case .episodeNotNew: return "That episode is no longer in New Episodes"
        case .couldNotPlay: return "Could not play that new episode"
        }
    }
}

public enum FollowedShowInboxLog {
    public static func deduplicated(_ ids: [UUID]) -> [UUID] {
        var seen = Set<UUID>()
        return ids.filter { seen.insert($0).inserted }
    }

    public static func normalized(_ entries: [FollowedShowInboxEntry]) -> [FollowedShowInboxEntry] {
        var seen = Set<UUID>()
        return entries.filter { !$0.showKey.isEmpty && seen.insert($0.trackID).inserted }
    }

    public static func reconciled(
        _ state: FollowedShowInboxState,
        followed: [FollowedShow],
        episodes: [FollowedShowInboxEpisode],
        now: Date
    ) -> FollowedShowInboxState {
        var next = state
        let followedKeys = Set(FollowedShowLog.normalized(followed).map(\.showKey))
        var unique: [FollowedShowInboxEpisode] = []
        var seenIDs = Set<UUID>()
        for episode in episodes where seenIDs.insert(episode.trackID).inserted {
            unique.append(episode)
        }
        if !state.hasBaseline {
            next.hasBaseline = true
            next.knownTrackIDs = deduplicated(state.knownTrackIDs + unique.map(\.trackID))
            next.entries = []
            return next
        }
        var known = Set(state.knownTrackIDs)
        var entries = normalized(state.entries)
        for episode in unique where known.insert(episode.trackID).inserted {
            next.knownTrackIDs.append(episode.trackID)
            if let key = episode.showKey, followedKeys.contains(key) {
                entries.append(FollowedShowInboxEntry(trackID: episode.trackID, showKey: key, discoveredAt: now))
            }
        }
        let byID = Dictionary(uniqueKeysWithValues: unique.map { ($0.trackID, $0) })
        next.entries = entries.filter { entry in
            guard let episode = byID[entry.trackID], let key = episode.showKey else { return false }
            return key == entry.showKey && followedKeys.contains(key)
        }
        return next
    }

    public static func rows(
        state: FollowedShowInboxState,
        followed: [FollowedShow],
        episodes: [FollowedShowInboxEpisode]
    ) -> [FollowedShowInboxRow] {
        let names = Dictionary(FollowedShowLog.normalized(followed).map { ($0.showKey, $0.showName) }, uniquingKeysWith: { first, _ in first })
        var byID: [UUID: FollowedShowInboxEpisode] = [:]
        for episode in episodes where byID[episode.trackID] == nil {
            byID[episode.trackID] = episode
        }
        return normalized(state.entries).compactMap { entry in
            guard let episode = byID[entry.trackID], !episode.isHidden,
                  episode.showKey == entry.showKey, names[entry.showKey] != nil else { return nil }
            return FollowedShowInboxRow(
                trackID: entry.trackID,
                title: episode.title,
                showKey: entry.showKey,
                showName: episode.showName ?? names[entry.showKey] ?? entry.showKey,
                duration: episode.duration,
                status: episode.status,
                discoveredAt: entry.discoveredAt,
                libraryIndex: episode.libraryIndex
            )
        }
    }

    public static func sorted(_ rows: [FollowedShowInboxRow], by sort: FollowedShowInboxSort) -> [FollowedShowInboxRow] {
        rows.sorted { lhs, rhs in
            switch sort {
            case .newestFirst:
                if lhs.discoveredAt != rhs.discoveredAt { return lhs.discoveredAt > rhs.discoveredAt }
            case .showName:
                let comparison = lhs.showName.localizedCaseInsensitiveCompare(rhs.showName)
                if comparison != .orderedSame { return comparison == .orderedAscending }
            case .episodeOrder:
                let comparison = lhs.showName.localizedCaseInsensitiveCompare(rhs.showName)
                if comparison != .orderedSame { return comparison == .orderedAscending }
                switch (EpisodeNumberParser.parse(lhs.title), EpisodeNumberParser.parse(rhs.title)) {
                case let (l?, r?):
                    let ls = l.season ?? 0
                    let rs = r.season ?? 0
                    if ls != rs { return ls < rs }
                    if l.episode != r.episode { return l.episode < r.episode }
                case (.some, .none):
                    return true
                case (.none, .some):
                    return false
                case (.none, .none):
                    break
                }
            }
            if lhs.libraryIndex != rhs.libraryIndex { return lhs.libraryIndex < rhs.libraryIndex }
            return lhs.trackID.uuidString < rhs.trackID.uuidString
        }
    }

    public static func searchKey(_ value: String) -> String {
        FollowedShowLog.searchKey(value)
    }

    public static func effectiveShowFilter(_ filter: String?, rows: [FollowedShowInboxRow]) -> String? {
        guard let filter, rows.contains(where: { $0.showKey == filter }) else { return nil }
        return filter
    }

    public static func visible(
        _ rows: [FollowedShowInboxRow],
        search: String,
        preferences: FollowedShowInboxPreferences
    ) -> [FollowedShowInboxRow] {
        let query = searchKey(search)
        let filter = effectiveShowFilter(preferences.showFilter, rows: rows)
        let filtered = rows.filter { row in
            if let filter, row.showKey != filter { return false }
            guard !query.isEmpty else { return true }
            return searchKey(row.title).contains(query) || searchKey(row.showName).contains(query)
        }
        return sorted(filtered, by: preferences.sort)
    }

    public static func showFilters(rows: [FollowedShowInboxRow]) -> [FollowedShowInboxShowFilter] {
        var counts: [String: Int] = [:]
        var names: [String: String] = [:]
        for row in rows {
            counts[row.showKey, default: 0] += 1
            if names[row.showKey] == nil { names[row.showKey] = row.showName }
        }
        return counts.map { FollowedShowInboxShowFilter(showKey: $0.key, showName: names[$0.key] ?? $0.key, newCount: $0.value) }
            .sorted { lhs, rhs in
                let comparison = lhs.showName.localizedCaseInsensitiveCompare(rhs.showName)
                if comparison != .orderedSame { return comparison == .orderedAscending }
                return lhs.showKey < rhs.showKey
            }
    }

    public static func markingSeen(_ trackIDs: Set<UUID>, in state: FollowedShowInboxState) -> FollowedShowInboxState {
        var next = state
        next.entries = state.entries.filter { !trackIDs.contains($0.trackID) }
        return next
    }

    public static func markingUnseen(_ row: FollowedShowInboxRow, in state: FollowedShowInboxState) -> FollowedShowInboxState {
        var next = state
        guard !next.entries.contains(where: { $0.trackID == row.trackID }) else { return next }
        next.entries.append(FollowedShowInboxEntry(trackID: row.trackID, showKey: row.showKey, discoveredAt: row.discoveredAt))
        return next
    }

    public static func totalSeconds(_ rows: [FollowedShowInboxRow]) -> TimeInterval {
        rows.reduce(0) { $0 + $1.duration }
    }

    public static func durationText(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 60 else { return seconds >= 1 ? "under 1 min" : "0 min" }
        let minutes = Int((seconds / 60).rounded(.down))
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "\(hours) hr" : "\(hours) hr \(rest) min"
    }

    public static func countText(_ count: Int) -> String {
        FollowedShowLog.countText(count, singular: "new episode", plural: "new episodes")
    }

    public static func summaryText(rows: [FollowedShowInboxRow], followedShowCount: Int) -> String {
        if followedShowCount == 0 { return "No followed shows" }
        guard !rows.isEmpty else { return "No new episodes from followed shows" }
        let shows = Set(rows.map(\.showKey)).count
        return "\(countText(rows.count)) from \(FollowedShowLog.countText(shows, singular: "show", plural: "shows")), \(durationText(totalSeconds(rows)))"
    }

    public static func detailText(for row: FollowedShowInboxRow) -> String {
        var parts = [row.showName]
        if row.duration > 0 { parts.append(durationText(row.duration)) }
        if row.status != .unplayed { parts.append(row.status.title) }
        return parts.joined(separator: ", ")
    }

    public static func sidebarTitle(count: Int) -> String {
        count == 0 ? "New Episodes" : "New Episodes (\(count))"
    }

    public static func discoveredText(for row: FollowedShowInboxRow, now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(row.discoveredAt, inSameDayAs: now) { return "Added today" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(row.discoveredAt, inSameDayAs: yesterday) { return "Added yesterday" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: row.discoveredAt), to: calendar.startOfDay(for: now)).day ?? 0
        if days > 1 && days < 7 { return "Added \(days) days ago" }
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return "Added \(formatter.string(from: row.discoveredAt))"
    }
}
