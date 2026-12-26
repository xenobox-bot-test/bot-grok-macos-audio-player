import AppKit
import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    public func episodeNote(for trackID: UUID) -> EpisodeNote? {
        EpisodeNoteLog.note(for: trackID, in: episodeNotes)
    }

    public func episodeNoteText(for trackID: UUID) -> String {
        episodeNote(for: trackID)?.text ?? ""
    }

    public func hasEpisodeNote(for trackID: UUID) -> Bool {
        episodeNote(for: trackID) != nil
    }

    public func episodeNoteBadgeHelp(for trackID: UUID) -> String? {
        guard let note = episodeNote(for: trackID) else { return nil }
        return "Note: \(note.preview)"
    }

    public var episodeNoteTrackCount: Int {
        let present = Set(library.map(\.id) + controller.queue.map(\.id))
        return episodeNotes.filter { present.contains($0.trackID) }.count
    }

    public var episodeNotesFilterTitle: String {
        episodeNoteTrackCount == 0 ? "With Notes" : "With Notes (\(episodeNoteTrackCount))"
    }

    public func episodeNoteTrack(id trackID: UUID) -> AudioTrack? {
        library.first { $0.id == trackID } ?? controller.queue.first { $0.id == trackID }
    }

    @discardableResult
    public func presentEpisodeNoteEditor(for trackID: UUID) -> Bool {
        guard episodeNoteTrack(id: trackID) != nil else { return false }
        if let open = episodeNoteEditorTrackID, open != trackID {
            commitEpisodeNoteDraft()
        }
        episodeNoteEditorTrackID = trackID
        episodeNoteDraft = episodeNoteText(for: trackID)
        episodeNoteCopyStatus = nil
        return true
    }

    @discardableResult
    public func presentEpisodeNoteEditorForCurrentTrack() -> Bool {
        guard let track = currentTrack else { return false }
        return presentEpisodeNoteEditor(for: track.id)
    }

    public var canOpenEpisodeNoteForCurrentTrack: Bool {
        currentTrack != nil
    }

    public var episodeNoteEditorTrack: AudioTrack? {
        guard let episodeNoteEditorTrackID else { return nil }
        return episodeNoteTrack(id: episodeNoteEditorTrackID)
    }

    public var episodeNoteEditorTitle: String {
        guard let track = episodeNoteEditorTrack else { return "Episode Note" }
        return "Note for \(track.title)"
    }

    public func dismissEpisodeNoteEditor() {
        commitEpisodeNoteDraft()
        episodeNoteEditorTrackID = nil
        episodeNoteCopyStatus = nil
    }

    @discardableResult
    public func commitEpisodeNoteDraft() -> Bool {
        guard let trackID = episodeNoteEditorTrackID else { return false }
        return setEpisodeNote(episodeNoteDraft, for: trackID)
    }

    @discardableResult
    public func setEpisodeNote(_ text: String, for trackID: UUID) -> Bool {
        guard episodeNoteTrack(id: trackID) != nil else { return false }
        let updated = EpisodeNoteLog.setting(text, for: trackID, at: currentDate(), in: episodeNotes)
        guard updated != episodeNotes else { return false }
        episodeNotes = updated
        persistEpisodeNotes()
        touch()
        return true
    }

    public var episodeNoteTimestampSource: TimeInterval {
        guard let trackID = episodeNoteEditorTrackID else { return 0 }
        if currentTrack?.id == trackID {
            return controller.currentTime
        }
        return controller.resumeStore?.position(for: trackID) ?? 0
    }

    public var episodeNoteTimestampButtonTitle: String {
        "Insert Timestamp \(EpisodeNoteTimestamp.clock(episodeNoteTimestampSource))"
    }

    @discardableResult
    public func insertTimestampIntoEpisodeNoteDraft() -> Bool {
        guard episodeNoteEditorTrackID != nil else { return false }
        episodeNoteDraft = EpisodeNoteTimestamp.appending(episodeNoteTimestampSource, to: episodeNoteDraft)
        episodeNoteCopyStatus = nil
        return commitEpisodeNoteDraft()
    }

    public var episodeNoteDraftTimestamps: [TimeInterval] {
        EpisodeNoteTimestamp.timestamps(in: episodeNoteDraft)
    }

    public func episodeNoteTimestampLabel(_ time: TimeInterval) -> String {
        EpisodeNoteTimestamp.clock(time)
    }

    @discardableResult
    public func playEpisodeNoteTimestamp(_ time: TimeInterval) -> Bool {
        guard let trackID = episodeNoteEditorTrackID, time.isFinite, time >= 0 else { return false }
        commitEpisodeNoteDraft()
        if currentTrack?.id != trackID {
            guard playFromLibrary(trackID: trackID) else { return false }
        }
        guard currentTrack?.id == trackID else { return false }
        let duration = controller.duration
        let target = duration > 0 ? min(time, duration) : time
        let origin = controller.currentTime
        let originTrackID = currentTrack?.id
        let seeked = controller.seek(to: target)
        rememberPositionBeforeJump(trackID: originTrackID, from: origin, succeeded: seeked)
        rebaseMiniPlayerSavings()
        if seeked, !controller.isPlaying {
            controller.play()
        }
        touch()
        return seeked
    }

    public var canCopyEpisodeNoteDraft: Bool {
        !EpisodeNote.normalizedText(episodeNoteDraft).isEmpty
    }

    public var episodeNoteExportText: String {
        guard let track = episodeNoteEditorTrack else { return EpisodeNote.normalizedText(episodeNoteDraft) }
        let body = EpisodeNote.normalizedText(episodeNoteDraft)
        guard !body.isEmpty else { return "" }
        return "\(track.title)\n\(body)"
    }

    @discardableResult
    public func copyEpisodeNoteDraft(to pasteboard: NSPasteboard = .general) -> Bool {
        guard canCopyEpisodeNoteDraft else { return false }
        pasteboard.clearContents()
        let copied = pasteboard.setString(episodeNoteExportText, forType: .string)
        episodeNoteCopyStatus = copied ? "Copied note" : "Could not copy note"
        return copied
    }

    public var canDeleteEpisodeNoteDraft: Bool {
        guard let trackID = episodeNoteEditorTrackID else { return false }
        return hasEpisodeNote(for: trackID) || !EpisodeNote.normalizedText(episodeNoteDraft).isEmpty
    }

    @discardableResult
    public func deleteEpisodeNoteDraft() -> Bool {
        guard let trackID = episodeNoteEditorTrackID, canDeleteEpisodeNoteDraft else { return false }
        episodeNoteDraft = ""
        episodeNoteCopyStatus = nil
        let removed = setEpisodeNote("", for: trackID)
        return removed || !hasEpisodeNote(for: trackID)
    }

    @discardableResult
    public func deleteEpisodeNote(for trackID: UUID) -> Bool {
        let updated = EpisodeNoteLog.removing(trackID: trackID, from: episodeNotes)
        guard updated != episodeNotes else { return false }
        episodeNotes = updated
        if episodeNoteEditorTrackID == trackID {
            episodeNoteDraft = ""
        }
        persistEpisodeNotes()
        touch()
        return true
    }

    public var episodeNoteDraftCharacterCountText: String {
        let count = episodeNoteDraft.count
        return count == 1 ? "1 character" : "\(count) characters"
    }

    private func persistEpisodeNotes() {
        libraryStore?.saveEpisodeNotes(episodeNotes)
    }

    func dropEpisodeNotesForTracksNoLongerPresent() {
        let present = Set(library.map(\.id) + controller.queue.map(\.id))
        let kept = EpisodeNoteLog.droppingNotes(notIn: present, from: episodeNotes)
        if let open = episodeNoteEditorTrackID, !present.contains(open) {
            episodeNoteEditorTrackID = nil
            episodeNoteDraft = ""
        }
        guard kept != episodeNotes else { return }
        episodeNotes = kept
        persistEpisodeNotes()
    }
}
