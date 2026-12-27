import Foundation

public struct BookmarkTourLinkCandidate: Equatable, Identifiable, Sendable {
    public var id: UUID { tourID }
    public var tourID: UUID
    public var tourName: String
    public var original: BookmarkTourItem
    public var position: Int
    public var targetBookmarkID: UUID?
    public var existing: BookmarkTourItem?
    public var existingPosition: Int?
    public var customNote: String? = nil

    public var mergesDuplicate: Bool { existing != nil }

    public var combinedNote: String {
        guard let existing else { return original.reflection }
        let first = existing.reflection
        let second = original.reflection
        if first.isEmpty { return second }
        if second.isEmpty || first == second { return first }
        return first + "\n\n" + second
    }

    public var resultingNote: String {
        if mergesDuplicate, let customNote {
            return customNote.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return combinedNote
    }

    public var resultingStatus: BookmarkTourItemStatus {
        guard let existing else { return original.status }
        if original.status == .pending || existing.status == .pending { return .pending }
        if original.status == .reviewed || existing.status == .reviewed { return .reviewed }
        return .skipped
    }

    public var problem: String? {
        guard resultingNote.count > 1000 else { return nil }
        return "The combined tour note for \(tourName) has \(resultingNote.count) characters. Shorten it to 1,000 or fewer"
    }

    public func representsSameStop(as other: BookmarkTourLinkCandidate) -> Bool {
        var left = self
        var right = other
        left.customNote = nil
        right.customNote = nil
        return left == right
    }
}

public extension BookmarkTourState {
    func restoredBookmarkLinks(
        originalBookmarkID: UUID,
        targetBookmarkID: UUID?,
        excludingTourID: UUID? = nil
    ) -> [BookmarkTourLinkCandidate] {
        guard originalBookmarkID != targetBookmarkID else { return [] }
        var result: [BookmarkTourLinkCandidate] = []
        for tour in tours where tour.id != excludingTourID {
            guard let index = tour.items.firstIndex(where: { $0.bookmarkID == originalBookmarkID }) else {
                continue
            }
            let targetIndex = targetBookmarkID.flatMap { target in
                tour.items.firstIndex { $0.bookmarkID == target }
            }
            result.append(BookmarkTourLinkCandidate(
                tourID: tour.id,
                tourName: tour.name,
                original: tour.items[index],
                position: index + 1,
                targetBookmarkID: targetBookmarkID,
                existing: targetIndex.map { tour.items[$0] },
                existingPosition: targetIndex.map { $0 + 1 }
            ))
        }
        return result
    }

    mutating func linkRestoredBookmark(
        _ links: [BookmarkTourLinkCandidate],
        originalBookmarkID: UUID,
        to bookmark: Bookmark,
        targetAlreadyExisted: Bool,
        excludingTourID: UUID? = nil,
        at date: Date
    ) throws {
        guard !links.isEmpty else { return }
        guard originalBookmarkID != bookmark.id else {
            throw BookmarkTourError.invalid("Choose a restored bookmark to link these tours")
        }
        guard Set(links.map { $0.tourID }).count == links.count else {
            throw BookmarkTourError.invalid("Choose each bookmark tour only once")
        }
        let current = restoredBookmarkLinks(
            originalBookmarkID: originalBookmarkID,
            targetBookmarkID: targetAlreadyExisted ? bookmark.id : nil,
            excludingTourID: excludingTourID
        )
        var next = self
        for link in links {
            guard let latest = current.first(where: { $0.tourID == link.tourID }),
                  latest.representsSameStop(as: link) else {
                throw BookmarkTourError.invalid(
                    "\(link.tourName) changed. Review the other tours before linking this bookmark"
                )
            }
            if let problem = link.problem {
                throw BookmarkTourError.invalid(problem)
            }
            try next.update(link.tourID, at: date) { tour in
                guard let originalIndex = tour.items.firstIndex(where: {
                    $0.bookmarkID == originalBookmarkID
                }) else {
                    throw BookmarkTourError.invalid("This stop is no longer in \(tour.name)")
                }
                var merged = link.existing ?? link.original
                merged.bookmarkID = bookmark.id
                merged.savedTitle = bookmark.title
                merged.reflection = link.resultingNote
                merged.status = link.resultingStatus

                if let existing = link.existing,
                   let targetIndex = tour.items.firstIndex(where: { $0.bookmarkID == bookmark.id }) {
                    if link.original.listenAgain == true || existing.listenAgain == true {
                        merged.listenAgain = true
                    }
                    merged.autoplaySeconds = existing.autoplaySeconds ?? link.original.autoplaySeconds
                    let insertion = min(originalIndex, targetIndex)
                    let removal = max(originalIndex, targetIndex)
                    tour.items[insertion] = merged
                    tour.items.remove(at: removal)
                } else {
                    guard !tour.items.contains(where: { $0.bookmarkID == bookmark.id }) else {
                        throw BookmarkTourError.invalid("\(tour.name) already contains this bookmark")
                    }
                    tour.items[originalIndex] = merged
                }
                if tour.currentBookmarkID == originalBookmarkID {
                    tour.currentBookmarkID = bookmark.id
                }
            }
        }
        try next.validate()
        self = next
    }
}
