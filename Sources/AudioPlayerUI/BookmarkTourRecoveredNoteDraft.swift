import Foundation
import AudioPlayerCore

@MainActor
extension BookmarkTourRecapModel {
    func updateRecoveredDraftRecap(
        _ id: UUID,
        _ body: (inout BookmarkTourSessionRecap) throws -> Void
    ) throws -> BookmarkTourSessionRecap {
        if unsaved.contains(where: { $0.id == id }) {
            guard retrySaving() else {
                throw BookmarkTourError.invalid(errorText ?? "The session recap could not be saved")
            }
        }
        guard !loadFailed else {
            throw BookmarkTourError.invalid("Recover saved session recaps first")
        }
        var next = try readDiskForRecoveredDraft()
        guard let index = next.sessions.firstIndex(where: { $0.id == id }) else {
            throw BookmarkTourError.invalid("The recovered session recap no longer exists")
        }
        try body(&next.sessions[index])
        try writeRecoveredDraftHistory(next)
        return next.sessions[index]
    }
}

@MainActor
public extension BookmarkTourModel {
    func editRecoveredNoteDraft(_ text: String) {
        guard var recovered = recoveredSession, var draft = recovered.noteDraft,
              draft.text != text else { return }
        draft.text = text
        recovered.noteDraft = draft
        do {
            let updated = try recaps.updateRecoveredDraftRecap(recovered.id) { recap in
                recap.recoveredNoteDraft = draft
                recap.unsavedNote = BookmarkTourUnsavedNote(
                    bookmarkID: draft.bookmarkID,
                    text: text.trimmingCharacters(in: .whitespacesAndNewlines)
                )
            }
            recovered.recap = updated
            setRecoveredNoteError(nil)
        } catch {
            setRecoveredNoteError(
                "Could not keep the edited draft: \(error.localizedDescription). Save the note now to avoid losing your changes."
            )
        }
        setRecoveredSession(recovered)
    }

    func recoveredNoteConflict(player: PlayerViewModel) -> BookmarkTourNoteConflict? {
        guard let recovered = recoveredSession, let draft = recovered.noteDraft else { return nil }
        return recovered.noteConflict(with: player.bookmarkStore.bookmark(id: draft.bookmarkID))
    }

    @discardableResult
    func resolveRecoveredNoteConflict(
        _ shown: BookmarkTourNoteConflict,
        with resolution: BookmarkTourNoteConflictResolution,
        player: PlayerViewModel
    ) -> Bool {
        guard var recovered = recoveredSession, let draft = recovered.noteDraft else {
            setRecoveredNoteError("There is no recovered note draft to save")
            return false
        }
        setRecoveredNoteError(nil)
        guard let current = recoveredNoteConflict(player: player), current == shown else {
            setRecoveredNoteError(
                "The bookmark note or recovered draft changed again. Review the latest notes before saving. The draft was kept."
            )
            return false
        }
        guard resolution == .keepCurrentNote else {
            return commitRecoveredNoteDraft(player: player, resolution: resolution, approved: shown)
        }
        guard !autoplay.isActive else {
            setRecoveredNoteError("Stop the current autoplay before saving this recovered note")
            return false
        }
        do {
            let updated = try recaps.updateRecoveredDraftRecap(recovered.id) { recap in
                guard let index = recap.stops.firstIndex(where: {
                    $0.id == draft.stopID && $0.bookmarkID == draft.bookmarkID
                }) else {
                    throw BookmarkTourError.invalid("This stop is no longer in the recovered session recap")
                }
                recap.stops[index].bookmarkNote = current.currentNote
                recap.recoveredNoteDraft = nil
                recap.recoveredDraftContext = nil
                if recap.unsavedNote?.bookmarkID == draft.bookmarkID {
                    recap.unsavedNote = nil
                }
            }
            recovered.recap = updated
            recovered.noteDraft = nil
            setRecoveredSession(recovered)
            return true
        } catch {
            setRecoveredNoteError(
                "Could not update the session recap: \(error.localizedDescription). The draft was kept; try saving again."
            )
            return false
        }
    }

