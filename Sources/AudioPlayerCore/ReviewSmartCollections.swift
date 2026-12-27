import Foundation

extension ReviewNotesContentFilter: Codable {}
extension ReviewNotesStatusFilter: Codable {}
extension ReviewNotesSort: Codable {}
extension ReviewTagMatch: Codable {}

extension ReviewNotesQuery: Codable {
    private enum CodingKeys: String, CodingKey {
        case text, playlistID, trackID, content, status, sort, tags, tagMatch, untaggedOnly, removedTags
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        text = try container.decodeIfPresent(String.self, forKey: .text) ?? ""
        playlistID = try container.decodeIfPresent(UUID.self, forKey: .playlistID)
        trackID = try container.decodeIfPresent(UUID.self, forKey: .trackID)
        content = try container.decodeIfPresent(ReviewNotesContentFilter.self, forKey: .content) ?? .all
        status = try container.decodeIfPresent(ReviewNotesStatusFilter.self, forKey: .status) ?? .all
        sort = try container.decodeIfPresent(ReviewNotesSort.self, forKey: .sort) ?? .library
        tags = try container.decodeIfPresent([String].self, forKey: .tags) ?? []
        tagMatch = try container.decodeIfPresent(ReviewTagMatch.self, forKey: .tagMatch) ?? .all
        untaggedOnly = try container.decodeIfPresent(Bool.self, forKey: .untaggedOnly) ?? false
        removedTags = try container.decodeIfPresent([String].self, forKey: .removedTags) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(text, forKey: .text)
        try container.encodeIfPresent(playlistID, forKey: .playlistID)
        try container.encodeIfPresent(trackID, forKey: .trackID)
        try container.encode(content, forKey: .content)
        try container.encode(status, forKey: .status)
        try container.encode(sort, forKey: .sort)
        try container.encode(tags, forKey: .tags)
        try container.encode(tagMatch, forKey: .tagMatch)
        try container.encode(untaggedOnly, forKey: .untaggedOnly)
        if !removedTags.isEmpty {
            try container.encode(removedTags, forKey: .removedTags)
        }
    }

    var excludesAllClipsForRemovedTags: Bool {
        !removedTags.isEmpty && (tagMatch == .all || tags.isEmpty)
    }

    mutating func renameFilterTag(_ source: String, to destination: String) {
        var seen = Set<String>()
        tags = tags.map { tag -> String in
            let normalized = (try? ReviewClipTags.normalize(tag)) ?? tag
            return normalized == source ? destination : tag
        }.filter { tag in
            seen.insert((try? ReviewClipTags.normalize(tag)) ?? tag).inserted
        }
    }

    mutating func removeFilterTags(_ removed: Set<String>) {
        guard !removed.isEmpty else { return }
        var remaining: [String] = []
        for tag in tags {
            let normalized = (try? ReviewClipTags.normalize(tag)) ?? tag
            if removed.contains(normalized) {
                if !removedTags.contains(normalized) { removedTags.append(normalized) }
            } else {
                remaining.append(tag)
            }
        }
        tags = remaining
    }
}

public struct ReviewSmartCollection: Codable, Equatable, Identifiable, Sendable {
    public static let maximumCollections = 100
    public static let maximumNameLength = 80

    private enum CodingKeys: String, CodingKey {
        case id, name, query, isPinned, openCount, lastOpenedAt
    }

    public let id: UUID
    public var name: String
    public var query: ReviewNotesQuery
    public var isPinned: Bool
    public var openCount: Int
    public var lastOpenedAt: Date?

    public init(
        id: UUID = UUID(),
        name: String,
        query: ReviewNotesQuery,
        isPinned: Bool = false,
        openCount: Int = 0,
        lastOpenedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.query = query
        self.isPinned = isPinned
        self.openCount = openCount
        self.lastOpenedAt = lastOpenedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        query = try container.decode(ReviewNotesQuery.self, forKey: .query)
        isPinned = try container.decodeIfPresent(Bool.self, forKey: .isPinned) ?? false
        openCount = try container.decodeIfPresent(Int.self, forKey: .openCount) ?? 0
        lastOpenedAt = try container.decodeIfPresent(Date.self, forKey: .lastOpenedAt)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(query, forKey: .query)
        if isPinned {
            try container.encode(isPinned, forKey: .isPinned)
        }
        if openCount != 0 {
            try container.encode(openCount, forKey: .openCount)
        }
        try container.encodeIfPresent(lastOpenedAt, forKey: .lastOpenedAt)
    }

