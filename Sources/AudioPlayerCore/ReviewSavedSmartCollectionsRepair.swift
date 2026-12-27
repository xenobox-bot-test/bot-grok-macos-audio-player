import Foundation

public enum ReviewSavedSmartCollectionIssue: Hashable, Sendable {
    case missingTag(String)
    case removedTag(String)
    case missingPlaylist
    case missingEpisode
    case episodeOutsidePlaylist
}

public struct ReviewSavedSmartCollectionHealth: Identifiable, Equatable, Sendable {
    public var id: UUID { collection.id }
    public let collection: ReviewSmartCollection
    public let issues: [ReviewSavedSmartCollectionIssue]

    public var isHealthy: Bool { issues.isEmpty }
}

public struct ReviewSavedSmartCollectionsHealthReport: Equatable, Sendable {
    public let collections: [ReviewSavedSmartCollectionHealth]

    public var affected: [ReviewSavedSmartCollectionHealth] {
        collections.filter { !$0.isHealthy }
    }

    public var healthyCount: Int {
        collections.count - affected.count
    }

    public var issueCount: Int {
        collections.reduce(0) { $0 + $1.issues.count }
    }

    public func health(for id: UUID) -> ReviewSavedSmartCollectionHealth? {
        collections.first { $0.id == id }
    }
}

public struct ReviewSavedSmartCollectionRepairEntry: Identifiable, Equatable, Sendable {
    public var id: UUID { original.id }
    public let original: ReviewSmartCollection
    public let repaired: ReviewSmartCollection
    public let originalIssues: [ReviewSavedSmartCollectionIssue]
    public let remainingIssues: [ReviewSavedSmartCollectionIssue]
    public let originalCount: Int
    public let repairedCount: Int

    public var hasChanges: Bool { original.query != repaired.query }
}

public struct ReviewSavedSmartCollectionsRepairPreview: Equatable, Sendable {
    public let originalCollections: [ReviewSmartCollection]
    public let focusID: UUID?
    public internal(set) var remappings: [UUID: ReviewSmartCollectionRemapping]
    public internal(set) var entries: [ReviewSavedSmartCollectionRepairEntry]
    let context: [ReviewSmartCollectionRemappingContext]

    public var changedEntries: [ReviewSavedSmartCollectionRepairEntry] {
        entries.filter(\.hasChanges)
    }

    public var remainingIssueCount: Int {
        entries.reduce(0) { $0 + $1.remainingIssues.count }
    }

    public var hasRepairs: Bool {
        remappings.values.contains { !$0.isEmpty }
    }

    public var tagIssues: [ReviewSmartCollectionTagIssue] {
        var order: [String] = []
        var grouped: [String: [ReviewSmartCollection]] = [:]
        for entry in entries {
            for issue in entry.originalIssues {
                let tag: String
                switch issue {
                case .missingTag(let value), .removedTag(let value): tag = value
                default: continue
                }
                if grouped[tag] == nil { order.append(tag) }
                if grouped[tag]?.contains(where: { $0.id == entry.id }) != true {
                    grouped[tag, default: []].append(entry.original)
                }
            }
        }
        return order.map { ReviewSmartCollectionTagIssue(tag: $0, collections: grouped[$0] ?? []) }
    }

    public var scopeIssues: [ReviewSavedSmartCollectionRepairEntry] {
        entries.filter { entry in
            entry.originalIssues.contains { issue in
                switch issue {
                case .missingPlaylist, .missingEpisode, .episodeOutsidePlaylist: return true
                case .missingTag, .removedTag: return false
                }
            }
        }
    }

    public func tagRepair(_ tag: String, collectionID: UUID) -> ReviewSmartCollectionTagRepair {
        remappings[collectionID]?.tags[tag] ?? .keep
    }

    public func scope(for collectionID: UUID) -> ReviewSmartCollectionScope? {
        entries.first { $0.id == collectionID }.map { ReviewSmartCollectionScope($0.repaired.query) }
    }
}

