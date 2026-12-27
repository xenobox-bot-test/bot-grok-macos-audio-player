import Foundation

public struct ReviewSmartCollectionsBackup: Codable, Equatable, Sendable {
    public static let identifier = "review-smart-collections"
    public static let currentVersion = 1
    public static let maximumBytes = 5 * 1_024 * 1_024

    public var format: String
    public var version: Int
    public var exportedAt: Date
    public var collections: [ReviewSmartCollection]

    public init(collections: [ReviewSmartCollection], exportedAt: Date) {
        format = Self.identifier
        version = Self.currentVersion
        self.exportedAt = Date(timeIntervalSince1970: floor(exportedAt.timeIntervalSince1970))
        self.collections = collections
    }

    private struct Header: Decodable {
        let format: String
        let version: Int
    }

    public func validated() throws -> ReviewSmartCollectionsBackup {
        try Self.checkHeader(format: format, version: version)
        guard collections.count <= ReviewSmartCollection.maximumCollections else {
            throw ReviewReplayError.invalid("A smart collections backup can contain up to 100 collections")
        }
        guard Set(collections.map(\.id)).count == collections.count else {
            throw ReviewReplayError.invalid("The smart collections backup contains the same collection more than once")
        }
        var result = self
        var names = Set<String>()
        for index in collections.indices {
            let item = collections[index]
            let name = try ReviewSmartCollection.normalizedName(item.name)
            let query = try ReviewSmartCollection.normalizedQuery(item.query)
            guard names.insert(ReviewNotesText.fold(name)).inserted else {
                throw ReviewReplayError.invalid("The smart collections backup contains the name \"\(name)\" more than once")
            }
            result.collections[index].name = name
            result.collections[index].query = query
        }
        return result
    }

    private static func checkHeader(format: String, version: Int) throws {
        guard format == identifier else {
            throw ReviewReplayError.invalid("This file is not a smart collections backup")
        }
        guard version == currentVersion else {
            throw ReviewReplayError.invalid("Smart collections backup version \(version) is not supported")
        }
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(validated())
        guard data.count <= Self.maximumBytes else {
            throw ReviewReplayError.invalid("The smart collections backup is larger than 5 MB")
        }
        return data
    }

    public static func decode(_ data: Data) throws -> ReviewSmartCollectionsBackup {
        guard data.count <= maximumBytes else {
            throw ReviewReplayError.invalid("Choose a smart collections backup smaller than 5 MB")
        }
        var content = data
        if content.starts(with: [0xEF, 0xBB, 0xBF]) {
            content = Data(content.dropFirst(3))
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let header: Header
        do {
            header = try decoder.decode(Header.self, from: content)
        } catch {
            throw ReviewReplayError.invalid("Could not read this JSON file as a smart collections backup")
        }
        try checkHeader(format: header.format, version: header.version)
        let backup: ReviewSmartCollectionsBackup
        do {
            backup = try decoder.decode(ReviewSmartCollectionsBackup.self, from: content)
        } catch {
            throw ReviewReplayError.invalid("The smart collections backup is damaged or incomplete")
        }
        return try backup.validated()
    }

    public static func read(from url: URL) throws -> ReviewSmartCollectionsBackup {
        guard url.isFileURL, url.pathExtension.lowercased() == "json" else {
            throw ReviewReplayError.invalid("Choose a local JSON smart collections backup")
        }
        let values = try url.resolvingSymlinksInPath().resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values.isRegularFile == true else {
            throw ReviewReplayError.invalid("Choose a regular smart collections backup file")
        }
        guard (values.fileSize ?? 0) <= maximumBytes else {
            throw ReviewReplayError.invalid("Choose a smart collections backup smaller than 5 MB")
        }
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let data = try handle.read(upToCount: maximumBytes + 1) ?? Data()
        return try decode(data)
    }

    public static func filesOverlap(_ url: URL, _ other: URL) -> Bool {
        let destination = url.standardizedFileURL.resolvingSymlinksInPath()
        let resolved = other.standardizedFileURL.resolvingSymlinksInPath()
        if resolved == destination || resolved.path == url.standardizedFileURL.path {
            return true
        }
        let manager = FileManager.default
        if let destinationAttributes = try? manager.attributesOfItem(atPath: destination.path),
           let otherAttributes = try? manager.attributesOfItem(atPath: resolved.path),
           let file = destinationAttributes[.systemFileNumber] as? NSNumber,
           let otherFile = otherAttributes[.systemFileNumber] as? NSNumber,
           let system = destinationAttributes[.systemNumber] as? NSNumber,
           let otherSystem = otherAttributes[.systemNumber] as? NSNumber,
           file == otherFile, system == otherSystem {
            return true
        }
        return false
    }

    public func write(to url: URL, protectedURLs: Set<URL>) throws {
        guard url.isFileURL, url.pathExtension.lowercased() == "json" else {
            throw ReviewReplayError.invalid("Save this smart collections backup as a .json file")
        }
        for protected in protectedURLs where Self.filesOverlap(url, protected) {
            throw ReviewReplayError.invalid("Choose another file to avoid overwriting audio or saved review data")
        }
        let manager = FileManager.default
        if let attributes = try? manager.attributesOfItem(atPath: url.path),
           let type = attributes[.type] as? FileAttributeType {
            guard type != .typeSymbolicLink else {
                throw ReviewReplayError.invalid("Save the smart collections backup to a regular file, not a symbolic link")
            }
            guard type == .typeRegular else {
                throw ReviewReplayError.invalid("Choose a regular file for the smart collections backup")
            }
        }
        let data = try encoded()
        try data.write(to: url, options: .atomic)
    }
}

public enum ReviewSmartCollectionImportMode: String, CaseIterable, Identifiable, Sendable {
    case keepExisting = "Merge, Keep Existing"
    case overwriteMatching = "Merge, Overwrite Matching Names"
    case replaceAll = "Replace All"

