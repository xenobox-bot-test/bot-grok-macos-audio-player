import Foundation
import AudioPlayerCore

@MainActor
extension BookmarkTourModel {
    public var checkpointURL: URL? {
        guard let file = savedDataURLs.first else { return nil }
        return file.deletingLastPathComponent().appendingPathComponent(
            file.deletingPathExtension().lastPathComponent + "-autoplay-checkpoint.json"
        )
    }

    var hasCheckpointFile: Bool {
        guard let url = checkpointURL else { return false }
        return (try? FileManager.default.attributesOfItem(atPath: url.path)) != nil
    }

    func readCheckpoint() throws -> BookmarkTourCheckpoint {
        guard let url = checkpointURL else {
            throw BookmarkTourError.invalid("Autoplay checkpoints are not stored")
        }
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard attributes[.type] as? FileAttributeType == .typeRegular else {
            throw BookmarkTourError.invalid("The autoplay checkpoint is not a regular file")
        }
        if let size = attributes[.size] as? NSNumber, size.intValue > 10_000_000 {
            throw BookmarkTourError.invalid("The autoplay checkpoint is too large")
        }
        let data = try Data(contentsOf: url)
        let checkpoint: BookmarkTourCheckpoint
        do {
            checkpoint = try JSONDecoder().decode(BookmarkTourCheckpoint.self, from: data)
        } catch {
            throw BookmarkTourError.invalid("The autoplay checkpoint is damaged or unreadable")
        }
        try checkpoint.validate()
        return checkpoint
    }

    func writeCheckpoint(_ checkpoint: BookmarkTourCheckpoint) throws {
        guard let url = checkpointURL else { return }
        try checkpoint.validate()
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(checkpoint).write(to: url, options: .atomic)
    }

    func removeCheckpointFile() throws {
        guard let url = checkpointURL, hasCheckpointFile else { return }
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        if attributes[.type] as? FileAttributeType == .typeDirectory {
            let contents = try FileManager.default.contentsOfDirectory(atPath: url.path)
            guard contents.isEmpty else {
                throw BookmarkTourError.invalid("The checkpoint location contains a folder with other files")
            }
        }
        try FileManager.default.removeItem(at: url)
    }

    func recoverCheckpoint() {
        guard checkpointURL != nil, !hasActiveCheckpointSession else { return }
        guard hasCheckpointFile else {
            setCheckpointError(nil)
            restorePendingRecoveredDraft()
            return
        }
        let checkpoint: BookmarkTourCheckpoint
        do {
            checkpoint = try readCheckpoint()
        } catch {
            setCheckpointError(
                "Could not recover the previous autoplay session: \(error.localizedDescription). Clear the checkpoint to continue.",
                canClear: true
            )
            return
        }
        let history = recaps
        if history.unsaved.contains(where: { $0.id == checkpoint.recap.id }) {
            _ = history.retrySaving()
        }
        do {
            if let existing = try history.persistedSession(checkpoint.recap.id) {
                if existing.recoveredFromCheckpoint == true && recoveredSession?.id != existing.id {
                    setRecoveredSession(BookmarkTourRecoveredSession(checkpoint: checkpoint, recap: existing))
                }
            } else {
                var recap = checkpoint.recap
                recap.recoveredNoteDraft = checkpoint.noteDraft
                recap.recoveredDraftContext = checkpoint.noteDraft.map { _ in
                    BookmarkTourRecoveredDraftContext(checkpoint: checkpoint)
                }
                if let draft = checkpoint.noteDraft {
                    recap.unsavedNote = BookmarkTourUnsavedNote(
                        bookmarkID: draft.bookmarkID,
                        text: draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
                    )
                }
                history.record(recap)
                guard let stored = try history.persistedSession(checkpoint.recap.id) else {
                    throw BookmarkTourError.invalid(history.errorText ?? "The recovered session could not be saved")
                }
                setRecoveredSession(BookmarkTourRecoveredSession(checkpoint: checkpoint, recap: stored))
            }
        } catch {
            setCheckpointError(
                "Could not save the recovered autoplay session: \(error.localizedDescription). The checkpoint was kept.",
                canClear: true
            )
            return
        }
        do {
            try removeCheckpointFile()
            setCheckpointError(nil)
        } catch {
            setCheckpointError(
                "The previous session was saved, but its checkpoint could not be removed: \(error.localizedDescription)",
                canClear: true
            )
        }
    }

