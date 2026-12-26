import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    public var displayedWaveform: WaveformOverview? {
        guard showsWaveformOverview, let currentTrack, currentWaveformTrackID == currentTrack.id else { return nil }
        return currentWaveform
    }

    public var waveformDuration: TimeInterval {
        if duration > 0 {
            return duration
        }
        if let displayedWaveform, displayedWaveform.duration > 0 {
            return displayedWaveform.duration
        }
        return duration
    }

    public var waveformVisibleRange: WaveformVisibleRange {
        WaveformLayout.visibleRange(duration: waveformDuration, playhead: currentTime, zoom: waveformZoom)
    }

    public var displayedWaveformPeaks: [Float] {
        guard let displayedWaveform else { return [] }
        return displayedWaveform.resampledPeaks(in: waveformVisibleRange, count: 180)
    }

    public var waveformPlayheadFraction: Double? {
        WaveformLayout.fraction(of: currentTime, in: waveformVisibleRange)
    }

    public var waveformMarkers: [WaveformMarker] {
        guard showsWaveformMarkers, displayedWaveform != nil else { return [] }
        let chapters = currentTrackChapters.map { (title: $0.title, time: $0.startTime, id: $0.id) }
        let bookmarks = currentTrackBookmarks.map { (title: $0.title, time: $0.time, id: $0.id) }
        return WaveformLayout.markers(chapters: chapters, bookmarks: bookmarks, in: waveformVisibleRange)
    }

    public func waveformMarkerFraction(_ marker: WaveformMarker) -> Double? {
        WaveformLayout.fraction(of: marker.time, in: waveformVisibleRange)
    }

    public var waveformVisibilityButtonTitle: String {
        showsWaveformOverview ? "Hide Waveform" : "Show Waveform"
    }

    public var waveformMarkerButtonTitle: String {
        showsWaveformMarkers ? "Hide Markers" : "Show Markers"
    }

    public var waveformZoomChoices: [WaveformZoom] {
        WaveformZoom.allCases
    }

    public func isWaveformZoomSelected(_ zoom: WaveformZoom) -> Bool {
        waveformZoom == zoom
    }

    public var waveformStatusText: String {
        guard showsWaveformOverview else { return "Waveform is hidden" }
        guard let track = currentTrack else { return "Play a track to see its waveform" }
        if isWaveformLoading { return "Reading waveform…" }
        if let waveformErrorText { return waveformErrorText }
        guard displayedWaveform != nil else { return "Waveform is not ready yet" }
        if displayedWaveform?.isSilent == true {
            return "\(displayTitle(for: track)) is silent across the waveform"
        }
        let range = waveformVisibleRange
        if waveformZoom == .entireTrack || range.duration >= waveformDuration {
            return "Waveform of \(displayTitle(for: track))"
        }
        return "Waveform of \(displayTitle(for: track)) from \(TimeFormatting.clock(range.start)) to \(TimeFormatting.clock(range.end))"
    }

    public var waveformHoverTimeText: String? {
        guard let waveformHoverFraction, displayedWaveform != nil else { return nil }
        let time = WaveformLayout.time(atFraction: waveformHoverFraction, in: waveformVisibleRange)
        return TimeFormatting.clock(time)
    }

    public var canSeekOnWaveform: Bool {
        displayedWaveform != nil && duration > 0
    }

    public func setShowsWaveformOverview(_ shows: Bool) {
        guard shows != showsWaveformOverview else { return }
        showsWaveformOverview = shows
        if !shows {
            waveformHoverFraction = nil
            waveformSeekStatus = nil
        }
        persistWaveformPreferences()
    }

    public func toggleShowsWaveformOverview() {
        setShowsWaveformOverview(!showsWaveformOverview)
    }

    public func setShowsWaveformMarkers(_ shows: Bool) {
        guard shows != showsWaveformMarkers else { return }
        showsWaveformMarkers = shows
        persistWaveformPreferences()
    }

    public func toggleShowsWaveformMarkers() {
        setShowsWaveformMarkers(!showsWaveformMarkers)
    }

    public func setWaveformZoom(_ zoom: WaveformZoom) {
        guard zoom != waveformZoom else { return }
        waveformZoom = zoom
        persistWaveformPreferences()
    }

    public func setWaveformHoverFraction(_ fraction: Double?) {
        guard let fraction, fraction.isFinite, displayedWaveform != nil else {
            waveformHoverFraction = nil
            return
        }
        waveformHoverFraction = min(max(fraction, 0), 1)
    }

    public func refreshCurrentTrackWaveform() async {
        waveformLoadGeneration += 1
        let generation = waveformLoadGeneration
        guard showsWaveformOverview, let track = currentTrack else {
            currentWaveform = nil
            currentWaveformTrackID = nil
            isWaveformLoading = false
            waveformErrorText = nil
            waveformHoverFraction = nil
            return
        }
        if currentWaveformTrackID != track.id {
            currentWaveform = nil
            currentWaveformTrackID = nil
            waveformErrorText = nil
            waveformSeekStatus = nil
            waveformHoverFraction = nil
        }
        let key = track.url.standardizedFileURL.path
        if let cached = waveformCache[key] {
            currentWaveform = cached
            currentWaveformTrackID = track.id
            isWaveformLoading = false
            waveformErrorText = nil
            return
        }
        isWaveformLoading = true
        waveformErrorText = nil
        do {
            let overview = try await waveformReader.overview(for: track.url)
            guard generation == waveformLoadGeneration else { return }
            waveformCache[key] = overview
            isWaveformLoading = false
            guard currentTrack?.id == track.id else { return }
            currentWaveform = overview
            currentWaveformTrackID = track.id
        } catch {
            guard generation == waveformLoadGeneration else { return }
            isWaveformLoading = false
            guard currentTrack?.id == track.id else { return }
            currentWaveform = nil
            currentWaveformTrackID = track.id
            waveformErrorText = Self.waveformFailureText(for: error)
        }
    }

    @discardableResult
    public func seekWaveform(toFraction fraction: Double) -> Bool {
        guard canSeekOnWaveform, fraction.isFinite else { return false }
        let time = WaveformLayout.time(atFraction: fraction, in: waveformVisibleRange)
        let bounded = duration > 0 ? min(time, duration) : time
        guard seek(to: bounded) else {
            waveformSeekStatus = "Could not jump on the waveform"
            return false
        }
        waveformSeekStatus = "Jumped to \(TimeFormatting.clock(bounded)) on the waveform"
        return true
    }

    public func clearWaveformSeekStatus() {
        waveformSeekStatus = nil
    }

    public func reloadCurrentTrackWaveform() async {
        if let track = currentTrack {
            waveformCache.removeValue(forKey: track.url.standardizedFileURL.path)
        }
        await refreshCurrentTrackWaveform()
    }

    private func persistWaveformPreferences() {
        waveformPreferencesStore?.saveWaveformPreferences(
            WaveformPreferences(
                showsWaveform: showsWaveformOverview,
                zoom: waveformZoom,
                showsMarkers: showsWaveformMarkers
            )
        )
    }

    private static func waveformFailureText(for error: Error) -> String {
        switch error as? WaveformError {
        case .missingFile:
            return "The audio file is missing, so its waveform cannot be drawn"
        case .emptyAudio:
            return "This track has no audio to draw as a waveform"
        case .unreadableFile, .none:
            return "Could not read the waveform for this track"
        }
    }
}
