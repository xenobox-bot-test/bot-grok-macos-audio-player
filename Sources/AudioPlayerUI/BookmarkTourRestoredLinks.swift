import Foundation
import AudioPlayerCore

public struct BookmarkTourLinkUndo: Equatable, Sendable {
    public var before: [BookmarkTour]
    public var after: [BookmarkTour]
}

@MainActor
public extension BookmarkTourModel {
    func otherTourLinks(
        for recap: BookmarkTourSessionRecap,
        plan: BookmarkTourBookmarkRecreation
    ) -> [BookmarkTourLinkCandidate] {
        guard !loadFailed else { return [] }
        return saved.restoredBookmarkLinks(
            originalBookmarkID: plan.draft.bookmarkID,
            targetBookmarkID: plan.existingBookmark?.id,
            excludingTourID: recap.tourID
        )
    }

    func remainingRestoredBookmarkLinks(
        for recap: BookmarkTourSessionRecap,
        player: PlayerViewModel
    ) -> [BookmarkTourLinkCandidate] {
        guard !loadFailed, let restored = recap.restoredBookmark,
              player.bookmarkStore.bookmark(id: restored.originalBookmarkID) == nil,
              player.bookmarkStore.bookmark(id: restored.bookmarkID) != nil else { return [] }
        return saved.restoredBookmarkLinks(
            originalBookmarkID: restored.originalBookmarkID,
            targetBookmarkID: restored.bookmarkID
        )
    }

    @discardableResult
    func linkRemainingTours(
        _ links: [BookmarkTourLinkCandidate],
        from recap: BookmarkTourSessionRecap,
        player: PlayerViewModel
    ) throws -> BookmarkTourLinkUndo {
        guard !links.isEmpty else {
            throw BookmarkTourError.invalid("Choose at least one tour to link")
        }
        guard !autoplay.isActive else {
            throw BookmarkTourError.invalid("Stop the current autoplay before linking other tours")
        }
        guard !loadFailed else {
            throw BookmarkTourError.invalid("Recover saved bookmark tours before linking this bookmark")
        }
        let stored = try recreationStoredRecap(recap.id)
        guard let restored = stored.restoredBookmark, restored == recap.restoredBookmark else {
            throw BookmarkTourError.invalid("This session recap no longer has the same restored bookmark")
        }
        guard player.bookmarkStore.bookmark(id: restored.originalBookmarkID) == nil else {
            throw BookmarkTourError.invalid("The original bookmark exists again")
        }
        guard let bookmark = player.bookmarkStore.bookmark(id: restored.bookmarkID) else {
            throw BookmarkTourError.invalid("The restored bookmark was deleted")
        }
        guard let track = recreationEpisodes(player: player).first(where: { $0.id == bookmark.trackID }) else {
            throw BookmarkTourError.invalid("The episode for the restored bookmark is no longer in the library")
        }
        guard track.duration <= 0 || bookmark.time <= track.duration else {
            throw BookmarkTourError.invalid("The restored bookmark is beyond the end of the episode")
        }
        let ids = links.map { $0.tourID }
        let before = ids.compactMap { saved.tour($0) }
        let date = now()
        let status = links.count == 1
            ? "Linked restored bookmark in 1 tour"
            : "Linked restored bookmark in \(links.count) tours"
        let success = change(status) { state in
            try state.linkRestoredBookmark(
                links,
                originalBookmarkID: restored.originalBookmarkID,
                to: bookmark,
                targetAlreadyExisted: true,
                at: date
            )
        }
        guard success else {
            throw BookmarkTourError.invalid(errorText ?? "The selected tours could not be updated")
        }
        return BookmarkTourLinkUndo(before: before, after: ids.compactMap { saved.tour($0) })
    }

    func canUndoRestoredBookmarkLinks(_ undo: BookmarkTourLinkUndo) -> Bool {
        !loadFailed && !autoplay.isActive && !undo.after.isEmpty
            && undo.after.allSatisfy { saved.tour($0.id) == $0 }
    }

    func undoRestoredBookmarkLinks(_ undo: BookmarkTourLinkUndo) throws {
        guard canUndoRestoredBookmarkLinks(undo) else {
            throw BookmarkTourError.invalid(
                "These tours changed or autoplay is running, so linking cannot be undone"
            )
        }
        let success = change("Undid linking of restored bookmark") { state in
            for previous in undo.before {
                guard let index = state.tours.firstIndex(where: { $0.id == previous.id }) else {
                    throw BookmarkTourError.invalid("This bookmark tour no longer exists")
                }
                state.tours[index] = previous
            }
        }
        guard success else {
            throw BookmarkTourError.invalid(errorText ?? "Linking could not be undone")
        }
    }
}