    func finishCheckpoint(for id: UUID) {
        guard checkpointURL != nil, hasCheckpointFile else {
            if checkpointURL != nil { setCheckpointError(nil) }
            return
        }
        do {
            guard try recaps.persistedSession(id) != nil else {
                setCheckpointError(
                    "The final session recap could not be saved. The autoplay checkpoint was kept for recovery.",
                    canClear: true
                )
                return
            }
            try removeCheckpointFile()
            setCheckpointError(nil)
        } catch {
            setCheckpointError(
                "Could not clear the autoplay checkpoint: \(error.localizedDescription)",
                canClear: true
            )
        }
    }

    func cleanUpPersistedCheckpoint() {
        guard !hasActiveCheckpointSession, hasCheckpointFile,
              let checkpoint = try? readCheckpoint(),
              let existing = try? recaps.persistedSession(checkpoint.recap.id) else { return }
        if existing.recoveredFromCheckpoint == true && recoveredSession?.id != existing.id {
            setRecoveredSession(BookmarkTourRecoveredSession(checkpoint: checkpoint, recap: existing))
        }
        do {
            try removeCheckpointFile()
            setCheckpointError(nil)
        } catch {
            setCheckpointError(
                "Could not clear the autoplay checkpoint: \(error.localizedDescription)",
                canClear: true
            )
        }
    }

    func prepareCheckpointForNewSession() -> Bool {
        guard checkpointURL != nil else { return true }
        if hasCheckpointFile {
            recoverCheckpoint()
        }
        guard !hasCheckpointFile else {
            return false
        }
        setCheckpointError(nil)
        return true
    }

    @discardableResult
    public func clearCheckpoint() -> Bool {
        guard !hasActiveCheckpointSession else {
            setCheckpointError("Stop the current autoplay before clearing its checkpoint", canClear: false)
            return false
        }
        do {
            try removeCheckpointFile()
            setCheckpointError(nil)
            return true
        } catch {
            setCheckpointError(
                "Could not clear the autoplay checkpoint: \(error.localizedDescription)",
                canClear: true
            )
            return false
        }
    }

    @discardableResult
    public func retryCheckpointRecovery() -> Bool {
        recoverCheckpoint()
        return !hasCheckpointFile && checkpointError == nil
    }

    public func dismissRecoveredSession() {
        guard retainRecoveredDraftInRecap() else { return }
        setRecoveredSession(nil)
    }

    @discardableResult
    public func resumeRecoveredSession(player: PlayerViewModel) -> Bool {
        guard let recovered = recoveredSession else { return false }
        guard let recap = recaps.allSessions.first(where: { $0.id == recovered.id }) else {
            setCheckpointError("The recovered session recap no longer exists", canClear: hasCheckpointFile)
            return false
        }
        if recovered.noteDraft != nil {
            guard retainRecoveredDraftInRecap() else { return false }
        }
        guard autoplay.resumeRemainingStops(from: recap, player: player) else {
            if let draft = recovered.noteDraft {
                do {
                    _ = try recaps.updateRecoveredDraftRecap(recovered.id) { value in
                        value.recoveredNoteDraft = draft
                        value.retainedNoteDraft = nil
                        value.recoveredDraftContext = recovered.recap.recoveredDraftContext
                            ?? BookmarkTourRecoveredDraftContext(session: recovered)
                        value.unsavedNote = BookmarkTourUnsavedNote(
                            bookmarkID: draft.bookmarkID,
                            text: draft.text.trimmingCharacters(in: .whitespacesAndNewlines)
                        )
                    }
                } catch {
                    setRecoveredNoteError(
                        "Could not keep the recovered draft: \(error.localizedDescription). Save or discard the draft before closing."
                    )
                }
            }
            return false
        }
        setRecoveredSession(nil)
        return true
    }

    func saveCheckpointForBookmarkChange() {
        autoplayStorage?.saveCheckpointAfterChange()
    }
}
