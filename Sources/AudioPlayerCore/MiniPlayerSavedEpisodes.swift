import Foundation

public enum MiniPlayerSavedFilter: String, CaseIterable, Identifiable, Sendable {
    case listenLater
    case favorites
    case allSaved

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .listenLater: return "Listen Later"
        case .favorites: return "Favorites"
        case .allSaved: return "All Saved"
        }
    }
}

public struct MiniPlayerSavedRow: Equatable, Identifiable, Sendable {
    public var trackID: UUID
    public var title: String
    public var show: String?
    public var duration: TimeInterval
    public var isFavorite: Bool
    public var isListenLater: Bool
    public var isCurrent: Bool
    public var isPlaying: Bool
    public var resumePosition: TimeInterval?

    public var id: UUID { trackID }

    public init(
        trackID: UUID,
        title: String,
        show: String?,
        duration: TimeInterval,
        isFavorite: Bool,
        isListenLater: Bool,
        isCurrent: Bool,
        isPlaying: Bool,
        resumePosition: TimeInterval?
    ) {
        self.trackID = trackID
        self.title = title
        self.show = show
        self.duration = duration
        self.isFavorite = isFavorite
        self.isListenLater = isListenLater
        self.isCurrent = isCurrent
        self.isPlaying = isPlaying
        self.resumePosition = resumePosition
    }
}

public enum MiniPlayerSavedEpisodes {
    public static func showName(album: String?, artist: String?) -> String? {
        for candidate in [album, artist] {
            if let value = candidate?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty {
                return value
            }
        }
        return nil
    }

    public static func displayTitle(show: String?, title: String) -> String {
        guard let show, !show.isEmpty, show != title else { return title }
        return "\(show) — \(title)"
    }

    public static func orderedTrackIDs(
        filter: MiniPlayerSavedFilter,
        listenLaterIDs: [UUID],
        favoriteIDs: [UUID]
    ) -> [UUID] {
        switch filter {
        case .listenLater:
            return unique(listenLaterIDs)
        case .favorites:
            return unique(favoriteIDs)
        case .allSaved:
            return unique(listenLaterIDs + favoriteIDs)
        }
    }

    private static func unique(_ ids: [UUID]) -> [UUID] {
        var seen = Set<UUID>()
        return ids.filter { seen.insert($0).inserted }
    }

    public static func matches(_ row: MiniPlayerSavedRow, query: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return true }
        if row.title.lowercased().contains(needle) { return true }
        if let show = row.show, show.lowercased().contains(needle) { return true }
        return false
    }

    public static func visibleRows(_ rows: [MiniPlayerSavedRow], query: String) -> [MiniPlayerSavedRow] {
        rows.filter { matches($0, query: query) }
    }

    public static func savedCount(listenLaterIDs: [UUID], favoriteIDs: [UUID]) -> Int {
        Set(listenLaterIDs).union(favoriteIDs).count
    }

    public static func badgeText(listenLaterCount: Int, savedCount: Int, currentIsFavorite: Bool) -> String {
        if currentIsFavorite {
            return listenLaterCount > 0 ? "♥ \(listenLaterCount)" : "♥"
        }
        if listenLaterCount > 0 { return "\(listenLaterCount)" }
        if savedCount > 0 { return "\(savedCount)" }
        return MiniPlayerSavedEpisodesText.idleBadge
    }

    public static func isHighlighted(savedCount: Int, currentIsFavorite: Bool, currentIsListenLater: Bool) -> Bool {
        savedCount > 0 || currentIsFavorite || currentIsListenLater
    }

    public static func countText(_ count: Int) -> String {
        count == 1 ? "1 episode" : "\(count) episodes"
    }

    public static func summaryText(
        filter: MiniPlayerSavedFilter,
        total: Int,
        visible: Int,
        query: String,
        totalDuration: TimeInterval
    ) -> String {
        let searching = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if total == 0 {
            return MiniPlayerSavedEpisodesText.emptyText(filter: filter)
        }
        if searching {
            return "\(visible) of \(countText(total)) in \(filter.title)"
        }
        let duration = ListenLaterLog.totalDurationText([AudioTrack(url: URL(fileURLWithPath: "/duration"), duration: totalDuration)])
        return "\(countText(total)) in \(filter.title), \(duration)"
    }

    public static func detailText(_ row: MiniPlayerSavedRow) -> String {
        var parts: [String] = []
        if row.isCurrent {
            parts.append(row.isPlaying ? "Playing" : "Current")
        } else if let position = row.resumePosition, position > 0 {
            parts.append("Resume at \(MiniPlayerTimeText.clock(position))")
        }
        if row.duration > 0 {
            parts.append(MiniPlayerTimeText.clock(row.duration))
        }
        if row.isFavorite { parts.append("Favorite") }
        if row.isListenLater { parts.append("Listen Later") }
        return parts.joined(separator: ", ")
    }

    public static func playTitle(_ row: MiniPlayerSavedRow) -> String {
        if row.isCurrent, row.isPlaying { return "Playing" }
        if row.isCurrent { return "Resume" }
        if let position = row.resumePosition, position > 0 { return "Resume" }
        return "Play"
    }

    public static func showsListenLaterReorder(filter: MiniPlayerSavedFilter, query: String) -> Bool {
        filter == .listenLater && query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public static func listenLaterPosition(of trackID: UUID, in listenLaterIDs: [UUID]) -> Int? {
        listenLaterIDs.firstIndex(of: trackID).map { $0 + 1 }
    }

    public static func favoriteHelp(for row: MiniPlayerSavedRow, name: String) -> String {
        row.isFavorite ? "Remove \(name) from Favorites" : "Add \(name) to Favorites"
    }

    public static func listenLaterHelp(for row: MiniPlayerSavedRow, name: String) -> String {
        row.isListenLater ? "Remove \(name) from Listen Later" : "Add \(name) to Listen Later"
    }

    public static func moveHelp(_ move: ListenLaterMove, name: String) -> String {
        switch move {
        case .top: return "Move \(name) to the top of Listen Later"
        case .up: return "Move \(name) up in Listen Later"
        case .down: return "Move \(name) down in Listen Later"
        case .bottom: return "Move \(name) to the bottom of Listen Later"
        }
    }

    public static func signature(
        currentTrackID: UUID?,
        filter: MiniPlayerSavedFilter,
        query: String,
        listenLaterIDs: [UUID],
        favoriteIDs: [UUID]
    ) -> String {
        [
            currentTrackID?.uuidString ?? "none",
            filter.rawValue,
            query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
            listenLaterIDs.map(\.uuidString).joined(separator: ","),
            favoriteIDs.map(\.uuidString).joined(separator: ",")
        ].joined(separator: "|")
    }
}