public struct ReviewSavedSmartCollectionsRepairRefresh: Equatable, Sendable {
    public let preview: ReviewSavedSmartCollectionsRepairPreview
    public let discardedRepairs: Int
}

public extension ReviewReplayState {
    func savedSmartCollectionIssues(_ collection: ReviewSmartCollection) -> [ReviewSavedSmartCollectionIssue] {
        savedSmartCollectionsHealthIssues(
            collection,
            availableTags: Set(playlists.flatMap { $0.clips.flatMap(\.clipTags) })
        )
    }

    var savedSmartCollectionsHealth: ReviewSavedSmartCollectionsHealthReport {
        guard !savedSmartCollections.isEmpty else {
            return ReviewSavedSmartCollectionsHealthReport(collections: [])
        }
        let available = Set(playlists.flatMap { $0.clips.flatMap(\.clipTags) })
        return ReviewSavedSmartCollectionsHealthReport(collections: savedSmartCollections.map {
            ReviewSavedSmartCollectionHealth(
                collection: $0,
                issues: savedSmartCollectionsHealthIssues($0, availableTags: available)
            )
        })
    }

    func previewSavedSmartCollectionsRepair(
        focusID: UUID? = nil,
        at date: Date
    ) throws -> ReviewSavedSmartCollectionsRepairPreview {
        if let focusID, smartCollection(focusID) == nil {
            throw ReviewReplayError.invalid("This smart collection no longer exists")
        }
        return makeSavedSmartCollectionsRepairPreview(focusID: focusID, remappings: [:], at: date)
    }

    func savedSmartCollectionsRepairIsStale(_ preview: ReviewSavedSmartCollectionsRepairPreview) -> Bool {
        preview.originalCollections != savedSmartCollections || preview.context != savedSmartCollectionsRepairContext
    }

    func repairingSavedSmartCollectionTag(
        _ tag: String,
        with repair: ReviewSmartCollectionTagRepair,
        collectionID: UUID? = nil,
        in preview: ReviewSavedSmartCollectionsRepairPreview,
        at date: Date
    ) throws -> ReviewSavedSmartCollectionsRepairPreview {
        try requireCurrentSavedSmartCollectionsRepair(preview)
        let normalized = try ReviewClipTags.normalize(tag)
        guard let issue = preview.tagIssues.first(where: { $0.tag == normalized }) else {
            throw ReviewReplayError.invalid("Choose a missing tag from your saved smart collections")
        }
        var targets = issue.collections.map(\.id)
        if let collectionID {
            guard targets.contains(collectionID) else {
                throw ReviewReplayError.invalid("This smart collection does not need a repair for #\(normalized)")
            }
            targets = [collectionID]
        }
        let selected: ReviewSmartCollectionTagRepair
        switch repair {
        case .keep, .drop:
            selected = repair
        case .map(let destination):
            let value = try ReviewClipTags.normalize(destination)
            guard playlists.contains(where: { $0.clips.contains { $0.clipTags.contains(value) } }) else {
                throw ReviewReplayError.invalid("Choose an existing library tag to replace #\(normalized)")
            }
            selected = .map(value)
        }
        var remappings = preview.remappings
        for id in targets {
            var remapping = remappings[id] ?? ReviewSmartCollectionRemapping()
            if selected == .keep {
                remapping.tags.removeValue(forKey: normalized)
                remapping.tagCollections.removeValue(forKey: normalized)
            } else {
                remapping.tags[normalized] = selected
                remapping.tagCollections[normalized] = [id]
            }
            remappings[id] = remapping.isEmpty ? nil : remapping
        }
        return makeSavedSmartCollectionsRepairPreview(focusID: preview.focusID, remappings: remappings, at: date)
    }

