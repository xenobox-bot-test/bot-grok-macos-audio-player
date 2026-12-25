import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var libraryFileHealthButtonTitle: String {
        let issues = libraryFileHealthReport.issueCount
        return issues == 0 ? "File Health" : "File Health (\(issues))"
    }

    public var visibleLibraryFileHealthEntries: [LibraryFileHealthEntry] {
        LibraryFileHealthInspector.matching(
            libraryFileHealthReport.entries,
            filter: libraryFileHealthFilter,
            search: libraryFileHealthSearchText
        )
    }

    public var libraryFileHealthSummaryText: String {
        LibraryFileHealthInspector.summaryText(report: libraryFileHealthReport)
    }

    public var canRemoveAllBrokenLibraryTracks: Bool {
        libraryFileHealthReport.entries.contains { !$0.status.isHealthy && !$0.isIgnored }
    }

    public var canResetIgnoredLibraryFileHealth: Bool {
        !libraryFileHealthSettings.ignoredTrackIDs.isEmpty
    }

    public func presentLibraryFileHealth() {
        libraryFileHealthErrorText = nil
        libraryFileHealthStatusText = nil
        scanLibraryFileHealth()
        isLibraryFileHealthPresented = true
    }

    public func closeLibraryFileHealth() {
        isLibraryFileHealthPresented = false
    }

    @discardableResult
    public func scanLibraryFileHealth(fileManager: FileManager = .default) -> LibraryFileHealthReport {
        let ignored = Set(libraryFileHealthSettings.ignoredTrackIDs)
        let report = LibraryFileHealthInspector.scan(
            tracks: library,
            ignoredTrackIDs: ignored,
            titleProvider: { [weak self] track in
                self?.displayTitle(for: track) ?? track.title
            },
            fileManager: fileManager
        )
        libraryFileHealthReport = report
        return report
    }

    @discardableResult
    public func relinkLibraryTrack(
        trackID: UUID,
        to replacementURL: URL,
        fileManager: FileManager = .default
    ) -> Bool {
        switch LibraryFileHealthInspector.validateRelink(
            trackID: trackID,
            replacementURL: replacementURL,
            in: library,
            fileManager: fileManager
        ) {
        case .failure(let error):
            libraryFileHealthStatusText = nil
            libraryFileHealthErrorText = error.message
            touch()
            return false
        case .success(let updated):
            guard let index = library.firstIndex(where: { $0.id == trackID }) else {
                libraryFileHealthStatusText = nil
                libraryFileHealthErrorText = LibraryFileHealthRelinkError.trackNotFound.message
                touch()
                return false
            }
            library[index] = updated
            if libraryStore?.corruptionBackupURL == nil {
                persistLibrary()
            }
            if libraryFileHealthSettings.ignoredTrackIDs.contains(trackID) {
                libraryFileHealthSettings.ignoredTrackIDs.removeAll { $0 == trackID }
                persistLibraryFileHealthSettings()
            }
            scanLibraryFileHealth(fileManager: fileManager)
            libraryFileHealthErrorText = nil
            libraryFileHealthStatusText = "Relinked \(displayTitle(for: updated)) to \(updated.url.lastPathComponent)"
            touch()
            return true
        }
    }

    @discardableResult
    public func setLibraryFileHealthIgnored(_ ignored: Bool, for trackID: UUID) -> Bool {
        guard library.contains(where: { $0.id == trackID }) else {
            libraryFileHealthStatusText = nil
            libraryFileHealthErrorText = "That track is no longer in the library"
            touch()
            return false
        }
        var ids = libraryFileHealthSettings.ignoredTrackIDs
        if ignored {
            if !ids.contains(trackID) {
                ids.append(trackID)
            }
            libraryFileHealthStatusText = "Ignored health warning for track"
        } else {
            ids.removeAll { $0 == trackID }
            libraryFileHealthStatusText = "Restored health warning for track"
        }
        libraryFileHealthSettings.ignoredTrackIDs = LibraryFileHealthInspector.normalizedIgnored(ids)
        libraryFileHealthErrorText = nil
        persistLibraryFileHealthSettings()
        scanLibraryFileHealth()
        touch()
        return true
    }

    @discardableResult
    public func resetIgnoredLibraryFileHealthWarnings() -> Int {
        let count = libraryFileHealthSettings.ignoredTrackIDs.count
        guard count > 0 else { return 0 }
        libraryFileHealthSettings.ignoredTrackIDs = []
        libraryFileHealthErrorText = nil
        libraryFileHealthStatusText = count == 1 ? "Restored 1 ignored warning" : "Restored \(count) ignored warnings"
        persistLibraryFileHealthSettings()
        scanLibraryFileHealth()
        touch()
        return count
    }

    @discardableResult
    public func removeBrokenTrackFromHealthInspector(trackID: UUID) -> Bool {
        if currentTrack?.id == trackID && isPlaying {
            libraryFileHealthStatusText = nil
            libraryFileHealthErrorText = "Pause playback before removing the currently playing track"
            touch()
            return false
        }
        guard let track = library.first(where: { $0.id == trackID }) else {
            libraryFileHealthStatusText = nil
            libraryFileHealthErrorText = "That track is no longer in the library"
            touch()
            return false
        }
        let title = displayTitle(for: track)
        guard removeFromLibrary(trackID: trackID) else { return false }
        scanLibraryFileHealth()
        libraryFileHealthErrorText = nil
        libraryFileHealthStatusText = "Removed \(title) from the library"
        touch()
        return true
    }

    @discardableResult
    public func removeAllBrokenLibraryTracks() -> Int {
        let brokenIDs = libraryFileHealthReport.entries
            .filter { !$0.status.isHealthy && !$0.isIgnored }
            .map(\.trackID)
        guard !brokenIDs.isEmpty else {
            libraryFileHealthStatusText = nil
            libraryFileHealthErrorText = "There are no broken tracks to remove"
            touch()
            return 0
        }
        var removed = 0
        var skippedPlaying = false
        for id in brokenIDs {
            if currentTrack?.id == id && isPlaying {
                skippedPlaying = true
                continue
            }
            if removeFromLibrary(trackID: id) {
                removed += 1
            }
        }
        scanLibraryFileHealth()
        libraryFileHealthErrorText = nil
        let word = removed == 1 ? "track" : "tracks"
        if skippedPlaying {
            libraryFileHealthStatusText = "Removed \(removed) broken \(word), skipped currently playing track"
        } else {
            libraryFileHealthStatusText = "Removed \(removed) broken \(word)"
        }
        touch()
        return removed
    }

    func dropFileHealthIgnoredTracksNoLongerPresent() {
        let present = Set(library.map(\.id))
        let filtered = libraryFileHealthSettings.ignoredTrackIDs.filter { present.contains($0) }
        guard filtered != libraryFileHealthSettings.ignoredTrackIDs else { return }
        libraryFileHealthSettings.ignoredTrackIDs = filtered
        persistLibraryFileHealthSettings()
    }

    func persistLibraryFileHealthSettings() {
        guard libraryStore?.corruptionBackupURL == nil else { return }
        libraryStore?.saveFileHealthSettings(libraryFileHealthSettings)
    }
}
