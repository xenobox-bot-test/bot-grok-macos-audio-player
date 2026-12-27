import Combine
import Foundation
import AudioPlayerCore

@MainActor
public final class BookmarkTourRecapNoteEditor: ObservableObject {
    private struct Snapshot: Equatable {
        var unsavedNote: BookmarkTourUnsavedNote?
        var recoveredNoteDraft: BookmarkTourCheckpointNoteDraft?
        var recoveredDraftContext: BookmarkTourRecoveredDraftContext?
        var retainedNoteDraft: BookmarkTourCheckpointNoteDraft?

        init(_ recap: BookmarkTourSessionRecap) {
            unsavedNote = recap.unsavedNote
            recoveredNoteDraft = recap.recoveredNoteDraft
            recoveredDraftContext = recap.recoveredDraftContext
            retainedNoteDraft = recap.retainedNoteDraft
        }
    }

    @Published public private(set) var sessionID: UUID?
    @Published public private(set) var draft: BookmarkTourCheckpointNoteDraft?
    @Published public private(set) var errorText: String?
    @Published public private(set) var errorSessionID: UUID?
    @Published public private(set) var statusText: String?
    @Published public private(set) var statusSessionID: UUID?
    @Published public private(set) var changedElsewhere = false

    private weak var tours: BookmarkTourModel?
    private var snapshot: Snapshot?
    private var recap: BookmarkTourSessionRecap?
    private var hasUnpersistedEdit = false

    public init() {}

    @discardableResult
    public func open(sessionID id: UUID, tours: BookmarkTourModel) -> Bool {
        if sessionID != nil, sessionID != id {
            guard close() else { return false }
        }
        do {
            let stored = try readStored(id, tours: tours)
            var available = stored.recapNoteDraft
            if let recovered = tours.recoveredSession, recovered.id == id,
               let bannerDraft = recovered.noteDraft {
                available = bannerDraft
            }
            guard let available else {
                throw BookmarkTourError.invalid("This session recap no longer has an unsaved note")
            }
            self.tours = tours
            sessionID = id
            draft = available
            recap = stored
            snapshot = Snapshot(stored)
            hasUnpersistedEdit = available != stored.recapNoteDraft
            changedElsewhere = false
            setError(nil)
            statusText = nil
            statusSessionID = nil
            return true
        } catch {
            setError(error.localizedDescription, sessionID: id)
            return false
        }
    }

    public func edit(_ text: String) {
        guard var current = draft, current.text != text else { return }
        current.text = text
        draft = current
        hasUnpersistedEdit = true
        _ = persistEdit()
    }

    @discardableResult
    public func close() -> Bool {
        guard sessionID != nil else {
            setError(nil)
            return true
        }
        if hasUnpersistedEdit {
            guard persistEdit() else { return false }
        }
        resetEditor()
        setError(nil)
        return true
    }

    public func conflict(player: PlayerViewModel) -> BookmarkTourNoteConflict? {
        guard let draft, let recap else { return nil }
        return draft.conflict(in: recap, with: player.bookmarkStore.bookmark(id: draft.bookmarkID))
    }

    @discardableResult
    public func save(player: PlayerViewModel) -> Bool {
        guard let draft else {
            setError("There is no unsaved note to save")
            return false
        }
        if let conflict = conflict(player: player) {
            setError(BookmarkTourModel.recoveredNoteConflictMessage, sessionID: sessionID)
            return false
        }
        return commit(
            note: draft.text.trimmingCharacters(in: .whitespacesAndNewlines),
            player: player,
            keepCurrent: false
        )
    }

    @discardableResult
    public func resolve(
        _ shown: BookmarkTourNoteConflict,
        with resolution: BookmarkTourNoteConflictResolution,
        player: PlayerViewModel
    ) -> Bool {
        guard let draft, let current = conflict(player: player), current == shown else {
            setError(
                "The bookmark note or unsaved draft changed again. Review the latest notes before saving. The draft was kept.",
                sessionID: sessionID
            )
            return false
        }
        switch resolution {
        case .keepCurrentNote:
            return commit(note: current.currentNote, player: player, keepCurrent: true)
        case .overwriteWithDraft:
            return commit(
                note: draft.text.trimmingCharacters(in: .whitespacesAndNewlines),
                player: player,
                keepCurrent: false
            )
        case .combineNotes:
            guard current.canCombine else {
                setError(
                    "Combining these notes would exceed 1,000 characters. Shorten the draft, overwrite the bookmark note, or keep the current note.",
                    sessionID: sessionID
                )
                return false
            }
            return commit(note: current.combinedNote, player: player, keepCurrent: false)
        }
    }

