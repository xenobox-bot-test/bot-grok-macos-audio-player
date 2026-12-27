import Foundation

public enum BookmarkTourError: Error, Equatable, LocalizedError {
    case invalid(String)

    public var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        }
    }
}

public enum BookmarkTourItemStatus: String, Codable, CaseIterable, Identifiable, Sendable {
    case pending
    case reviewed
    case skipped

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pending: return "Not reviewed"
        case .reviewed: return "Reviewed"
        case .skipped: return "Skipped"
        }
    }
}

public enum BookmarkTourFilter: String, Codable, CaseIterable, Identifiable, Sendable {
    case all
    case pending
    case reviewed
    case skipped
    case unavailable

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .all: return "All stops"
        case .pending: return "Not reviewed"
        case .reviewed: return "Reviewed"
        case .skipped: return "Skipped"
        case .unavailable: return "Unavailable"
        }
    }
}

public struct BookmarkTourItem: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID { bookmarkID }
    public var bookmarkID: UUID
    public var savedTitle: String
    public var status: BookmarkTourItemStatus
    public var reflection: String
    public var listenAgain: Bool? = nil
    public var autoplaySeconds: Int? = nil

    public init(bookmark: Bookmark) {
        bookmarkID = bookmark.id
        savedTitle = bookmark.title
        status = .pending
        reflection = ""
    }
}

public struct BookmarkTour: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var items: [BookmarkTourItem]
    public var currentBookmarkID: UUID?
    public var leadIn: Int
    public var filter: BookmarkTourFilter
    public var createdAt: Date
    public var updatedAt: Date
    public var followUpOf: UUID? = nil
    public var autoplay: BookmarkTourAutoplaySettings? = nil

    public var reviewedCount: Int { items.filter { $0.status == .reviewed }.count }
    public var pendingCount: Int { items.filter { $0.status == .pending }.count }
    public var isComplete: Bool { !items.isEmpty && pendingCount == 0 }
    public var progress: Double {
        items.isEmpty ? 0 : Double(items.count - pendingCount) / Double(items.count)
    }

    public static func clean(_ text: String) -> String {
        text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
    }

    public func validate() throws {
        guard !name.isEmpty, name == Self.clean(name), name.count <= 80 else {
            throw BookmarkTourError.invalid("Enter a tour name of 1 to 80 characters")
        }
        guard items.count <= 200, Set(items.map { $0.bookmarkID }).count == items.count else {
            throw BookmarkTourError.invalid("A bookmark tour can contain up to 200 different bookmarks")
        }
        guard (0...30).contains(leadIn) else {
            throw BookmarkTourError.invalid("Choose a lead-in between 0 and 30 seconds")
        }
        guard items.allSatisfy({ $0.reflection.count <= 1000 }) else {
            throw BookmarkTourError.invalid("A tour note can contain up to 1,000 characters")
        }
        if let currentBookmarkID, !items.contains(where: { $0.bookmarkID == currentBookmarkID }) {
            throw BookmarkTourError.invalid("The current stop is not in this bookmark tour")
        }
        try autoplay?.validate()
        guard items.allSatisfy({ item in
            item.autoplaySeconds.map { BookmarkTourAutoplaySettings.allowedSeconds.contains($0) } ?? true
        }) else {
            throw BookmarkTourError.invalid("Choose an autoplay time between 5 and 600 seconds for each stop")
        }
        guard followUpOf != id else {
            throw BookmarkTourError.invalid("A bookmark tour cannot be a follow-up to itself")
        }
        guard createdAt.timeIntervalSinceReferenceDate.isFinite,
              updatedAt.timeIntervalSinceReferenceDate.isFinite else {
            throw BookmarkTourError.invalid("The saved bookmark tour contains an invalid date")
        }
    }
}

public struct BookmarkTourStop: Identifiable, Equatable, Sendable {
    public var id: UUID { item.bookmarkID }
    public var item: BookmarkTourItem
    public var position: Int
    public var entry: AllBookmarksEntry?
    public var problem: String?

    public var title: String { entry?.bookmark.title ?? item.savedTitle }
    public var isAvailable: Bool { problem == nil && entry != nil }
}

public struct BookmarkTourState: Codable, Equatable, Sendable {
    public var tours: [BookmarkTour] = []
    public var selectedTourID: UUID? = nil

    public init() {}

    public var selected: BookmarkTour? {
        tours.first { $0.id == selectedTourID } ?? tours.first
    }

