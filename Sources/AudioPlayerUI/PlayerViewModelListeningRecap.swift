import AppKit
import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    var listeningRecapTrackInputs: [ListeningRecapTrackInput] {
        let tracksByID = Dictionary(uniqueKeysWithValues: library.map { ($0.id, $0) })
        let ratingsByID = TrackRatingLog.starsByTrack(trackRatings)
        var inputs: [ListeningRecapTrackInput] = []
        for entry in listeningHistory {
            guard let track = tracksByID[entry.trackID] else { continue }
            let bookmarkCount = bookmarkStore.bookmarks(for: track.id).count
            inputs.append(ListeningRecapTrackInput(
                trackID: track.id,
                title: displayTitle(for: track),
                showKey: ShowIdentity.key(for: track),
                showName: ShowIdentity.name(for: track),
                duration: track.duration,
                playCount: entry.playCount,
                lastPlayedAt: entry.lastPlayedAt,
                status: listeningStatus(for: track.id),
                rating: ratingsByID[track.id],
                bookmarkCount: bookmarkCount
            ))
        }
        return inputs
    }

    public func listeningRecapReport(now: Date = Date()) -> ListeningRecapReport {
        ListeningRecapBuilder.build(
            inputs: listeningRecapTrackInputs,
            preferences: listeningRecapPreferences,
            now: now,
            calendar: statisticsCalendar
        )
    }

    public var currentListeningRecapReport: ListeningRecapReport {
        listeningRecapReport()
    }

    public var listeningRecapSummaryText: String {
        ListeningRecapBuilder.summaryText(report: currentListeningRecapReport)
    }

    public var listeningRecapExportMarkdown: String {
        ListeningRecapBuilder.exportMarkdown(
            report: currentListeningRecapReport,
            includeHighlights: listeningRecapPreferences.includeHighlightsInExport
        )
    }

    public func presentListeningRecap() {
        listeningRecapErrorText = nil
        listeningRecapStatusText = nil
        isListeningRecapPresented = true
    }

    public func closeListeningRecap() {
        isListeningRecapPresented = false
    }

    public func setListeningRecapPeriod(_ period: ListeningRecapPeriod) {
        guard listeningRecapPreferences.period != period else { return }
        listeningRecapPreferences.period = period
        listeningRecapErrorText = nil
        listeningRecapStatusText = "Showing recap for \(period.title)"
        persistListeningRecapPreferences()
        touch()
    }

    @discardableResult
    public func setListeningRecapTopShowLimit(_ limit: Int) -> Bool {
        guard limit >= ListeningRecapBuilder.minimumTopShowLimit,
              limit <= ListeningRecapBuilder.maximumTopShowLimit else {
            listeningRecapStatusText = nil
            listeningRecapErrorText = "Top show limit must be between \(ListeningRecapBuilder.minimumTopShowLimit) and \(ListeningRecapBuilder.maximumTopShowLimit)"
            touch()
            return false
        }
        guard listeningRecapPreferences.topShowLimit != limit else { return true }
        listeningRecapPreferences.topShowLimit = limit
        listeningRecapErrorText = nil
        listeningRecapStatusText = "Showing top \(limit) shows"
        persistListeningRecapPreferences()
        touch()
        return true
    }

    public func setListeningRecapIncludeHighlightsInExport(_ include: Bool) {
        guard listeningRecapPreferences.includeHighlightsInExport != include else { return }
        listeningRecapPreferences.includeHighlightsInExport = include
        listeningRecapErrorText = nil
        listeningRecapStatusText = include ? "Highlights included in recap export" : "Highlights omitted from recap export"
        persistListeningRecapPreferences()
        touch()
    }

    @discardableResult
    public func copyListeningRecapMarkdown(now: Date = Date()) -> String {
        let report = listeningRecapReport(now: now)
        let markdown = ListeningRecapBuilder.exportMarkdown(
            report: report,
            includeHighlights: listeningRecapPreferences.includeHighlightsInExport
        )
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown, forType: .string)
        listeningRecapErrorText = nil
        listeningRecapStatusText = "Copied \(report.period.title) recap to clipboard"
        touch()
        return markdown
    }

    @discardableResult
    public func playListeningRecapHighlight(trackID: UUID) -> Bool {
        guard playFromLibrary(trackID: trackID) else {
            listeningRecapStatusText = nil
            listeningRecapErrorText = "Could not play that episode"
            touch()
            return false
        }
        listeningRecapErrorText = nil
        if let track = currentTrack {
            listeningRecapStatusText = "Playing \(displayTitle(for: track))"
        }
        touch()
        return true
    }

    func persistListeningRecapPreferences() {
        guard libraryStore?.corruptionBackupURL == nil else { return }
        libraryStore?.saveListeningRecapPreferences(listeningRecapPreferences)
    }
}