public enum MiniPlayerSavedEpisodesText {
    public static let title = "Favorites and Listen Later"
    public static let idleBadge = "Saved"
    public static let searchPlaceholder = "Search saved episodes"
    public static let clearListenLaterTitle = "Clear Listen Later"
    public static let queueAllTitle = "Queue All Listen Later"
    public static let playNextTitle = "Play Next"
    public static let noTrack = "Play an episode to save it to Favorites or Listen Later"
    public static let addedFavorite = "Added this episode to Favorites"
    public static let removedFavorite = "Removed this episode from Favorites"
    public static let addedListenLater = "Added this episode to Listen Later"
    public static let removedListenLater = "Removed this episode from Listen Later"
    public static let clearedListenLater = "Cleared Listen Later"
    public static let nothingToClear = "Listen Later is already empty"
    public static let nothingToQueue = "Every Listen Later episode is already in Up Next"

    public static func emptyText(filter: MiniPlayerSavedFilter) -> String {
        switch filter {
        case .listenLater: return "Listen Later is empty"
        case .favorites: return "No favorites yet"
        case .allSaved: return "Nothing saved yet"
        }
    }

    public static func favoriteTitle(for episode: String?) -> String {
        guard let episode else { return "Favorite" }
        return "Favorite \(episode)"
    }

    public static func listenLaterTitle(for episode: String?) -> String {
        guard let episode else { return "Listen Later" }
        return "Listen Later \(episode)"
    }

    public static func started(_ name: String) -> String {
        "Playing \(name)"
    }

    public static func resumed(_ name: String, at position: TimeInterval) -> String {
        "Resumed \(name) at \(MiniPlayerTimeText.clock(position))"
    }

    public static func alreadyPlaying(_ name: String) -> String {
        "\(name) is already playing"
    }

    public static func couldNotPlay(_ name: String) -> String {
        "Could not play \(name)"
    }

    public static func queuedNext(_ name: String) -> String {
        "\(name) plays next"
    }

    public static func cannotQueueCurrent(_ name: String) -> String {
        "\(name) is the current episode"
    }

    public static func removed(_ name: String, from filter: MiniPlayerSavedFilter) -> String {
        switch filter {
        case .listenLater: return "Removed \(name) from Listen Later"
        case .favorites: return "Removed \(name) from Favorites"
        case .allSaved: return "Removed \(name) from saved episodes"
        }
    }

    public static func queuedAll(_ count: Int) -> String {
        count == 1 ? "Added 1 Listen Later episode to Up Next" : "Added \(count) Listen Later episodes to Up Next"
    }

    public static let reorderOnlyInListenLater = "Switch to Listen Later to change the order"
    public static let reorderWhileSearching = "Clear the search to change the Listen Later order"

    public static func addedFavorite(_ name: String) -> String {
        "Added \(name) to Favorites"
    }

    public static func removedFavorite(_ name: String) -> String {
        "Removed \(name) from Favorites"
    }

    public static func addedListenLater(_ name: String) -> String {
        "Added \(name) to Listen Later"
    }

    public static func removedListenLater(_ name: String) -> String {
        "Removed \(name) from Listen Later"
    }

    public static func notInListenLater(_ name: String) -> String {
        "\(name) is not in Listen Later"
    }

    public static func moved(_ name: String, _ move: ListenLaterMove, to position: Int, of count: Int) -> String {
        switch move {
        case .top: return "Moved \(name) to the top of Listen Later"
        case .bottom: return "Moved \(name) to the bottom of Listen Later"
        case .up, .down: return "Moved \(name) to \(position) of \(count) in Listen Later"
        }
    }

    public static func cannotMove(_ name: String, _ move: ListenLaterMove) -> String {
        switch move {
        case .top, .up: return "\(name) is already at the top of Listen Later"
        case .down, .bottom: return "\(name) is already at the bottom of Listen Later"
        }
    }

    public static func buttonHelp(listenLaterCount: Int, favoriteCount: Int, currentIsFavorite: Bool) -> String {
        var parts = ["\(listenLaterCount) in Listen Later", "\(favoriteCount) favorites"]
        if currentIsFavorite { parts.append("this episode is a favorite") }
        return "\(title), \(parts.joined(separator: ", "))"
    }
}
