import AppKit
import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    private var knownTracksForQueueSnapshots: [AudioTrack] {
        var seen = Set<UUID>()
        var combined: [AudioTrack] = []
        for track in library + controller.queue {
            if seen.insert(track.id).inserted {
                combined.append(track)
            }
        }
        return combined
    }

    private func persistQueueSnapshots() {
        queueSnapshotStore?.saveQueueSnapshots(queueSnapshots)
    }

    public var queueSnapshotsButtonTitle: String {
        queueSnapshots.isEmpty ? "Snapshots" : "Snapshots (\(queueSnapshots.count))"
    }

    public var visibleQueueSnapshots: [QueueSnapshot] {
        QueueSnapshotCatalog.filtered(queueSnapshots, search: queueSnapshotSearchText)
    }

    public var canCaptureQueueSnapshot: Bool {
        !controller.queue.isEmpty
    }

    public func presentQueueSnapshots() {
        queueSnapshotErrorText = nil
        queueSnapshotStatusText = nil
        isQueueSnapshotsPresented = true
    }

    public func closeQueueSnapshots() {
        isQueueSnapshotsPresented = false
    }

    public func dismissQueueSnapshotRecoveryWarning() {
        queueSnapshotRecoveryWarningText = nil
        touch()
    }

    public func queueSnapshotResolution(for snapshot: QueueSnapshot) -> QueueSnapshotResolution {
        QueueSnapshotCatalog.resolve(snapshot, against: knownTracksForQueueSnapshots)
    }

    public func queueSnapshotSummaryText(for snapshot: QueueSnapshot) -> String {
        let resolution = queueSnapshotResolution(for: snapshot)
        let trackWord = snapshot.entries.count == 1 ? "track" : "tracks"
        var parts = [
            "\(snapshot.entries.count) \(trackWord)",
            QueueSnapshotCatalog.formatDuration(snapshot.totalDuration)
        ]
        if !resolution.missingEntries.isEmpty {
            parts.append("\(resolution.missingEntries.count) missing")
        }
        if snapshot.currentTime > 0 {
            parts.append("saved at \(QueueSnapshotCatalog.formatDuration(snapshot.currentTime))")
        }
        return parts.joined(separator: " | ")
    }

    @discardableResult
    public func captureQueueSnapshot(name: String, note: String = "") -> UUID? {
        let result = QueueSnapshotCatalog.capture(
            name: name,
            note: note,
            queue: controller.queue,
            currentTrackID: currentTrack?.id,
            currentTime: currentTime,
            existing: queueSnapshots,
            now: currentDate()
        )
        switch result {
        case .failure(let error):
            queueSnapshotStatusText = nil
            queueSnapshotErrorText = error.message
            touch()
            return nil
        case .success(let snapshot):
            queueSnapshots = QueueSnapshotCatalog.normalized([snapshot] + queueSnapshots)
            persistQueueSnapshots()
            queueSnapshotErrorText = nil
            queueSnapshotStatusText = "Saved queue snapshot \"\(snapshot.name)\""
            touch()
            return snapshot.id
        }
    }

    @discardableResult
    public func updateQueueSnapshot(id: UUID, name: String, note: String) -> Bool {
        guard let index = queueSnapshots.firstIndex(where: { $0.id == id }) else {
            queueSnapshotStatusText = nil
            queueSnapshotErrorText = QueueSnapshotError.snapshotMissing.message
            touch()
            return false
        }
        if let error = QueueSnapshotCatalog.validate(name: name, note: note, existing: queueSnapshots, excludingID: id) {
            queueSnapshotStatusText = nil
            queueSnapshotErrorText = error.message
            touch()
            return false
        }
        var updated = queueSnapshots[index]
        updated.name = QueueSnapshotCatalog.cleanedName(name)
        updated.note = QueueSnapshotCatalog.cleanedNote(note)
        updated.updatedAt = currentDate()
        queueSnapshots[index] = updated
        queueSnapshots = QueueSnapshotCatalog.normalized(queueSnapshots)
        persistQueueSnapshots()
        queueSnapshotErrorText = nil
        queueSnapshotStatusText = "Updated snapshot \"\(updated.name)\""
        touch()
        return true
    }

    @discardableResult
    public func deleteQueueSnapshot(id: UUID) -> Bool {
        guard let index = queueSnapshots.firstIndex(where: { $0.id == id }) else {
            queueSnapshotStatusText = nil
            queueSnapshotErrorText = QueueSnapshotError.snapshotMissing.message
            touch()
            return false
        }
        let removed = queueSnapshots.remove(at: index)
        persistQueueSnapshots()
        queueSnapshotErrorText = nil
        queueSnapshotStatusText = "Deleted snapshot \"\(removed.name)\""
        touch()
        return true
    }

    @discardableResult
    public func restoreQueueSnapshot(id: UUID, mode: QueueSnapshotRestoreMode = .replaceQueue) -> Bool {
        guard let snapshot = queueSnapshots.first(where: { $0.id == id }) else {
            queueSnapshotStatusText = nil
            queueSnapshotErrorText = QueueSnapshotError.snapshotMissing.message
            touch()
            return false
        }
        let resolution = queueSnapshotResolution(for: snapshot)
        guard !resolution.availableTracks.isEmpty else {
            queueSnapshotStatusText = nil
            queueSnapshotErrorText = QueueSnapshotError.noAvailableTracks.message
            touch()
            return false
        }
        switch mode {
        case .replaceQueue:
            let targetID = resolution.resolvedCurrentTrackID ?? resolution.availableTracks.first?.id
            controller.setPlaylist(Playlist(tracks: resolution.availableTracks, currentTrackID: targetID))
            if let targetID {
                _ = selectQueueTrack(id: targetID)
                if resolution.resolvedCurrentTime > 0 {
                    _ = seek(to: resolution.resolvedCurrentTime)
                }
            }
            queueSnapshotErrorText = nil
            if resolution.missingEntries.isEmpty {
                queueSnapshotStatusText = "Restored \"\(snapshot.name)\" (\(resolution.availableTracks.count) tracks)"
            } else {
                queueSnapshotStatusText = "Restored \"\(snapshot.name)\" (\(resolution.availableTracks.count) available, \(resolution.missingEntries.count) missing)"
            }
        case .appendToQueue:
            var addedCount = 0
            for track in resolution.availableTracks {
                if controller.append(track) {
                    addedCount += 1
                }
            }
            queueSnapshotErrorText = nil
            queueSnapshotStatusText = "Appended \(addedCount) track(s) from \"\(snapshot.name)\""
        }
        touch()
        return true
    }

    public func copyQueueSnapshotSummary(id: UUID) -> Bool {
        guard let snapshot = queueSnapshots.first(where: { $0.id == id }) else {
            queueSnapshotStatusText = nil
            queueSnapshotErrorText = QueueSnapshotError.snapshotMissing.message
            touch()
            return false
        }
        let text = QueueSnapshotCatalog.exportText(for: snapshot)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        queueSnapshotErrorText = nil
        queueSnapshotStatusText = "Copied \"\(snapshot.name)\" summary"
        touch()
        return true
    }
}