    func repairingSavedSmartCollectionScope(
        _ collectionID: UUID,
        with scope: ReviewSmartCollectionScope?,
        in preview: ReviewSavedSmartCollectionsRepairPreview,
        at date: Date
    ) throws -> ReviewSavedSmartCollectionsRepairPreview {
        try requireCurrentSavedSmartCollectionsRepair(preview)
        guard let entry = preview.scopeIssues.first(where: { $0.id == collectionID }) else {
            throw ReviewReplayError.invalid("Choose a saved smart collection with a missing or mismatched scope")
        }
        let source = savedRepairBackup([entry.original])
        var remapping = preview.remappings[collectionID] ?? ReviewSmartCollectionRemapping()
        if let scope, scope != ReviewSmartCollectionScope(entry.original.query) {
            remapping.scopes[collectionID] = scope
        } else {
            remapping.scopes.removeValue(forKey: collectionID)
        }
        try validateSmartCollectionRemapping(remapping, source: source)
        var remappings = preview.remappings
        remappings[collectionID] = remapping.isEmpty ? nil : remapping
        return makeSavedSmartCollectionsRepairPreview(focusID: preview.focusID, remappings: remappings, at: date)
    }

    func refreshedSavedSmartCollectionsRepair(
        _ preview: ReviewSavedSmartCollectionsRepairPreview,
        at date: Date
    ) -> ReviewSavedSmartCollectionsRepairRefresh {
        let focus = preview.focusID.flatMap { smartCollection($0)?.id }
        let initial = makeSavedSmartCollectionsRepairPreview(focusID: focus, remappings: [:], at: date)
        let available = Set(playlists.flatMap { $0.clips.flatMap(\.clipTags) })
        var kept: [UUID: ReviewSmartCollectionRemapping] = [:]
        var discarded = 0

        for (id, remapping) in preview.remappings {
            let old = preview.originalCollections.first { $0.id == id }
            guard let entry = initial.entries.first(where: { $0.id == id }),
                  let old, old.query == entry.original.query else {
                discarded += remapping.count
                continue
            }
            var valid = ReviewSmartCollectionRemapping()
            for (tag, repair) in remapping.tags {
                let stillMissing = entry.originalIssues.contains(.missingTag(tag)) ||
                    entry.originalIssues.contains(.removedTag(tag))
                var destinationExists = true
                if case .map(let destination) = repair {
                    destinationExists = available.contains(destination)
                }
                if stillMissing && destinationExists {
                    valid.tags[tag] = repair
                    valid.tagCollections[tag] = [id]
                } else {
                    discarded += 1
                }
            }
            for (collectionID, scope) in remapping.scopes {
                if initial.scopeIssues.contains(where: { $0.id == collectionID }),
                   isValidSmartCollectionScopeRepair(
                    collectionID,
                    scope: scope,
                    source: savedRepairBackup([entry.original])
                   ) {
                    valid.scopes[collectionID] = scope
                } else {
                    discarded += 1
                }
            }
            if !valid.isEmpty { kept[id] = valid }
        }
        return ReviewSavedSmartCollectionsRepairRefresh(
            preview: makeSavedSmartCollectionsRepairPreview(focusID: focus, remappings: kept, at: date),
            discardedRepairs: discarded
        )
    }

    @discardableResult
    mutating func applySavedSmartCollectionsRepair(
        _ preview: ReviewSavedSmartCollectionsRepairPreview
    ) throws -> Int {
        try requireCurrentSavedSmartCollectionsRepair(preview)
        var next = savedSmartCollections
        var changed = 0
        for entry in preview.entries where entry.hasChanges {
            guard let index = next.firstIndex(where: { $0.id == entry.id }) else {
                throw ReviewReplayError.invalid("This smart collection no longer exists")
            }
            let remapping = preview.remappings[entry.id] ?? ReviewSmartCollectionRemapping()
            let source = savedRepairBackup([next[index]])
            try validateSmartCollectionRemapping(remapping, source: source)
            next[index].query = try ReviewSmartCollection.normalizedQuery(
                remapping.applying(to: source).collections[0].query
            )
            changed += 1
        }
        guard changed > 0 else {
            throw ReviewReplayError.invalid("Choose at least one repair before applying")
        }
        var candidate = self
        candidate.smartCollections = next
        try candidate.validateSmartCollections()
        self = candidate
        return changed
    }
}