    public func tour(_ id: UUID) -> BookmarkTour? {
        tours.first { $0.id == id }
    }

    public func validate() throws {
        guard tours.count <= 50,
              Set(tours.map { $0.id }).count == tours.count else {
            throw BookmarkTourError.invalid("You can save up to 50 bookmark tours")
        }
        var names = Set<String>()
        for tour in tours {
            try tour.validate()
            let key = Self.key(tour.name)
            guard names.insert(key).inserted else {
                throw BookmarkTourError.invalid("A bookmark tour already uses this name")
            }
        }
        if let selectedTourID, tour(selectedTourID) == nil {
            throw BookmarkTourError.invalid("The selected bookmark tour no longer exists")
        }
    }

    public static func key(_ text: String) -> String {
        BookmarkTour.clean(text).folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
    }

    @discardableResult
    public mutating func create(name: String, bookmarks: [Bookmark], at date: Date) throws -> UUID {
        guard !bookmarks.isEmpty else {
            throw BookmarkTourError.invalid("Choose at least one bookmark for the tour")
        }
        guard Set(bookmarks.map { $0.id }).count == bookmarks.count else {
            throw BookmarkTourError.invalid("Choose each bookmark only once")
        }
        let tour = BookmarkTour(
            id: UUID(),
            name: BookmarkTour.clean(name),
            items: bookmarks.map { BookmarkTourItem(bookmark: $0) },
            currentBookmarkID: bookmarks.first?.id,
            leadIn: 0,
            filter: .all,
            createdAt: date,
            updatedAt: date
        )
        var next = self
        next.tours.append(tour)
        next.selectedTourID = tour.id
        try next.validate()
        self = next
        return tour.id
    }

    public mutating func update(_ id: UUID, at date: Date, _ body: (inout BookmarkTour) throws -> Void) throws {
        guard let index = tours.firstIndex(where: { $0.id == id }) else {
            throw BookmarkTourError.invalid("This bookmark tour no longer exists")
        }
        var next = self
        try body(&next.tours[index])
        next.tours[index].updatedAt = date
        try next.validate()
        self = next
    }

    public mutating func delete(_ id: UUID) throws {
        guard tours.contains(where: { $0.id == id }) else {
            throw BookmarkTourError.invalid("This bookmark tour no longer exists")
        }
        tours.removeAll { $0.id == id }
        if selectedTourID == id {
            selectedTourID = tours.first?.id
        }
    }

