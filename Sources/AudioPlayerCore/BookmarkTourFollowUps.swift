import Foundation

public enum BookmarkTourFollowUpOrder: String, CaseIterable, Identifiable, Sendable {
    case original
    case episode

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .original: return "Original tour order"
        case .episode: return "Group by episode"
        }
    }
}

public struct BookmarkTourFollowUpOptions: Equatable, Sendable {
    public var includePending = true
    public var includeSkipped = true
    public var includeListenAgain = true
    public var copyNotes = true
    public var order = BookmarkTourFollowUpOrder.original
    public var excluded: Set<UUID> = []

    public init() {}

    public func matches(_ item: BookmarkTourItem) -> Bool {
        (includePending && item.status == .pending)
            || (includeSkipped && item.status == .skipped)
            || (includeListenAgain && item.listenAgain == true)
    }
}

public struct BookmarkTourFollowUpPlan: Equatable, Sendable {
    public var candidates: [BookmarkTourStop]
    public var unavailable: [BookmarkTourStop]
    public var selected: [BookmarkTourStop]

    public init(stops: [BookmarkTourStop], options: BookmarkTourFollowUpOptions) {
        let matching = stops.filter { options.matches($0.item) }
        var available = matching.filter { $0.isAvailable }
        if options.order == .episode {
            var episodeOrder: [UUID: Int] = [:]
            for stop in available {
                if let track = stop.entry?.trackID, episodeOrder[track] == nil {
                    episodeOrder[track] = episodeOrder.count
                }
            }
            available.sort { left, right in
                let leftTrack = left.entry?.trackID
                let rightTrack = right.entry?.trackID
                let leftEpisode = leftTrack.flatMap { episodeOrder[$0] } ?? Int.max
                let rightEpisode = rightTrack.flatMap { episodeOrder[$0] } ?? Int.max
                if leftEpisode != rightEpisode { return leftEpisode < rightEpisode }
                let leftTime = left.entry?.bookmark.time ?? 0
                let rightTime = right.entry?.bookmark.time ?? 0
                if leftTime != rightTime { return leftTime < rightTime }
                return left.position < right.position
            }
        }
        candidates = available
        unavailable = matching.filter { !$0.isAvailable }
        selected = available.filter { !options.excluded.contains($0.id) }
    }
}

public extension BookmarkTour {
    mutating func setListenAgain(_ value: Bool, for id: UUID) throws {
        guard let index = items.firstIndex(where: { $0.bookmarkID == id }) else {
            throw BookmarkTourError.invalid("This stop is no longer in the bookmark tour")
        }
        items[index].listenAgain = value ? true : nil
    }
}

public extension BookmarkTourState {
    func suggestedFollowUpName(for source: BookmarkTour) -> String {
        let used = Set(tours.map { Self.key($0.name) })
        var number = 1
        while true {
            let suffix = number == 1 ? " follow-up" : " follow-up \(number)"
            let prefix = BookmarkTour.clean(String(source.name.prefix(80 - suffix.count)))
            let candidate = prefix + suffix
            if !used.contains(Self.key(candidate)) {
                return candidate
            }
            number += 1
        }
    }

    @discardableResult
    mutating func createFollowUp(
        from source: BookmarkTour,
        name: String,
        options: BookmarkTourFollowUpOptions,
        stops: [BookmarkTourStop],
        expectedIDs: [UUID],
        at date: Date
    ) throws -> UUID {
        guard let current = tour(source.id) else {
            throw BookmarkTourError.invalid("The original bookmark tour no longer exists")
        }
        guard current == source else {
            throw BookmarkTourError.invalid("The original tour changed. Refresh the preview before creating the follow-up")
        }
        let plan = BookmarkTourFollowUpPlan(stops: stops, options: options)
        let ids = plan.selected.map { $0.id }
        guard ids == expectedIDs else {
            throw BookmarkTourError.invalid("Some bookmarks changed or became unavailable. Refresh the preview before creating the follow-up")
        }
        guard !plan.selected.isEmpty else {
            throw BookmarkTourError.invalid("Choose at least one available stop for the follow-up tour")
        }
        let items = try plan.selected.map { stop -> BookmarkTourItem in
            guard let original = current.items.first(where: { $0.id == stop.id }),
                  let bookmark = stop.entry?.bookmark else {
                throw BookmarkTourError.invalid("This stop is no longer in the bookmark tour")
            }
            var item = BookmarkTourItem(bookmark: bookmark)
            if options.copyNotes {
                item.reflection = original.reflection
            }
            item.autoplaySeconds = original.autoplaySeconds
            return item
        }
        var followUp = BookmarkTour(
            id: UUID(),
            name: BookmarkTour.clean(name),
            items: items,
            currentBookmarkID: items.first?.id,
            leadIn: current.leadIn,
            filter: .all,
            createdAt: date,
            updatedAt: date
        )
        followUp.followUpOf = current.id
        followUp.autoplay = current.autoplay
        var next = self
        next.tours.append(followUp)
        next.selectedTourID = followUp.id
        try next.validate()
        self = next
        return followUp.id
    }
}
