import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    private func persistLibraryBulkSelection() {
        libraryBulkSelectionStore?.saveLibraryBulkSelection(libraryBulkSelection)
    }

    private func bulkTrack(id trackID: UUID) -> AudioTrack? {
        library.first(where: { $0.id == trackID }) ?? controller.queue.first(where: { $0.id == trackID })
    }

    public var isLibraryBulkSelecting: Bool {
        libraryBulkSelection.isSelecting
    }

    public var libraryBulkSelectedTrackIDs: [UUID] {
        LibraryBulkSelectionEngine.orderedSelection(libraryBulkSelection, visibleOrder: visibleTracks.map(\.id))
    }

    public var libraryBulkSelectedTracks: [AudioTrack] {
        libraryBulkSelectedTrackIDs.compactMap { bulkTrack(id: $0) }
    }

    public var libraryBulkSelectionSummaryText: String {
        let tracks = libraryBulkSelectedTracks
        return LibraryBulkSelectionEngine.selectionSummary(
            selected: tracks.count,
            totalSeconds: tracks.reduce(0) { $0 + $1.duration }
        )
    }

    public var libraryBulkButtonTitle: String {
        let count = libraryBulkSelection.selectedCount
        return count > 0 ? "Bulk Select (\(count))" : "Bulk Select"
    }

    public var canUndoLibraryBulkAction: Bool {
        libraryBulkSelection.undoRecord != nil
    }

    public var libraryBulkUndoTitle: String {
        guard let record = libraryBulkSelection.undoRecord else { return "Undo Bulk Action" }
        return "Undo \(record.action.title)"
    }

    public var libraryBulkRecentActionsNewestFirst: [String] {
        Array(libraryBulkSelection.recentActions.reversed())
    }

    public func isLibraryBulkSelected(_ trackID: UUID) -> Bool {
        libraryBulkSelection.selectedTrackIDs.contains(trackID)
    }

    public func libraryBulkSelectionSymbol(for trackID: UUID) -> String {
        isLibraryBulkSelected(trackID) ? "checkmark.circle.fill" : "circle"
    }

    public func presentLibraryBulkSelection() {
        libraryBulkSelectionErrorText = nil
        libraryBulkSelectionStatusText = nil
        isLibraryBulkSelectionPresented = true
    }

    public func closeLibraryBulkSelection() {
        isLibraryBulkSelectionPresented = false
    }

    public func dismissLibraryBulkSelectionRecoveryWarning() {
        libraryBulkSelectionRecoveryWarningText = nil
        touch()
    }

    public func setLibraryBulkSelecting(_ selecting: Bool) {
        libraryBulkSelection.isSelecting = selecting
        if !selecting {
            libraryBulkSelection.selectedTrackIDs = []
        }
        persistLibraryBulkSelection()
        libraryBulkSelectionErrorText = nil
        libraryBulkSelectionStatusText = selecting ? "Selection mode on. Click the circles beside tracks to select them." : "Selection mode off"
        touch()
    }

    public func toggleLibraryBulkSelecting() {
        setLibraryBulkSelecting(!libraryBulkSelection.isSelecting)
    }

    @discardableResult
    public func toggleLibraryBulkSelection(trackID: UUID) -> Bool {
        let visible = Set(visibleTracks.map(\.id))
        guard visible.contains(trackID) || isLibraryBulkSelected(trackID) else {
            libraryBulkSelectionStatusText = nil
            libraryBulkSelectionErrorText = LibraryBulkSelectionError.trackNotSelectable.message
            touch()
            return false
        }
        switch LibraryBulkSelectionEngine.toggling(trackID, in: libraryBulkSelection) {
        case .failure(let error):
            libraryBulkSelectionStatusText = nil
            libraryBulkSelectionErrorText = error.message
            touch()
            return false
        case .success(let updated):
            libraryBulkSelection = updated
            if !libraryBulkSelection.isSelecting {
                libraryBulkSelection.isSelecting = true
            }
            persistLibraryBulkSelection()
            libraryBulkSelectionErrorText = nil
            libraryBulkSelectionStatusText = libraryBulkSelectionSummaryText
            touch()
            return true
        }
    }

    @discardableResult
    public func selectAllVisibleTracksForBulkSelection() -> Int {
        let ids = visibleTracks.map(\.id)
        guard !ids.isEmpty else {
            libraryBulkSelectionStatusText = nil
            libraryBulkSelectionErrorText = "There are no visible tracks to select"
            touch()
            return 0
        }
        let before = libraryBulkSelection.selectedCount
        libraryBulkSelection = LibraryBulkSelectionEngine.selecting(ids, in: libraryBulkSelection)
        libraryBulkSelection.isSelecting = true
        persistLibraryBulkSelection()
        let added = libraryBulkSelection.selectedCount - before
        libraryBulkSelectionErrorText = nil
        if libraryBulkSelection.selectedCount >= LibraryBulkSelectionState.maximumSelection, added < ids.count {
            libraryBulkSelectionStatusText = "\(libraryBulkSelectionSummaryText). \(LibraryBulkSelectionError.selectionFull.message)"
        } else {
            libraryBulkSelectionStatusText = libraryBulkSelectionSummaryText
        }
        touch()
        return added
    }

    public func clearLibraryBulkSelection() {
        libraryBulkSelection.selectedTrackIDs = []
        persistLibraryBulkSelection()
        libraryBulkSelectionErrorText = nil
        libraryBulkSelectionStatusText = "Cleared selection"
        touch()
    }

    private func bulkSnapshot(for trackID: UUID) -> LibraryBulkTrackSnapshot {
        LibraryBulkTrackSnapshot(
            trackID: trackID,
            listeningStatus: listeningStatus(for: trackID),
            wasFavorite: isFavorite(trackID),
            wasHidden: isTrackHidden(trackID),
            wasInListenLater: isInListenLater(trackID),
            wasInQueue: controller.queue.contains { $0.id == trackID }
        )
    }

    private func applyBulkAction(_ action: LibraryBulkAction, to trackID: UUID) -> Bool {
        guard let track = bulkTrack(id: trackID) else { return false }
        switch action {
        case .markPlayed:
            return markPlayed(trackID: trackID)
        case .markUnplayed:
            return markUnplayed(trackID: trackID)
        case .addToQueue:
            return enqueue(track)
        case .playNext:
            return playNext(track)
        case .addToListenLater:
            return addToListenLater(trackID)
        case .addFavorite:
            return setFavorite(true, trackID: trackID)
        case .removeFavorite:
            return setFavorite(false, trackID: trackID)
        case .hide:
            return hideTrack(trackID)
        }
    }

    @discardableResult
    public func performLibraryBulkAction(_ action: LibraryBulkAction) -> Int {
        pruneLibraryBulkSelection()
        let targets = libraryBulkSelectedTrackIDs
        guard !targets.isEmpty else {
            libraryBulkSelectionStatusText = nil
            libraryBulkSelectionErrorText = LibraryBulkSelectionError.nothingSelected.message
            touch()
            return 0
        }
        var snapshots = targets.map { bulkSnapshot(for: $0) }
        let order = action == .playNext ? Array(targets.indices.reversed()) : Array(targets.indices)
        for index in order {
            snapshots[index].changed = applyBulkAction(action, to: targets[index])
        }
        let changed = snapshots.filter(\.changed).count
        let skipped = snapshots.count - changed
        guard changed > 0 else {
            libraryBulkSelectionStatusText = nil
            libraryBulkSelectionErrorText = LibraryBulkSelectionError.noTracksChanged(action).message
            touch()
            return 0
        }
        libraryBulkSelection.undoRecord = LibraryBulkUndoRecord(action: action, performedAt: currentDate(), snapshots: snapshots)
        let text = LibraryBulkSelectionEngine.resultText(action: action, changed: changed, skipped: skipped)
        libraryBulkSelection = LibraryBulkSelectionEngine.recordingRecentAction(text, in: libraryBulkSelection)
        persistLibraryBulkSelection()
        libraryBulkSelectionErrorText = nil
        libraryBulkSelectionStatusText = text
        touch()
        return changed
    }

    @discardableResult
    public func undoLibraryBulkAction() -> Int {
        guard let record = libraryBulkSelection.undoRecord else {
            libraryBulkSelectionStatusText = nil
            libraryBulkSelectionErrorText = LibraryBulkSelectionError.nothingToUndo.message
            touch()
            return 0
        }
        var restored = 0
        for snapshot in record.snapshots where snapshot.changed {
            guard bulkTrack(id: snapshot.trackID) != nil else { continue }
            switch record.action {
            case .markPlayed, .markUnplayed:
                if listeningStatus(for: snapshot.trackID) != snapshot.listeningStatus {
                    applyListeningStatusKeepingResumePosition(snapshot.listeningStatus, for: snapshot.trackID)
                    restored += 1
                }
            case .addToQueue, .playNext:
                if !snapshot.wasInQueue,
                   controller.currentTrack?.id != snapshot.trackID,
                   controller.queue.contains(where: { $0.id == snapshot.trackID }),
                   controller.removeFromQueue(id: snapshot.trackID) {
                    restored += 1
                }
            case .addToListenLater:
                if !snapshot.wasInListenLater, removeFromListenLater(snapshot.trackID) {
                    restored += 1
                }
            case .addFavorite, .removeFavorite:
                if isFavorite(snapshot.trackID) != snapshot.wasFavorite, setFavorite(snapshot.wasFavorite, trackID: snapshot.trackID) {
                    restored += 1
                }
            case .hide:
                if !snapshot.wasHidden, unhideTrack(snapshot.trackID) {
                    restored += 1
                }
            }
        }
        libraryBulkSelection.undoRecord = nil
        let noun = restored == 1 ? "track" : "tracks"
        let text = "Undid \(record.action.title) for \(restored) \(noun)"
        libraryBulkSelection = LibraryBulkSelectionEngine.recordingRecentAction(text, in: libraryBulkSelection)
        persistLibraryBulkSelection()
        libraryBulkSelectionErrorText = nil
        libraryBulkSelectionStatusText = text
        touch()
        return restored
    }

    public func clearLibraryBulkRecentActions() {
        libraryBulkSelection.recentActions = []
        persistLibraryBulkSelection()
        touch()
    }

    func pruneLibraryBulkSelection() {
        let present = Set(library.map(\.id) + controller.queue.map(\.id))
        let pruned = LibraryBulkSelectionEngine.keeping(trackIDs: present, in: libraryBulkSelection)
        guard pruned != libraryBulkSelection else { return }
        libraryBulkSelection = pruned
        persistLibraryBulkSelection()
    }
}
