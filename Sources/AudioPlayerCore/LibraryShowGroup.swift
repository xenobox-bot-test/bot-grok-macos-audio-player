import Foundation

public struct LibraryShowGroup: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let tracks: [AudioTrack]

    public init(id: String, title: String, tracks: [AudioTrack]) {
        self.id = id
        self.title = title
        self.tracks = tracks
    }

    public var trackCount: Int { tracks.count }

    public var totalDuration: TimeInterval {
        tracks.reduce(0) { $0 + max(0, $1.duration) }
    }

    public var countText: String {
        trackCount == 1 ? "1 track" : "\(trackCount) tracks"
    }
}

public enum LibraryShowGrouping {
    public static let unknownShowID = "unknown-show"
    public static let unknownShowTitle = "No Show or Artist"
    public static let pinnedGroupID = "pinned-tracks"
    public static let pinnedGroupTitle = "Pinned"

    public static func groups(from tracks: [AudioTrack]) -> [LibraryShowGroup] {
        var order: [String] = []
        var buckets: [String: [AudioTrack]] = [:]
        var titles: [String: String] = [:]
        for track in tracks {
            let id = ShowIdentity.key(for: track) ?? unknownShowID
            if buckets[id] == nil {
                order.append(id)
                titles[id] = ShowIdentity.name(for: track) ?? unknownShowTitle
            }
            buckets[id, default: []].append(track)
        }
        return order.map { id in
            LibraryShowGroup(id: id, title: titles[id] ?? unknownShowTitle, tracks: buckets[id] ?? [])
        }
    }

    public static func durationText(_ duration: TimeInterval) -> String {
        guard duration.isFinite, duration >= 1 else { return "0 min" }
        let totalMinutes = Int((duration / 60).rounded(.down))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 {
            return minutes > 0 ? "\(hours) hr \(minutes) min" : "\(hours) hr"
        }
        if totalMinutes > 0 {
            return "\(totalMinutes) min"
        }
        return "\(Int(duration.rounded(.down))) sec"
    }

    public static func summaryText(for group: LibraryShowGroup) -> String {
        "\(group.countText), \(durationText(group.totalDuration))"
    }
}
