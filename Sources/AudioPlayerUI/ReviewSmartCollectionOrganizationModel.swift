import Foundation
import AudioPlayerCore

public extension ReviewNotesLibraryModel {
    var displayedSmartCollectionSummaries: [ReviewSmartCollectionSummary] {
        replay.saved.orderedSmartCollectionSummaries(
            at: replay.now,
            sort: smartCollectionSortOrder,
            searchText: smartCollectionSearchText
        )
    }

    var hasPinnedSmartCollections: Bool {
        smartCollections.contains(where: \.isPinned)
    }

    var canManuallyReorderSmartCollections: Bool {
        canChange
            && smartCollectionSortOrder == .manual
            && smartCollectionSearchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !hasPinnedSmartCollections
    }

    func smartCollectionUsageSummary(_ collection: ReviewSmartCollection) -> String? {
        var parts: [String] = []
        if collection.isPinned {
            parts.append("Pinned")
        }
        if collection.openCount == 1 {
            parts.append("Opened once")
        } else if collection.openCount > 1 {
            parts.append("Opened \(collection.openCount) times")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " | ")
    }

    @discardableResult
    func togglePinSmartCollection(_ id: UUID) -> Bool {
        guard let existing = replay.saved.smartCollection(id) else {
            reportSmartCollectionError("This smart collection no longer exists")
            return false
        }
        var pinned = existing.isPinned
        let success = changeSmartCollections(existing.isPinned ? "Unpinned smart collection" : "Pinned smart collection") {
            pinned = try $0.togglePinSmartCollection(id)
        }
        if success {
            reportSmartCollection(pinned
                ? "Pinned smart collection \"\(existing.name)\""
                : "Unpinned smart collection \"\(existing.name)\"")
        }
        return success
    }

    @discardableResult
    func duplicateSmartCollection(_ id: UUID, named customName: String? = nil) -> UUID? {
        guard replay.saved.smartCollection(id) != nil else {
            reportSmartCollectionError("This smart collection no longer exists")
            return nil
        }
        var created: UUID?
        let success = changeSmartCollections("Duplicated smart collection") {
            created = try $0.duplicateSmartCollection(id, named: customName)
        }
        guard success, let createdID = created, let duplicated = replay.saved.smartCollection(createdID) else {
            return nil
        }
        activeSmartCollectionID = createdID
        query = duplicated.query
        showingNewOnlyForSmartCollection = false
        selection.removeAll()
        selectionAnchor = nil
        reportSmartCollection("Duplicated smart collection as \"\(duplicated.name)\"")
        return createdID
    }

    func clearSmartCollectionSearch() {
        smartCollectionSearchText = ""
    }
}
