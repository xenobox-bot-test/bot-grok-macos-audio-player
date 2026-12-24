import Foundation

public struct Bookmark: Identifiable, Equatable, Hashable, Sendable, Codable {
    public let id: UUID
    public let trackID: UUID
    public let title: String
    public let time: TimeInterval
    public let note: String?

    public init(id: UUID = UUID(), trackID: UUID, title: String? = nil, time: TimeInterval, note: String? = nil) {
        self.id = id
        self.trackID = trackID
        self.time = time.isFinite ? max(0, time) : 0
        self.title = Bookmark.normalizedTitle(title, for: self.time)
        self.note = Bookmark.normalizedNote(note)
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case trackID
        case title
        case time
        case note
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try container.decode(UUID.self, forKey: .id),
            trackID: try container.decode(UUID.self, forKey: .trackID),
            title: try container.decodeIfPresent(String.self, forKey: .title),
            time: try container.decode(TimeInterval.self, forKey: .time),
            note: try container.decodeIfPresent(String.self, forKey: .note)
        )
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(trackID, forKey: .trackID)
        try container.encode(title, forKey: .title)
        try container.encode(time, forKey: .time)
        try container.encodeIfPresent(note, forKey: .note)
    }

    public static func normalizedTitle(_ title: String?, for time: TimeInterval) -> String {
        guard let title else { return defaultTitle(for: time) }
        let collapsed = title
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return collapsed.isEmpty ? defaultTitle(for: time) : collapsed
    }

    public static func normalizedNote(_ note: String?) -> String? {
        guard let note else { return nil }
        let collapsed = note
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        return collapsed.isEmpty ? nil : collapsed
    }

    public static func defaultTitle(for time: TimeInterval) -> String {
        let total = Int(max(0, time).rounded(.down))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "Bookmark %d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "Bookmark %d:%02d", minutes, seconds)
    }
}

public struct BookmarkStore: Equatable, Sendable {
    public private(set) var bookmarks: [Bookmark]

    public init(bookmarks: [Bookmark] = []) {
        var seen = Set<UUID>()
        self.bookmarks = BookmarkStore.sorted(bookmarks.filter { seen.insert($0.id).inserted })
    }

    @discardableResult
    public mutating func add(_ bookmark: Bookmark) -> Bool {
        guard !bookmarks.contains(where: { $0.id == bookmark.id }) else { return false }
        bookmarks.append(bookmark)
        bookmarks = BookmarkStore.sorted(bookmarks)
        return true
    }

    @discardableResult
    public mutating func addBookmark(trackID: UUID, at time: TimeInterval, title: String? = nil, note: String? = nil) -> Bookmark? {
        let bookmark = Bookmark(trackID: trackID, title: title, time: time, note: note)
        guard !bookmarks.contains(where: { $0.trackID == trackID && $0.time == bookmark.time }) else { return nil }
        add(bookmark)
        return bookmark
    }

    @discardableResult
    public mutating func rename(id: UUID, title: String) -> Bookmark? {
        guard let index = bookmarks.firstIndex(where: { $0.id == id }) else { return nil }
        let existing = bookmarks[index]
        let updated = Bookmark(id: existing.id, trackID: existing.trackID, title: title, time: existing.time, note: existing.note)
        bookmarks[index] = updated
        return updated
    }

    @discardableResult
    public mutating func updateNote(id: UUID, note: String?) -> Bookmark? {
        guard let index = bookmarks.firstIndex(where: { $0.id == id }) else { return nil }
        let existing = bookmarks[index]
        let updated = Bookmark(id: existing.id, trackID: existing.trackID, title: existing.title, time: existing.time, note: note)
        bookmarks[index] = updated
        return updated
    }

    @discardableResult
    public mutating func remove(id: UUID) -> Bookmark? {
        guard let index = bookmarks.firstIndex(where: { $0.id == id }) else { return nil }
        return bookmarks.remove(at: index)
    }

    public func bookmark(for trackID: UUID, at time: TimeInterval) -> Bookmark? {
        let normalizedTime = time.isFinite ? max(0, time) : 0
        return bookmarks.first { $0.trackID == trackID && $0.time == normalizedTime }
    }

    public func bookmarks(for trackID: UUID) -> [Bookmark] {
        bookmarks.filter { $0.trackID == trackID }
    }

    public func bookmark(id: UUID) -> Bookmark? {
        bookmarks.first { $0.id == id }
    }

    public mutating func removeAll(for trackID: UUID) {
        bookmarks.removeAll { $0.trackID == trackID }
    }

    static func sorted(_ bookmarks: [Bookmark]) -> [Bookmark] {
        bookmarks.sorted { lhs, rhs in
            if lhs.trackID != rhs.trackID { return lhs.trackID.uuidString < rhs.trackID.uuidString }
            if lhs.time != rhs.time { return lhs.time < rhs.time }
            return lhs.id.uuidString < rhs.id.uuidString
        }
    }
}
