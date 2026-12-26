import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var removedTrackRecords: [RemovedTrackRecord] {
        removedTracksLog.records
    }

    public var visibleRemovedTrackRecords: [RemovedTrackRecord] {
        removedTracksLog.filtered(searchText: removedTracksSearchText, source: removedTracksSourceFilter)
    }

    public var removedTracksButtonTitle: String {
        removedTracksLog.records.isEmpty ? "Removed Tracks" : "Removed Tracks (\(removedTracksLog.records.count))"
    }

    public var removedTracksSummaryText: String {
        removedTracksLog.summary
    }

    public var canClearRemovedTracks: Bool {
        !removedTracksLog.records.isEmpty
    }

    public var canRestoreLastRemovedTrack: Bool {
        removedTracksLog.records.first != nil
    }

    public func removedTrackRowDetail(_ record: RemovedTrackRecord) -> String {
        var parts = ["From \(record.source.title)", "position \(record.index + 1)"]
        if let album = record.album, !album.isEmpty { parts.append(album) }
        if record.duration > 0 { parts.append(TimeFormatting.clock(record.duration)) }
        if removedTrackIsPresent(record) { parts.append("already back") }
        return parts.joined(separator: ", ")
    }

    public func removedTrackIsPresent(_ record: RemovedTrackRecord) -> Bool {
        switch record.source {
        case .queue:
            return controller.queue.contains { $0.id == record.trackID }
        case .library:
            return library.contains { $0.id == record.trackID }
        }
    }

    public func presentRemovedTracks() {
        isRemovedTracksPresented = true
    }

    public func closeRemovedTracks() {
        isRemovedTracksPresented = false
    }

    func recordRemovedTrack(_ track: AudioTrack, source: RemovedTrackSource, index: Int) {
        let record = RemovedTrackRecord(track: track, source: source, index: index, removedAt: currentDate())
        let updated = removedTracksLog.recordsRemoval(record)
        guard updated != removedTracksLog else { return }
        removedTracksLog = updated
        persistRemovedTracks()
    }

    private func insertRestoredLibraryTrack(_ track: AudioTrack, at index: Int) {
        guard !library.contains(where: { $0.id == track.id }) else { return }
        let target = removedTracksLog.restoresToOriginalPosition ? index : library.count
        insertLibraryTrack(track, at: target)
        persistLibrary()
    }

    private func insertRestoredQueueTrack(_ track: AudioTrack, at index: Int) -> Bool {
        guard !controller.queue.contains(where: { $0.id == track.id }) else { return false }
        guard controller.enqueue(track) else { return false }
        guard removedTracksLog.restoresToOriginalPosition else { return true }
        let appendedIndex = controller.queue.count - 1
        let target = min(max(0, index), appendedIndex)
        if target != appendedIndex {
            _ = controller.moveInQueue(from: appendedIndex, to: target)
        }
        return true
    }

    @discardableResult
    public func restoreRemovedTrack(_ recordID: UUID) -> Bool {
        guard let record = removedTracksLog.records.first(where: { $0.id == recordID }) else {
            removedTracksErrorText = "That removed track is no longer in the history"
            removedTracksStatusText = nil
            return false
        }
        let track = record.track
        var restored = false
        switch record.source {
        case .library:
            if library.contains(where: { $0.id == track.id }) {
                removedTracksErrorText = "\(record.title) is already in the library"
                removedTracksStatusText = nil
                return false
            }
            insertRestoredLibraryTrack(track, at: record.index)
            restored = library.contains { $0.id == track.id }
        case .queue:
            if controller.queue.contains(where: { $0.id == track.id }) {
                removedTracksErrorText = "\(record.title) is already in the queue"
                removedTracksStatusText = nil
                return false
            }
            if !library.contains(where: { $0.id == track.id }) {
                insertRestoredLibraryTrack(track, at: library.count)
            }
            restored = insertRestoredQueueTrack(track, at: record.index)
        }
        guard restored else {
            removedTracksErrorText = "Could not restore \(record.title)"
            removedTracksStatusText = nil
            return false
        }
        removedTracksLog = removedTracksLog.removing(recordIDs: [record.id])
        persistRemovedTracks()
        removedTracksErrorText = nil
        removedTracksStatusText = "Restored \(record.title) to the \(record.source.title.lowercased())"
        touch()
        return true
    }

    @discardableResult
    public func restoreLastRemovedTrack() -> Bool {
        guard let last = removedTracksLog.records.first else {
            removedTracksErrorText = "No removed tracks to restore"
            return false
        }
        return restoreRemovedTrack(last.id)
    }

    @discardableResult
    public func restoreVisibleRemovedTracks() -> Int {
        let ids = visibleRemovedTrackRecords.map(\.id)
        var restored = 0
        for id in ids where restoreRemovedTrack(id) {
            restored += 1
        }
        if restored > 0 {
            removedTracksStatusText = restored == 1 ? "Restored 1 removed track" : "Restored \(restored) removed tracks"
        } else if !ids.isEmpty {
            removedTracksErrorText = "None of the shown tracks could be restored"
        }
        return restored
    }

    @discardableResult
    public func forgetRemovedTrack(_ recordID: UUID) -> Bool {
        guard let record = removedTracksLog.records.first(where: { $0.id == recordID }) else { return false }
        removedTracksLog = removedTracksLog.removing(recordIDs: [recordID])
        persistRemovedTracks()
        removedTracksErrorText = nil
        removedTracksStatusText = "Forgot \(record.title)"
        touch()
        return true
    }

    @discardableResult
    public func clearRemovedTracks() -> Int {
        let count = removedTracksLog.records.count
        guard count > 0 else { return 0 }
        removedTracksLog.records = []
        persistRemovedTracks()
        removedTracksErrorText = nil
        removedTracksStatusText = count == 1 ? "Cleared 1 removed track" : "Cleared \(count) removed tracks"
        touch()
        return count
    }

    @discardableResult
    public func setRemovedTracksRecordingEnabled(_ enabled: Bool) -> Bool {
        guard removedTracksLog.isRecordingEnabled != enabled else { return false }
        removedTracksLog.isRecordingEnabled = enabled
        removedTracksStatusText = enabled ? "Removals are recorded" : "Removals are no longer recorded"
        persistRemovedTracks()
        touch()
        return true
    }

    @discardableResult
    public func setRemovedTracksRecordsQueueRemovals(_ records: Bool) -> Bool {
        guard removedTracksLog.recordsQueueRemovals != records else { return false }
        removedTracksLog.recordsQueueRemovals = records
        removedTracksStatusText = records ? "Queue removals are recorded" : "Queue removals are not recorded"
        persistRemovedTracks()
        touch()
        return true
    }

    @discardableResult
    public func setRemovedTracksRecordsLibraryRemovals(_ records: Bool) -> Bool {
        guard removedTracksLog.recordsLibraryRemovals != records else { return false }
        removedTracksLog.recordsLibraryRemovals = records
        removedTracksStatusText = records ? "Library removals are recorded" : "Library removals are not recorded"
        persistRemovedTracks()
        touch()
        return true
    }

    @discardableResult
    public func setRemovedTracksRestoresToOriginalPosition(_ restores: Bool) -> Bool {
        guard removedTracksLog.restoresToOriginalPosition != restores else { return false }
        removedTracksLog.restoresToOriginalPosition = restores
        removedTracksStatusText = restores ? "Restored tracks return to their old position" : "Restored tracks go to the end"
        persistRemovedTracks()
        touch()
        return true
    }

    @discardableResult
    public func setRemovedTracksHistoryLimit(_ limit: Int) -> Bool {
        let normalized = RemovedTracksLog.normalizedLimit(limit)
        guard removedTracksLog.historyLimit != normalized else { return false }
        removedTracksLog.historyLimit = normalized
        removedTracksLog.records = RemovedTracksLog.trimmed(removedTracksLog.records, limit: normalized)
        removedTracksStatusText = "Keeping the last \(normalized) removed tracks"
        persistRemovedTracks()
        touch()
        return true
    }

    @discardableResult
    public func resetRemovedTracksSettings() -> Bool {
        guard !removedTracksLog.settingsAreDefault || removedTracksStatusText != nil || removedTracksErrorText != nil else { return false }
        removedTracksLog.isRecordingEnabled = true
        removedTracksLog.recordsQueueRemovals = true
        removedTracksLog.recordsLibraryRemovals = true
        removedTracksLog.restoresToOriginalPosition = true
        removedTracksLog.historyLimit = RemovedTracksLog.defaultHistoryLimit
        removedTracksLog.records = RemovedTracksLog.trimmed(removedTracksLog.records, limit: removedTracksLog.historyLimit)
        removedTracksErrorText = nil
        removedTracksStatusText = "Removed Tracks settings reset to defaults"
        persistRemovedTracks()
        touch()
        return true
    }

    public func dismissRemovedTracksRecoveryWarning() {
        removedTracksRecoveryWarningText = nil
    }

    func restoreRemovedTracksLogAfterMiniPlayerUndo(_ log: RemovedTracksLog) {
        removedTracksLog = log
        persistRemovedTracks()
    }

    private func persistRemovedTracks() {
        removedTracksStore?.saveRemovedTracks(removedTracksLog)
    }
}
