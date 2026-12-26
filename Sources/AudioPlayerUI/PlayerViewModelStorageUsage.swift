import AppKit
import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    var storageUsageTrackInputs: [LibraryStorageTrackInput] {
        let playingID = currentTrack?.id
        let pinnedSet = Set(pinnedTrackIDs)
        return library.map { track in
            LibraryStorageTrackInput(
                trackID: track.id,
                title: displayTitle(for: track),
                showKey: ShowIdentity.key(for: track) ?? "__ungrouped__",
                showName: ShowIdentity.name(for: track) ?? "Single Episodes",
                url: track.url,
                duration: track.duration,
                status: listeningStatus(for: track.id),
                isPinned: pinnedSet.contains(track.id),
                bookmarkCount: bookmarkStore.bookmarks(for: track.id).count,
                isCurrentlyPlaying: track.id == playingID
            )
        }
    }

    public var storageUsageButtonTitle: String {
        if storageUsageReport.isOverBudget {
            return "Storage (!)"
        }
        return "Storage"
    }

    public var storageUsageSummaryText: String {
        LibraryStorageAnalyzer.summaryText(report: storageUsageReport)
    }

    public var visibleStorageUsageShows: [LibraryStorageShowSummary] {
        LibraryStorageAnalyzer.filteredShows(
            in: storageUsageReport,
            searchText: storageUsageSearchText,
            sortOrder: storageUsagePreferences.sortOrder
        )
    }

    public var visibleStorageUsageReclaimableTracks: [LibraryStorageTrackEntry] {
        LibraryStorageAnalyzer.filteredReclaimableTracks(
            in: storageUsageReport,
            searchText: storageUsageSearchText
        )
    }

    public var visibleStorageUsageLargestTracks: [LibraryStorageTrackEntry] {
        LibraryStorageAnalyzer.filteredLargestTracks(
            in: storageUsageReport,
            searchText: storageUsageSearchText,
            largeOnly: storageUsageLargeOnly
        )
    }

    public var canRemoveAllReclaimablePlayedTracks: Bool {
        !storageUsageReport.reclaimableTrackIDs.isEmpty
    }

    public func presentStorageUsage(now: Date = Date()) {
        storageUsageErrorText = nil
        storageUsageStatusText = nil
        storageUsageReport = LibraryStorageAnalyzer.scan(
            inputs: storageUsageTrackInputs,
            preferences: storageUsagePreferences,
            now: now
        )
        isStorageUsagePresented = true
        touch()
    }

    public func closeStorageUsage() {
        isStorageUsagePresented = false
    }

    @discardableResult
    public func scanStorageUsage(now: Date = Date()) -> LibraryStorageReport {
        let report = LibraryStorageAnalyzer.scan(
            inputs: storageUsageTrackInputs,
            preferences: storageUsagePreferences,
            now: now
        )
        storageUsageReport = report
        storageUsageErrorText = nil
        storageUsageStatusText = "Scanned \(report.totalTracks) episode\(report.totalTracks == 1 ? "" : "s") (\(LibraryStorageAnalyzer.formatBytes(report.totalBytes)))"
        touch()
        return report
    }

    public func setStorageBudgetPreset(_ preset: LibraryStorageBudgetPreset) {
        guard storageUsagePreferences.budgetPreset != preset else { return }
        storageUsagePreferences.budgetPreset = preset
        storageUsageErrorText = nil
        storageUsageStatusText = "Storage budget set to \(preset.title)"
        persistStorageUsagePreferences()
        refreshStorageUsageReport()
        touch()
    }

    @discardableResult
    public func setStorageLargeEpisodeThresholdMB(_ megabytes: Int) -> Bool {
        guard megabytes >= LibraryStorageAnalyzer.minimumLargeEpisodeThresholdMB,
              megabytes <= LibraryStorageAnalyzer.maximumLargeEpisodeThresholdMB else {
            storageUsageStatusText = nil
            storageUsageErrorText = "Large episode threshold must be between \(LibraryStorageAnalyzer.minimumLargeEpisodeThresholdMB) and \(LibraryStorageAnalyzer.maximumLargeEpisodeThresholdMB) MB"
            touch()
            return false
        }
        guard storageUsagePreferences.largeEpisodeThresholdMB != megabytes else { return true }
        storageUsagePreferences.largeEpisodeThresholdMB = megabytes
        storageUsageErrorText = nil
        storageUsageStatusText = "Large episode threshold set to \(megabytes) MB"
        persistStorageUsagePreferences()
        refreshStorageUsageReport()
        touch()
        return true
    }

    public func setStorageKeepPinnedEpisodes(_ keep: Bool) {
        guard storageUsagePreferences.keepPinnedEpisodes != keep else { return }
        storageUsagePreferences.keepPinnedEpisodes = keep
        storageUsageErrorText = nil
        storageUsageStatusText = keep ? "Pinned episodes are protected from cleanup" : "Pinned played episodes can be cleaned up"
        persistStorageUsagePreferences()
        refreshStorageUsageReport()
        touch()
    }

    public func setStorageKeepBookmarkedEpisodes(_ keep: Bool) {
        guard storageUsagePreferences.keepBookmarkedEpisodes != keep else { return }
        storageUsagePreferences.keepBookmarkedEpisodes = keep
        storageUsageErrorText = nil
        storageUsageStatusText = keep ? "Bookmarked episodes are protected from cleanup" : "Bookmarked played episodes can be cleaned up"
        persistStorageUsagePreferences()
        refreshStorageUsageReport()
        touch()
    }

    public func setStorageSortOrder(_ sortOrder: LibraryStorageSortOrder) {
        guard storageUsagePreferences.sortOrder != sortOrder else { return }
        storageUsagePreferences.sortOrder = sortOrder
        storageUsageErrorText = nil
        storageUsageStatusText = "Sorted shows by \(sortOrder.title)"
        persistStorageUsagePreferences()
        refreshStorageUsageReport()
        touch()
    }

    @discardableResult
    public func removeReclaimablePlayedTracks(forShowKey showKey: String) -> Int {
        refreshStorageUsageReport()
        guard let show = storageUsageReport.shows.first(where: { $0.showKey == showKey }),
              !show.reclaimableTrackIDs.isEmpty else {
            storageUsageStatusText = nil
            storageUsageErrorText = "No reclaimable played episodes in that show"
            touch()
            return 0
        }
        let targetBytes = show.reclaimableBytes
        let removedCount = removeTrackIDsSafely(show.reclaimableTrackIDs)
        refreshStorageUsageReport()
        if removedCount > 0 {
            storageUsageErrorText = nil
            storageUsageStatusText = "Removed \(removedCount) played episode\(removedCount == 1 ? "" : "s") from \(show.showName) (\(LibraryStorageAnalyzer.formatBytes(targetBytes)))"
        } else {
            storageUsageStatusText = nil
            storageUsageErrorText = "Could not remove played episodes from \(show.showName)"
        }
        touch()
        return removedCount
    }

    @discardableResult
    public func removeAllReclaimablePlayedTracks() -> Int {
        refreshStorageUsageReport()
        let ids = storageUsageReport.reclaimableTrackIDs
        guard !ids.isEmpty else {
            storageUsageStatusText = nil
            storageUsageErrorText = "No reclaimable played episodes to remove"
            touch()
            return 0
        }
        let targetBytes = storageUsageReport.reclaimableBytes
        let removedCount = removeTrackIDsSafely(ids)
        refreshStorageUsageReport()
        if removedCount > 0 {
            storageUsageErrorText = nil
            storageUsageStatusText = "Removed \(removedCount) played episode\(removedCount == 1 ? "" : "s") (\(LibraryStorageAnalyzer.formatBytes(targetBytes)))"
        } else {
            storageUsageStatusText = nil
            storageUsageErrorText = "Could not remove played episodes"
        }
        touch()
        return removedCount
    }

    @discardableResult
    public func removeStorageTrack(trackID: UUID) -> Bool {
        if currentTrack?.id == trackID {
            storageUsageStatusText = nil
            storageUsageErrorText = "Cannot remove the currently playing episode"
            touch()
            return false
        }
        guard let entry = storageUsageReport.tracks.first(where: { $0.trackID == trackID }) else {
            storageUsageStatusText = nil
            storageUsageErrorText = "Episode not found in storage report"
            touch()
            return false
        }
        guard removeFromLibrary(trackID: trackID) else {
            storageUsageStatusText = nil
            storageUsageErrorText = "Could not remove \(entry.title)"
            touch()
            return false
        }
        refreshStorageUsageReport()
        storageUsageErrorText = nil
        storageUsageStatusText = "Removed \(entry.title) (\(LibraryStorageAnalyzer.formatBytes(entry.fileSizeBytes)))"
        touch()
        return true
    }

    @discardableResult
    public func revealStorageTrackInFinder(trackID: UUID) -> Bool {
        guard let track = library.first(where: { $0.id == trackID }),
              track.url.isFileURL,
              FileManager.default.fileExists(atPath: track.url.path) else {
            storageUsageStatusText = nil
            storageUsageErrorText = "File does not exist on disk"
            touch()
            return false
        }
        NSWorkspace.shared.activateFileViewerSelecting([track.url])
        storageUsageErrorText = nil
        storageUsageStatusText = "Revealed \(displayTitle(for: track)) in Finder"
        touch()
        return true
    }

    @discardableResult
    public func copyStorageUsageMarkdown() -> String {
        let markdown = LibraryStorageAnalyzer.exportMarkdown(report: storageUsageReport)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown, forType: .string)
        storageUsageErrorText = nil
        storageUsageStatusText = "Copied storage report to clipboard"
        touch()
        return markdown
    }

    private func removeTrackIDsSafely(_ trackIDs: [UUID]) -> Int {
        let playingID = currentTrack?.id
        var removed = 0
        for id in trackIDs {
            if id == playingID {
                continue
            }
            if removeFromLibrary(trackID: id) {
                removed += 1
            }
        }
        return removed
    }

    private func refreshStorageUsageReport() {
        storageUsageReport = LibraryStorageAnalyzer.scan(
            inputs: storageUsageTrackInputs,
            preferences: storageUsagePreferences
        )
    }

    func persistStorageUsagePreferences() {
        guard libraryStore?.corruptionBackupURL == nil else { return }
        libraryStore?.saveStorageUsagePreferences(storageUsagePreferences)
    }
}