    @discardableResult
    func saveRecoveredNoteDraft(player: PlayerViewModel) -> Bool {
        commitRecoveredNoteDraft(player: player, resolution: nil, approved: nil)
    }

    private func commitRecoveredNoteDraft(
        player: PlayerViewModel,
        resolution: BookmarkTourNoteConflictResolution?,
        approved: BookmarkTourNoteConflict?
    ) -> Bool {
        guard var recovered = recoveredSession, let draft = recovered.noteDraft else {
            setRecoveredNoteError("There is no recovered note draft to save")
            return false
        }
        setRecoveredNoteError(nil)
        guard let previousBookmark = player.bookmarkStore.bookmark(id: draft.bookmarkID) else {
            let title = recovered.recap.stops.first(where: { $0.id == draft.stopID })?.title ?? "Bookmark"
            setRecoveredNoteError(
                "The bookmark \"\(title)\" was deleted, so this note cannot be saved. Copy the text if you need it, or choose Discard Draft."
            )
            return false
        }
        var note = draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let conflict = recovered.noteConflict(with: previousBookmark) {
            guard approved == conflict, let resolution else {
                setRecoveredNoteError(BookmarkTourModel.recoveredNoteConflictMessage)
                return false
            }
            switch resolution {
            case .overwriteWithDraft:
                break
            case .combineNotes:
                guard conflict.canCombine else {
                    setRecoveredNoteError(
                        "Combining these notes would exceed 1,000 characters. Shorten the draft, overwrite the bookmark note, or keep the current note."
                    )
                    return false
                }
                note = conflict.combinedNote
            case .keepCurrentNote:
                return false
            }
        }
        guard note.count <= 1000 else {
            setRecoveredNoteError("A note can contain up to 1,000 characters. Shorten the draft before saving.")
            return false
        }
        guard !autoplay.isActive else {
            setRecoveredNoteError("Stop the current autoplay before saving this recovered note")
            return false
        }
        let existing: BookmarkTourSessionRecap
        do {
            if recaps.unsaved.contains(where: { $0.id == recovered.id }) {
                _ = recaps.retrySaving()
            }
            guard let stored = try recaps.persistedSession(recovered.id) else {
                throw BookmarkTourError.invalid("The recovered session recap no longer exists")
            }
            guard stored.stops.contains(where: { $0.id == draft.stopID && $0.bookmarkID == draft.bookmarkID }) else {
                throw BookmarkTourError.invalid("This stop is no longer in the recovered session recap")
            }
            existing = stored
        } catch {
            setRecoveredNoteError("Could not save the recovered note: \(error.localizedDescription). The draft was kept.")
            return false
        }

        var updatedTourNote: String?
        let tourItem = saved.tour(existing.tourID)?.items.first(where: { $0.id == draft.stopID })
        if let tourItem, tourItem.reflection == draft.originalTourNote, tourItem.reflection != note {
            let success = update(existing.tourID, status: "Saved recovered tour note") { tour in
                try tour.setReflection(note, for: draft.stopID, expected: draft.originalTourNote)
            }
            guard success else {
                setRecoveredNoteError(
                    "Could not save the recovered note: \(errorText ?? "Unknown error"). The draft was kept."
                )
                return false
            }
            updatedTourNote = note
        }

        func restoreTourNote() {
            guard let updatedTourNote else { return }
            _ = update(existing.tourID) { tour in
                try tour.setReflection(draft.originalTourNote, for: draft.stopID, expected: updatedTourNote)
            }
        }

        guard let bookmark = player.updateBookmarkNote(id: draft.bookmarkID, note: note) else {
            restoreTourNote()
            setRecoveredNoteError(
                "The bookmark was deleted or could not be updated, so this note cannot be saved. The draft was kept."
            )
            return false
        }

        do {
            let updated = try recaps.updateRecoveredDraftRecap(recovered.id) { recap in
                guard let index = recap.stops.firstIndex(where: {
                    $0.id == draft.stopID && $0.bookmarkID == draft.bookmarkID
                }) else {
                    throw BookmarkTourError.invalid("This stop is no longer in the recovered session recap")
                }
                recap.stops[index].bookmarkNote = bookmark.note ?? ""
                if let updatedTourNote {
                    recap.stops[index].note = updatedTourNote
                }
                recap.recoveredNoteDraft = nil
                recap.recoveredDraftContext = nil
                if recap.unsavedNote?.bookmarkID == draft.bookmarkID {
                    recap.unsavedNote = nil
                }
            }
            recovered.recap = updated
            recovered.noteDraft = nil
            setRecoveredSession(recovered)
            return true
        } catch {
            _ = player.updateBookmarkNote(id: draft.bookmarkID, note: previousBookmark.note)
            restoreTourNote()
            setRecoveredNoteError(
                "Could not update the session recap: \(error.localizedDescription). The draft was kept; try saving again."
            )
            return false
        }
    }