extension ReviewReplayState {
    var savedSmartCollectionsRepairContext: [ReviewSmartCollectionRemappingContext] {
        playlists.map { playlist in
            ReviewSmartCollectionRemappingContext(
                playlistID: playlist.id,
                title: playlist.title,
                trackIDs: playlist.clips.map { $0.source.trackID },
                episodeTitles: playlist.clips.map { $0.source.episodeTitle },
                tags: playlist.clips.map(\.clipTags)
            )
        }
    }

    func savedRepairBackup(_ collections: [ReviewSmartCollection]) -> ReviewSmartCollectionsBackup {
        ReviewSmartCollectionsBackup(collections: collections, exportedAt: Date(timeIntervalSince1970: 0))
    }

    func savedSmartCollectionsHealthIssues(
        _ collection: ReviewSmartCollection,
        availableTags: Set<String>
    ) -> [ReviewSavedSmartCollectionIssue] {
        let query = collection.query
        var issues: [ReviewSavedSmartCollectionIssue] = []
        var seen = Set<String>()
        for tag in query.removedTags where seen.insert(tag).inserted {
            issues.append(.removedTag(tag))
        }
        for tag in query.tags where !availableTags.contains(tag) && seen.insert(tag).inserted {
            issues.append(.missingTag(tag))
        }
        if let playlistID = query.playlistID {
            if let playlist = playlists.first(where: { $0.id == playlistID }) {
                if let trackID = query.trackID,
                   !playlist.clips.contains(where: { $0.source.trackID == trackID }) {
                    let exists = playlists.contains { $0.clips.contains { $0.source.trackID == trackID } }
                    issues.append(exists ? .episodeOutsidePlaylist : .missingEpisode)
                }
            } else {
                issues.append(.missingPlaylist)
                if let trackID = query.trackID,
                   !playlists.contains(where: { $0.clips.contains { $0.source.trackID == trackID } }) {
                    issues.append(.missingEpisode)
                }
            }
        } else if query.trackID != nil,
                  smartCollectionScopeNeedsRepair(ReviewSmartCollectionScope(query)) {
            issues.append(.missingEpisode)
        }
        return issues
    }

    func requireCurrentSavedSmartCollectionsRepair(
        _ preview: ReviewSavedSmartCollectionsRepairPreview
    ) throws {
        guard !savedSmartCollectionsRepairIsStale(preview) else {
            throw ReviewReplayError.invalid("Your smart collections or library changed after the preview. Refresh the preview before continuing.")
        }
    }

    func makeSavedSmartCollectionsRepairPreview(
        focusID: UUID?,
        remappings: [UUID: ReviewSmartCollectionRemapping],
        at date: Date
    ) -> ReviewSavedSmartCollectionsRepairPreview {
        let available = Set(playlists.flatMap { $0.clips.flatMap(\.clipTags) })
        var entries: [ReviewSavedSmartCollectionRepairEntry] = []
        for collection in savedSmartCollections {
            if let focusID, collection.id != focusID { continue }
            let issues = savedSmartCollectionsHealthIssues(collection, availableTags: available)
            guard !issues.isEmpty else { continue }
            let remapping = remappings[collection.id] ?? ReviewSmartCollectionRemapping()
            let repaired = remapping.applying(to: savedRepairBackup([collection])).collections[0]
            let originalCount = searchNotesLibrary(collection.query, at: date).count
            let repairedCount = repaired.query == collection.query
                ? originalCount
                : searchNotesLibrary(repaired.query, at: date).count
            entries.append(ReviewSavedSmartCollectionRepairEntry(
                original: collection,
                repaired: repaired,
                originalIssues: issues,
                remainingIssues: savedSmartCollectionsHealthIssues(repaired, availableTags: available),
                originalCount: originalCount,
                repairedCount: repairedCount
            ))
        }
        return ReviewSavedSmartCollectionsRepairPreview(
            originalCollections: savedSmartCollections,
            focusID: focusID,
            remappings: remappings,
            entries: entries,
            context: savedSmartCollectionsRepairContext
        )
    }
}
