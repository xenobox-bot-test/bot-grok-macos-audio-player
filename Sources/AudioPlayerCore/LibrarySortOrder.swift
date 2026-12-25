import Foundation

public enum LibrarySortOrder: String, Codable, CaseIterable, Identifiable, Sendable {
    case libraryOrder
    case titleAscending
    case titleDescending
    case showAscending
    case showDescending
    case shortestFirst
    case longestFirst
    case recentlyPlayedFirst
    case highestRatedFirst
    case lowestRatedFirst

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .libraryOrder: return "Library Order"
        case .titleAscending: return "Title A to Z"
        case .titleDescending: return "Title Z to A"
        case .showAscending: return "Show or Artist A to Z"
        case .showDescending: return "Show or Artist Z to A"
        case .shortestFirst: return "Shortest First"
        case .longestFirst: return "Longest First"
        case .recentlyPlayedFirst: return "Recently Played First"
        case .highestRatedFirst: return "Highest Rated First"
        case .lowestRatedFirst: return "Lowest Rated First"
        }
    }

    public static func stored(_ rawValue: String?) -> LibrarySortOrder {
        guard let rawValue, let order = LibrarySortOrder(rawValue: rawValue) else { return .libraryOrder }
        return order
    }

    public func sorted(_ tracks: [AudioTrack], lastPlayedAt: (UUID) -> Date? = { _ in nil }, stars: (UUID) -> Int? = { _ in nil }) -> [AudioTrack] {
        guard self != .libraryOrder else { return tracks }
        if self == .highestRatedFirst || self == .lowestRatedFirst {
            return TrackRatingSort.sorted(tracks, highestFirst: self == .highestRatedFirst, stars: stars)
        }
        return tracks.enumerated()
            .sorted { lhs, rhs in
                if let precedes = precedes(lhs.element, rhs.element, lastPlayedAt: lastPlayedAt) {
                    return precedes
                }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    private func precedes(_ lhs: AudioTrack, _ rhs: AudioTrack, lastPlayedAt: (UUID) -> Date?) -> Bool? {
        switch self {
        case .libraryOrder:
            return nil
        case .titleAscending:
            return LibrarySortOrder.textPrecedes(lhs.title, rhs.title, ascending: true)
        case .titleDescending:
            return LibrarySortOrder.textPrecedes(lhs.title, rhs.title, ascending: false)
        case .showAscending:
            return LibrarySortOrder.optionalTextPrecedes(ShowIdentity.name(for: lhs), ShowIdentity.name(for: rhs), ascending: true)
        case .showDescending:
            return LibrarySortOrder.optionalTextPrecedes(ShowIdentity.name(for: lhs), ShowIdentity.name(for: rhs), ascending: false)
        case .shortestFirst:
            return LibrarySortOrder.numberPrecedes(lhs.duration, rhs.duration, ascending: true)
        case .longestFirst:
            return LibrarySortOrder.numberPrecedes(lhs.duration, rhs.duration, ascending: false)
        case .recentlyPlayedFirst:
            return LibrarySortOrder.datePrecedesLatestFirst(lastPlayedAt(lhs.id), lastPlayedAt(rhs.id))
        case .highestRatedFirst, .lowestRatedFirst:
            return nil
        }
    }

    static func textPrecedes(_ lhs: String, _ rhs: String, ascending: Bool) -> Bool? {
        let result = lhs.localizedStandardCompare(rhs)
        guard result != .orderedSame else { return nil }
        return ascending ? result == .orderedAscending : result == .orderedDescending
    }

    static func optionalTextPrecedes(_ lhs: String?, _ rhs: String?, ascending: Bool) -> Bool? {
        switch (lhs, rhs) {
        case (nil, nil): return nil
        case (nil, _): return false
        case (_, nil): return true
        case let (left?, right?): return textPrecedes(left, right, ascending: ascending)
        }
    }

    static func numberPrecedes(_ lhs: Double, _ rhs: Double, ascending: Bool) -> Bool? {
        guard lhs != rhs else { return nil }
        return ascending ? lhs < rhs : lhs > rhs
    }

    static func datePrecedesLatestFirst(_ lhs: Date?, _ rhs: Date?) -> Bool? {
        switch (lhs, rhs) {
        case (nil, nil): return nil
        case (nil, _): return false
        case (_, nil): return true
        case let (left?, right?):
            guard left != right else { return nil }
            return left > right
        }
    }
}
