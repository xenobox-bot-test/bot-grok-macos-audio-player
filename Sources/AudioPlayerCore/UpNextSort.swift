import Foundation

public enum UpNextSortOrder: String, CaseIterable, Sendable {
    case reverse
    case shortestFirst
    case longestFirst
    case unplayedFirst

    public var title: String {
        switch self {
        case .reverse: return "Reverse Order"
        case .shortestFirst: return "Shortest First"
        case .longestFirst: return "Longest First"
        case .unplayedFirst: return "Unplayed First"
        }
    }

    public var pastTenseDescription: String {
        switch self {
        case .reverse: return "reversed Up Next"
        case .shortestFirst: return "sorted Up Next by shortest first"
        case .longestFirst: return "sorted Up Next by longest first"
        case .unplayedFirst: return "moved unplayed tracks to the front of Up Next"
        }
    }
}

public enum UpNextSort {
    public static func sortedIDs(
        _ upcomingIDs: [UUID],
        by order: UpNextSortOrder,
        duration: (UUID) -> TimeInterval,
        isPlayed: (UUID) -> Bool
    ) -> [UUID] {
        switch order {
        case .reverse:
            return upcomingIDs.reversed()
        case .shortestFirst:
            return stableSort(upcomingIDs) { duration($0) < duration($1) }
        case .longestFirst:
            return stableSort(upcomingIDs) { duration($0) > duration($1) }
        case .unplayedFirst:
            return upcomingIDs.filter { !isPlayed($0) } + upcomingIDs.filter { isPlayed($0) }
        }
    }

    private static func stableSort(_ ids: [UUID], isBefore: (UUID, UUID) -> Bool) -> [UUID] {
        ids.enumerated()
            .sorted { lhs, rhs in
                if isBefore(lhs.element, rhs.element) { return true }
                if isBefore(rhs.element, lhs.element) { return false }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    public static func sortedText(order: UpNextSortOrder, count: Int) -> String {
        let description = order.pastTenseDescription
        let tracks = count == 1 ? "1 track" : "\(count) tracks"
        return "\(description.prefix(1).uppercased())\(description.dropFirst()) (\(tracks))"
    }

    public static let restoredText = "Restored the previous Up Next order"

    public static func menuHelp(upcomingCount: Int) -> String {
        upcomingCount < 2 ? "Up Next needs at least two tracks to sort" : "Reorder the \(upcomingCount) tracks in Up Next without changing the track playing"
    }
}