    public func bookmarkRecreation(
        player: PlayerViewModel,
        selectedTrackID: UUID? = nil,
        selectedTime: TimeInterval? = nil
    ) -> BookmarkTourBookmarkRecreation? {
        guard let id = sessionID, let draft, let tours else { return nil }
        let current = tours.recaps.allSessions.first(where: { $0.id == id }) ?? recap
        guard let current else { return nil }
        return tours.bookmarkRecreation(
            for: current,
            draft: draft,
            player: player,
            selectedTrackID: selectedTrackID,
            selectedTime: selectedTime
        )
    }

    @discardableResult
    public func recreateBookmark(
        _ shown: BookmarkTourBookmarkRecreation,
        action: BookmarkTourRecreationAction = .createNew,
        title: String? = nil,
        restoreToTour: Bool = true,
        otherTours: [BookmarkTourLinkCandidate] = [],
        player: PlayerViewModel
    ) -> Bool {
        guard let id = sessionID, let draft, let tours else {
            setError("There is no unsaved note to save")
            return false
        }
        setError(nil)
        do {
            let stored = try readStored(id, tours: tours)
            try verifyUnchanged(stored)
            let updated = try tours.performBookmarkRecreation(
                shown,
                stored: stored,
                draft: draft,
                action: action,
                title: title,
                restoreToTour: restoreToTour,
                otherTours: otherTours,
                player: player,
                verify: { value in
                    try verifyUnchanged(value)
                }
            )
            var status = action == .createNew
                ? "New bookmark created with your note"
                : "Note resolved using the bookmark at the original time"
            if !otherTours.isEmpty {
                status += otherTours.count == 1
                    ? ". Linked in 1 other tour"
                    : ". Linked in \(otherTours.count) other tours"
            }
            finish(
                updated,
                bookmarkID: draft.bookmarkID,
                tours: tours,
                status: status
            )
            return true
        } catch {
            recordFailure(
                "Could not recreate the bookmark: \(error.localizedDescription). The draft was kept."
            )
            return false
        }
    }

    @discardableResult
    public func discard() -> Bool {
        guard let id = sessionID, let draft, let tours else { return false }
        do {
            let updated = try tours.recaps.updateRecoveredDraftRecap(id) { value in
                try verifyUnchanged(value)
                value.clearRecapNoteDraft()
            }
            finish(updated, bookmarkID: draft.bookmarkID, tours: tours, status: "Unsaved note discarded")
            return true
        } catch {
            recordFailure("Could not discard the unsaved note: \(error.localizedDescription). The draft was kept.")
            return false
        }
    }

    private func commit(note: String, player: PlayerViewModel, keepCurrent: Bool) -> Bool {
        guard let id = sessionID, let draft, let tours else {
            setError("There is no unsaved note to save")
            return false
        }
        setError(nil)
        let existing: BookmarkTourSessionRecap
        do {
            existing = try readStored(id, tours: tours)
            try verifyUnchanged(existing)
            guard existing.stops.contains(where: {
                $0.id == draft.stopID && $0.bookmarkID == draft.bookmarkID
            }) else {
                throw BookmarkTourError.invalid("This stop is no longer in the session recap")
            }
        } catch {
            recordFailure("Could not save the note: \(error.localizedDescription). The draft was kept.")
            return false
        }
        guard let previousBookmark = player.bookmarkStore.bookmark(id: draft.bookmarkID) else {
            let title = existing.stops.first(where: { $0.id == draft.stopID })?.title ?? "Bookmark"
            setError(
                "The bookmark \"\(title)\" was deleted. Create a new bookmark to save this note, or copy or discard the draft.",
                sessionID: id
            )
            return false
        }
        guard keepCurrent || note.count <= 1000 else {
            setError("A note can contain up to 1,000 characters. Shorten the draft before saving.", sessionID: id)
            return false
        }
        guard !tours.autoplay.isActive else {
            setError("Stop the current autoplay before saving this note", sessionID: id)
            return false
        }

        var updatedTourNote: String?
        let tourItem = tours.saved.tour(existing.tourID)?.items.first(where: { $0.id == draft.stopID })
        if !keepCurrent, let tourItem, tourItem.reflection == draft.originalTourNote,
           tourItem.reflection != note {
            let success = tours.update(existing.tourID, status: "Saved note from session recap") { tour in
                try tour.setReflection(note, for: draft.stopID, expected: draft.originalTourNote)
            }
            guard success else {
                setError(
                    "Could not save the note: \(tours.errorText ?? "Unknown error"). The draft was kept.",
                    sessionID: id
                )
                return false
            }
            updatedTourNote = note
        }

        func restoreTourNote() {
            guard let updatedTourNote else { return }
            _ = tours.update(existing.tourID) { tour in
                try tour.setReflection(draft.originalTourNote, for: draft.stopID, expected: updatedTourNote)
            }
        }

        let savedBookmarkNote: String
        if keepCurrent {
            savedBookmarkNote = previousBookmark.note ?? ""
        } else {
            guard let bookmark = player.updateBookmarkNote(id: draft.bookmarkID, note: note) else {
                restoreTourNote()
                setError(
                    "The bookmark was deleted or could not be updated, so this note cannot be saved. The draft was kept.",
                    sessionID: id
                )
                return false
            }
            savedBookmarkNote = bookmark.note ?? ""
        }

        do {
            let updated = try tours.recaps.updateRecoveredDraftRecap(id) { value in
                try verifyUnchanged(value)
                guard let index = value.stops.firstIndex(where: {
                    $0.id == draft.stopID && $0.bookmarkID == draft.bookmarkID
                }) else {
                    throw BookmarkTourError.invalid("This stop is no longer in the session recap")
                }
                value.stops[index].bookmarkNote = savedBookmarkNote
                if let updatedTourNote {
                    value.stops[index].note = updatedTourNote
                }
                value.clearRecapNoteDraft()
            }
            finish(
                updated,
                bookmarkID: draft.bookmarkID,
                tours: tours,
                status: keepCurrent ? "Current bookmark note kept" : "Note saved to bookmark"
            )
            return true
        } catch {
            if !keepCurrent {
                _ = player.updateBookmarkNote(id: draft.bookmarkID, note: previousBookmark.note)
                restoreTourNote()
            }
            recordFailure(
                "Could not update the session recap: \(error.localizedDescription). The draft was kept; try saving again."
            )
            return false
        }
    }