    @discardableResult
    func saveRecoveredNoteDraftAndResume(player: PlayerViewModel) -> Bool {
        guard recoveredSession?.noteDraft != nil else {
            setRecoveredNoteError("There is no recovered note draft to save")
            return false
        }
        guard saveRecoveredNoteDraft(player: player) else { return false }
        guard resumeRecoveredSession(player: player) else {
            let reason = autoplay.continuationError ?? checkpointError ?? "Could not resume autoplay"
            setRecoveredNoteError("The note was saved, but autoplay could not resume: \(reason)")
            return false
        }
        return true
    }

    @discardableResult
    func discardRecoveredNoteDraft() -> Bool {
        guard var recovered = recoveredSession, let draft = recovered.noteDraft else {
            setRecoveredNoteError(nil)
            return false
        }
        do {
            let stored = try recaps.persistedSession(recovered.id)
            if stored != nil || recaps.unsaved.contains(where: { $0.id == recovered.id }) {
                recovered.recap = try recaps.updateRecoveredDraftRecap(recovered.id) { recap in
                    recap.recoveredNoteDraft = nil
                    recap.recoveredDraftContext = nil
                    if recap.unsavedNote?.bookmarkID == draft.bookmarkID {
                        recap.unsavedNote = nil
                    }
                }
            } else {
                recovered.recap.recoveredNoteDraft = nil
                recovered.recap.recoveredDraftContext = nil
                if recovered.recap.unsavedNote?.bookmarkID == draft.bookmarkID {
                    recovered.recap.unsavedNote = nil
                }
            }
            recovered.noteDraft = nil
            setRecoveredSession(recovered)
            setRecoveredNoteError(nil)
            return true
        } catch {
            setRecoveredNoteError(
                "Could not discard the recovered draft: \(error.localizedDescription). The draft was kept."
            )
            return false
        }
    }
}

@MainActor
extension BookmarkTourModel {
    static let recoveredNoteConflictMessage =
        "This bookmark's note changed while the draft was unsaved. Choose which note to keep."

    func restorePendingRecoveredDraft() {
        guard recoveredSession == nil, !hasActiveCheckpointSession else { return }
        let pending = recaps.allSessions
            .filter { $0.recoveredNoteDraft != nil }
            .sorted { $0.endedAt > $1.endedAt }
        for recap in pending {
            if let session = BookmarkTourRecoveredSession(pendingRecap: recap) {
                setRecoveredSession(session)
                return
            }
        }
    }

    func retainRecoveredDraftInRecap() -> Bool {
        guard let recovered = recoveredSession, let draft = recovered.noteDraft else { return true }
        do {
            let stored = try recaps.persistedSession(recovered.id)
            guard stored != nil || recaps.unsaved.contains(where: { $0.id == recovered.id }) else {
                return true
            }
            _ = try recaps.updateRecoveredDraftRecap(recovered.id) { recap in
                recap.recoveredNoteDraft = nil
                recap.recoveredDraftContext = nil
                recap.retainedNoteDraft = draft
                recap.unsavedNote = BookmarkTourUnsavedNote(
                    bookmarkID: draft.bookmarkID,
                    text: draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
                )
            }
            return true
        } catch {
            setRecoveredNoteError(
                "Could not keep the unsaved note in the session recap: \(error.localizedDescription). Save or discard the draft first."
            )
            return false
        }
    }
}