    public func matches(_ other: ReviewNotesQuery) -> Bool {
        guard let normalized = try? Self.normalizedQuery(other) else { return query == other }
        return query == normalized
    }

    static func normalizedName(_ input: String) throws -> String {
        let name = input.precomposedStringWithCanonicalMapping
            .split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard !name.isEmpty, name.count <= maximumNameLength else {
            throw ReviewReplayError.invalid("Enter a smart collection name of 1 to 80 characters")
        }
        guard !name.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) else {
            throw ReviewReplayError.invalid("Smart collection names cannot contain control characters")
        }
        return name
    }

    static func normalizedTags(_ input: [String]) throws -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for item in input {
            let tag = try ReviewClipTags.normalize(item)
            if seen.insert(tag).inserted { result.append(tag) }
        }
        return result
    }

    static func normalizedQuery(_ input: ReviewNotesQuery) throws -> ReviewNotesQuery {
        var result = input
        result.tags = try normalizedTags(input.tags)
        result.removedTags = try normalizedTags(input.removedTags)
        guard result.text.count <= 2_000 else {
            throw ReviewReplayError.invalid("Smart collection searches can have up to 2,000 characters")
        }
        guard !result.untaggedOnly || (result.tags.isEmpty && result.removedTags.isEmpty) else {
            throw ReviewReplayError.invalid("Choose either specific tags or untagged clips for a smart collection")
        }
        return result
    }
}

public struct ReviewSmartCollectionSummary: Identifiable, Equatable, Sendable {
    public var id: UUID { collection.id }
    public let collection: ReviewSmartCollection
    public let count: Int
}

public extension ReviewReplayState {
    var savedSmartCollections: [ReviewSmartCollection] {
        smartCollections ?? []
    }

    func smartCollection(_ id: UUID) -> ReviewSmartCollection? {
        savedSmartCollections.first { $0.id == id }
    }

    func smartCollectionEntries(_ id: UUID, at date: Date) -> [ReviewNotesLibraryEntry] {
        guard let collection = smartCollection(id) else { return [] }
        return searchNotesLibrary(collection.query, at: date)
    }

    func smartCollectionSummaries(at date: Date) -> [ReviewSmartCollectionSummary] {
        savedSmartCollections.map {
            ReviewSmartCollectionSummary(collection: $0, count: searchNotesLibrary($0.query, at: date).count)
        }
    }

    @discardableResult
    mutating func saveSmartCollection(name: String, query: ReviewNotesQuery) throws -> UUID {
        let validName = try ReviewSmartCollection.normalizedName(name)
        try requireUniqueSmartCollectionName(validName, excluding: nil)
        guard savedSmartCollections.count < ReviewSmartCollection.maximumCollections else {
            throw ReviewReplayError.invalid("You can save up to 100 smart collections")
        }
        let collection = ReviewSmartCollection(name: validName, query: try ReviewSmartCollection.normalizedQuery(query))
        smartCollections = savedSmartCollections + [collection]
        return collection.id
    }

    mutating func renameSmartCollection(_ id: UUID, to name: String) throws {
        let index = try smartCollectionIndex(id)
        let validName = try ReviewSmartCollection.normalizedName(name)
        try requireUniqueSmartCollectionName(validName, excluding: id)
        smartCollections?[index].name = validName
    }

    mutating func updateSmartCollection(_ id: UUID, query: ReviewNotesQuery) throws {
        let index = try smartCollectionIndex(id)
        smartCollections?[index].query = try ReviewSmartCollection.normalizedQuery(query)
    }

    mutating func deleteSmartCollection(_ id: UUID) throws {
        let index = try smartCollectionIndex(id)
        var items = savedSmartCollections
        items.remove(at: index)
        smartCollections = items.isEmpty ? nil : items
        removeSmartCollectionSnapshotIfPresent(id)
    }

    mutating func moveSmartCollection(_ id: UUID, to destination: Int) throws {
        let index = try smartCollectionIndex(id)
        var items = savedSmartCollections
        guard items.indices.contains(destination) else {
            throw ReviewReplayError.invalid("Choose a valid position for the smart collection")
        }
        let item = items.remove(at: index)
        items.insert(item, at: destination)
        smartCollections = items
    }

