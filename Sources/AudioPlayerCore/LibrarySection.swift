import Foundation

public enum LibrarySection: String, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case allTracks
    case podcasts
    case music
    case favorites
    case recentlyPlayed
    case unplayed
    case inProgress
    case queue
    case failed

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .allTracks: return "All Tracks"
        case .podcasts: return "Podcasts"
        case .music: return "Music"
        case .favorites: return "Favorites"
        case .recentlyPlayed: return "Recently Played"
        case .unplayed: return "Unplayed"
        case .inProgress: return "In Progress"
        case .queue: return "Up Next"
        case .failed: return "Failed"
        }
    }

    public var systemImage: String {
        switch self {
        case .allTracks: return "music.note.list"
        case .podcasts: return "mic"
        case .music: return "music.note"
        case .favorites: return "star"
        case .recentlyPlayed: return "clock.arrow.circlepath"
        case .unplayed: return "circle.fill"
        case .inProgress: return "circle.lefthalf.filled"
        case .queue: return "list.bullet"
        case .failed: return "exclamationmark.triangle"
        }
    }

    public func tracks(library: [AudioTrack], queue: [AudioTrack], search: String, favoriteIDs: Set<UUID> = []) -> [AudioTrack] {
        let source: [AudioTrack]
        switch self {
        case .allTracks:
            source = library
        case .podcasts:
            source = library.filter { $0.kind == .podcast }
        case .music:
            source = library.filter { $0.kind == .music }
        case .favorites:
            var seen = Set<UUID>()
            source = (library + queue).filter { seen.insert($0.id).inserted && favoriteIDs.contains($0.id) }
        case .recentlyPlayed, .unplayed, .inProgress:
            source = []
        case .queue:
            source = queue
        case .failed:
            source = library
        }
        return LibrarySection.filter(source, search: search)
    }

    public static func filter(_ tracks: [AudioTrack], search: String) -> [AudioTrack] {
        let query = search
            .replacingOccurrences(of: "\u{200B}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .precomposedStringWithCanonicalMapping
            .lowercased()
        guard !query.isEmpty else { return tracks }
        return tracks.filter { track in
            [track.title, track.artist ?? "", track.album ?? ""].contains { field in
                field.precomposedStringWithCanonicalMapping.lowercased().contains(query)
            }
        }
    }
}
