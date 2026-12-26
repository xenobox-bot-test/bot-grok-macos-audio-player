import Foundation

public enum MiniPlayerHistoryFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case unfinished

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All Recent"
        case .unfinished: return "Unfinished"
        }
    }
}

public enum MiniPlayerHistoryProgress: Equatable, Sendable {
    case notStarted
    case inProgress(position: TimeInterval)
    case completed

    public var isUnfinished: Bool {
        if case .inProgress = self { return true }
        return false
    }
}

public struct MiniPlayerHistoryRow: Equatable, Identifiable, Sendable {
    public var trackID: UUID
    public var title: String
    public var show: String?
    public var playCount: Int
    public var lastPlayedAt: Date
    public var duration: TimeInterval
    public var progress: MiniPlayerHistoryProgress
    public var isCurrent: Bool

    public var id: UUID { trackID }

    public init(
        trackID: UUID,
        title: String,
        show: String?,
        playCount: Int,
        lastPlayedAt: Date,
        duration: TimeInterval,
        progress: MiniPlayerHistoryProgress,
        isCurrent: Bool
    ) {
        self.trackID = trackID
        self.title = title
        self.show = show
        self.playCount = playCount
        self.lastPlayedAt = lastPlayedAt
        self.duration = duration
        self.progress = progress
        self.isCurrent = isCurrent
    }

    public var resumePosition: TimeInterval? {
        if case .inProgress(let position) = progress, position > 0 { return position }
        return nil
    }
}

public enum MiniPlayerListeningHistory {
    public static func showName(album: String?, artist: String?) -> String? {
        let albumName = album?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !albumName.isEmpty { return albumName }
        let artistName = artist?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return artistName.isEmpty ? nil : artistName
    }

    public static func displayTitle(show: String?, title: String) -> String {
        let episode = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let show, !show.isEmpty, show != episode else { return episode }
        return episode.isEmpty ? show : "\(show) — \(episode)"
    }

    public static func progress(
        status: ListeningStatus,
        savedPosition: TimeInterval?,
        currentPosition: TimeInterval?,
        duration: TimeInterval
    ) -> MiniPlayerHistoryProgress {
        if status == .played { return .completed }
        let position = currentPosition ?? savedPosition
        if let position, position.isFinite, position > 0 {
            if duration > 0, position >= duration { return .completed }
            return .inProgress(position: position)
        }
        if status == .inProgress { return .inProgress(position: 0) }
        return .notStarted
    }

    public static func progressText(_ row: MiniPlayerHistoryRow) -> String {
        switch row.progress {
        case .completed:
            return "Played"
        case .notStarted:
            return row.duration > 0 ? "Not started, \(MiniPlayerTimeText.clock(row.duration))" : "Not started"
        case .inProgress(let position):
            guard position > 0 else { return "In Progress" }
            let start = MiniPlayerTimeText.clock(position)
            guard row.duration > 0 else { return "Resume at \(start)" }
            let left = MiniPlayerTimeText.clock(MiniPlayerTimeText.remaining(currentTime: position, duration: row.duration))
            return "\(start) of \(MiniPlayerTimeText.clock(row.duration)), \(left) left"
        }
    }

    public static func fraction(_ row: MiniPlayerHistoryRow) -> Double {
        switch row.progress {
        case .completed: return 1
        case .notStarted: return 0
        case .inProgress(let position): return MiniPlayerTimeText.fraction(currentTime: position, duration: row.duration)
        }
    }

    public static func recencyText(_ row: MiniPlayerHistoryRow, now: Date) -> String {
        ListeningHistoryFormatting.detailText(playCount: row.playCount, lastPlayedAt: row.lastPlayedAt, now: now)
    }

    public static func matches(_ row: MiniPlayerHistoryRow, query: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return true }
        if row.title.localizedCaseInsensitiveContains(needle) { return true }
        if let show = row.show, show.localizedCaseInsensitiveContains(needle) { return true }
        return false
    }

    public static func visibleRows(
        _ rows: [MiniPlayerHistoryRow],
        filter: MiniPlayerHistoryFilter,
        query: String
    ) -> [MiniPlayerHistoryRow] {
        rows.filter { row in
            (filter == .all || row.progress.isUnfinished) && matches(row, query: query)
        }
    }

    public static func unfinishedCount(_ rows: [MiniPlayerHistoryRow]) -> Int {
        rows.filter { $0.progress.isUnfinished }.count
    }

    public static func badgeText(total: Int, unfinished: Int) -> String {
        if unfinished > 0 { return "\(unfinished)" }
        if total > 0 { return "\(total)" }
        return "History"
    }

    public static func summaryText(total: Int, unfinished: Int, visible: Int, filter: MiniPlayerHistoryFilter, query: String) -> String {
        guard total > 0 else { return MiniPlayerListeningHistoryText.emptyHistory }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if visible == 0 {
            if !trimmed.isEmpty { return "No history matches “\(trimmed)”" }
            if filter == .unfinished { return "No unfinished episodes in your history" }
        }
        let recent = total == 1 ? "1 recent" : "\(total) recent"
        return "\(recent), \(unfinished) unfinished"
    }

    public static func resumeActionTitle(_ row: MiniPlayerHistoryRow, isPlaying: Bool = true) -> String {
        if row.isCurrent, isPlaying { return "Playing" }
        if let position = row.resumePosition { return "Resume \(MiniPlayerTimeText.clock(position))" }
        if row.progress == .completed { return "Play Again" }
        return "Play"
    }

    public static func signature(
        currentTrackID: UUID?,
        filter: MiniPlayerHistoryFilter,
        query: String,
        rows: [MiniPlayerHistoryRow]
    ) -> String {
        let entries = rows.map { row -> String in
            "\(row.trackID.uuidString):\(row.playCount):\(Int(row.lastPlayedAt.timeIntervalSince1970))"
        }
        return ([currentTrackID?.uuidString ?? "-", filter.rawValue, query] + entries).joined(separator: "|")
    }
}

public enum MiniPlayerListeningHistoryText {
    public static let title = "Listening History"
    public static let emptyHistory = "Nothing played yet"
    public static let searchPlaceholder = "Search history"
    public static let clearTitle = "Clear History"
    public static let startOverTitle = "Start Over"

    public static func resumed(_ name: String, at position: TimeInterval) -> String {
        "Resumed \(name) at \(MiniPlayerTimeText.clock(position))"
    }

    public static func started(_ name: String) -> String {
        "Playing \(name) from the start"
    }

    public static func startedOver(_ name: String) -> String {
        "Started \(name) over from 0:00"
    }

    public static func alreadyPlaying(_ name: String) -> String {
        "\(name) is already playing"
    }

    public static func couldNotPlay(_ name: String) -> String {
        "Could not play \(name)"
    }

    public static func removed(_ name: String) -> String {
        "Removed \(name) from history"
    }

    public static func cleared(_ count: Int) -> String {
        count == 1 ? "Cleared 1 entry from history" : "Cleared \(count) entries from history"
    }
}
