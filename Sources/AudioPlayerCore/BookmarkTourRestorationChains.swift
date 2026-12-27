import Foundation

public struct BookmarkTourRestorationEdge: Codable, Equatable, Sendable {
    public var originalBookmarkID: UUID
    public var bookmarkID: UUID
    public var originalTitle: String
    public var title: String

    public init(originalBookmarkID: UUID, bookmarkID: UUID, originalTitle: String, title: String) {
        self.originalBookmarkID = originalBookmarkID
        self.bookmarkID = bookmarkID
        self.originalTitle = originalTitle
        self.title = title
    }

    public func connectsSameBookmarks(as other: BookmarkTourRestorationEdge) -> Bool {
        originalBookmarkID == other.originalBookmarkID && bookmarkID == other.bookmarkID
    }
}

public extension BookmarkTourSessionRecap {
    var restorationEdge: BookmarkTourRestorationEdge? {
        guard let restored = restoredBookmark else { return nil }
        let original = stops.first { $0.bookmarkID == restored.originalBookmarkID }
        let target = stops.first { $0.bookmarkID == restored.bookmarkID }
        return BookmarkTourRestorationEdge(
            originalBookmarkID: restored.originalBookmarkID,
            bookmarkID: restored.bookmarkID,
            originalTitle: restored.originalTitle ?? original?.title ?? target?.title ?? "Deleted bookmark",
            title: restored.restoredTitle ?? target?.title ?? "Restored bookmark"
        )
    }
}

public extension BookmarkTourRecapHistory {
    mutating func retainRestorations(from previous: BookmarkTourRecapHistory?) {
        var result = previous?.restorationHistory ?? []
        func append(_ edge: BookmarkTourRestorationEdge) {
            if !result.contains(where: { $0.connectsSameBookmarks(as: edge) }) {
                result.append(edge)
            }
        }
        for edge in restorationHistory ?? [] { append(edge) }
        for session in previous?.sessions ?? [] {
            if let edge = session.restorationEdge { append(edge) }
        }
        for session in sessions {
            if let edge = session.restorationEdge { append(edge) }
        }
        if !result.isEmpty {
            restorationHistory = result
        }
    }
}

public struct BookmarkTourRestorationPath: Equatable, Identifiable, Sendable {
    public var id: String { ids.map { $0.uuidString }.joined(separator: "-") }
    public var ids: [UUID]
    public var titles: [String]

    public var originalID: UUID { ids[0] }
    public var targetID: UUID { ids[ids.count - 1] }
    public var steps: Int { ids.count - 1 }
    public var description: String { titles.joined(separator: " → ") }
}

public struct BookmarkTourRestorationResolution: Equatable, Identifiable, Sendable {
    public var id: UUID { originalBookmarkID }
    public var originalBookmarkID: UUID
    public var originalTitle: String
    public var paths: [BookmarkTourRestorationPath]
    public var problem: String?

    public var isAmbiguous: Bool { paths.count > 1 }

    public func selectedPath(_ choices: [UUID: UUID]) -> BookmarkTourRestorationPath? {
        if let choice = choices[originalBookmarkID] {
            return paths.first { $0.targetID == choice }
        }
        return paths.count == 1 ? paths[0] : nil
    }
}

public struct BookmarkTourRestorationGraph: Sendable {
    public private(set) var edges: [BookmarkTourRestorationEdge] = []
    private var outgoing: [UUID: [BookmarkTourRestorationEdge]] = [:]
    private var adjacent: [UUID: [UUID]] = [:]

    public init(stored: [BookmarkTourRestorationEdge], sessions: [BookmarkTourSessionRecap]) {
        let candidates = stored + sessions.compactMap { $0.restorationEdge }
        for edge in candidates {
            if outgoing[edge.originalBookmarkID, default: []].contains(where: {
                $0.connectsSameBookmarks(as: edge)
            }) {
                continue
            }
            edges.append(edge)
            outgoing[edge.originalBookmarkID, default: []].append(edge)
            adjacent[edge.originalBookmarkID, default: []].append(edge.bookmarkID)
            adjacent[edge.bookmarkID, default: []].append(edge.originalBookmarkID)
        }
    }

    public func relatedBookmarks(to seeds: [UUID]) -> Set<UUID> {
        var visited = Set<UUID>()
        var queue = seeds
        while let id = queue.popLast() {
            guard visited.insert(id).inserted else { continue }
            queue.append(contentsOf: adjacent[id] ?? [])
        }
        return visited
    }

