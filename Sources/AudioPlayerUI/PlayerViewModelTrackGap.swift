import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var isTrackGapEnabled: Bool {
        trackGapSettings.isEnabled
    }

    public var isTrackGapHolding: Bool {
        trackGapRemainingSeconds != nil
    }

    public var trackGapButtonTitle: String {
        if let remaining = trackGapRemainingSeconds {
            return "Gap \(TrackGapPlanner.secondsText(remaining.rounded(.up)))"
        }
        return trackGapSettings.isEnabled ? "Track Gap On" : "Track Gap"
    }

    public var trackGapSummaryText: String {
        trackGapSettings.summary
    }

    public var trackGapSecondsText: String {
        TrackGapPlanner.secondsText(trackGapSettings.seconds)
    }

    public var trackGapCountdownText: String? {
        guard let remaining = trackGapRemainingSeconds, trackGapSettings.showsCountdown else { return nil }
        return TrackGapPlanner.countdownText(remaining: remaining)
    }

    public var trackGapPreviewText: String {
        guard trackGapSettings.isEnabled else { return "Tracks follow each other without a pause" }
        let repeated = trackGapSettings.appliesToRepeatedTrack ? ", including a repeated track" : ""
        return "Waits \(trackGapSecondsText) before the next track starts automatically\(repeated)"
    }

    public func presentTrackGap() {
        isTrackGapPresented = true
    }

    public func closeTrackGap() {
        isTrackGapPresented = false
    }

    @discardableResult
    public func setTrackGapEnabled(_ enabled: Bool) -> Bool {
        guard trackGapSettings.isEnabled != enabled else { return false }
        trackGapSettings.isEnabled = enabled
        trackGapErrorText = nil
        if !enabled {
            cancelTrackGapHold(status: nil)
        }
        trackGapStatusText = enabled ? "A pause is added before the next track" : "Tracks follow each other without a pause"
        persistTrackGapSettings()
        touch()
        return true
    }

    @discardableResult
    public func toggleTrackGap() -> Bool {
        setTrackGapEnabled(!trackGapSettings.isEnabled)
    }

    @discardableResult
    public func setTrackGapSeconds(_ seconds: Double) -> Bool {
        guard seconds.isFinite, seconds >= TrackGapSettings.minimumSeconds, seconds <= TrackGapSettings.maximumSeconds else {
            trackGapErrorText = "Choose a pause from 1 to 60 seconds"
            trackGapStatusText = nil
            return false
        }
        let clamped = TrackGapSettings.clampedSeconds(seconds, fallback: trackGapSettings.seconds)
        guard abs(clamped - trackGapSettings.seconds) >= 0.001 else { return false }
        trackGapSettings.seconds = clamped
        trackGapErrorText = nil
        trackGapStatusText = "Pause between tracks set to \(TrackGapPlanner.secondsText(clamped))"
        persistTrackGapSettings()
        touch()
        return true
    }

    @discardableResult
    public func setTrackGapSeconds(text: String) -> Bool {
        guard let seconds = TrackGapSettings.parseSeconds(text) else {
            trackGapErrorText = "Enter a pause from 1 to 60 seconds"
            trackGapStatusText = nil
            return false
        }
        let changed = setTrackGapSeconds(seconds)
        if !changed, trackGapErrorText == nil {
            trackGapStatusText = "Pause between tracks is already \(TrackGapPlanner.secondsText(trackGapSettings.seconds))"
        }
        return changed
    }

    @discardableResult
    public func setTrackGapScope(_ scope: TrackGapScope) -> Bool {
        guard trackGapSettings.scope != scope else { return false }
        trackGapSettings.scope = scope
        trackGapStatusText = scope == .allTracks ? "The pause applies between all tracks" : "The pause applies when a podcast is involved"
        persistTrackGapSettings()
        touch()
        return true
    }

    @discardableResult
    public func setTrackGapAppliesToRepeatedTrack(_ applies: Bool) -> Bool {
        guard trackGapSettings.appliesToRepeatedTrack != applies else { return false }
        trackGapSettings.appliesToRepeatedTrack = applies
        trackGapStatusText = applies ? "A repeated track also waits before starting again" : "A repeated track starts again without waiting"
        persistTrackGapSettings()
        touch()
        return true
    }

    @discardableResult
    public func setTrackGapShowsCountdown(_ shows: Bool) -> Bool {
        guard trackGapSettings.showsCountdown != shows else { return false }
        trackGapSettings.showsCountdown = shows
        trackGapStatusText = shows ? "The countdown is shown while waiting" : "The countdown is hidden while waiting"
        persistTrackGapSettings()
        touch()
        return true
    }

    @discardableResult
    public func startNextTrackNow() -> Bool {
        guard trackGapRemainingSeconds != nil else { return false }
        trackGapRemainingSeconds = nil
        trackGapHeldTrackID = nil
        controller.play()
        trackGapStatusText = controller.isPlaying ? "Started the next track now" : "Could not start the next track"
        touch()
        return controller.isPlaying
    }

    @discardableResult
    public func resetTrackGapSettings() -> Bool {
        guard trackGapSettings.isCustomized || trackGapRemainingSeconds != nil || trackGapStatusText != nil || trackGapErrorText != nil else { return false }
        trackGapSettings = .standard
        cancelTrackGapHold(status: nil)
        trackGapErrorText = nil
        trackGapStatusText = "Track Gap settings reset to defaults"
        persistTrackGapSettings()
        touch()
        return true
    }

    public func dismissTrackGapRecoveryWarning() {
        trackGapRecoveryWarningText = nil
    }

    private func cancelTrackGapHold(status: String?) {
        guard trackGapRemainingSeconds != nil else { return }
        trackGapRemainingSeconds = nil
        trackGapHeldTrackID = nil
        if let status {
            trackGapStatusText = status
        }
    }

    private func trackGapKind(of trackID: UUID?) -> MediaKind? {
        guard let trackID else { return nil }
        return (library + controller.queue).first { $0.id == trackID }?.kind
    }

    func holdNextTrackForGapIfNeeded() {
        let finishedCount = controller.finishedPlaybackCount
        guard finishedCount != observedTrackGapFinishedCount else { return }
        let stoppedBySleep = controller.sleepStoppedFinishCount != observedTrackGapSleepStopCount
        observedTrackGapFinishedCount = finishedCount
        observedTrackGapSleepStopCount = stoppedBySleepCountForTrackGap()
        guard let finishedID = controller.lastFinishedTrackID else { return }
        let currentID = controller.currentTrack?.id
        let continued = controller.isPlaying
        let repeated = continued && currentID == finishedID
        let decision = TrackGapPlanner.decision(
            settings: trackGapSettings,
            finishedKind: trackGapKind(of: finishedID) ?? .music,
            nextKind: continued ? trackGapKind(of: currentID) : nil,
            stoppedBySleep: stoppedBySleep,
            continuedAutomatically: continued,
            repeatedSameTrack: repeated
        )
        guard case .hold(let seconds) = decision else { return }
        controller.pause()
        guard !controller.isPlaying else { return }
        trackGapRemainingSeconds = seconds
        trackGapHeldTrackID = currentID
        trackGapHeldCount += 1
        trackGapStatusText = TrackGapPlanner.countdownText(remaining: seconds)
    }

    private func stoppedBySleepCountForTrackGap() -> Int {
        controller.sleepStoppedFinishCount
    }

    func advanceTrackGapHold(elapsed: TimeInterval) {
        guard let remaining = trackGapRemainingSeconds else { return }
        if controller.currentTrack?.id != trackGapHeldTrackID {
            cancelTrackGapHold(status: "Track gap cancelled because another track was selected")
            return
        }
        if controller.isPlaying {
            cancelTrackGapHold(status: "Track gap ended because playback started")
            return
        }
        guard controller.state == .paused else {
            cancelTrackGapHold(status: "Track gap cancelled")
            return
        }
        let next = TrackGapPlanner.advanced(remaining: remaining, by: elapsed)
        if next > 0 {
            trackGapRemainingSeconds = next
            return
        }
        trackGapRemainingSeconds = nil
        trackGapHeldTrackID = nil
        controller.play()
        trackGapStatusText = controller.isPlaying ? "Started the next track after the gap" : "Could not start the next track after the gap"
    }

    private func persistTrackGapSettings() {
        trackGapStore?.saveTrackGapSettings(trackGapSettings)
    }
}