    mutating func reorderSmartCollections(from offsets: IndexSet, to destination: Int) throws {
        let items = savedSmartCollections
        guard destination >= 0, destination <= items.count,
              offsets.allSatisfy({ items.indices.contains($0) }) else {
            throw ReviewReplayError.invalid("Choose a valid position for the smart collections")
        }
        let moving = offsets.map { items[$0] }
        var remaining = items.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
        let insertion = destination - offsets.filter { $0 < destination }.count
        remaining.insert(contentsOf: moving, at: insertion)
        smartCollections = remaining.isEmpty ? smartCollections : remaining
    }

    @discardableResult
    mutating func createSmartCollectionPlaylist(_ id: UUID, title: String? = nil, at date: Date) throws -> UUID {
        let collection = savedSmartCollections[try smartCollectionIndex(id)]
        let entries = searchNotesLibrary(collection.query, at: date)
        guard !entries.isEmpty else {
            throw ReviewReplayError.invalid("No clips currently match the smart collection \"\(collection.name)\"")
        }
        let requested = (title ?? collection.name).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !requested.isEmpty, requested.count <= 200 else {
            throw ReviewReplayError.invalid("Enter a playlist name of 1 to 200 characters")
        }
        let existing = Set(playlists.map(\.title))
        var name = requested
        var number = 2
        while existing.contains(name) {
            let suffix = " (\(number))"
            name = String(requested.prefix(200 - suffix.count)) + suffix
            number += 1
        }
        let ordered = entries.map(\.id)
        return try createNotesPlaylist(title: name, locations: Set(ordered), at: date, ordered: ordered)
    }
}

extension ReviewReplayState {
    func smartCollectionIndex(_ id: UUID) throws -> Int {
        guard let index = savedSmartCollections.firstIndex(where: { $0.id == id }) else {
            throw ReviewReplayError.invalid("This smart collection no longer exists")
        }
        return index
    }

    func requireUniqueSmartCollectionName(_ name: String, excluding id: UUID?) throws {
        let folded = ReviewNotesText.fold(name)
        guard !savedSmartCollections.contains(where: { $0.id != id && ReviewNotesText.fold($0.name) == folded }) else {
            throw ReviewReplayError.invalid("A smart collection named \"\(name)\" already exists")
        }
    }

    func validateSmartCollections() throws {
        let items = savedSmartCollections
        guard items.count <= ReviewSmartCollection.maximumCollections,
              Set(items.map(\.id)).count == items.count else {
            throw ReviewReplayError.invalid("The saved smart collections are invalid")
        }
        var names = Set<String>()
        for item in items {
            let name = try ReviewSmartCollection.normalizedName(item.name)
            let query = try ReviewSmartCollection.normalizedQuery(item.query)
            let validOpenDate = item.lastOpenedAt.map { $0.timeIntervalSince1970.isFinite } ?? true
            guard name == item.name, query == item.query,
                  item.openCount >= 0, validOpenDate,
                  names.insert(ReviewNotesText.fold(name)).inserted else {
                throw ReviewReplayError.invalid("The saved smart collection \"\(item.name)\" is invalid")
            }
        }
    }

    mutating func renameSmartCollectionTags(from source: String, to destination: String) {
        guard var items = smartCollections else { return }
        for index in items.indices {
            items[index].query.renameFilterTag(source, to: destination)
        }
        smartCollections = items
    }

    public mutating func reconcileSmartCollectionTags(previous: ReviewReplayState) {
        guard var items = smartCollections, !items.isEmpty else { return }
        let before = Set(previous.playlists.flatMap { $0.clips.flatMap(\.clipTags) } + (previous.clipArchive?.clips.flatMap { $0.clip.clipTags } ?? []))
        let after = Set(playlists.flatMap { $0.clips.flatMap(\.clipTags) } + (clipArchive?.clips.flatMap { $0.clip.clipTags } ?? []))
        let removed = before.subtracting(after)
        guard !removed.isEmpty else { return }
        for index in items.indices {
            items[index].query.removeFilterTags(removed)
        }
        smartCollections = items
    }
}
