import Foundation

public struct ReviewSmartCollectionSnapshot: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID { collectionID }
    public let collectionID: UUID
    public var checkedAt: Date
    public var clipIDs: [UUID]

    public init(collectionID: UUID, checkedAt: Date, clipIDs: [UUID]) {
        self.collectionID = collectionID
        self.checkedAt = Date(timeIntervalSince1970: floor(checkedAt.timeIntervalSince1970))
        self.clipIDs = clipIDs
    }
}

public struct ReviewSmartCollectionDiff: Equatable, Sendable {
    public let collectionID: UUID
    public let checkedAt: Date
    public let added: [ReviewNotesLibraryEntry]
    public let removedCount: Int
    public let unchangedCount: Int

    public var addedCount: Int { added.count }
    public var hasChanges: Bool { !added.isEmpty || removedCount > 0 }
}

public extension ReviewReplayState {
    var savedSmartCollectionSnapshots: [ReviewSmartCollectionSnapshot] {
        smartCollectionSnapshots ?? []
    }

    func smartCollectionSnapshot(_ id: UUID) -> ReviewSmartCollectionSnapshot? {
        savedSmartCollectionSnapshots.first { $0.collectionID == id }
    }

    func smartCollectionDiff(_ id: UUID, at date: Date) -> ReviewSmartCollectionDiff? {
        guard smartCollection(id) != nil, let snapshot = smartCollectionSnapshot(id) else {
            return nil
        }
        let entries = smartCollectionEntries(id, at: date)
        let baseline = Set(snapshot.clipIDs)
        let current = Set(entries.map(\.clip.id))
        let added = entries.filter { !baseline.contains($0.clip.id) }
        let removedCount = baseline.subtracting(current).count
        let unchangedCount = entries.count - added.count
        return ReviewSmartCollectionDiff(
            collectionID: id,
            checkedAt: snapshot.checkedAt,
            added: added,
            removedCount: removedCount,
            unchangedCount: unchangedCount
        )
    }

    @discardableResult
    mutating func markSmartCollectionChecked(_ id: UUID, at date: Date) throws -> ReviewSmartCollectionSnapshot {
        guard date.timeIntervalSince1970.isFinite else {
            throw ReviewReplayError.invalid("The smart collection check date is invalid")
        }
        _ = try smartCollectionIndex(id)
        var seen = Set<UUID>()
        let clipIDs = smartCollectionEntries(id, at: date)
            .map(\.clip.id)
            .filter { seen.insert($0).inserted }
        let snapshot = ReviewSmartCollectionSnapshot(collectionID: id, checkedAt: date, clipIDs: clipIDs)
        var items = savedSmartCollectionSnapshots
        if let existingIndex = items.firstIndex(where: { $0.collectionID == id }) {
            items[existingIndex] = snapshot
        } else {
            items.append(snapshot)
        }
        smartCollectionSnapshots = items
        return snapshot
    }

    mutating func clearSmartCollectionSnapshot(_ id: UUID) throws {
        _ = try smartCollectionIndex(id)
        var items = savedSmartCollectionSnapshots
        guard let index = items.firstIndex(where: { $0.collectionID == id }) else {
            throw ReviewReplayError.invalid("This smart collection does not have a saved baseline")
        }
        items.remove(at: index)
        smartCollectionSnapshots = items.isEmpty ? nil : items
    }

    @discardableResult
    mutating func createPlaylistFromNewSmartCollectionClips(
        _ id: UUID,
        title: String? = nil,
        at date: Date
    ) throws -> UUID {
        let collection = savedSmartCollections[try smartCollectionIndex(id)]
        guard let diff = smartCollectionDiff(id, at: date) else {
            throw ReviewReplayError.invalid("Mark this smart collection checked before creating a playlist of new clips")
        }
        guard !diff.added.isEmpty else {
            throw ReviewReplayError.invalid("There are no new clips in \"\(collection.name)\" since the last check")
        }
        let defaultSuffix = " (New)"
        let defaultTitle = String(collection.name.prefix(200 - defaultSuffix.count)) + defaultSuffix
        let requested = (title ?? defaultTitle).trimmingCharacters(in: .whitespacesAndNewlines)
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
        let ordered = diff.added.map(\.id)
        return try createNotesPlaylist(title: name, locations: Set(ordered), at: date, ordered: ordered)
    }
}

extension ReviewReplayState {
    mutating func removeSmartCollectionSnapshotIfPresent(_ id: UUID) {
        guard var items = smartCollectionSnapshots else { return }
        items.removeAll { $0.collectionID == id }
        smartCollectionSnapshots = items.isEmpty ? nil : items
    }

    func validateSmartCollectionSnapshots() throws {
        let items = savedSmartCollectionSnapshots
        guard items.count <= ReviewSmartCollection.maximumCollections,
              Set(items.map(\.collectionID)).count == items.count else {
            throw ReviewReplayError.invalid("The saved smart collection baselines are invalid")
        }
        let validIDs = Set(savedSmartCollections.map(\.id))
        for item in items {
            guard validIDs.contains(item.collectionID),
                  item.checkedAt.timeIntervalSince1970.isFinite,
                  Set(item.clipIDs).count == item.clipIDs.count else {
                throw ReviewReplayError.invalid("The saved smart collection baseline is invalid")
            }
        }
    }
}
