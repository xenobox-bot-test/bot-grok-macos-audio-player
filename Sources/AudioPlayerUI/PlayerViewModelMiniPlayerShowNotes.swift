import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    public var canEditMiniPlayerShowNotes: Bool {
        currentTrack != nil
    }

    func syncMiniPlayerShowNotesDraftTrack() {
        guard let draftTrackID = miniPlayerShowNotesDraftTrackID, draftTrackID != currentTrack?.id else { return }
        if episodeNoteTrack(id: draftTrackID) != nil {
            _ = setEpisodeNote(miniPlayerShowNotesStoredDraft, for: draftTrackID)
        }
        miniPlayerShowNotesDraftTrackID = nil
        miniPlayerShowNotesStoredDraft = ""
        miniPlayerShowNotesFilter = ""
    }

    public var miniPlayerShowNotesDraft: String {
        get {
            guard let track = currentTrack else { return "" }
            if miniPlayerShowNotesDraftTrackID == track.id {
                return miniPlayerShowNotesStoredDraft
            }
            return episodeNoteText(for: track.id)
        }
        set {
            guard let track = currentTrack else { return }
            if let draftTrackID = miniPlayerShowNotesDraftTrackID, draftTrackID != track.id {
                syncMiniPlayerShowNotesDraftTrack()
            }
            miniPlayerShowNotesDraftTrackID = track.id
            miniPlayerShowNotesStoredDraft = newValue
        }
    }

    public var miniPlayerShowNotesHasUnsavedChanges: Bool {
        guard let track = currentTrack else { return false }
        return EpisodeNote.normalizedText(miniPlayerShowNotesDraft) != episodeNoteText(for: track.id)
    }

    var miniPlayerShowNotesSavedText: String {
        guard let track = currentTrack else { return "" }
        return episodeNoteText(for: track.id)
    }

    public var miniPlayerShowNotesTimestamps: [MiniPlayerShowNoteTimestamp] {
        MiniPlayerShowNotesParser.timestamps(in: miniPlayerShowNotesDraft)
    }

    public var miniPlayerShowNotesAllSections: [MiniPlayerShowNoteSection] {
        MiniPlayerShowNotesParser.sections(in: miniPlayerShowNotesDraft, at: controller.currentTime)
    }

    public var miniPlayerShowNotesSections: [MiniPlayerShowNoteSection] {
        var sections = miniPlayerShowNotesAllSections
        if miniPlayerShowNotesCurrentSectionOnly {
            sections = sections.filter(\.isCurrent)
        }
        return MiniPlayerShowNotesParser.filtered(sections, query: miniPlayerShowNotesFilter)
    }

    public var miniPlayerShowNotesEmptyText: String? {
        guard currentTrack != nil else { return MiniPlayerShowNotesText.noTrack }
        if EpisodeNote.normalizedText(miniPlayerShowNotesDraft).isEmpty { return MiniPlayerShowNotesText.noNotes }
        if miniPlayerShowNotesSections.isEmpty { return MiniPlayerShowNotesText.noMatches }
        return nil
    }

    public var miniPlayerShowNotesTimestampCountText: String {
        MiniPlayerShowNotesText.timestampCountText(miniPlayerShowNotesTimestamps.count)
    }

    public var miniPlayerShowNotesBadgeText: String {
        guard let track = currentTrack, hasEpisodeNote(for: track.id) else { return MiniPlayerShowNotesText.idleBadge }
        return MiniPlayerShowNotesText.badge(timestampCount: MiniPlayerShowNotesParser.timestamps(in: episodeNoteText(for: track.id)).count)
    }

    public var miniPlayerShowNotesIsHighlighted: Bool {
        guard let track = currentTrack else { return false }
        return hasEpisodeNote(for: track.id)
    }

    public var miniPlayerShowNotesButtonHelp: String {
        guard let track = currentTrack else { return MiniPlayerShowNotesText.title }
        let text = episodeNoteText(for: track.id)
        return MiniPlayerShowNotesText.buttonHelp(
            hasNotes: !text.isEmpty,
            timestampCount: MiniPlayerShowNotesParser.timestamps(in: text).count
        )
    }

    public var miniPlayerShowNotesTitle: String {
        guard let track = currentTrack else { return MiniPlayerShowNotesText.title }
        return "\(MiniPlayerShowNotesText.title) for \(track.title)"
    }

    public var miniPlayerShowNotesStatusText: String? {
        guard let status = storedMiniPlayerShowNotesStatus else { return nil }
        guard status.trackID == currentTrack?.id else { return nil }
        guard status.noteText == miniPlayerShowNotesSavedText else { return nil }
        return status.text
    }

    func recordMiniPlayerShowNotesStatus(_ text: String) {
        storedMiniPlayerShowNotesStatus = (currentTrack?.id, miniPlayerShowNotesSavedText, text)
    }

    public func dismissMiniPlayerShowNotesStatus() {
        guard storedMiniPlayerShowNotesStatus != nil else { return }
        storedMiniPlayerShowNotesStatus = nil
        touch()
    }

    public var canSaveMiniPlayerShowNotes: Bool {
        canEditMiniPlayerShowNotes && miniPlayerShowNotesHasUnsavedChanges
    }

    @discardableResult
    public func saveMiniPlayerShowNotes() -> Bool {
        defer { touch() }
        syncMiniPlayerShowNotesDraftTrack()
        guard let track = currentTrack else {
            recordMiniPlayerShowNotesStatus(MiniPlayerShowNotesText.noTrack)
            return false
        }
        guard miniPlayerShowNotesHasUnsavedChanges else {
            recordMiniPlayerShowNotesStatus(MiniPlayerShowNotesText.nothingToSave)
            return false
        }
        let draft = miniPlayerShowNotesDraft
        let clears = EpisodeNote.normalizedText(draft).isEmpty
        _ = setEpisodeNote(draft, for: track.id)
        miniPlayerShowNotesDraftTrackID = nil
        miniPlayerShowNotesStoredDraft = ""
        if episodeNoteEditorTrackID == track.id {
            episodeNoteDraft = episodeNoteText(for: track.id)
        }
        recordMiniPlayerShowNotesStatus(clears ? MiniPlayerShowNotesText.clearedStatus : MiniPlayerShowNotesText.savedStatus)
        return true
    }

    public var canClearMiniPlayerShowNotes: Bool {
        guard currentTrack != nil else { return false }
        return !EpisodeNote.normalizedText(miniPlayerShowNotesDraft).isEmpty
    }

    @discardableResult
    public func clearMiniPlayerShowNotes() -> Bool {
        defer { touch() }
        syncMiniPlayerShowNotesDraftTrack()
        guard let track = currentTrack else {
            recordMiniPlayerShowNotesStatus(MiniPlayerShowNotesText.noTrack)
            return false
        }
        guard canClearMiniPlayerShowNotes else {
            recordMiniPlayerShowNotesStatus(MiniPlayerShowNotesText.nothingToClear)
            return false
        }
        _ = setEpisodeNote("", for: track.id)
        miniPlayerShowNotesDraftTrackID = nil
        miniPlayerShowNotesStoredDraft = ""
        if episodeNoteEditorTrackID == track.id {
            episodeNoteDraft = ""
        }
        recordMiniPlayerShowNotesStatus(MiniPlayerShowNotesText.clearedStatus)
        return true
    }

    public var miniPlayerShowNotesInsertTimestampTitle: String {
        MiniPlayerShowNotesText.insertTimestampTitle(at: controller.currentTime)
    }

    @discardableResult
    public func insertCurrentTimeIntoMiniPlayerShowNotes() -> Bool {
        defer { touch() }
        syncMiniPlayerShowNotesDraftTrack()
        guard currentTrack != nil else {
            recordMiniPlayerShowNotesStatus(MiniPlayerShowNotesText.noTrack)
            return false
        }
        miniPlayerShowNotesDraft = EpisodeNoteTimestamp.appending(controller.currentTime, to: miniPlayerShowNotesDraft)
        recordMiniPlayerShowNotesStatus(MiniPlayerShowNotesText.insertedStatus)
        return true
    }

    public func canJumpToMiniPlayerShowNoteTimestamp(_ time: TimeInterval) -> Bool {
        return currentTrack != nil && time.isFinite && time >= 0
    }

    @discardableResult
    public func jumpToMiniPlayerShowNoteTimestamp(_ timestamp: MiniPlayerShowNoteTimestamp) -> Bool {
        defer { touch() }
        guard currentTrack != nil, timestamp.time.isFinite, timestamp.time >= 0 else {
            recordMiniPlayerShowNotesStatus(MiniPlayerShowNotesText.noTrack)
            return false
        }
        let duration = controller.duration
        let target = duration > 0 ? min(timestamp.time, duration) : timestamp.time
        guard seek(to: target) else {
            recordMiniPlayerShowNotesStatus(MiniPlayerShowNotesText.noTrack)
            return false
        }
        if !controller.isPlaying {
            controller.play()
        }
        recordMiniPlayerShowNotesStatus(MiniPlayerShowNotesText.jumpedStatus(stamp: timestamp.stamp, label: timestamp.label))
        return true
    }

    public func miniPlayerShowNoteSectionJumpTarget(_ section: MiniPlayerShowNoteSection) -> MiniPlayerShowNoteTimestamp? {
        guard let start = section.start else { return nil }
        return miniPlayerShowNotesTimestamps.first { $0.lineIndex >= 0 && $0.time == start && section.lines.first?.contains($0.stamp) == true }
    }
}
