import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var isKeepAwakeEnabled: Bool {
        keepAwakeSettings.mode != .off
    }

    public var isKeepAwakeHolding: Bool {
        keepAwakeActivityToken != nil
    }

    public var keepAwakeButtonTitle: String {
        if isKeepAwakeHolding { return "Keep Awake: On" }
        return isKeepAwakeEnabled ? "Keep Awake: \(keepAwakeSettings.mode.title)" : "Keep Awake"
    }

    public var keepAwakeSummaryText: String {
        keepAwakeSettings.summary
    }

    public var keepAwakeStatusSummaryText: String {
        KeepAwakePlanner.statusText(
            isHolding: isKeepAwakeHolding,
            settings: keepAwakeSettings,
            graceRemaining: keepAwakeGraceRemainingSeconds
        )
    }

    public var keepAwakeWantsAwakeNow: Bool {
        KeepAwakePlanner.wantsAwake(
            settings: keepAwakeSettings,
            isPlaying: isPlaying,
            hasLoadedTrack: currentTrack != nil,
            currentKind: currentTrack?.kind
        )
    }

    public func keepAwakeGraceLabel(_ seconds: Double) -> String {
        seconds <= 0 ? "No grace" : KeepAwakePlanner.graceText(seconds)
    }

    public func presentKeepAwake() {
        isKeepAwakePresented = true
    }

    public func closeKeepAwake() {
        isKeepAwakePresented = false
    }

    @discardableResult
    public func setKeepAwakeMode(_ mode: KeepAwakeMode) -> Bool {
        guard keepAwakeSettings.mode != mode else { return false }
        keepAwakeSettings.mode = mode
        keepAwakeReleasedUntilIdle = false
        keepAwakeErrorText = nil
        switch mode {
        case .off:
            keepAwakeStatusText = "The Mac can sleep normally"
        case .whilePlaying:
            keepAwakeStatusText = "The Mac stays awake while audio is playing"
        case .whileTrackLoaded:
            keepAwakeStatusText = "The Mac stays awake while a track is loaded"
        }
        persistKeepAwakeSettings()
        refreshKeepAwake(elapsed: 0)
        touch()
        return true
    }

    @discardableResult
    public func setKeepAwakeTarget(_ target: KeepAwakeTarget) -> Bool {
        guard keepAwakeSettings.target != target else { return false }
        keepAwakeSettings.target = target
        keepAwakeErrorText = nil
        keepAwakeStatusText = "Keeping the \(target.title.lowercased()) awake"
        if let token = keepAwakeActivityToken {
            keepAwakeActivityManager?.endKeepingAwake(token)
            keepAwakeActivityToken = nil
            keepAwakeHeldTarget = nil
        }
        persistKeepAwakeSettings()
        refreshKeepAwake(elapsed: 0)
        touch()
        return true
    }

    @discardableResult
    public func setKeepAwakeGraceSeconds(_ seconds: Double) -> Bool {
        guard seconds.isFinite, seconds >= 0, seconds <= KeepAwakeSettings.maximumGraceSeconds else {
            keepAwakeErrorText = "Choose a grace period from 0 to 600 seconds"
            return false
        }
        let clamped = KeepAwakeSettings.clampedGrace(seconds)
        guard abs(clamped - keepAwakeSettings.graceSeconds) >= 0.001 else { return false }
        keepAwakeSettings.graceSeconds = clamped
        keepAwakeErrorText = nil
        keepAwakeStatusText = clamped == 0 ? "Awake hold ends as soon as playback stops" : "Awake hold continues \(KeepAwakePlanner.graceText(clamped)) after playback stops"
        persistKeepAwakeSettings()
        refreshKeepAwake(elapsed: 0)
        touch()
        return true
    }

    @discardableResult
    public func setKeepAwakePodcastsOnly(_ podcastsOnly: Bool) -> Bool {
        guard keepAwakeSettings.podcastsOnly != podcastsOnly else { return false }
        keepAwakeSettings.podcastsOnly = podcastsOnly
        keepAwakeStatusText = podcastsOnly ? "Only podcasts keep the Mac awake" : "Any track can keep the Mac awake"
        persistKeepAwakeSettings()
        refreshKeepAwake(elapsed: 0)
        touch()
        return true
    }

    @discardableResult
    public func releaseKeepAwakeNow() -> Bool {
        guard isKeepAwakeHolding else { return false }
        endKeepAwakeActivity()
        keepAwakeGraceRemainingSeconds = nil
        keepAwakeReleasedUntilIdle = true
        keepAwakeStatusText = "Released the awake hold until playback stops"
        touch()
        return true
    }

    @discardableResult
    public func resetKeepAwakeSettings() -> Bool {
        guard keepAwakeSettings.isCustomized || isKeepAwakeHolding || (keepAwakeStatusText != nil && keepAwakeStatusText != "Keep Awake settings reset to defaults") || keepAwakeErrorText != nil else { return false }
        keepAwakeSettings = .standard
        endKeepAwakeActivity()
        keepAwakeGraceRemainingSeconds = nil
        keepAwakeErrorText = nil
        keepAwakeStatusText = "Keep Awake settings reset to defaults"
        persistKeepAwakeSettings()
        touch()
        return true
    }

    public func dismissKeepAwakeRecoveryWarning() {
        keepAwakeRecoveryWarningText = nil
    }

    private func endKeepAwakeActivity() {
        guard let token = keepAwakeActivityToken else { return }
        keepAwakeActivityManager?.endKeepingAwake(token)
        keepAwakeActivityToken = nil
        keepAwakeHeldTarget = nil
    }

    private func beginKeepAwakeActivity() {
        guard keepAwakeActivityToken == nil, let manager = keepAwakeActivityManager else { return }
        let target = keepAwakeSettings.target
        guard let token = manager.beginKeepingAwake(
            display: target.keepsDisplayAwake,
            system: target.keepsSystemAwake,
            reason: "Keep Awake while listening"
        ) else {
            keepAwakeErrorText = "Could not keep the Mac awake"
            return
        }
        keepAwakeActivityToken = token
        keepAwakeHeldTarget = target
        keepAwakeErrorText = nil
    }

    func refreshKeepAwake(elapsed: TimeInterval) {
        guard keepAwakeActivityManager != nil else { return }
        if let held = keepAwakeHeldTarget, held != keepAwakeSettings.target {
            endKeepAwakeActivity()
        }
        if keepAwakeWantsAwakeNow {
            keepAwakeGraceRemainingSeconds = nil
            if !keepAwakeReleasedUntilIdle {
                beginKeepAwakeActivity()
            }
            return
        }
        keepAwakeReleasedUntilIdle = false
        guard isKeepAwakeHolding else {
            keepAwakeGraceRemainingSeconds = nil
            return
        }
        guard keepAwakeSettings.graceSeconds > 0, keepAwakeSettings.mode != .off else {
            endKeepAwakeActivity()
            keepAwakeGraceRemainingSeconds = nil
            return
        }
        let remaining = keepAwakeGraceRemainingSeconds ?? keepAwakeSettings.graceSeconds
        let step = elapsed.isFinite && elapsed > 0 ? elapsed : 0
        let next = remaining - step
        if next <= 0 {
            endKeepAwakeActivity()
            keepAwakeGraceRemainingSeconds = nil
        } else {
            keepAwakeGraceRemainingSeconds = next
        }
    }

    private func persistKeepAwakeSettings() {
        keepAwakeStore?.saveKeepAwakeSettings(keepAwakeSettings)
    }
}
