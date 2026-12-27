import Foundation

public enum ReviewSmartCollectionTagRepair: Hashable, Sendable {
    case keep
    case map(String)
    case drop
}

public struct ReviewSmartCollectionScope: Hashable, Sendable {
    public var playlistID: UUID?
    public var trackID: UUID?

    public init(playlistID: UUID?, trackID: UUID?) {
        self.playlistID = playlistID
        self.trackID = trackID
    }

    init(_ query: ReviewNotesQuery) {
        playlistID = query.playlistID
        trackID = query.trackID
    }
}

public struct ReviewSmartCollectionRemapping: Equatable, Sendable {
    public internal(set) var tags: [String: ReviewSmartCollectionTagRepair] = [:]
    public internal(set) var tagCollections: [String: Set<UUID>] = [:]
    public internal(set) var scopes: [UUID: ReviewSmartCollectionScope] = [:]

    public init() {}

    public var isEmpty: Bool { tags.isEmpty && scopes.isEmpty }
    public var count: Int { tags.count + scopes.count }

    func applying(to backup: ReviewSmartCollectionsBackup) -> ReviewSmartCollectionsBackup {
        var result = backup
        for index in result.collections.indices {
            let original = backup.collections[index].query
            var query = original
            if !tags.isEmpty {
                let collectionID = backup.collections[index].id
                func repair(for tag: String) -> ReviewSmartCollectionTagRepair {
                    guard tagCollections[tag]?.contains(collectionID) == true else { return .keep }
                    return tags[tag] ?? .keep
                }
                var included: [String] = []
                var seen = Set<String>()
                func include(_ tag: String) {
                    if seen.insert(tag).inserted { included.append(tag) }
                }
                for tag in original.tags {
                    switch repair(for: tag) {
                    case .keep: include(tag)
                    case .map(let destination): include(destination)
                    case .drop: break
                    }
                }
                var removed: [String] = []
                for tag in original.removedTags {
                    switch repair(for: tag) {
                    case .keep: removed.append(tag)
                    case .map(let destination): include(destination)
                    case .drop: break
                    }
                }
                query.tags = included
                query.removedTags = removed
            }
            if let scope = scopes[backup.collections[index].id] {
                query.playlistID = scope.playlistID
                query.trackID = scope.trackID
            }
            result.collections[index].query = query
        }
        return result
    }
}

public struct ReviewSmartCollectionTagIssue: Identifiable, Equatable, Sendable {
    public var id: String { tag }
    public let tag: String
    public let collections: [ReviewSmartCollection]
}

struct ReviewSmartCollectionRemappingContext: Equatable, Sendable {
    let playlistID: UUID
    let title: String
    let trackIDs: [UUID]
    let episodeTitles: [String]
    let tags: [[String]]
}

public extension ReviewReplayState {
    func smartCollectionScopeNeedsRepair(_ scope: ReviewSmartCollectionScope) -> Bool {
        if let playlistID = scope.playlistID {
            guard let playlist = playlists.first(where: { $0.id == playlistID }) else { return true }
            if let trackID = scope.trackID {
                return !playlist.clips.contains { $0.source.trackID == trackID }
            }
            return false
        }
        if let trackID = scope.trackID {
            return !playlists.contains { $0.clips.contains { $0.source.trackID == trackID } }
        }
        return false
    }

    func smartCollectionImportTagIssues(_ preview: ReviewSmartCollectionImportPreview) -> [ReviewSmartCollectionTagIssue] {
        let available = Set(playlists.flatMap { $0.clips.flatMap(\.clipTags) })
        var order: [String] = []
        var grouped: [String: [ReviewSmartCollection]] = [:]
        for collection in preview.sourceBackup.collections {
            var seen = Set<String>()
            for tag in collection.query.tags + collection.query.removedTags where seen.insert(tag).inserted {
                let missing = !available.contains(tag) || collection.query.removedTags.contains(tag)
                let repaired = preview.remapping.tagCollections[tag]?.contains(collection.id) == true
                guard missing || repaired else { continue }
                if grouped[tag] == nil { order.append(tag) }
                grouped[tag, default: []].append(collection)
            }
        }
        return order.map { ReviewSmartCollectionTagIssue(tag: $0, collections: grouped[$0] ?? []) }
    }

    func smartCollectionImportScopeIssues(_ preview: ReviewSmartCollectionImportPreview) -> [ReviewSmartCollection] {
        preview.sourceBackup.collections.filter {
            preview.remapping.scopes[$0.id] != nil || smartCollectionScopeNeedsRepair(ReviewSmartCollectionScope($0.query))
        }
    }

    func smartCollectionImportEpisodes() -> [ReviewNotesEpisode] {
        notesLibraryEpisodes()
    }

    func smartCollectionImportMatchCount(_ collection: ReviewSmartCollection, at date: Date) -> Int {
        searchNotesLibrary(collection.query, at: date).count
    }

    func previewSmartCollectionsImport(
        _ input: ReviewSmartCollectionsBackup,
        remapping: ReviewSmartCollectionRemapping
    ) throws -> ReviewSmartCollectionImportPreview {
        let source = try input.validated()
        guard !remapping.isEmpty else { return try previewSmartCollectionsImport(source) }
        try validateSmartCollectionRemapping(remapping, source: source)
        var preview = try previewSmartCollectionsImport(remapping.applying(to: source))
        preview.originalBackup = source
        preview.remapping = remapping
        preview.remappingContext = playlists.map { playlist in
            ReviewSmartCollectionRemappingContext(
                playlistID: playlist.id,
                title: playlist.title,
                trackIDs: playlist.clips.map { $0.source.trackID },
                episodeTitles: playlist.clips.map { $0.source.episodeTitle },
                tags: playlist.clips.map(\.clipTags)
            )
        }
        return preview
    }

