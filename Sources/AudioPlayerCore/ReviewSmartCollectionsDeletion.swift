import Foundation

public enum ReviewDeletionTarget: Hashable, Sendable {
    case tag(String)
    case playlist(UUID)
}

public enum ReviewDeletionFilter: Hashable, Sendable {
    case tag(String)
    case playlist
    case episode
}

public enum ReviewDeletionAction: Hashable, Sendable {
    case keep
    case drop
    case replaceTag(String)
    case replacePlaylist(UUID)
}

public struct ReviewDeletionFilterChange: Identifiable, Equatable, Sendable {
    public var id: ReviewDeletionFilter { filter }
    public let filter: ReviewDeletionFilter
    public let action: ReviewDeletionAction
}

public struct ReviewDeletionImpactEntry: Identifiable, Equatable, Sendable {
    public var id: UUID { original.id }
    public let original: ReviewSmartCollection
    public let updated: ReviewSmartCollection
    public let filters: [ReviewDeletionFilterChange]
    public let issues: [ReviewSavedSmartCollectionIssue]
    public let beforeCount: Int
    public let afterCount: Int

    public func action(for filter: ReviewDeletionFilter) -> ReviewDeletionAction {
        filters.first { $0.filter == filter }?.action ?? .keep
    }
}

public struct ReviewDeletionPreview: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let target: ReviewDeletionTarget
    public let title: String
    public let affectedClipCount: Int
    public let replacementTags: [String]
    public let replacementPlaylists: [ReviewDeletionPlaylist]
    public let entries: [ReviewDeletionImpactEntry]
    let context: ReviewDeletionContext
    let choices: [UUID: [ReviewDeletionFilter: ReviewDeletionAction]]

    public var changedCount: Int {
        entries.filter { $0.original.query != $0.updated.query }.count
    }

    public var remainingIssueCount: Int {
        entries.reduce(0) { $0 + $1.issues.count }
    }

    public func commonAction(for filter: ReviewDeletionFilter) -> ReviewDeletionAction? {
        let actions = entries.compactMap { entry in
            entry.filters.first { $0.filter == filter }?.action
        }
        guard let first = actions.first, actions.allSatisfy({ $0 == first }) else { return nil }
        return first
    }
}

public struct ReviewDeletionPlaylist: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let trackIDs: [UUID]
}

struct ReviewDeletionContext: Equatable, Sendable {
    let collections: [ReviewSmartCollection]
    let playlists: [ReviewSmartCollectionRemappingContext]
    let clipIDs: [[UUID]]
    let memoryCues: ReviewMemoryCueState?
}

public extension ReviewReplayState {
    func smartCollectionsAffected(by target: ReviewDeletionTarget) -> [ReviewSmartCollection] {
        guard let plan = try? deletionPlan(target) else { return [] }
        return savedSmartCollections.filter { !deletionFilters(for: $0, plan: plan).isEmpty }
    }

    func previewDeletion(_ target: ReviewDeletionTarget, at date: Date) throws -> ReviewDeletionPreview {
        let plan = try deletionPlan(target)
        return try makeDeletionPreview(id: UUID(), plan: plan, choices: [:], at: date)
    }

    func deletionPreviewIsStale(_ preview: ReviewDeletionPreview) -> Bool {
        preview.context != deletionContext
    }

    func choosingDeletionAction(
        _ action: ReviewDeletionAction,
        for filter: ReviewDeletionFilter,
        collectionID: UUID? = nil,
        in preview: ReviewDeletionPreview,
        at date: Date
    ) throws -> ReviewDeletionPreview {
        try requireCurrentDeletionPreview(preview)
        let plan = try deletionPlan(preview.target)
        let normalized = try validatedDeletionAction(action, for: filter, plan: plan)
        var entries = preview.entries.filter { entry in
            entry.filters.contains { $0.filter == filter }
        }
        if let collectionID {
            entries = entries.filter { $0.id == collectionID }
        }
        guard !entries.isEmpty else {
            throw ReviewReplayError.invalid("Choose a smart collection affected by this deletion")
        }
        var choices = preview.choices
        for entry in entries {
            var selected = choices[entry.id] ?? [:]
            if normalized == .keep {
                selected.removeValue(forKey: filter)
            } else {
                selected[filter] = normalized
            }
            choices[entry.id] = selected.isEmpty ? nil : selected
        }
        return try makeDeletionPreview(id: preview.id, plan: plan, choices: choices, at: date)
    }

    func refreshedDeletionPreview(_ preview: ReviewDeletionPreview, at date: Date) throws -> ReviewDeletionPreview {
        let plan = try deletionPlan(preview.target)
        var kept: [UUID: [ReviewDeletionFilter: ReviewDeletionAction]] = [:]
        for collection in savedSmartCollections {
            guard let previous = preview.entries.first(where: { $0.id == collection.id }),
                  previous.original.query == collection.query,
                  let choices = preview.choices[collection.id] else { continue }
            let filters = deletionFilters(for: collection, plan: plan)
            var selected: [ReviewDeletionFilter: ReviewDeletionAction] = [:]
            for (filter, action) in choices where filters.contains(filter) {
                if let valid = try? validatedDeletionAction(action, for: filter, plan: plan) {
                    selected[filter] = valid
                }
            }
            if !selected.isEmpty { kept[collection.id] = selected }
        }
        return try makeDeletionPreview(id: preview.id, plan: plan, choices: kept, at: date)
    }

