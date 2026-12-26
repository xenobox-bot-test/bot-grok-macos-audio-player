import Foundation

public enum MiniPlayerQuickPickSource: Hashable, Identifiable, Sendable {
    case unplayed
    case inProgress
    case shortUnplayed
    case favorites
    case listenLater
    case smartPlaylist(UUID)

    public static let builtIn: [MiniPlayerQuickPickSource] = [.unplayed, .inProgress, .shortUnplayed, .favorites, .listenLater]

    public var id: String {
        switch self {
        case .unplayed: return "unplayed"
        case .inProgress: return "inProgress"
        case .shortUnplayed: return "shortUnplayed"
        case .favorites: return "favorites"
        case .listenLater: return "listenLater"
        case .smartPlaylist(let id): return "smart-" + id.uuidString
        }
    }

    public var builtInTitle: String {
        switch self {
        case .unplayed: return "Unplayed"
        case .inProgress: return "In Progress"
        case .shortUnplayed: return "Short Unplayed"
        case .favorites: return "Favorites"
        case .listenLater: return "Listen Later"
        case .smartPlaylist: return "Smart Playlist"
        }
    }

    public var symbolName: String {
        switch self {
        case .unplayed: return "circle.fill"
        case .inProgress: return "circle.lefthalf.filled"
        case .shortUnplayed: return "timer"
        case .favorites: return "heart.fill"
        case .listenLater: return "bookmark.fill"
        case .smartPlaylist: return "sparkles"
        }
    }
}

public struct MiniPlayerQuickPickSourceItem: Equatable, Identifiable, Sendable {
    public var source: MiniPlayerQuickPickSource
    public var title: String
    public var count: Int

    public var id: String { source.id }

    public init(source: MiniPlayerQuickPickSource, title: String, count: Int) {
        self.source = source
        self.title = title
        self.count = count
    }

    public var buttonTitle: String { "\(title) (\(count))" }
}

public struct MiniPlayerQuickPickRow: Equatable, Identifiable, Sendable {
    public var trackID: UUID
    public var title: String
    public var show: String?
    public var duration: TimeInterval
    public var status: ListeningStatus
    public var isFavorite: Bool
    public var isListenLater: Bool
    public var isCurrent: Bool
    public var isPlaying: Bool
    public var isUpNext: Bool
    public var resumePosition: TimeInterval?

    public var id: UUID { trackID }

    public init(
        trackID: UUID,
        title: String,
        show: String?,
        duration: TimeInterval,
        status: ListeningStatus,
        isFavorite: Bool,
        isListenLater: Bool,
        isCurrent: Bool,
        isPlaying: Bool,
        isUpNext: Bool,
        resumePosition: TimeInterval?
    ) {
        self.trackID = trackID
        self.title = title
        self.show = show
        self.duration = duration
        self.status = status
        self.isFavorite = isFavorite
        self.isListenLater = isListenLater
        self.isCurrent = isCurrent
        self.isPlaying = isPlaying
        self.isUpNext = isUpNext
        self.resumePosition = resumePosition
    }
}

public enum MiniPlayerQuickPickQueueNeed: Equatable, Sendable {
    case append
    case moveToEnd
    case none
}

public enum MiniPlayerQuickPicksText {
    public static let title = "Quick Picks"
    public static let idleBadge = "Picks"
    public static let searchPlaceholder = "Search this pick"
    public static let playPickTitle = "Play Pick"
    public static let addPickToUpNextTitle = "Add Pick to Up Next"
    public static let playNextTitle = "Play Next"
    public static let replaceQueueTitle = "Replace Queue"
    public static let undoReplaceQueueTitle = "Undo Replace"
    public static let shortUnplayedLimit: TimeInterval = 15 * 60

    public static func countText(_ count: Int) -> String {
        count == 1 ? "1 episode" : "\(count) episodes"
    }

    public static func emptyPick(_ pick: String) -> String {
        "\(pick) has no episodes"
    }

    public static func noSearchMatch(_ query: String, pick: String) -> String {
        "No episodes in \(pick) match \"\(query)\""
    }

