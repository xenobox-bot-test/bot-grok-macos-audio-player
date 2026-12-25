import Foundation

public struct FollowedShow: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var showKey: String
    public var showName: String
    public var followedAt: Date

    public var id: String { showKey }

    public init(showKey: String, showName: String, followedAt: Date = Date()) {
        self.showKey = showKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.showName = showName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.followedAt = followedAt
    }

    private enum CodingKeys: String, CodingKey {
        case showKey
        case showName
        case followedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let key = try container.decodeIfPresent(String.self, forKey: .showKey) ?? ""
        let name = try container.decodeIfPresent(String.self, forKey: .showName) ?? ""
        guard !key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw DecodingError.dataCorruptedError(forKey: .showKey, in: container, debugDescription: "Invalid followed show")
        }
        let followedAt = (try? container.decodeIfPresent(Date.self, forKey: .followedAt)) ?? nil
        self.init(showKey: key, showName: name, followedAt: followedAt ?? Date(timeIntervalSinceReferenceDate: 0))
    }
}

public enum FollowedShowSort: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case name
    case mostUnfinished
    case recentlyPlayed
    case recentlyFollowed

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .name: return "Name"
        case .mostUnfinished: return "Most Unplayed"
        case .recentlyPlayed: return "Recently Played"
        case .recentlyFollowed: return "Recently Followed"
        }
    }
}

public struct FollowedShowsPreferences: Codable, Equatable, Hashable, Sendable {
    public var sort: FollowedShowSort
    public var showsOnlyWithUnfinished: Bool

    public static let standard = FollowedShowsPreferences(sort: .name, showsOnlyWithUnfinished: false)

    public init(sort: FollowedShowSort = .name, showsOnlyWithUnfinished: Bool = false) {
        self.sort = sort
        self.showsOnlyWithUnfinished = showsOnlyWithUnfinished
    }

    private enum CodingKeys: String, CodingKey {
        case sort
        case showsOnlyWithUnfinished
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let rawSort = (try? container.decodeIfPresent(String.self, forKey: .sort)) ?? nil
        let onlyUnfinished = (try? container.decodeIfPresent(Bool.self, forKey: .showsOnlyWithUnfinished)) ?? nil
        self.init(
            sort: rawSort.flatMap(FollowedShowSort.init(rawValue:)) ?? .name,
            showsOnlyWithUnfinished: onlyUnfinished ?? false
        )
    }
}

public struct FollowedShowEpisodeInput: Equatable, Sendable {
    public var trackID: UUID
    public var title: String
    public var showKey: String?
    public var showName: String?
    public var duration: TimeInterval
    public var status: ListeningStatus
    public var resumePosition: TimeInterval
    public var libraryIndex: Int
    public var lastPlayedAt: Date?

    public init(
        trackID: UUID,
        title: String,
        showKey: String?,
        showName: String?,
        duration: TimeInterval,
        status: ListeningStatus,
        resumePosition: TimeInterval = 0,
        libraryIndex: Int,
        lastPlayedAt: Date? = nil
    ) {
        self.trackID = trackID
        self.title = title
        self.showKey = showKey
        self.showName = showName
        self.duration = duration.isFinite ? max(0, duration) : 0
        self.status = status
        self.resumePosition = resumePosition.isFinite ? max(0, resumePosition) : 0
        self.libraryIndex = libraryIndex
        self.lastPlayedAt = lastPlayedAt
    }
}

public struct FollowedShowRow: Equatable, Hashable, Sendable, Identifiable {
    public var showKey: String
    public var showName: String
    public var followedAt: Date
    public var episodeCount: Int
    public var unplayedCount: Int
    public var inProgressCount: Int
    public var playedCount: Int
    public var remainingSeconds: TimeInterval
    public var lastPlayedAt: Date?
    public var nextEpisodeID: UUID?
    public var nextEpisodeTitle: String?
    public var nextEpisodeIsInProgress: Bool

    public var id: String { showKey }

    public init(
        showKey: String,
        showName: String,
        followedAt: Date,
        episodeCount: Int,
        unplayedCount: Int,
        inProgressCount: Int,
        playedCount: Int,
        remainingSeconds: TimeInterval,
        lastPlayedAt: Date?,
        nextEpisodeID: UUID?,
        nextEpisodeTitle: String?,
        nextEpisodeIsInProgress: Bool
    ) {
        self.showKey = showKey
        self.showName = showName
        self.followedAt = followedAt
        self.episodeCount = episodeCount
        self.unplayedCount = unplayedCount
        self.inProgressCount = inProgressCount
        self.playedCount = playedCount
        self.remainingSeconds = remainingSeconds
        self.lastPlayedAt = lastPlayedAt
        self.nextEpisodeID = nextEpisodeID
        self.nextEpisodeTitle = nextEpisodeTitle
        self.nextEpisodeIsInProgress = nextEpisodeIsInProgress
    }

    public var unfinishedCount: Int { unplayedCount + inProgressCount }

    public var isMissingFromLibrary: Bool { episodeCount == 0 }