    @discardableResult
    mutating func applyDeletion(_ preview: ReviewDeletionPreview) throws -> Int {
        try requireCurrentDeletionPreview(preview)
        let plan = try deletionPlan(preview.target)
        let next = try deletionResult(plan: plan, choices: preview.choices)
        let before = savedSmartCollections
        let changed = next.savedSmartCollections.filter { collection in
            before.first { $0.id == collection.id }?.query != collection.query
        }.count
        self = next
        return changed
    }

    func deletionQueryDescription(_ query: ReviewNotesQuery, preview: ReviewDeletionPreview) -> String {
        var parts: [String] = []
        if let id = query.playlistID {
            if let playlist = playlists.first(where: { $0.id == id }) {
                parts.append(playlist.title)
            } else if case .playlist(let deleted) = preview.target, deleted == id {
                parts.append(preview.title)
            } else {
                parts.append("Deleted playlist")
            }
        } else {
            parts.append("All playlists")
        }
        if let track = query.trackID {
            parts.append(notesLibraryEpisodes().first { $0.id == track }?.title ?? "Unavailable episode")
        }
        if query.untaggedOnly { parts.append("Untagged") }
        if !query.tags.isEmpty {
            let separator = query.tagMatch == .all ? " and " : " or "
            parts.append(query.tags.map { "#" + $0 }.joined(separator: separator))
        }
        if !query.removedTags.isEmpty {
            parts.append("Removed tags: " + query.removedTags.map { "#" + $0 }.joined(separator: ", "))
        }
        let text = query.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty { parts.append("Search: " + text) }
        if query.content != .all { parts.append(query.content.rawValue) }
        if query.status != .all { parts.append(query.status.rawValue) }
        return parts.joined(separator: " | ")
    }
}

struct ReviewDeletionPlan {
    let target: ReviewDeletionTarget
    let title: String
    let affectedClipCount: Int
    let deleted: ReviewReplayState
    let removedTags: [String]
    let removedEpisodes: Set<UUID>
}

extension ReviewReplayState {
    var deletionContext: ReviewDeletionContext {
        ReviewDeletionContext(
            collections: savedSmartCollections,
            playlists: savedSmartCollectionsRepairContext,
            clipIDs: playlists.map { $0.clips.map(\.id) },
            memoryCues: memoryCues
        )
    }

    func deletionPlan(_ input: ReviewDeletionTarget) throws -> ReviewDeletionPlan {
        var deleted = self
        let target: ReviewDeletionTarget
        let title: String
        let count: Int
        switch input {
        case .tag(let tag):
            let normalized = try ReviewClipTags.normalize(tag)
            count = try deleted.deleteClipTag(normalized)
            target = .tag(normalized)
            title = "#" + normalized
        case .playlist(let id):
            guard let index = deleted.playlists.firstIndex(where: { $0.id == id }) else {
                throw ReviewReplayError.invalid("This review playlist no longer exists")
            }
            let playlist = deleted.playlists.remove(at: index)
            if deleted.selectedID == id {
                deleted.selectedID = deleted.playlists.isEmpty
                    ? nil
                    : deleted.playlists[min(index, deleted.playlists.count - 1)].id
            }
            deleted.reconcileSmartCollectionTags(previous: self)
            target = .playlist(id)
            title = playlist.title
            count = playlist.clips.count
        }
        let remainingTags = Set(deleted.playlists.flatMap { $0.clips.flatMap(\.clipTags) })
        let remainingEpisodes = Set(deleted.playlists.flatMap { $0.clips.map { $0.source.trackID } })
        var removedTags: [String] = []
        for tag in playlists.flatMap({ $0.clips.flatMap(\.clipTags) }) {
            if !remainingTags.contains(tag) && !removedTags.contains(tag) {
                removedTags.append(tag)
            }
        }
        let removedEpisodes = Set(playlists.flatMap { $0.clips.map { $0.source.trackID } })
            .subtracting(remainingEpisodes)
        return ReviewDeletionPlan(
            target: target,
            title: title,
            affectedClipCount: count,
            deleted: deleted,
            removedTags: removedTags,
            removedEpisodes: removedEpisodes
        )
    }

    func deletionFilters(for collection: ReviewSmartCollection, plan: ReviewDeletionPlan) -> [ReviewDeletionFilter] {
        var filters: [ReviewDeletionFilter] = []
        if case .playlist(let id) = plan.target, collection.query.playlistID == id {
            filters.append(.playlist)
        }
        for tag in collection.query.tags {
            let normalized = (try? ReviewClipTags.normalize(tag)) ?? tag
            if plan.removedTags.contains(normalized), !filters.contains(.tag(normalized)) {
                filters.append(.tag(normalized))
            }
        }
        if let track = collection.query.trackID {
            if plan.removedEpisodes.contains(track) {
                filters.append(.episode)
            } else if case .playlist(let id) = plan.target, collection.query.playlistID == id {
                filters.append(.episode)
            }
        }
        return filters
    }