    public func resolve(
        _ start: UUID,
        bookmark: (UUID) -> Bookmark?
    ) -> BookmarkTourRestorationResolution? {
        guard bookmark(start) == nil, let first = outgoing[start]?.first else { return nil }
        var paths: [BookmarkTourRestorationPath] = []
        var cycle = false
        var exceeded = false
        var visits = 0

        func visit(_ id: UUID, ids: [UUID], titles: [String]) {
            visits += 1
            if visits > 500 {
                exceeded = true
                return
            }
            for edge in outgoing[id] ?? [] {
                if exceeded { return }
                let next = edge.bookmarkID
                if ids.contains(next) {
                    cycle = true
                    continue
                }
                let nextIDs = ids + [next]
                if let live = bookmark(next) {
                    if !paths.contains(where: { $0.targetID == next }) {
                        paths.append(BookmarkTourRestorationPath(
                            ids: nextIDs,
                            titles: titles + [live.title]
                        ))
                    }
                } else {
                    visit(next, ids: nextIDs, titles: titles + [edge.title])
                }
            }
        }

        visit(start, ids: [start], titles: [first.originalTitle])
        var problem: String?
        if exceeded {
            paths = []
            problem = "There are too many restoration paths for this bookmark to choose one safely."
        } else if paths.isEmpty && cycle {
            problem = "The restoration history for this bookmark loops back to a deleted bookmark."
        } else if paths.isEmpty {
            problem = "None of the bookmarks restored from this bookmark still exist."
        }
        return BookmarkTourRestorationResolution(
            originalBookmarkID: start,
            originalTitle: first.originalTitle,
            paths: paths,
            problem: problem
        )
    }
}

public struct BookmarkTourChainDestination: Equatable, Sendable {
    public var path: BookmarkTourRestorationPath
    public var bookmark: Bookmark
    public var episode: String

    public init(path: BookmarkTourRestorationPath, bookmark: Bookmark, episode: String) {
        self.path = path
        self.bookmark = bookmark
        self.episode = episode
    }
}

public struct BookmarkTourChainGroup: Equatable, Identifiable, Sendable {
    public var id: UUID { destination.bookmark.id }
    public var destination: BookmarkTourChainDestination
    public var paths: [BookmarkTourRestorationPath]
    public var merged: Bool
    public var defaultNote: String
    public var customNote: String? = nil

    public var note: String {
        if merged, let customNote {
            return customNote.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return defaultNote
    }
}

public enum BookmarkTourChainMerge {
    public static func notes(_ values: [String]) -> String {
        var result: [String] = []
        for value in values where !value.isEmpty && !result.contains(value) {
            result.append(value)
        }
        return result.joined(separator: "\n\n")
    }

    public static func status(_ values: [BookmarkTourItemStatus]) -> BookmarkTourItemStatus {
        if values.contains(.pending) { return .pending }
        if values.contains(.reviewed) { return .reviewed }
        return .skipped
    }

    static func orderedTargets(
        _ ids: [UUID],
        destinations: [UUID: BookmarkTourChainDestination]
    ) -> [UUID] {
        var result: [UUID] = []
        for id in ids {
            if let destination = destinations[id], !result.contains(destination.bookmark.id) {
                result.append(destination.bookmark.id)
            }
        }
        return result
    }
}

public struct BookmarkTourChainTour: Equatable, Identifiable, Sendable {
    public var id: UUID { before.id }
    public var before: BookmarkTour
    public var groups: [BookmarkTourChainGroup]

    public var problem: String? {
        for group in groups where group.note.count > 1000 {
            return "The merged tour note for \(before.name) has \(group.note.count) characters. Shorten it to 1,000 or fewer."
        }
        return nil
    }

    public func representsSameChange(as other: BookmarkTourChainTour) -> Bool {
        func normalized(_ value: BookmarkTourChainTour) -> BookmarkTourChainTour {
            var copy = value
            for index in copy.groups.indices {
                copy.groups[index].customNote = nil
            }
            return copy
        }
        return normalized(self) == normalized(other)
    }

