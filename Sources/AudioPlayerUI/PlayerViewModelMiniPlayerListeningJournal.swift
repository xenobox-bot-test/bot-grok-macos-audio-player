import AppKit
import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    public var miniPlayerListeningJournalRows: [MiniPlayerListeningJournalRow] {
        let today = ListeningStatisticsLog.dayKey(for: currentDate())
        let currentID = currentTrack?.id
        return MiniPlayerListeningJournalList.filtered(
            listeningJournal,
            scope: miniPlayerListeningJournalScope,
            currentTrackID: currentID,
            search: miniPlayerListeningJournalSearchText
        ) { [self] trackID in
            journalTrackTitle(trackID)
        }.map { entry in
            MiniPlayerListeningJournalList.row(for: entry, currentTrackID: currentID, todayKey: today) { [self] trackID in
                journalTrackTitle(trackID)
            }
        }
    }

    public var miniPlayerListeningJournalCurrentEpisodeCount: Int {
        MiniPlayerListeningJournalList.currentEpisodeCount(listeningJournal, currentTrackID: currentTrack?.id)
    }

    public var miniPlayerListeningJournalBadgeText: String {
        MiniPlayerListeningJournalText.badgeText(currentEpisodeCount: miniPlayerListeningJournalCurrentEpisodeCount)
    }

    public var miniPlayerListeningJournalIsHighlighted: Bool {
        miniPlayerListeningJournalCurrentEpisodeCount > 0
    }

    public var miniPlayerListeningJournalButtonHelp: String {
        MiniPlayerListeningJournalText.buttonHelp(
            currentEpisodeCount: miniPlayerListeningJournalCurrentEpisodeCount,
            hasTrack: currentTrack != nil
        )
    }

    public var miniPlayerListeningJournalCountText: String {
        MiniPlayerListeningJournalText.countText(miniPlayerListeningJournalRows.count)
    }

    public var miniPlayerListeningJournalEmptyText: String? {
        guard miniPlayerListeningJournalRows.isEmpty else { return nil }
        return MiniPlayerListeningJournalList.emptyText(
            totalCount: listeningJournal.count,
            scope: miniPlayerListeningJournalScope,
            hasTrack: currentTrack != nil,
            search: miniPlayerListeningJournalSearchText
        )
    }

    public var miniPlayerListeningJournalMoment: TimeInterval {
        guard controller.state == .stopped, currentTime <= 0, let trackID = currentTrack?.id else {
            return currentTime
        }
        return controller.resumeStore?.position(for: trackID) ?? currentTime
    }

    public var miniPlayerListeningJournalMomentText: String {
        MiniPlayerTimeText.clock(miniPlayerListeningJournalMoment)
    }

    public var miniPlayerListeningJournalAddTitle: String {
        MiniPlayerListeningJournalText.addTitle(timeText: miniPlayerListeningJournalMomentText)
    }

    public var canAddMiniPlayerListeningJournalEntry: Bool {
        currentTrack != nil && !ListeningJournalLog.cleanedText(miniPlayerListeningJournalDraft).isEmpty
    }

    public var miniPlayerListeningJournalTargetText: String {
        guard let track = currentTrack else { return MiniPlayerListeningJournalText.noTrack }
        return "\(displayTitle(for: track)) at \(miniPlayerListeningJournalMomentText)"
    }

    @discardableResult
    public func addMiniPlayerListeningJournalEntry() -> Bool {
        guard let track = currentTrack else {
            miniPlayerListeningJournalStatusText = MiniPlayerListeningJournalText.needsTrackToAdd
            touch()
            return false
        }
        let timeText = miniPlayerListeningJournalMomentText
        guard addListeningJournalEntry(
            text: miniPlayerListeningJournalDraft,
            day: currentDate(),
            trackID: track.id,
            position: miniPlayerListeningJournalMoment
        ) != nil else {
            miniPlayerListeningJournalStatusText = listeningJournalErrorText
            touch()
            return false
        }
        miniPlayerListeningJournalDraft = ""
        miniPlayerListeningJournalStatusText = MiniPlayerListeningJournalText.addedStatus(
            episode: displayTitle(for: track),
            timeText: timeText
        )
        touch()
        return true
    }

    public func beginEditingMiniPlayerListeningJournalEntry(id: UUID) {
        guard let entry = listeningJournalEntry(id: id) else {
            miniPlayerListeningJournalStatusText = MiniPlayerListeningJournalText.missingEntry
            touch()
            return
        }
        miniPlayerListeningJournalEditingID = id
        miniPlayerListeningJournalEditDraft = entry.text
        touch()
    }

    public func cancelEditingMiniPlayerListeningJournalEntry() {
        miniPlayerListeningJournalEditingID = nil
        miniPlayerListeningJournalEditDraft = ""
        touch()
    }

    public func isEditingMiniPlayerListeningJournalEntry(_ id: UUID) -> Bool {
        miniPlayerListeningJournalEditingID == id
    }

    @discardableResult
    public func saveMiniPlayerListeningJournalEdit() -> Bool {
        guard let id = miniPlayerListeningJournalEditingID, let entry = listeningJournalEntry(id: id) else {
            miniPlayerListeningJournalEditingID = nil
            miniPlayerListeningJournalStatusText = MiniPlayerListeningJournalText.missingEntry
            touch()
            return false
        }
        let cleaned = ListeningJournalLog.cleanedText(miniPlayerListeningJournalEditDraft)
        if cleaned == entry.text {
            miniPlayerListeningJournalEditingID = nil
            miniPlayerListeningJournalEditDraft = ""
            miniPlayerListeningJournalStatusText = MiniPlayerListeningJournalText.editUnchanged
            touch()
            return true
        }
        guard updateListeningJournalEntry(id: id, text: miniPlayerListeningJournalEditDraft, day: journalDate(for: entry)) else {
            miniPlayerListeningJournalStatusText = listeningJournalErrorText
            touch()
            return false
        }
        miniPlayerListeningJournalEditingID = nil
        miniPlayerListeningJournalEditDraft = ""
        miniPlayerListeningJournalStatusText = MiniPlayerListeningJournalText.updatedStatus
        touch()
        return true
    }

    @discardableResult
    public func deleteMiniPlayerListeningJournalEntry(id: UUID) -> Bool {
        guard let entry = listeningJournalEntry(id: id) else {
            miniPlayerListeningJournalStatusText = MiniPlayerListeningJournalText.missingEntry
            touch()
            return false
        }
        guard deleteListeningJournalEntry(id: id) else {
            miniPlayerListeningJournalStatusText = MiniPlayerListeningJournalText.missingEntry
            touch()
            return false
        }
        if miniPlayerListeningJournalEditingID == id {
            miniPlayerListeningJournalEditingID = nil
            miniPlayerListeningJournalEditDraft = ""
        }
        miniPlayerListeningJournalDeletion = MiniPlayerListeningJournalDeletion(entry: entry, journalAfterDelete: listeningJournal)
        miniPlayerListeningJournalStatusText = MiniPlayerListeningJournalText.deletedStatus
        touch()
        return true
    }

    @discardableResult
    public func jumpToMiniPlayerListeningJournalEntry(id: UUID) -> Bool {
        guard let entry = listeningJournalEntry(id: id) else {
            miniPlayerListeningJournalStatusText = MiniPlayerListeningJournalText.missingEntry
            touch()
            return false
        }
        guard let trackID = entry.trackID, let episode = journalTrackTitle(trackID) else {
            miniPlayerListeningJournalStatusText = MiniPlayerListeningJournalText.missingEpisode
            touch()
            return false
        }
        let switched = currentTrack?.id != trackID
        guard entry.position != nil || switched else {
            miniPlayerListeningJournalStatusText = MiniPlayerListeningJournalText.noMoment
            touch()
            return false
        }
        if switched, !playFromLibrary(trackID: trackID) {
            miniPlayerListeningJournalStatusText = MiniPlayerListeningJournalText.jumpFailed
            touch()
            return false
        }
        if let position = entry.position {
            guard seek(to: position) else {
                miniPlayerListeningJournalStatusText = MiniPlayerListeningJournalText.jumpFailed
                touch()
                return false
            }
            miniPlayerListeningJournalStatusText = MiniPlayerListeningJournalText.jumpedStatus(
                episode: episode,
                timeText: MiniPlayerTimeText.clock(position),
                switchedEpisode: switched
            )
        } else {
            miniPlayerListeningJournalStatusText = MiniPlayerListeningJournalText.openedStatus(episode: episode)
        }
        touch()
        return true
    }

    public func dismissMiniPlayerListeningJournalStatus() {
        guard miniPlayerListeningJournalStatusText != nil else { return }
        miniPlayerListeningJournalStatusText = nil
        touch()
    }

    public var miniPlayerListeningJournalVisibleEntries: [ListeningJournalEntry] {
        MiniPlayerListeningJournalList.filtered(
            listeningJournal,
            scope: miniPlayerListeningJournalScope,
            currentTrackID: currentTrack?.id,
            search: miniPlayerListeningJournalSearchText
        ) { [self] trackID in
            journalTrackTitle(trackID)
        }
    }

    public var miniPlayerListeningJournalMarkdownText: String {
        MiniPlayerListeningJournalMarkdown.text(miniPlayerListeningJournalVisibleEntries) { [self] trackID in
            journalTrackTitle(trackID)
        }
    }

    public var canCopyVisibleMiniPlayerListeningJournalNotes: Bool {
        !miniPlayerListeningJournalVisibleEntries.isEmpty
    }

    @discardableResult
    public func copyVisibleMiniPlayerListeningJournalNotes(to pasteboard: NSPasteboard = .general) -> Bool {
        let entries = miniPlayerListeningJournalVisibleEntries
        guard !entries.isEmpty else {
            miniPlayerListeningJournalStatusText = MiniPlayerListeningJournalText.nothingVisibleToCopy
            touch()
            return false
        }
        let text = MiniPlayerListeningJournalMarkdown.text(entries) { [self] trackID in
            journalTrackTitle(trackID)
        }
        pasteboard.clearContents()
        guard pasteboard.setString(text, forType: .string) else {
            miniPlayerListeningJournalStatusText = MiniPlayerListeningJournalText.copyFailed
            touch()
            return false
        }
        miniPlayerListeningJournalStatusText = MiniPlayerListeningJournalText.copiedStatus(count: entries.count)
        touch()
        return true
    }

    public var canUndoMiniPlayerListeningJournalDelete: Bool {
        guard let deletion = miniPlayerListeningJournalDeletion else { return false }
        return deletion.canRestore(into: listeningJournal)
    }

    public var miniPlayerListeningJournalUndoText: String? {
        guard canUndoMiniPlayerListeningJournalDelete, let deletion = miniPlayerListeningJournalDeletion else { return nil }
        return MiniPlayerListeningJournalText.deletedStatusWithUndo(text: deletion.entry.text)
    }

    @discardableResult
    public func undoMiniPlayerListeningJournalDelete() -> Bool {
        guard let deletion = miniPlayerListeningJournalDeletion, deletion.canRestore(into: listeningJournal) else {
            miniPlayerListeningJournalDeletion = nil
            miniPlayerListeningJournalStatusText = MiniPlayerListeningJournalText.nothingToUndo
            touch()
            return false
        }
        listeningJournal = ListeningJournalLog.adding(deletion.entry, to: listeningJournal)
        libraryStore?.saveListeningJournal(listeningJournal)
        miniPlayerListeningJournalDeletion = nil
        miniPlayerListeningJournalStatusText = MiniPlayerListeningJournalText.restoredStatus
        touch()
        return true
    }

    public var canExportVisibleMiniPlayerListeningJournalNotes: Bool {
        !miniPlayerListeningJournalVisibleEntries.isEmpty
    }

    public var miniPlayerListeningJournalExportEpisodeTitle: String? {
        guard let track = currentTrack else { return nil }
        return displayTitle(for: track)
    }

    public func suggestedMiniPlayerListeningJournalExportFileName(
        format: MiniPlayerListeningJournalExportFormat
    ) -> String {
        MiniPlayerListeningJournalExport.suggestedFileName(
            scope: miniPlayerListeningJournalScope,
            episodeTitle: miniPlayerListeningJournalExportEpisodeTitle,
            dayKey: ListeningStatisticsLog.dayKey(for: currentDate()),
            format: format
        )
    }

    @discardableResult
    public func exportVisibleMiniPlayerListeningJournalNotes(
        format: MiniPlayerListeningJournalExportFormat,
        to url: URL,
        write: (String, URL) throws -> Void = MiniPlayerListeningJournalExport.write
    ) -> Bool {
        let entries = miniPlayerListeningJournalVisibleEntries
        guard !entries.isEmpty else {
            miniPlayerListeningJournalStatusText = MiniPlayerListeningJournalText.nothingVisibleToExport
            touch()
            return false
        }
        let text = MiniPlayerListeningJournalExport.text(entries, format: format) { [self] trackID in
            journalTrackTitle(trackID)
        }
        do {
            try write(text, url)
        } catch {
            miniPlayerListeningJournalStatusText = MiniPlayerListeningJournalText.exportFailedStatus(fileName: url.lastPathComponent)
            touch()
            return false
        }
        miniPlayerListeningJournalStatusText = MiniPlayerListeningJournalText.exportedStatus(
            count: entries.count,
            format: format,
            fileName: url.lastPathComponent
        )
        touch()
        return true
    }
}