    func validatedDeletionAction(
        _ action: ReviewDeletionAction,
        for filter: ReviewDeletionFilter,
        plan: ReviewDeletionPlan
    ) throws -> ReviewDeletionAction {
        switch (filter, action) {
        case (_, .keep), (_, .drop):
            return action
        case (.tag, .replaceTag(let tag)):
            let normalized = try ReviewClipTags.normalize(tag)
            guard plan.deleted.playlists.contains(where: { playlist in
                playlist.clips.contains { $0.clipTags.contains(normalized) }
            }) else {
                throw ReviewReplayError.invalid("Choose a replacement tag that will remain after deletion")
            }
            return .replaceTag(normalized)
        case (.playlist, .replacePlaylist(let id)):
            guard plan.deleted.playlists.contains(where: { $0.id == id }) else {
                throw ReviewReplayError.invalid("Choose a different existing review playlist")
            }
            return action
        default:
            throw ReviewReplayError.invalid("This choice cannot be used for the selected filter")
        }
    }

    func deletionResult(
        plan: ReviewDeletionPlan,
        choices: [UUID: [ReviewDeletionFilter: ReviewDeletionAction]]
    ) throws -> ReviewReplayState {
        var result = plan.deleted
        guard var collections = result.smartCollections else {
            try result.validate()
            return result
        }
        for index in collections.indices {
            guard let original = smartCollection(collections[index].id) else { continue }
            let selected = choices[original.id] ?? [:]
            var query = collections[index].query
            for filter in deletionFilters(for: original, plan: plan) {
                let action = try validatedDeletionAction(selected[filter] ?? .keep, for: filter, plan: plan)
                switch filter {
                case .tag(let tag):
                    switch action {
                    case .replaceTag(let replacement):
                        var tags: [String] = []
                        for value in original.query.tags {
                            let normalized = (try? ReviewClipTags.normalize(value)) ?? value
                            let next: String?
                            if normalized == tag {
                                next = replacement
                            } else if plan.removedTags.contains(normalized) {
                                switch selected[.tag(normalized)] ?? .keep {
                                case .replaceTag(let other): next = other
                                case .drop, .keep: next = nil
                                case .replacePlaylist: next = nil
                                }
                            } else {
                                next = value
                            }
                            if let next, !tags.contains(next) { tags.append(next) }
                        }
                        query.tags = tags
                        query.removedTags.removeAll { $0 == tag }
                    case .drop:
                        query.removedTags.removeAll { $0 == tag }
                    case .keep, .replacePlaylist:
                        break
                    }
                case .playlist:
                    switch action {
                    case .drop:
                        query.playlistID = nil
                    case .replacePlaylist(let id):
                        query.playlistID = id
                    case .keep, .replaceTag:
                        break
                    }
                case .episode:
                    if action == .drop { query.trackID = nil }
                }
            }
            collections[index].query = try ReviewSmartCollection.normalizedQuery(query)
        }
        result.smartCollections = collections
        try result.validate()
        return result
    }

    func makeDeletionPreview(
        id: UUID,
        plan: ReviewDeletionPlan,
        choices: [UUID: [ReviewDeletionFilter: ReviewDeletionAction]],
        at date: Date
    ) throws -> ReviewDeletionPreview {
        let result = try deletionResult(plan: plan, choices: choices)
        let available = Set(result.playlists.flatMap { $0.clips.flatMap(\.clipTags) })
        var entries: [ReviewDeletionImpactEntry] = []
        for original in savedSmartCollections {
            let filters = deletionFilters(for: original, plan: plan)
            guard !filters.isEmpty, let updated = result.smartCollection(original.id) else { continue }
            entries.append(ReviewDeletionImpactEntry(
                original: original,
                updated: updated,
                filters: filters.map {
                    ReviewDeletionFilterChange(filter: $0, action: choices[original.id]?[$0] ?? .keep)
                },
                issues: result.savedSmartCollectionsHealthIssues(updated, availableTags: available),
                beforeCount: searchNotesLibrary(original.query, at: date).count,
                afterCount: result.searchNotesLibrary(updated.query, at: date).count
            ))
        }
        return ReviewDeletionPreview(
            id: id,
            target: plan.target,
            title: plan.title,
            affectedClipCount: plan.affectedClipCount,
            replacementTags: plan.deleted.reviewTagSummaries().map(\.name),
            replacementPlaylists: plan.deleted.playlists.map {
                ReviewDeletionPlaylist(id: $0.id, title: $0.title, trackIDs: $0.clips.map { $0.source.trackID })
            },
            entries: entries,
            context: deletionContext,
            choices: choices
        )
    }

    func requireCurrentDeletionPreview(_ preview: ReviewDeletionPreview) throws {
        guard !deletionPreviewIsStale(preview) else {
            throw ReviewReplayError.invalid("Your library or smart collections changed after the preview. Refresh the preview before deleting.")
        }
    }
}