    public func applied() throws -> BookmarkTour {
        if let problem { throw BookmarkTourError.invalid(problem) }
        var result = before
        for group in groups {
            let target = group.destination.bookmark
            let sources = Set(group.paths.map { $0.originalID })
            let indices = result.items.indices.filter {
                sources.contains(result.items[$0].bookmarkID) || result.items[$0].bookmarkID == target.id
            }
            guard let insertion = indices.first else {
                throw BookmarkTourError.invalid("This stop is no longer in \(before.name)")
            }
            let items = indices.map { result.items[$0] }
            let existing = items.first { $0.bookmarkID == target.id }
            let ordered = (existing.map { [$0] } ?? []) + items.filter { $0.bookmarkID != target.id }
            var merged = ordered[0]
            merged.bookmarkID = target.id
            merged.savedTitle = target.title
            merged.reflection = group.note
            merged.status = BookmarkTourChainMerge.status(ordered.map { $0.status })
            if ordered.contains(where: { $0.listenAgain == true }) {
                merged.listenAgain = true
            }
            merged.autoplaySeconds = ordered.compactMap { $0.autoplaySeconds }.first
            let removed = Set(indices.dropFirst())
            result.items[insertion] = merged
            result.items = result.items.enumerated().compactMap { index, item in
                removed.contains(index) ? nil : item
            }
            if let current = result.currentBookmarkID, sources.contains(current) {
                result.currentBookmarkID = target.id
            }
        }
        try result.validate()
        return result
    }

    public static func make(
        tour: BookmarkTour,
        destinations: [UUID: BookmarkTourChainDestination]
    ) -> BookmarkTourChainTour? {
        let targets = BookmarkTourChainMerge.orderedTargets(
            tour.items.map { $0.bookmarkID },
            destinations: destinations
        )
        guard !targets.isEmpty else { return nil }
        var groups: [BookmarkTourChainGroup] = []
        for target in targets {
            let sources = tour.items.filter { destinations[$0.bookmarkID]?.bookmark.id == target }
            guard let first = sources.first, let destination = destinations[first.bookmarkID] else { continue }
            let existing = tour.items.first { $0.bookmarkID == target }
            let ordered = (existing.map { [$0] } ?? []) + sources
            groups.append(BookmarkTourChainGroup(
                destination: destination,
                paths: sources.compactMap { destinations[$0.bookmarkID]?.path },
                merged: ordered.count > 1,
                defaultNote: BookmarkTourChainMerge.notes(ordered.map { $0.reflection })
            ))
        }
        return BookmarkTourChainTour(before: tour, groups: groups)
    }
}

public struct BookmarkTourChainRecap: Equatable, Identifiable, Sendable {
    public var id: UUID { before.id }
    public var before: BookmarkTourSessionRecap
    public var groups: [BookmarkTourChainGroup]

    public var problem: String? {
        for group in groups where group.note.count > 1000 {
            return "The merged recap note for \(before.tourName) has \(group.note.count) characters. Shorten it to 1,000 or fewer."
        }
        if let draft = before.recapNoteDraft {
            let affected = groups.contains { group in
                group.paths.contains { $0.originalID == draft.bookmarkID }
            }
            if affected && !before.stops.contains(where: {
                $0.id == draft.stopID && $0.bookmarkID == draft.bookmarkID
            }) {
                return "The unsaved note in \(before.tourName) no longer matches a stop. Copy or discard that draft first."
            }
        }
        return nil
    }

    public func representsSameChange(as other: BookmarkTourChainRecap) -> Bool {
        func normalized(_ value: BookmarkTourChainRecap) -> BookmarkTourChainRecap {
            var copy = value
            for index in copy.groups.indices {
                copy.groups[index].customNote = nil
            }
            return copy
        }
        return normalized(self) == normalized(other)
    }

