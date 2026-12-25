import Foundation

public enum AllBookmarksSort: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case trackThenTime
    case title
    case timeInTrack
    case showThenTrack

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .trackThenTime: return "Track and Time"
        case .title: return "Bookmark Title"
        case .timeInTrack: return "Time in Track"
        case .showThenTrack: return "Show and Track"
        }
    }
}

public struct AllBookmarksPreferences: Codable, Equatable, Hashable, Sendable {
    public static let standard = AllBookmarksPreferences(sort: .trackThenTime, showsOnlyWithNotes: false)

    public var sort: AllBookmarksSort
    public var showsOnlyWithNotes: Bool

    public init(sort: AllBookmarksSort = .trackThenTime, showsOnlyWithNotes: Bool = false) {
        self.sort = sort
        self.showsOnlyWithNotes = showsOnlyWithNotes
    }

    private enum CodingKeys: String, CodingKey {
        case sort
        case showsOnlyWithNotes
    }

    public init(from decoder: Decoder) throws {
        guard let container = try? decoder.container(keyedBy: CodingKeys.self) else {
            self = .standard
            return
        }
        let rawSort = ((try? container.decodeIfPresent(String.self, forKey: .sort)) ?? nil) ?? ""
        sort = AllBookmarksSort(rawValue: rawSort) ?? .trackThenTime
        showsOnlyWithNotes = ((try? container.decodeIfPresent(Bool.self, forKey: .showsOnlyWithNotes)) ?? nil) ?? false
    }
}

public struct AllBookmarksEntry: Equatable, Hashable, Sendable, Identifiable {
    public var bookmark: Bookmark
    public var trackTitle: String?
    public var showKey: String?
    public var showName: String?

    public var id: UUID { bookmark.id }
    public var trackID: UUID { bookmark.trackID }
    public var isTrackAvailable: Bool { trackTitle != nil }

    public init(bookmark: Bookmark, trackTitle: String?, showKey: String?, showName: String?) {
        self.bookmark = bookmark
        self.trackTitle = trackTitle
        self.showKey = showKey
        self.showName = showName
    }

    public var displayTrackTitle: String {
        trackTitle ?? "Missing track"
    }

    public var displayShowName: String {
        showName ?? "No show"
    }
}

public struct AllBookmarksShowOption: Equatable, Hashable, Sendable, Identifiable {
    public var key: String
    public var name: String
    public var bookmarkCount: Int

    public var id: String { key }

    public init(key: String, name: String, bookmarkCount: Int) {
        self.key = key
        self.name = name
        self.bookmarkCount = bookmarkCount
    }
}

public enum AllBookmarksError: Error, Equatable, Sendable {
    case bookmarkMissing
    case trackMissing
    case nothingToCopy
    case nothingToDelete
    case showMissing

    public var message: String {
        switch self {
        case .bookmarkMissing: return "That bookmark no longer exists"
        case .trackMissing: return "The track for that bookmark is no longer in the library"
        case .nothingToCopy: return "No bookmarks to copy"
        case .nothingToDelete: return "No bookmarks to delete"
        case .showMissing: return "That show has no bookmarks anymore"
        }
    }
}

public enum AllBookmarksLog {
    public static func entries(
        bookmarks: [Bookmark],
        tracks: [AudioTrack],
        title: (AudioTrack) -> String
    ) -> [AllBookmarksEntry] {
        var byID: [UUID: AudioTrack] = [:]
        for track in tracks where byID[track.id] == nil {
            byID[track.id] = track
        }
        return bookmarks.map { bookmark in
            guard let track = byID[bookmark.trackID] else {
                return AllBookmarksEntry(bookmark: bookmark, trackTitle: nil, showKey: nil, showName: nil)
            }
            let show = CatchUpPlanner.showKeyAndName(for: track)
            return AllBookmarksEntry(bookmark: bookmark, trackTitle: title(track), showKey: show.key, showName: show.name)
        }
    }

    public static func showOptions(in entries: [AllBookmarksEntry]) -> [AllBookmarksShowOption] {
        var counts: [String: Int] = [:]
        var names: [String: String] = [:]
        for entry in entries {
            guard let key = entry.showKey, let name = entry.showName else { continue }
            counts[key, default: 0] += 1
            if names[key] == nil { names[key] = name }
        }
        return counts.keys.map { key in
            AllBookmarksShowOption(key: key, name: names[key] ?? key, bookmarkCount: counts[key] ?? 0)
        }
        .sorted { lhs, rhs in
            let order = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            if order != .orderedSame { return order == .orderedAscending }
            return lhs.key < rhs.key
        }
    }

