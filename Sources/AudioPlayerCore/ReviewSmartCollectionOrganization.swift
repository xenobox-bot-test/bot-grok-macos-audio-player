import Foundation

public enum ReviewSmartCollectionSortOrder: String, Codable, CaseIterable, Identifiable, Sendable {
    case manual = "Saved Order"
    case mostUsed = "Most Used"
    case recentlyOpened = "Recently Opened"
    case name = "Name"

    public var id: String { rawValue }
}

public extension ReviewReplayState {
    @discardableResult
    mutating func setSmartCollectionPinned(_ id: UUID, _ pinned: Bool) throws -> Bool {
        let index = try smartCollectionIndex(id)
        let changed = savedSmartCollections[index].isPinned != pinned
        smartCollections?[index].isPinned = pinned
        return changed
    }

    @discardableResult
    mutating func togglePinSmartCollection(_ id: UUID) throws -> Bool {
        let index = try smartCollectionIndex(id)
        let next = !savedSmartCollections[index].isPinned
        smartCollections?[index].isPinned = next
        return next
    }

    mutating func recordSmartCollectionOpen(_ id: UUID, at date: Date) throws {
        guard date.timeIntervalSince1970.isFinite else {
            throw ReviewReplayError.invalid("The smart collection open date is invalid")
        }
        let index = try smartCollectionIndex(id)
        let current = savedSmartCollections[index]
        smartCollections?[index].openCount = current.openCount == Int.max ? Int.max : current.openCount + 1
        smartCollections?[index].lastOpenedAt = Date(timeIntervalSince1970: floor(date.timeIntervalSince1970))
    }

    @discardableResult
    mutating func duplicateSmartCollection(_ id: UUID, named customName: String? = nil) throws -> UUID {
        let index = try smartCollectionIndex(id)
        guard savedSmartCollections.count < ReviewSmartCollection.maximumCollections else {
            throw ReviewReplayError.invalid("You can save up to 100 smart collections")
        }
        let source = savedSmartCollections[index]
        let name: String
        if let customName {
            name = try ReviewSmartCollection.normalizedName(customName)
            try requireUniqueSmartCollectionName(name, excluding: nil)
        } else {
            name = try nextDuplicateSmartCollectionName(for: source.name)
        }
        let duplicate = ReviewSmartCollection(
            name: name,
            query: try ReviewSmartCollection.normalizedQuery(source.query),
            isPinned: false,
            openCount: 0,
            lastOpenedAt: nil
        )
        var items = savedSmartCollections
        items.insert(duplicate, at: index + 1)
        smartCollections = items
        return duplicate.id
    }

    func orderedSmartCollectionSummaries(
        at date: Date,
        sort: ReviewSmartCollectionSortOrder,
        searchText: String = ""
    ) -> [ReviewSmartCollectionSummary] {
        let needle = ReviewNotesText.fold(searchText.trimmingCharacters(in: .whitespacesAndNewlines))
        let base = smartCollectionSummaries(at: date).enumerated().filter { _, summary in
            guard !needle.isEmpty else { return true }
            if ReviewNotesText.fold(summary.collection.name).contains(needle) {
                return true
            }
            if ReviewNotesText.fold(summary.collection.query.text).contains(needle) {
                return true
            }
            return summary.collection.query.tags.contains { ReviewNotesText.fold($0).contains(needle) }
        }
        return base.sorted { left, right in
            let a = left.element.collection
            let b = right.element.collection
            if a.isPinned != b.isPinned {
                return a.isPinned
            }
            switch sort {
            case .manual:
                return left.offset < right.offset
            case .mostUsed:
                if a.openCount != b.openCount { return a.openCount > b.openCount }
                if a.lastOpenedAt != b.lastOpenedAt {
                    return (a.lastOpenedAt ?? .distantPast) > (b.lastOpenedAt ?? .distantPast)
                }
                return left.offset < right.offset
            case .recentlyOpened:
                if a.lastOpenedAt != b.lastOpenedAt {
                    return (a.lastOpenedAt ?? .distantPast) > (b.lastOpenedAt ?? .distantPast)
                }
                if a.openCount != b.openCount { return a.openCount > b.openCount }
                return left.offset < right.offset
            case .name:
                let comparison = a.name.localizedCaseInsensitiveCompare(b.name)
                if comparison != .orderedSame { return comparison == .orderedAscending }
                return left.offset < right.offset
            }
        }.map(\.element)
    }

    private func nextDuplicateSmartCollectionName(for baseName: String) throws -> String {
        let existing = Set(savedSmartCollections.map { ReviewNotesText.fold($0.name) })
        let base = try ReviewSmartCollection.normalizedName(baseName)
        let firstSuffix = " Copy"
        let firstBase = String(base.prefix(ReviewSmartCollection.maximumNameLength - firstSuffix.count))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let firstCandidate = (firstBase.isEmpty ? "Collection" : firstBase) + firstSuffix
        if !existing.contains(ReviewNotesText.fold(firstCandidate)) {
            return firstCandidate
        }
        var number = 2
        while number <= 1_000 {
            let suffix = " Copy \(number)"
            let trimmedBase = String(base.prefix(ReviewSmartCollection.maximumNameLength - suffix.count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let candidate = (trimmedBase.isEmpty ? "Collection" : trimmedBase) + suffix
            if !existing.contains(ReviewNotesText.fold(candidate)) {
                return candidate
            }
            number += 1
        }
        throw ReviewReplayError.invalid("Could not choose a unique name for the duplicated smart collection")
    }
}
