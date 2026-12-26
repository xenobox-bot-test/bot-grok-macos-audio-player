import AppKit
import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    var seriesTrackInputs: [SeriesTrackInput] {
        library.map { track in
            SeriesTrackInput(
                trackID: track.id,
                title: displayTitle(for: track),
                showKey: ShowIdentity.key(for: track) ?? "__ungrouped__",
                showName: ShowIdentity.name(for: track) ?? "Single Episodes",
                duration: track.duration,
                playbackRate: playbackRateWhenPlayed(track).value,
                status: listeningStatus(for: track.id),
                isHidden: isTrackHidden(track.id)
            )
        }
    }

    public var seriesTrackerButtonTitle: String {
        let activeCount = allSeriesSummaries.filter { $0.status == .inProgress }.count
        if activeCount > 0 {
            return "Series (\(activeCount))"
        }
        return "Series"
    }

    public var allSeriesSummaries: [SeriesProgressSummary] {
        EpisodeSeriesAnalyzer.summaries(
            preferences: seriesTrackerPreferences,
            inputs: seriesTrackInputs,
            searchText: ""
        )
    }

    public var visibleSeriesSummaries: [SeriesProgressSummary] {
        EpisodeSeriesAnalyzer.summaries(
            preferences: seriesTrackerPreferences,
            inputs: seriesTrackInputs,
            searchText: seriesTrackerSearchText
        )
    }

    public func presentSeriesTracker() {
        seriesTrackerErrorText = nil
        seriesTrackerStatusText = nil
        seriesAutoSuggestions = EpisodeSeriesAnalyzer.detectMultiPartSuggestions(
            inputs: seriesTrackInputs,
            existingArcs: seriesTrackerPreferences.arcs
        )
        isSeriesTrackerPresented = true
        touch()
    }

    public func closeSeriesTracker() {
        isSeriesTrackerPresented = false
    }

    @discardableResult
    public func scanForMultiPartSeriesSuggestions() -> [SeriesAutoSuggestion] {
        let found = EpisodeSeriesAnalyzer.detectMultiPartSuggestions(
            inputs: seriesTrackInputs,
            existingArcs: seriesTrackerPreferences.arcs
        )
        seriesAutoSuggestions = found
        seriesTrackerErrorText = nil
        seriesTrackerStatusText = found.isEmpty
            ? "No new multi-part series patterns detected in your library."
            : "Found \(found.count) multi-part series suggestion(s)."
        touch()
        return found
    }

    @discardableResult
    public func acceptSeriesSuggestion(_ suggestion: SeriesAutoSuggestion, now: Date = Date()) -> EpisodeSeriesArc? {
        let created = createSeriesArc(
            name: suggestion.suggestedName,
            note: "Auto-detected from \(suggestion.showName)",
            trackIDs: suggestion.trackIDs,
            now: now
        )
        if created != nil {
            seriesAutoSuggestions.removeAll { $0.id == suggestion.id }
            touch()
        }
        return created
    }

    @discardableResult
    public func createSeriesArc(
        name: String,
        note: String = "",
        trackIDs: [UUID],
        now: Date = Date()
    ) -> EpisodeSeriesArc? {
        switch EpisodeSeriesAnalyzer.createArc(
            name: name,
            note: note,
            trackIDs: trackIDs,
            existing: seriesTrackerPreferences.arcs,
            now: now
        ) {
        case .failure(let error):
            seriesTrackerStatusText = nil
            seriesTrackerErrorText = error.localizedDescription
            touch()
            return nil
        case .success(let arc):
            seriesTrackerPreferences.arcs.append(arc)
            persistSeriesTrackerPreferences()
            seriesTrackerErrorText = nil
            seriesTrackerStatusText = "Created series \(arc.name) with \(arc.trackIDs.count) episode(s)."
            touch()
            return arc
        }
    }

    @discardableResult
    public func addTrackToSeriesArc(trackID: UUID, arcID: UUID, now: Date = Date()) -> Bool {
        switch EpisodeSeriesAnalyzer.addTrack(trackID, to: arcID, in: seriesTrackerPreferences.arcs, now: now) {
        case .failure(let error):
            seriesTrackerStatusText = nil
            seriesTrackerErrorText = error.localizedDescription
            touch()
            return false
        case .success(let updated):
            seriesTrackerPreferences.arcs = updated
            persistSeriesTrackerPreferences()
            seriesTrackerErrorText = nil
            seriesTrackerStatusText = "Added episode to series."
            touch()
            return true
        }
    }

    @discardableResult
    public func removeTrackFromSeriesArc(trackID: UUID, arcID: UUID, now: Date = Date()) -> Bool {
        switch EpisodeSeriesAnalyzer.removeTrack(trackID, from: arcID, in: seriesTrackerPreferences.arcs, now: now) {
        case .failure(let error):
            seriesTrackerStatusText = nil
            seriesTrackerErrorText = error.localizedDescription
            touch()
            return false
        case .success(let updated):
            seriesTrackerPreferences.arcs = updated
            persistSeriesTrackerPreferences()
            seriesTrackerErrorText = nil
            seriesTrackerStatusText = "Removed episode from series."
            touch()
            return true
        }
    }

    @discardableResult
    public func moveSeriesTrack(arcID: UUID, from sourceIndex: Int, to destinationIndex: Int, now: Date = Date()) -> Bool {
        switch EpisodeSeriesAnalyzer.moveTrack(
            in: arcID,
            from: sourceIndex,
            to: destinationIndex,
            arcs: seriesTrackerPreferences.arcs,
            now: now
        ) {
        case .failure(let error):
            seriesTrackerStatusText = nil
            seriesTrackerErrorText = error.localizedDescription
            touch()
            return false
        case .success(let updated):
            seriesTrackerPreferences.arcs = updated
            persistSeriesTrackerPreferences()
            seriesTrackerErrorText = nil
            touch()
            return true
        }
    }

    public func toggleSeriesArcPinned(id: UUID) {
        guard let index = seriesTrackerPreferences.arcs.firstIndex(where: { $0.id == id }) else { return }
        seriesTrackerPreferences.arcs[index].isPinned.toggle()
        persistSeriesTrackerPreferences()
        touch()
    }

    public func deleteSeriesArc(id: UUID) {
        let before = seriesTrackerPreferences.arcs.count
        seriesTrackerPreferences.arcs.removeAll { $0.id == id }
        guard seriesTrackerPreferences.arcs.count != before else { return }
        persistSeriesTrackerPreferences()
        seriesTrackerErrorText = nil
        seriesTrackerStatusText = "Deleted episode series."
        touch()
    }

    public func setSeriesHideCompleted(_ hide: Bool) {
        seriesTrackerPreferences.hideCompletedArcs = hide
        persistSeriesTrackerPreferences()
        touch()
    }

    public func setSeriesSortOrder(_ order: SeriesSortOrder) {
        seriesTrackerPreferences.sortOrder = order
        persistSeriesTrackerPreferences()
        touch()
    }

    @discardableResult
    public func playNextEpisodeInSeries(arcID: UUID) -> Bool {
        guard let summary = allSeriesSummaries.first(where: { $0.arc.id == arcID }) else {
            seriesTrackerStatusText = nil
            seriesTrackerErrorText = SeriesTrackerError.arcNotFound.localizedDescription
            touch()
            return false
        }
        guard let nextID = summary.nextTrackID else {
            seriesTrackerStatusText = nil
            seriesTrackerErrorText = "All available episodes in \(summary.arc.name) are already played."
            touch()
            return false
        }
        guard playFromLibrary(trackID: nextID) else {
            seriesTrackerStatusText = nil
            seriesTrackerErrorText = "Could not start playback for the next episode."
            touch()
            return false
        }
        seriesTrackerErrorText = nil
        seriesTrackerStatusText = "Playing next episode in \(summary.arc.name)."
        touch()
        return true
    }

    @discardableResult
    public func queueRemainingEpisodesInSeries(arcID: UUID) -> Int {
        guard let summary = allSeriesSummaries.first(where: { $0.arc.id == arcID }) else {
            seriesTrackerStatusText = nil
            seriesTrackerErrorText = SeriesTrackerError.arcNotFound.localizedDescription
            touch()
            return 0
        }
        guard !summary.remainingTrackIDs.isEmpty else {
            seriesTrackerStatusText = nil
            seriesTrackerErrorText = "No remaining episodes left to queue in \(summary.arc.name)."
            touch()
            return 0
        }
        var queued = 0
        for trackID in summary.remainingTrackIDs {
            if enqueueFromLibrary(trackID: trackID) {
                queued += 1
            }
        }
        seriesTrackerErrorText = nil
        seriesTrackerStatusText = "Queued \(queued) remaining episode(s) from \(summary.arc.name)."
        touch()
        return queued
    }

    @discardableResult
    public func copySeriesTrackerMarkdown() -> String {
        let titleMap = Dictionary(uniqueKeysWithValues: library.map { ($0.id, displayTitle(for: $0)) })
        let markdown = EpisodeSeriesAnalyzer.exportMarkdown(
            summaries: visibleSeriesSummaries,
            trackTitles: titleMap
        )
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown, forType: .string)
        seriesTrackerErrorText = nil
        seriesTrackerStatusText = "Copied series tracker Markdown to clipboard."
        touch()
        return markdown
    }

    func persistSeriesTrackerPreferences() {
        guard libraryStore?.corruptionBackupURL == nil else { return }
        libraryStore?.saveSeriesTrackerPreferences(seriesTrackerPreferences)
    }
}
