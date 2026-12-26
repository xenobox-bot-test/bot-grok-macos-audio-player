import AppKit
import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    var showCadenceTrackInputs: [ShowCadenceTrackInput] {
        let lastPlayedByTrack = Dictionary(
            listeningHistory.map { ($0.trackID, $0.lastPlayedAt) },
            uniquingKeysWith: { lhs, rhs in max(lhs, rhs) }
        )
        return library.enumerated().map { index, track in
            let releaseDate = cadenceReleaseDate(for: track)
            return ShowCadenceTrackInput(
                trackID: track.id,
                title: displayTitle(for: track),
                showKey: ShowIdentity.key(for: track) ?? "__ungrouped__",
                showName: ShowIdentity.name(for: track) ?? "Single Episodes",
                duration: track.duration,
                playbackRate: Double(playbackRateWhenPlayed(track).value),
                status: listeningStatus(for: track.id),
                releaseDate: releaseDate,
                lastPlayedAt: lastPlayedByTrack[track.id],
                libraryOrderIndex: index,
                isHidden: isTrackHidden(track.id)
            )
        }
    }

    public var showCadenceButtonTitle: String {
        if showCadenceReport.growingShowCount > 0 {
            return "Cadence (\(showCadenceReport.growingShowCount))"
        }
        return "Cadence"
    }

    public var showCadenceSummaryText: String {
        ShowCadenceAnalyzer.summaryText(report: showCadenceReport)
    }

    public var visibleShowCadenceEntries: [ShowCadenceEntry] {
        ShowCadenceAnalyzer.filteredEntries(
            in: showCadenceReport,
            filter: showCadenceFilter,
            searchText: showCadenceSearchText,
            sortOrder: showCadencePreferences.sortOrder
        )
    }

    public func presentShowCadence(now: Date = Date()) {
        showCadenceErrorText = nil
        showCadenceStatusText = nil
        showCadenceReport = ShowCadenceAnalyzer.analyze(
            inputs: showCadenceTrackInputs,
            preferences: showCadencePreferences,
            now: now
        )
        isShowCadencePresented = true
        touch()
    }

    public func closeShowCadence() {
        isShowCadencePresented = false
    }

    @discardableResult
    public func refreshShowCadenceReport(now: Date = Date()) -> ShowCadenceReport {
        let report = ShowCadenceAnalyzer.analyze(
            inputs: showCadenceTrackInputs,
            preferences: showCadencePreferences,
            now: now
        )
        showCadenceReport = report
        touch()
        return report
    }

    public func setShowCadenceLookbackWeeks(_ weeks: Int, now: Date = Date()) {
        showCadencePreferences.lookbackWeeks = ShowCadenceAnalyzer.clampedLookbackWeeks(weeks)
        persistShowCadencePreferences()
        showCadenceErrorText = nil
        showCadenceStatusText = "Lookback window set to \(showCadencePreferences.lookbackWeeks) week\(showCadencePreferences.lookbackWeeks == 1 ? "" : "s")"
        showCadenceReport = ShowCadenceAnalyzer.analyze(
            inputs: showCadenceTrackInputs,
            preferences: showCadencePreferences,
            now: now
        )
        touch()
    }

    public func setShowCadenceSortOrder(_ order: ShowCadenceSortOrder, now: Date = Date()) {
        showCadencePreferences.sortOrder = order
        persistShowCadencePreferences()
        showCadenceErrorText = nil
        showCadenceReport = ShowCadenceAnalyzer.analyze(
            inputs: showCadenceTrackInputs,
            preferences: showCadencePreferences,
            now: now
        )
        touch()
    }

    public func setShowCadenceOverride(
        showKey: String,
        showName: String,
        cadence: ShowReleaseCadence?,
        isOnHiatus: Bool,
        now: Date = Date()
    ) {
        let trimmed = showKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            showCadenceStatusText = nil
            showCadenceErrorText = "Show key cannot be empty"
            touch()
            return
        }
        let override = ShowCadenceOverride(
            showKey: trimmed,
            showName: showName,
            cadenceOverride: cadence,
            isOnHiatus: isOnHiatus
        )
        showCadencePreferences = ShowCadenceAnalyzer.upsertOverride(override, in: showCadencePreferences)
        persistShowCadencePreferences()
        showCadenceErrorText = nil
        showCadenceStatusText = isOnHiatus
            ? "Marked \(override.showName) on hiatus"
            : "Saved cadence override for \(override.showName)"
        showCadenceReport = ShowCadenceAnalyzer.analyze(
            inputs: showCadenceTrackInputs,
            preferences: showCadencePreferences,
            now: now
        )
        touch()
    }

    public func clearShowCadenceOverride(showKey: String, now: Date = Date()) {
        showCadencePreferences = ShowCadenceAnalyzer.removeOverride(showKey: showKey, in: showCadencePreferences)
        persistShowCadencePreferences()
        showCadenceErrorText = nil
        showCadenceStatusText = "Reset show to auto-detected cadence"
        showCadenceReport = ShowCadenceAnalyzer.analyze(
            inputs: showCadenceTrackInputs,
            preferences: showCadencePreferences,
            now: now
        )
        touch()
    }

    @discardableResult
    public func queueOldestUnplayedFromCadenceShow(showKey: String) -> Bool {
        guard let entry = showCadenceReport.entries.first(where: { $0.showKey == showKey }),
              let trackID = entry.oldestUnplayedTrackID else {
            showCadenceStatusText = nil
            showCadenceErrorText = "No unplayed episodes left for this show"
            touch()
            return false
        }
        guard enqueueFromLibrary(trackID: trackID) else {
            showCadenceStatusText = nil
            showCadenceErrorText = "Oldest unplayed episode is already in the queue"
            touch()
            return false
        }
        showCadenceErrorText = nil
        showCadenceStatusText = "Queued oldest unplayed episode from \(entry.showName)"
        touch()
        return true
    }

    @discardableResult
    public func playOldestUnplayedFromCadenceShow(showKey: String) -> Bool {
        guard let entry = showCadenceReport.entries.first(where: { $0.showKey == showKey }),
              let trackID = entry.oldestUnplayedTrackID else {
            showCadenceStatusText = nil
            showCadenceErrorText = "No unplayed episodes left for this show"
            touch()
            return false
        }
        guard playFromLibrary(trackID: trackID) else {
            showCadenceStatusText = nil
            showCadenceErrorText = "Could not start playback for \(entry.showName)"
            touch()
            return false
        }
        showCadenceErrorText = nil
        showCadenceStatusText = "Playing oldest unplayed episode from \(entry.showName)"
        touch()
        return true
    }

    @discardableResult
    public func copyShowCadenceMarkdown() -> String {
        let markdown = ShowCadenceAnalyzer.exportMarkdown(
            report: showCadenceReport,
            preferences: showCadencePreferences
        )
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown, forType: .string)
        showCadenceErrorText = nil
        showCadenceStatusText = "Copied cadence forecast to clipboard"
        touch()
        return markdown
    }

    private func cadenceReleaseDate(for track: AudioTrack) -> Date? {
        guard track.url.isFileURL else { return nil }
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: track.url.path) else {
            return nil
        }
        return (attrs[.modificationDate] as? Date) ?? (attrs[.creationDate] as? Date)
    }

    func persistShowCadencePreferences() {
        guard libraryStore?.corruptionBackupURL == nil else { return }
        libraryStore?.saveShowCadencePreferences(showCadencePreferences)
    }
}