    private func persistEdit() -> Bool {
        guard let id = sessionID, let draft, let tours else { return false }
        do {
            let updated = try tours.recaps.updateRecoveredDraftRecap(id) { value in
                try verifyUnchanged(value)
                if value.recoveredNoteDraft != nil {
                    value.recoveredNoteDraft = draft
                } else {
                    value.retainedNoteDraft = draft
                }
                value.unsavedNote = BookmarkTourUnsavedNote(
                    bookmarkID: draft.bookmarkID,
                    text: draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
                )
            }
            snapshot = Snapshot(updated)
            recap = updated
            hasUnpersistedEdit = false
            changedElsewhere = false
            setError(nil)
            if var recovered = tours.recoveredSession, recovered.id == id {
                recovered.recap = updated
                if recovered.noteDraft != nil {
                    recovered.noteDraft = draft
                }
                tours.setRecoveredSession(recovered)
            }
            tours.autoplay.synchronizeRecapNote(updated, bookmarkID: draft.bookmarkID, resolved: false)
            return true
        } catch {
            recordFailure(
                "Could not keep the edited draft: \(error.localizedDescription). Save the note now to avoid losing your changes."
            )
            return false
        }
    }

    private func readStored(_ id: UUID, tours: BookmarkTourModel) throws -> BookmarkTourSessionRecap {
        if tours.recaps.unsaved.contains(where: { $0.id == id }) {
            guard tours.recaps.retrySaving() else {
                throw BookmarkTourError.invalid(tours.recaps.errorText ?? "The session recap could not be saved")
            }
        }
        guard !tours.recaps.loadFailed else {
            throw BookmarkTourError.invalid("Recover saved session recaps first")
        }
        guard let stored = try tours.recaps.persistedSession(id) else {
            throw BookmarkTourError.invalid("This session recap no longer exists")
        }
        return stored
    }

    private func verifyUnchanged(_ value: BookmarkTourSessionRecap) throws {
        guard let snapshot, Snapshot(value) == snapshot, value.recapNoteDraft != nil else {
            throw BookmarkTourError.invalid("The unsaved note changed elsewhere. Reload the latest draft to continue")
        }
    }

    private func finish(
        _ updated: BookmarkTourSessionRecap,
        bookmarkID: UUID,
        tours: BookmarkTourModel,
        status: String
    ) {
        if var recovered = tours.recoveredSession, recovered.id == updated.id {
            recovered.applyRestoredBookmark(from: updated, tour: tours.saved.tour(updated.tourID))
            tours.setRecoveredSession(recovered)
            tours.setRecoveredNoteError(nil)
        }
        tours.autoplay.synchronizeRecapNote(updated, bookmarkID: bookmarkID, resolved: true)
        resetEditor()
        setError(nil)
        statusText = status
        statusSessionID = updated.id
    }

    private func recordFailure(_ message: String) {
        setError(message, sessionID: sessionID)
        guard let id = sessionID, let tours else { return }
        do {
            if let stored = try tours.recaps.persistedSession(id) {
                changedElsewhere = Snapshot(stored) != snapshot || stored.recapNoteDraft == nil
            } else {
                changedElsewhere = true
            }
        } catch {
            changedElsewhere = false
        }
    }

    public func discardLocalEditsAndClose() {
        resetEditor()
        setError(nil)
    }

    private func resetEditor() {
        sessionID = nil
        draft = nil
        snapshot = nil
        recap = nil
        hasUnpersistedEdit = false
        changedElsewhere = false
    }

    private func setError(_ message: String?, sessionID id: UUID? = nil) {
        errorText = message
        errorSessionID = message == nil ? nil : id
    }
}
