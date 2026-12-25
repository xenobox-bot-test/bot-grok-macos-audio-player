import Foundation

public struct TrackRating: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var trackID: UUID
    public var stars: Int

    public var id: UUID { trackID }

    public init(trackID: UUID, stars: Int) {
        self.trackID = trackID
        self.stars = stars
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        trackID = try container.decode(UUID.self, forKey: .trackID)
        stars = try container.decode(Int.self, forKey: .stars)
    }
}

public enum TrackRatingLog {
    public static let minimumStars = 1
    public static let maximumStars = 5
    public static let starChoices = [1, 2, 3, 4, 5]

    public static func isValid(_ stars: Int) -> Bool {
        stars >= minimumStars && stars <= maximumStars
    }

    public static func normalized(_ ratings: [TrackRating]) -> [TrackRating] {
        var seen = Set<UUID>()
        var result: [TrackRating] = []
        for rating in ratings where isValid(rating.stars) {
            guard seen.insert(rating.trackID).inserted else { continue }
            result.append(rating)
        }
        return result
    }

    public static func stars(for trackID: UUID, in ratings: [TrackRating]) -> Int? {
        ratings.first { $0.trackID == trackID && isValid($0.stars) }?.stars
    }

    public static func setting(_ stars: Int, for trackID: UUID, in ratings: [TrackRating]) -> [TrackRating] {
        guard isValid(stars) else { return normalized(ratings) }
        var result = normalized(ratings).filter { $0.trackID != trackID }
        result.append(TrackRating(trackID: trackID, stars: stars))
        return result
    }

    public static func clearing(_ trackID: UUID, in ratings: [TrackRating]) -> [TrackRating] {
        normalized(ratings).filter { $0.trackID != trackID }
    }

    public static func keeping(trackIDs present: Set<UUID>, in ratings: [TrackRating]) -> [TrackRating] {
        normalized(ratings).filter { present.contains($0.trackID) }
    }

    public static func starsByTrack(_ ratings: [TrackRating]) -> [UUID: Int] {
        var result: [UUID: Int] = [:]
        for rating in normalized(ratings) {
            result[rating.trackID] = rating.stars
        }
        return result
    }

    public static func badgeText(stars: Int) -> String {
        String(repeating: "★", count: max(0, min(stars, maximumStars)))
    }

    public static func starsText(_ stars: Int) -> String {
        stars == 1 ? "1 star" : "\(stars) stars"
    }

    public static func choiceTitle(stars: Int, current: Int?) -> String {
        let label = badgeText(stars: stars) + " " + starsText(stars)
        return current == stars ? label + " (current)" : label
    }
}

public enum LibraryRatingFilter: String, Codable, CaseIterable, Identifiable, Sendable {
    case anyRating
    case unrated
    case threeStarsOrMore
    case fourStarsOrMore
    case fiveStars

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .anyRating: return "Any Rating"
        case .unrated: return "Not Rated"
        case .threeStarsOrMore: return "3 Stars or More"
        case .fourStarsOrMore: return "4 Stars or More"
        case .fiveStars: return "5 Stars"
        }
    }

    public var isActive: Bool {
        self != .anyRating
    }

    public func includes(stars: Int?) -> Bool {
        switch self {
        case .anyRating:
            return true
        case .unrated:
            return stars == nil
        case .threeStarsOrMore:
            return (stars ?? 0) >= 3
        case .fourStarsOrMore:
            return (stars ?? 0) >= 4
        case .fiveStars:
            return stars == 5
        }
    }

    public func filtered(_ tracks: [AudioTrack], stars: (UUID) -> Int?) -> [AudioTrack] {
        guard isActive else { return tracks }
        return tracks.filter { includes(stars: stars($0.id)) }
    }

    public static func stored(_ rawValue: String?) -> LibraryRatingFilter {
        guard let rawValue, let filter = LibraryRatingFilter(rawValue: rawValue) else { return .anyRating }
        return filter
    }
}

public enum TrackRatingSort {
    public static func sorted(_ tracks: [AudioTrack], highestFirst: Bool, stars: (UUID) -> Int?) -> [AudioTrack] {
        tracks.enumerated()
            .sorted { lhs, rhs in
                let left = stars(lhs.element.id)
                let right = stars(rhs.element.id)
                switch (left, right) {
                case (nil, nil):
                    return lhs.offset < rhs.offset
                case (nil, _):
                    return false
                case (_, nil):
                    return true
                case let (leftStars?, rightStars?):
                    if leftStars != rightStars {
                        return highestFirst ? leftStars > rightStars : leftStars < rightStars
                    }
                    return lhs.offset < rhs.offset
                }
            }
            .map(\.element)
    }
}