    public var isCaughtUp: Bool { episodeCount > 0 && unfinishedCount == 0 }
}

public struct FollowedShowCandidate: Equatable, Hashable, Sendable, Identifiable {
    public var showKey: String
    public var showName: String
    public var episodeCount: Int
    public var unfinishedCount: Int

    public var id: String { showKey }

    public init(showKey: String, showName: String, episodeCount: Int, unfinishedCount: Int) {
        self.showKey = showKey
        self.showName = showName
        self.episodeCount = episodeCount
        self.unfinishedCount = unfinishedCount
    }
}

public enum FollowedShowError: Error, Equatable, Sendable {
    case trackHasNoShow
    case noTrackLoaded
    case alreadyFollowed
    case notFollowed
    case showMissing
    case nothingUnfinished
    case nothingToUnfollow
    case nothingToFollow

    public var message: String {
        switch self {
        case .trackHasNoShow: return "This track has no show or artist to follow"
        case .noTrackLoaded: return "Play an episode before following its show"
        case .alreadyFollowed: return "You already follow this show"
        case .notFollowed: return "You do not follow this show"
        case .showMissing: return "That show is no longer in the library"
        case .nothingUnfinished: return "You are caught up on this show"
        case .nothingToUnfollow: return "No followed shows to unfollow"
        case .nothingToFollow: return "Every show in the library is already followed"
        }
    }
}

public enum FollowedShowLog {
    public static func normalized(_ shows: [FollowedShow]) -> [FollowedShow] {
        var seen = Set<String>()
        return shows.filter { !$0.showKey.isEmpty && !$0.showName.isEmpty && seen.insert($0.showKey).inserted }
    }

    public static func isFollowed(_ showKey: String, in shows: [FollowedShow]) -> Bool {
        shows.contains { $0.showKey == showKey }
    }

    public static func following(_ show: FollowedShow, in shows: [FollowedShow]) -> [FollowedShow] {
        normalized(shows) + [show].filter { !isFollowed($0.showKey, in: shows) && !$0.showKey.isEmpty }
    }

    public static func unfollowing(_ showKey: String, in shows: [FollowedShow]) -> [FollowedShow] {
        shows.filter { $0.showKey != showKey }
    }