    public var id: String { rawValue }

    public var explanation: String {
        switch self {
        case .keepExisting:
            return "Adds new collections and keeps your current collections when names match."
        case .overwriteMatching:
            return "Adds new collections and updates current collections with matching names. Other current collections stay."
        case .replaceAll:
            return "Replaces all current smart collections with the collections in this backup."
        }
    }
}

public enum ReviewSmartCollectionImportKind: Equatable, Sendable {
    case added
    case conflict
    case unchanged
}

public struct ReviewSmartCollectionImportEntry: Identifiable, Equatable, Sendable {
    public var id: UUID { incoming.id }
    public let incoming: ReviewSmartCollection
    public let existing: ReviewSmartCollection?
    public let missingTags: [String]
    public let missingPlaylist: Bool
    public let missingEpisode: Bool
    public var episodeOutsidePlaylist: Bool = false

    public var hasWarnings: Bool {
        !missingTags.isEmpty || missingPlaylist || missingEpisode || episodeOutsidePlaylist
    }

    public var kind: ReviewSmartCollectionImportKind {
        guard let existing else { return .added }
        return existing.name == incoming.name && existing.query == incoming.query ? .unchanged : .conflict
    }
}

public struct ReviewSmartCollectionImportPreview: Equatable, Sendable {
    public let backup: ReviewSmartCollectionsBackup
    public let originalCollections: [ReviewSmartCollection]
    public let entries: [ReviewSmartCollectionImportEntry]
    public let removedByReplacement: [ReviewSmartCollection]
    var originalBackup: ReviewSmartCollectionsBackup? = nil
    public internal(set) var remapping = ReviewSmartCollectionRemapping()
    var remappingContext: [ReviewSmartCollectionRemappingContext]? = nil

    public var sourceBackup: ReviewSmartCollectionsBackup { originalBackup ?? backup }
    public var withWarnings: [ReviewSmartCollectionImportEntry] { entries.filter(\.hasWarnings) }
    public var withMismatchedScopes: [ReviewSmartCollectionImportEntry] { entries.filter(\.episodeOutsidePlaylist) }

    public var added: [ReviewSmartCollectionImportEntry] { entries.filter { $0.kind == .added } }
    public var conflicts: [ReviewSmartCollectionImportEntry] { entries.filter { $0.kind == .conflict } }
    public var unchanged: [ReviewSmartCollectionImportEntry] { entries.filter { $0.kind == .unchanged } }
    public var withMissingTags: [ReviewSmartCollectionImportEntry] { entries.filter { !$0.missingTags.isEmpty } }

    public func result(for mode: ReviewSmartCollectionImportMode) -> [ReviewSmartCollection] {
        var result: [ReviewSmartCollection]
        switch mode {
        case .keepExisting, .overwriteMatching:
            result = originalCollections
            if mode == .overwriteMatching {
                for entry in entries where entry.kind == .conflict {
                    guard let existing = entry.existing,
                          let index = result.firstIndex(where: { $0.id == existing.id }) else { continue }
                    result[index].name = entry.incoming.name
                    result[index].query = entry.incoming.query
                }
            }
        case .replaceAll:
            result = []
        }

        var used = Set<UUID>()
        if mode == .replaceAll {
            used.formUnion(entries.compactMap { $0.existing?.id })
        } else {
            used.formUnion(originalCollections.map(\.id))
        }
        var reserved = used
        reserved.formUnion(entries.map(\.incoming.id))

        func imported(_ entry: ReviewSmartCollectionImportEntry) -> ReviewSmartCollection {
            var id = entry.incoming.id
            if used.contains(id) {
                repeat {
                    id = UUID()
                } while reserved.contains(id)
            }
            used.insert(id)
            reserved.insert(id)
            return ReviewSmartCollection(id: id, name: entry.incoming.name, query: entry.incoming.query)
        }

        for entry in entries {
            if mode == .replaceAll {
                if let existing = entry.existing {
                    var retained = existing
                    retained.name = entry.incoming.name
                    retained.query = entry.incoming.query
                    result.append(retained)
                } else {
                    result.append(imported(entry))
                }
            } else if entry.existing == nil {
                result.append(imported(entry))
            }
        }
        return result
    }