    public static func stops(
        for tour: BookmarkTour,
        entries: [AllBookmarksEntry],
        tracks: [AudioTrack]
    ) -> [BookmarkTourStop] {
        let byBookmark = Dictionary(entries.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let byTrack = Dictionary(tracks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return tour.items.enumerated().map { index, item in
            let entry = byBookmark[item.bookmarkID]
            var problem: String?
            if let entry {
                if let track = byTrack[entry.trackID] {
                    if track.duration > 0 && entry.bookmark.time > track.duration {
                        problem = "This bookmark is beyond the end of the episode"
                    }
                } else {
                    problem = "The episode for this bookmark is no longer in the library"
                }
            } else {
                problem = "This bookmark was deleted"
            }
            return BookmarkTourStop(item: item, position: index + 1, entry: entry, problem: problem)
        }
    }

    public static func visible(
        _ stops: [BookmarkTourStop],
        filter: BookmarkTourFilter,
        search: String
    ) -> [BookmarkTourStop] {
        let tokens = search.split(whereSeparator: { $0.isWhitespace }).map { key(String($0)) }
        return stops.filter { stop in
            switch filter {
            case .all: break
            case .pending: if stop.item.status != .pending { return false }
            case .reviewed: if stop.item.status != .reviewed { return false }
            case .skipped: if stop.item.status != .skipped { return false }
            case .unavailable: if stop.isAvailable { return false }
            }
            guard !tokens.isEmpty else { return true }
            let text = key([
                stop.title,
                stop.entry?.bookmark.note ?? "",
                stop.entry?.displayTrackTitle ?? "",
                stop.entry?.showName ?? "",
                stop.item.reflection
            ].joined(separator: "\n"))
            return tokens.allSatisfy { text.contains($0) }
        }
    }

    public static func markdown(tour: BookmarkTour, stops: [BookmarkTourStop], includeNotes: Bool) throws -> String {
        guard !stops.isEmpty else {
            throw BookmarkTourError.invalid("No bookmark tour stops match the current filters")
        }
        var lines = [
            "# Bookmark Tour: " + BookmarkTour.clean(tour.name),
            "",
            "Reviewed \(tour.reviewedCount) of \(tour.items.count) stops.",
            ""
        ]
        for stop in stops {
            lines.append("## \(stop.position). \(BookmarkTour.clean(stop.title))")
            lines.append("")
            lines.append("- Status: \(stop.item.status.title)")
            if let entry = stop.entry {
                var location = BookmarkTour.clean(entry.displayTrackTitle)
                if let show = entry.showName, show != entry.displayTrackTitle {
                    location = BookmarkTour.clean(show) + ", " + location
                }
                lines.append("- Episode: \(location) at \(AllBookmarksLog.clock(entry.bookmark.time))")
                if includeNotes, let note = entry.bookmark.note, !note.isEmpty {
                    lines.append("- Bookmark note: \(BookmarkTour.clean(note))")
                }
            }
            if includeNotes && !stop.item.reflection.isEmpty {
                lines.append("- Tour note: \(BookmarkTour.clean(stop.item.reflection))")
            }
            if let problem = stop.problem {
                lines.append("- Unavailable: \(problem)")
            }
            lines.append("")
        }
        return lines.joined(separator: "\n")
    }
}

public extension BookmarkTour {
    mutating func add(_ bookmarks: [Bookmark]) throws {
        guard !bookmarks.isEmpty else {
            throw BookmarkTourError.invalid("Choose at least one bookmark to add")
        }
        var seen = Set(items.map { $0.bookmarkID })
        var next = items
        for bookmark in bookmarks {
            guard seen.insert(bookmark.id).inserted else {
                throw BookmarkTourError.invalid("This tour already contains \(bookmark.title)")
            }
            next.append(BookmarkTourItem(bookmark: bookmark))
        }
        guard next.count <= 200 else {
            throw BookmarkTourError.invalid("A bookmark tour can contain up to 200 different bookmarks")
        }
        items = next
        if currentBookmarkID == nil {
            currentBookmarkID = next.first?.bookmarkID
        }
    }

    mutating func remove(_ ids: Set<UUID>) throws {
        guard !ids.isEmpty, ids.isSubset(of: Set(items.map { $0.bookmarkID })) else {
            throw BookmarkTourError.invalid("Choose stops that are still in this bookmark tour")
        }
        let oldIndex = currentBookmarkID.flatMap { current in items.firstIndex { $0.bookmarkID == current } } ?? 0
        let following = items.dropFirst(oldIndex).first { !ids.contains($0.bookmarkID) }
        items.removeAll { ids.contains($0.bookmarkID) }
        if let current = currentBookmarkID, ids.contains(current) {
            currentBookmarkID = following?.bookmarkID ?? items.last?.bookmarkID
        }
    }

    mutating func move(_ id: UUID, by offset: Int) throws {
        guard let index = items.firstIndex(where: { $0.bookmarkID == id }) else {
            throw BookmarkTourError.invalid("This stop is no longer in the bookmark tour")
        }
        let destination = index + offset
        guard items.indices.contains(destination) else {
            throw BookmarkTourError.invalid("This stop cannot move further in that direction")
        }
        items.swapAt(index, destination)
    }

    mutating func setStatus(_ status: BookmarkTourItemStatus, for id: UUID) throws {
        guard let index = items.firstIndex(where: { $0.bookmarkID == id }) else {
            throw BookmarkTourError.invalid("This stop is no longer in the bookmark tour")
        }
        items[index].status = status
        if status != .pending {
            let later = items.dropFirst(index + 1).first { $0.status == .pending }
            let earlier = items.prefix(index).first { $0.status == .pending }
            currentBookmarkID = later?.bookmarkID ?? earlier?.bookmarkID ?? id
        } else {
            currentBookmarkID = id
        }
    }

    mutating func setReflection(_ text: String, for id: UUID, expected: String) throws {
        guard let index = items.firstIndex(where: { $0.bookmarkID == id }) else {
            throw BookmarkTourError.invalid("This stop is no longer in the bookmark tour")
        }
        guard items[index].reflection == expected else {
            throw BookmarkTourError.invalid("This tour note changed. Open it again before saving")
        }
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value.count <= 1000 else {
            throw BookmarkTourError.invalid("A tour note can contain up to 1,000 characters")
        }
        items[index].reflection = value
    }

    mutating func restart() {
        for index in items.indices {
            items[index].status = .pending
        }
        currentBookmarkID = items.first?.bookmarkID
    }
}