    public static func filtered(
        _ entries: [AllBookmarksEntry],
        search: String,
        showKey: String?,
        onlyWithNotes: Bool
    ) -> [AllBookmarksEntry] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return entries.filter { entry in
            if onlyWithNotes, (entry.bookmark.note ?? "").isEmpty { return false }
            if let showKey, entry.showKey != showKey { return false }
            guard !query.isEmpty else { return true }
            let fields = [entry.bookmark.title, entry.bookmark.note ?? "", entry.displayTrackTitle, entry.showName ?? ""]
            return fields.contains { $0.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
    }

    public static func sorted(_ entries: [AllBookmarksEntry], by sort: AllBookmarksSort) -> [AllBookmarksEntry] {
        entries.sorted { lhs, rhs in
            switch sort {
            case .trackThenTime:
                if let order = compareText(lhs.displayTrackTitle, rhs.displayTrackTitle) { return order }
                if lhs.bookmark.time != rhs.bookmark.time { return lhs.bookmark.time < rhs.bookmark.time }
            case .title:
                if let order = compareText(lhs.bookmark.title, rhs.bookmark.title) { return order }
                if let order = compareText(lhs.displayTrackTitle, rhs.displayTrackTitle) { return order }
            case .timeInTrack:
                if lhs.bookmark.time != rhs.bookmark.time { return lhs.bookmark.time < rhs.bookmark.time }
                if let order = compareText(lhs.displayTrackTitle, rhs.displayTrackTitle) { return order }
            case .showThenTrack:
                if let order = compareText(lhs.displayShowName, rhs.displayShowName) { return order }
                if let order = compareText(lhs.displayTrackTitle, rhs.displayTrackTitle) { return order }
                if lhs.bookmark.time != rhs.bookmark.time { return lhs.bookmark.time < rhs.bookmark.time }
            }
            return lhs.bookmark.id.uuidString < rhs.bookmark.id.uuidString
        }
    }

    private static func compareText(_ lhs: String, _ rhs: String) -> Bool? {
        let order = lhs.localizedCaseInsensitiveCompare(rhs)
        if order == .orderedSame { return nil }
        return order == .orderedAscending
    }

    public static func summaryText(shownCount: Int, totalCount: Int, trackCount: Int) -> String {
        let bookmarks = totalCount == 1 ? "1 bookmark" : "\(totalCount) bookmarks"
        let tracks = trackCount == 1 ? "1 track" : "\(trackCount) tracks"
        if shownCount == totalCount {
            return "\(bookmarks) in \(tracks)"
        }
        return "Showing \(shownCount) of \(bookmarks) in \(tracks)"
    }

    public static func trackCount(in entries: [AllBookmarksEntry]) -> Int {
        Set(entries.map(\.trackID)).count
    }

    public static func clock(_ time: TimeInterval) -> String {
        guard time.isFinite, time > 0 else { return "0:00" }
        let total = Int(time.rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%d:%02d", minutes, seconds)
    }

    public static func markdown(for entries: [AllBookmarksEntry]) -> String {
        guard !entries.isEmpty else { return "" }
        var lines = ["# Bookmarks", ""]
        var currentTrack: UUID?
        for entry in entries {
            if entry.trackID != currentTrack {
                if currentTrack != nil { lines.append("") }
                var header = "## \(entry.displayTrackTitle)"
                if let show = entry.showName, show != entry.displayTrackTitle {
                    header += " (\(show))"
                }
                lines.append(header)
                currentTrack = entry.trackID
            }
            var line = "- \(clock(entry.bookmark.time)) \(entry.bookmark.title)"
            if let note = entry.bookmark.note, !note.isEmpty {
                let flat = note.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
                line += ": \(flat)"
            }
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }

    public static func copiedStatusText(count: Int) -> String {
        count == 1 ? "Copied 1 bookmark as Markdown" : "Copied \(count) bookmarks as Markdown"
    }

    public static func deletedStatusText(count: Int) -> String {
        count == 1 ? "Deleted 1 bookmark" : "Deleted \(count) bookmarks"
    }
}