    public func exceedsLimit(for mode: ReviewSmartCollectionImportMode) -> Bool {
        let count = mode == .replaceAll
            ? backup.collections.count
            : originalCollections.count + added.count
        return count > ReviewSmartCollection.maximumCollections
    }

    public func changesCollections(for mode: ReviewSmartCollectionImportMode) -> Bool {
        if !added.isEmpty { return true }
        switch mode {
        case .keepExisting:
            return false
        case .overwriteMatching:
            return !conflicts.isEmpty
        case .replaceAll:
            if !conflicts.isEmpty || !removedByReplacement.isEmpty { return true }
            return entries.compactMap { $0.existing?.id } != originalCollections.map(\.id)
        }
    }
}

public extension ReviewReplayState {
    func smartCollectionsBackup(at date: Date) throws -> ReviewSmartCollectionsBackup {
        try validateSmartCollections()
        return try ReviewSmartCollectionsBackup(collections: savedSmartCollections, exportedAt: date).validated()
    }

    func previewSmartCollectionsImport(_ input: ReviewSmartCollectionsBackup) throws -> ReviewSmartCollectionImportPreview {
        let backup = try input.validated()
        let current = savedSmartCollections
        var byName: [String: ReviewSmartCollection] = [:]
        for collection in current {
            byName[ReviewNotesText.fold(collection.name)] = collection
        }
        let availableTags = Set(playlists.flatMap { $0.clips.flatMap(\.clipTags) })
        let playlistIDs = Set(playlists.map(\.id))
        let trackIDs = Set(playlists.flatMap { $0.clips.map { $0.source.trackID } })
        var matched = Set<UUID>()
        let entries = backup.collections.map { incoming -> ReviewSmartCollectionImportEntry in
            let existing = byName[ReviewNotesText.fold(incoming.name)]
            if let existing { matched.insert(existing.id) }
            var seen = Set<String>()
            let missing = (incoming.query.tags + incoming.query.removedTags).filter {
                (!availableTags.contains($0) || incoming.query.removedTags.contains($0)) && seen.insert($0).inserted
            }
            var outside = false
            if let playlistID = incoming.query.playlistID,
               let trackID = incoming.query.trackID,
               trackIDs.contains(trackID),
               let playlist = playlists.first(where: { $0.id == playlistID }) {
                outside = !playlist.clips.contains { $0.source.trackID == trackID }
            }
            return ReviewSmartCollectionImportEntry(
                incoming: incoming,
                existing: existing,
                missingTags: missing,
                missingPlaylist: incoming.query.playlistID.map { !playlistIDs.contains($0) } ?? false,
                missingEpisode: incoming.query.trackID.map { !trackIDs.contains($0) } ?? false,
                episodeOutsidePlaylist: outside
            )
        }
        return ReviewSmartCollectionImportPreview(
            backup: backup,
            originalCollections: current,
            entries: entries,
            removedByReplacement: current.filter { !matched.contains($0.id) }
        )
    }

    @discardableResult
    mutating func applySmartCollectionsImport(
        _ preview: ReviewSmartCollectionImportPreview,
        mode: ReviewSmartCollectionImportMode
    ) throws -> Bool {
        let current = try currentSmartCollectionsImport(preview)
        guard current == preview else {
            throw ReviewReplayError.invalid("Your smart collections or library changed after the preview. Review the updated preview before importing.")
        }
        guard !preview.exceedsLimit(for: mode) else {
            throw ReviewReplayError.invalid("This import would exceed the limit of 100 smart collections. Delete some collections or choose Replace All.")
        }
        guard preview.changesCollections(for: mode) else { return false }
        var next = self
        let result = preview.result(for: mode)
        next.smartCollections = result.isEmpty ? nil : result
        if let snapshots = next.smartCollectionSnapshots {
            let remainingIDs = Set(result.map(\.id))
            let retained = snapshots.filter { remainingIDs.contains($0.collectionID) }
            next.smartCollectionSnapshots = retained.isEmpty ? nil : retained
        }
        try next.validateSmartCollections()
        try next.validateSmartCollectionSnapshots()
        self = next
        return true
    }
}