    public static func started(_ name: String) -> String {
        "Started \(name)"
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

    public static func alreadyNext(_ name: String) -> String {
        "\(name) already plays next"
    }

    public static func playingPick(_ pick: String, first: String, queued: Int) -> String {
        queued > 0
            ? "Playing \(pick) from \(first), \(countText(queued)) queued after it"
            : "Playing \(pick) from \(first)"
    }

    public static func continuedPick(_ pick: String, current: String, queued: Int) -> String {
        queued > 0
            ? "Continuing \(current), \(countText(queued)) from \(pick) queued after it"
            : "Continuing \(current)"
    }

    public static func addedPick(_ pick: String, count: Int) -> String {
        "Added \(countText(count)) from \(pick) to the end of Up Next"
    }

    public static func replacedQueue(_ pick: String, start: String, queued: Int, resumedAt position: TimeInterval?) -> String {
        let beginning = position.map { "Resumed \(start) at \(MiniPlayerTimeText.clock($0))" } ?? "Playing \(start)"
        let tail = queued > 0 ? ", \(countText(queued)) from \(pick) after it" : ""
        return "Replaced the queue with \(pick). \(beginning)\(tail)"
    }

    public static func queueAlreadyPick(_ pick: String) -> String {
        "The queue is already \(pick)"
    }

    public static func restoredQueueBeforeReplace(_ pick: String) -> String {
        "Restored the queue from before replacing it with \(pick)"
    }

    public static let couldNotRestoreQueueBeforeReplace = "The queue from before the replacement could not be restored"

    public static func nothingToAdd(_ pick: String) -> String {
        "Every episode in \(pick) is already in Up Next"
    }
}

public enum MiniPlayerQuickPicks {
    public static func showName(album: String?, artist: String?) -> String? {
        MiniPlayerSavedEpisodes.showName(album: album, artist: artist)
    }

    public static func displayTitle(show: String?, title: String) -> String {
        MiniPlayerSavedEpisodes.displayTitle(show: show, title: title)
    }

    public static func isShortUnplayed(duration: TimeInterval, status: ListeningStatus) -> Bool {
        status == .unplayed && duration > 0 && duration < MiniPlayerQuickPicksText.shortUnplayedLimit
    }

    public static func matches(_ row: MiniPlayerQuickPickRow, query: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return true }
        if row.title.lowercased().contains(needle) { return true }
        if let show = row.show, show.lowercased().contains(needle) { return true }
        return false
    }

    public static func visibleRows(_ rows: [MiniPlayerQuickPickRow], query: String) -> [MiniPlayerQuickPickRow] {
        rows.filter { matches($0, query: query) }
    }

    public static func queueNeed(isCurrent: Bool, isInQueue: Bool, isUpNext: Bool) -> MiniPlayerQuickPickQueueNeed {
        if isCurrent { return .none }
        if !isInQueue { return .append }
        return isUpNext ? .none : .moveToEnd
    }

    public static func queueMatchesReplacement(queueIDs: [UUID], currentID: UUID?, pickIDs: [UUID]) -> Bool {
        guard let first = pickIDs.first else { return false }
        return queueIDs == pickIDs && currentID == first
    }

    public static func playStartIndex(_ rows: [MiniPlayerQuickPickRow]) -> Int? {
        if let current = rows.firstIndex(where: { $0.isCurrent }) { return current }
        return rows.isEmpty ? nil : 0
    }

    public static func detailText(_ row: MiniPlayerQuickPickRow) -> String {
        var parts: [String] = []
        if row.isCurrent {
            parts.append(row.isPlaying ? "Playing" : "Current")
        } else if let position = row.resumePosition, position > 0 {
            parts.append("Resume at \(MiniPlayerTimeText.clock(position))")
        } else {
            parts.append(row.status.title)
        }
        if row.duration > 0 {
            parts.append(MiniPlayerTimeText.clock(row.duration))
        }
        if row.isUpNext { parts.append("In Up Next") }
        if row.isFavorite { parts.append("Favorite") }
        if row.isListenLater { parts.append("Listen Later") }
        return parts.joined(separator: ", ")
    }

    public static func summaryText(pick: String, total: Int, visible: Int, query: String, totalDuration: TimeInterval) -> String {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if total == 0 { return MiniPlayerQuickPicksText.emptyPick(pick) }
        if visible == 0 { return MiniPlayerQuickPicksText.noSearchMatch(trimmed, pick: pick) }
        let count = visible == total ? MiniPlayerQuickPicksText.countText(total) : "\(visible) of \(MiniPlayerQuickPicksText.countText(total))"
        guard totalDuration > 0 else { return "\(pick): \(count)" }
        return "\(pick): \(count), \(MiniPlayerTimeText.clock(totalDuration)) total"
    }

    public static func badgeText(unplayedCount: Int) -> String {
        unplayedCount > 0 ? "\(unplayedCount)" : MiniPlayerQuickPicksText.idleBadge
    }

    public static func buttonHelp(unplayedCount: Int, inProgressCount: Int, smartPlaylistCount: Int) -> String {
        "Quick Picks, \(MiniPlayerQuickPicksText.countText(unplayedCount)) unplayed, \(inProgressCount) in progress, \(smartPlaylistCount) smart playlists"
    }

    public static func signature(sourceID: String, query: String, currentTrackID: UUID?, rowIDs: [UUID]) -> String {
        [
            sourceID,
            query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
            currentTrackID?.uuidString ?? "none",
            rowIDs.map(\.uuidString).joined(separator: ",")
        ].joined(separator: "|")
    }
}