    public static func searchKey(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    public static func seriesSorted(_ episodes: [FollowedShowEpisodeInput]) -> [FollowedShowEpisodeInput] {
        episodes.sorted { lhs, rhs in
            switch (EpisodeNumberParser.parse(lhs.title), EpisodeNumberParser.parse(rhs.title)) {
            case let (l?, r?):
                let ls = l.season ?? 0
                let rs = r.season ?? 0
                if ls != rs { return ls < rs }
                if l.episode != r.episode { return l.episode < r.episode }
                return lhs.libraryIndex < rhs.libraryIndex
            case (.some, .none):
                return true
            case (.none, .some):
                return false
            case (.none, .none):
                return lhs.libraryIndex < rhs.libraryIndex
            }
        }
    }

    public static func nextEpisode(in episodes: [FollowedShowEpisodeInput]) -> FollowedShowEpisodeInput? {
        let ordered = seriesSorted(episodes)
        if let started = ordered.first(where: { $0.status == .inProgress }) {
            return started
        }
        return ordered.first { $0.status == .unplayed }
    }

    public static func remainingSeconds(for episode: FollowedShowEpisodeInput) -> TimeInterval {
        switch episode.status {
        case .played:
            return 0
        case .unplayed:
            return episode.duration
        case .inProgress:
            return max(0, episode.duration - min(episode.resumePosition, episode.duration))
        }
    }

    public static func unfinishedEpisodes(in episodes: [FollowedShowEpisodeInput]) -> [FollowedShowEpisodeInput] {
        seriesSorted(episodes).filter { $0.status != .played }
    }

    public static func episodesByShow(_ inputs: [FollowedShowEpisodeInput]) -> [String: [FollowedShowEpisodeInput]] {
        var buckets: [String: [FollowedShowEpisodeInput]] = [:]
        var seen = Set<UUID>()
        for input in inputs {
            guard let key = input.showKey, seen.insert(input.trackID).inserted else { continue }
            buckets[key, default: []].append(input)
        }
        return buckets
    }

    public static func rows(followed: [FollowedShow], episodes inputs: [FollowedShowEpisodeInput]) -> [FollowedShowRow] {
        let buckets = episodesByShow(inputs)
        return normalized(followed).map { show in
            let episodes = buckets[show.showKey] ?? []
            let next = nextEpisode(in: episodes)
            let currentName = episodes.compactMap(\.showName).first ?? show.showName
            return FollowedShowRow(
                showKey: show.showKey,
                showName: currentName,
                followedAt: show.followedAt,
                episodeCount: episodes.count,
                unplayedCount: episodes.filter { $0.status == .unplayed }.count,
                inProgressCount: episodes.filter { $0.status == .inProgress }.count,
                playedCount: episodes.filter { $0.status == .played }.count,
                remainingSeconds: episodes.reduce(0) { $0 + remainingSeconds(for: $1) },
                lastPlayedAt: episodes.compactMap(\.lastPlayedAt).max(),
                nextEpisodeID: next?.trackID,
                nextEpisodeTitle: next?.title,
                nextEpisodeIsInProgress: next?.status == .inProgress
            )
        }
    }

    public static func sorted(_ rows: [FollowedShowRow], by sort: FollowedShowSort) -> [FollowedShowRow] {
        rows.sorted { lhs, rhs in
            switch sort {
            case .name:
                break
            case .mostUnfinished:
                if lhs.unfinishedCount != rhs.unfinishedCount { return lhs.unfinishedCount > rhs.unfinishedCount }
            case .recentlyPlayed:
                let l = lhs.lastPlayedAt ?? .distantPast
                let r = rhs.lastPlayedAt ?? .distantPast
                if l != r { return l > r }
            case .recentlyFollowed:
                if lhs.followedAt != rhs.followedAt { return lhs.followedAt > rhs.followedAt }
            }
            let comparison = lhs.showName.localizedCaseInsensitiveCompare(rhs.showName)
            if comparison != .orderedSame { return comparison == .orderedAscending }
            return lhs.showKey < rhs.showKey
        }
    }

    public static func visible(
        _ rows: [FollowedShowRow],
        search: String,
        preferences: FollowedShowsPreferences
    ) -> [FollowedShowRow] {
        let query = searchKey(search)
        let filtered = rows.filter { row in
            if preferences.showsOnlyWithUnfinished, row.unfinishedCount == 0 { return false }
            guard !query.isEmpty else { return true }
            if searchKey(row.showName).contains(query) { return true }
            if let next = row.nextEpisodeTitle, searchKey(next).contains(query) { return true }
            return false
        }
        return sorted(filtered, by: preferences.sort)
    }

    public static func candidates(followed: [FollowedShow], episodes inputs: [FollowedShowEpisodeInput]) -> [FollowedShowCandidate] {
        let buckets = episodesByShow(inputs)
        let followedKeys = Set(normalized(followed).map(\.showKey))
        return buckets.compactMap { key, episodes -> FollowedShowCandidate? in
            guard !followedKeys.contains(key) else { return nil }
            let name = episodes.compactMap(\.showName).first ?? key
            return FollowedShowCandidate(
                showKey: key,
                showName: name,
                episodeCount: episodes.count,
                unfinishedCount: episodes.filter { $0.status != .played }.count
            )
        }
        .sorted { lhs, rhs in
            let comparison = lhs.showName.localizedCaseInsensitiveCompare(rhs.showName)
            if comparison != .orderedSame { return comparison == .orderedAscending }
            return lhs.showKey < rhs.showKey
        }
    }

    public static func matching(search: String, in candidates: [FollowedShowCandidate]) -> [FollowedShowCandidate] {
        let query = searchKey(search)
        guard !query.isEmpty else { return candidates }
        return candidates.filter { searchKey($0.showName).contains(query) }
    }

    public static func durationText(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 60 else { return seconds >= 1 ? "under 1 min left" : "0 min left" }
        let minutes = Int((seconds / 60).rounded(.down))
        if minutes < 60 { return "\(minutes) min left" }
        let hours = minutes / 60
        let rest = minutes % 60
        return rest == 0 ? "\(hours) hr left" : "\(hours) hr \(rest) min left"
    }

    public static func countText(_ count: Int, singular: String, plural: String) -> String {
        count == 1 ? "1 \(singular)" : "\(count) \(plural)"
    }

    public static func detailText(for row: FollowedShowRow) -> String {
        if row.isMissingFromLibrary { return "No episodes in the library" }
        var parts = [countText(row.episodeCount, singular: "episode", plural: "episodes")]
        if row.isCaughtUp {
            parts.append("Caught up")
        } else {
            if row.unplayedCount > 0 { parts.append("\(row.unplayedCount) unplayed") }
            if row.inProgressCount > 0 { parts.append("\(row.inProgressCount) in progress") }
            parts.append(durationText(row.remainingSeconds))
        }
        return parts.joined(separator: ", ")
    }

    public static func nextEpisodeText(for row: FollowedShowRow) -> String? {
        guard let title = row.nextEpisodeTitle else { return nil }
        return (row.nextEpisodeIsInProgress ? "Continue " : "Next ") + title
    }

    public static func summaryText(rows: [FollowedShowRow]) -> String {
        guard !rows.isEmpty else { return "No followed shows" }
        let unfinished = rows.reduce(0) { $0 + $1.unfinishedCount }
        let shows = countText(rows.count, singular: "followed show", plural: "followed shows")
        if unfinished == 0 { return "\(shows), all caught up" }
        return "\(shows), \(countText(unfinished, singular: "episode", plural: "episodes")) to hear"
    }

    public static func sidebarTitle(count: Int) -> String {
        count == 0 ? "Followed Shows" : "Followed Shows (\(count))"
    }
}