    public func applied() throws -> BookmarkTourSessionRecap {
        if let problem { throw BookmarkTourError.invalid(problem) }
        var result = before
        for group in groups {
            let destination = group.destination
            let target = destination.bookmark
            let sources = Set(group.paths.map { $0.originalID })
            let indices = result.stops.indices.filter {
                sources.contains(result.stops[$0].bookmarkID) || result.stops[$0].bookmarkID == target.id
            }
            guard let insertion = indices.first else {
                throw BookmarkTourError.invalid("This stop is no longer in the session recap")
            }
            let stops = indices.map { result.stops[$0] }
            let existing = stops.first { $0.bookmarkID == target.id }
            let ordered = (existing.map { [$0] } ?? []) + stops.filter { $0.bookmarkID != target.id }
            var merged = ordered[0]
            merged.bookmarkID = target.id
            merged.title = target.title
            merged.episode = destination.episode
            merged.bookmarkTime = target.time
            merged.trackID = target.trackID
            merged.note = group.note
            merged.bookmarkNote = target.note ?? ""
            merged.planned = stops.contains { $0.planned }
            merged.listeningSeconds = stops.reduce(0) { $0 + $1.listeningSeconds }
            merged.listenAgain = stops.contains { $0.listenAgain }
            merged.status = BookmarkTourChainMerge.status(ordered.map { $0.status })
            merged.autoplaySeconds = ordered.compactMap { $0.autoplaySeconds }.first

            let unfinished = ordered.filter {
                $0.planned && ($0.playback == .notPlayed || $0.playback == .listening || $0.playback == .interrupted)
            }
            let playbackSource = unfinished.first ?? merged
            if let unfinishedStop = unfinished.first {
                merged.playback = unfinishedStop.playback
            } else if stops.count > 1 {
                if stops.contains(where: { $0.playback == .played }) {
                    merged.playback = .played
                } else if stops.contains(where: { $0.playback == .skipped }) {
                    merged.playback = .skipped
                }
            }

            let relocated: Bool
            if let trackID = playbackSource.trackID {
                relocated = trackID != target.trackID || playbackSource.bookmarkTime != target.time
            } else {
                relocated = playbackSource.bookmarkTime != target.time
                    || (!playbackSource.episode.isEmpty && playbackSource.episode != destination.episode)
            }
            if relocated {
                merged.pausedAtTime = nil
                merged.remainingSeconds = nil
                merged.playbackStartTime = nil
            } else {
                merged.pausedAtTime = playbackSource.pausedAtTime
                merged.remainingSeconds = playbackSource.remainingSeconds
                merged.playbackStartTime = playbackSource.playbackStartTime
            }

            func transferred(_ draft: BookmarkTourCheckpointNoteDraft?) -> BookmarkTourCheckpointNoteDraft? {
                guard var draft, sources.contains(draft.bookmarkID) else { return draft }
                let previous = before.stops.first { $0.bookmarkID == draft.bookmarkID }
                if draft.originalBookmarkNote == nil {
                    draft.originalBookmarkNote = previous?.bookmarkNote ?? ""
                }
                draft.bookmarkID = target.id
                draft.stopID = target.id
                return draft
            }

            if result.recoveredNoteDraft == nil,
               let unsaved = result.unsavedNote,
               sources.contains(unsaved.bookmarkID),
               result.retainedNoteDraft?.bookmarkID != unsaved.bookmarkID {
                result.retainedNoteDraft = result.recapNoteDraft
            }
            result.recoveredNoteDraft = transferred(result.recoveredNoteDraft)
            result.retainedNoteDraft = transferred(result.retainedNoteDraft)
            if var unsaved = result.unsavedNote, sources.contains(unsaved.bookmarkID) {
                unsaved.bookmarkID = target.id
                result.unsavedNote = unsaved
            }
            if var context = result.recoveredDraftContext, sources.contains(context.currentStopID) {
                context.currentStopID = target.id
                if relocated && !context.wasOnBreak {
                    context.audioPosition = max(0, target.time - Double(result.leadIn))
                    context.remainingSeconds = Double(
                        merged.autoplaySeconds ?? result.autoplay?.defaultSeconds ?? 30
                    )
                }
                result.recoveredDraftContext = context
            }

            let removed = Set(indices.dropFirst())
            result.stops[insertion] = merged
            result.stops = result.stops.enumerated().compactMap { index, stop in
                removed.contains(index) ? nil : stop
            }
        }
        try result.validate()
        return result
    }

    public static func make(
        recap: BookmarkTourSessionRecap,
        destinations: [UUID: BookmarkTourChainDestination]
    ) -> BookmarkTourChainRecap? {
        let targets = BookmarkTourChainMerge.orderedTargets(
            recap.stops.map { $0.bookmarkID },
            destinations: destinations
        )
        guard !targets.isEmpty else { return nil }
        var groups: [BookmarkTourChainGroup] = []
        for target in targets {
            let sources = recap.stops.filter { destinations[$0.bookmarkID]?.bookmark.id == target }
            guard let first = sources.first, let destination = destinations[first.bookmarkID] else { continue }
            let existing = recap.stops.first { $0.bookmarkID == target }
            let ordered = (existing.map { [$0] } ?? []) + sources
            groups.append(BookmarkTourChainGroup(
                destination: destination,
                paths: sources.compactMap { destinations[$0.bookmarkID]?.path },
                merged: ordered.count > 1,
                defaultNote: BookmarkTourChainMerge.notes(ordered.map { $0.note })
            ))
        }
        return BookmarkTourChainRecap(before: recap, groups: groups)
    }
}