    func currentSmartCollectionsImport(
        _ preview: ReviewSmartCollectionImportPreview
    ) throws -> ReviewSmartCollectionImportPreview {
        try previewSmartCollectionsImport(preview.sourceBackup, remapping: preview.remapping)
    }

    func repairingSmartCollectionImportTag(
        _ tag: String,
        with repair: ReviewSmartCollectionTagRepair,
        in preview: ReviewSmartCollectionImportPreview
    ) throws -> ReviewSmartCollectionImportPreview {
        let normalized = try ReviewClipTags.normalize(tag)
        guard smartCollectionImportTagIssues(preview).contains(where: { $0.tag == normalized }) else {
            throw ReviewReplayError.invalid("Choose a missing tag from this import preview")
        }
        var remapping = preview.remapping
        switch repair {
        case .keep:
            remapping.tags.removeValue(forKey: normalized)
            remapping.tagCollections.removeValue(forKey: normalized)
        case .drop:
            remapping.tags[normalized] = .drop
        case .map(let destination):
            remapping.tags[normalized] = .map(try ReviewClipTags.normalize(destination))
        }
        if repair != .keep, remapping.tagCollections[normalized] == nil {
            let available = Set(playlists.flatMap { $0.clips.flatMap(\.clipTags) })
            let affected = preview.sourceBackup.collections.filter { collection in
                collection.query.removedTags.contains(normalized) ||
                    (collection.query.tags.contains(normalized) && !available.contains(normalized))
            }
            remapping.tagCollections[normalized] = Set(affected.map(\.id))
        }
        return try previewSmartCollectionsImport(preview.sourceBackup, remapping: remapping)
    }

    func repairingSmartCollectionImportScope(
        _ collectionID: UUID,
        with scope: ReviewSmartCollectionScope?,
        in preview: ReviewSmartCollectionImportPreview
    ) throws -> ReviewSmartCollectionImportPreview {
        guard let original = smartCollectionImportScopeIssues(preview).first(where: { $0.id == collectionID }) else {
            throw ReviewReplayError.invalid("Choose a collection with a missing or mismatched scope from this import preview")
        }
        var remapping = preview.remapping
        if let scope, scope != ReviewSmartCollectionScope(original.query) {
            remapping.scopes[collectionID] = scope
        } else {
            remapping.scopes.removeValue(forKey: collectionID)
        }
        return try previewSmartCollectionsImport(preview.sourceBackup, remapping: remapping)
    }

    func refreshedSmartCollectionsImport(
        _ preview: ReviewSmartCollectionImportPreview
    ) throws -> ReviewSmartCollectionImportRefresh {
        let source = try preview.sourceBackup.validated()
        var remapping = preview.remapping
        var discarded = 0
        for (tag, repair) in remapping.tags {
            if !isValidSmartCollectionTagRepair(tag, repair: repair, source: source) {
                remapping.tags.removeValue(forKey: tag)
                remapping.tagCollections.removeValue(forKey: tag)
                discarded += 1
            }
        }
        for (id, scope) in remapping.scopes {
            if !isValidSmartCollectionScopeRepair(id, scope: scope, source: source) {
                remapping.scopes.removeValue(forKey: id)
                discarded += 1
            }
        }
        return ReviewSmartCollectionImportRefresh(
            preview: try previewSmartCollectionsImport(source, remapping: remapping),
            discardedRepairs: discarded
        )
    }
}

public struct ReviewSmartCollectionImportRefresh: Equatable, Sendable {
    public let preview: ReviewSmartCollectionImportPreview
    public let discardedRepairs: Int
}

extension ReviewReplayState {
    func isValidSmartCollectionTagRepair(
        _ tag: String,
        repair: ReviewSmartCollectionTagRepair,
        source: ReviewSmartCollectionsBackup
    ) -> Bool {
        guard source.collections.contains(where: {
            $0.query.tags.contains(tag) || $0.query.removedTags.contains(tag)
        }) else { return false }
        if case .map(let destination) = repair {
            return playlists.contains { $0.clips.contains { $0.clipTags.contains(destination) } }
        }
        return true
    }

    func isValidSmartCollectionScopeRepair(
        _ id: UUID,
        scope: ReviewSmartCollectionScope,
        source: ReviewSmartCollectionsBackup
    ) -> Bool {
        guard let original = source.collections.first(where: { $0.id == id })?.query else { return false }
        if let playlistID = scope.playlistID, playlistID != original.playlistID {
            guard playlists.contains(where: { $0.id == playlistID }) else { return false }
        }
        if let trackID = scope.trackID, trackID != original.trackID {
            guard playlists.contains(where: { playlist in
                playlist.clips.contains { $0.source.trackID == trackID }
            }) else { return false }
        }
        return true
    }

    func validateSmartCollectionRemapping(
        _ remapping: ReviewSmartCollectionRemapping,
        source: ReviewSmartCollectionsBackup
    ) throws {
        for (tag, repair) in remapping.tags {
            guard isValidSmartCollectionTagRepair(tag, repair: repair, source: source) else {
                throw ReviewReplayError.invalid("Choose an existing library tag to replace #\(tag)")
            }
        }
        for (id, scope) in remapping.scopes {
            guard isValidSmartCollectionScopeRepair(id, scope: scope, source: source) else {
                throw ReviewReplayError.invalid("Choose a playlist and episode that are in your library")
            }
        }
    }
}
