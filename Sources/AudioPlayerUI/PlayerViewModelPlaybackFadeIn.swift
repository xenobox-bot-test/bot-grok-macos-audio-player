import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var isPlaybackFadeInEnabled: Bool {
        playbackFadeInSettings.isEnabled
    }

    public var playbackFadeInButtonTitle: String {
        guard playbackFadeInSettings.isEnabled else { return "Fade-In" }
        return "Fade-In \(playbackFadeInSettings.duration.title)"
    }

    public var playbackFadeInToggleTitle: String {
        playbackFadeInSettings.isEnabled ? "Turn Off Playback Fade-In" : "Turn On Playback Fade-In"
    }

    public var playbackFadeInSummaryText: String {
        playbackFadeInSettings.summary
    }

    public var playbackFadeInLiveStateText: String {
        if !playbackFadeInSettings.isEnabled {
            return "Off"
        }
        if controller.isPlaybackFadingIn {
            let percent = Int((controller.playbackFadeInGain * 100).rounded())
            return "Fading in, \(percent)% of volume"
        }
        return controller.isPlaying ? "Full volume" : "Ready"
    }

    public var playbackFadeInGainPercent: Int {
        Int((controller.playbackFadeInGain * 100).rounded())
    }

    public func presentPlaybackFadeIn() {
        isPlaybackFadeInPresented = true
    }

    public func closePlaybackFadeIn() {
        isPlaybackFadeInPresented = false
    }

    @discardableResult
    public func togglePlaybackFadeIn() -> Bool {
        setPlaybackFadeInEnabled(!playbackFadeInSettings.isEnabled)
    }

    @discardableResult
    public func setPlaybackFadeInEnabled(_ enabled: Bool) -> Bool {
        guard playbackFadeInSettings.isEnabled != enabled else { return false }
        playbackFadeInSettings.isEnabled = enabled
        playbackFadeInStatusText = enabled
            ? "Playback Fade-In on, \(playbackFadeInSettings.duration.title) from \(playbackFadeInSettings.startLevel.title.lowercased())"
            : "Playback Fade-In turned off"
        applyPlaybackFadeInSettings()
        return true
    }

    @discardableResult
    public func setPlaybackFadeInDuration(_ duration: PlaybackFadeInDuration) -> Bool {
        guard playbackFadeInSettings.duration != duration else { return false }
        playbackFadeInSettings.duration = duration
        playbackFadeInStatusText = "Fade-In length set to \(duration.title)"
        applyPlaybackFadeInSettings()
        return true
    }

    @discardableResult
    public func setPlaybackFadeInStartLevel(_ level: PlaybackFadeInStartLevel) -> Bool {
        guard playbackFadeInSettings.startLevel != level else { return false }
        playbackFadeInSettings.startLevel = level
        playbackFadeInStatusText = "Fade-In starts from \(level.title.lowercased())"
        applyPlaybackFadeInSettings()
        return true
    }

    @discardableResult
    public func setPlaybackFadeInTrigger(_ trigger: PlaybackFadeInTrigger) -> Bool {
        guard playbackFadeInSettings.trigger != trigger else { return false }
        playbackFadeInSettings.trigger = trigger
        playbackFadeInStatusText = "Fade-In applies: \(trigger.title.lowercased())"
        applyPlaybackFadeInSettings()
        return true
    }

    @discardableResult
    public func resetPlaybackFadeInSettings() -> Bool {
        guard playbackFadeInSettings != .standard || (playbackFadeInStatusText != nil && playbackFadeInStatusText != "Playback Fade-In settings reset to defaults") else { return false }
        playbackFadeInSettings = .standard
        playbackFadeInStatusText = "Playback Fade-In settings reset to defaults"
        controller.setPlaybackFadeInSettings(playbackFadeInSettings)
        playbackFadeInStore?.savePlaybackFadeInSettings(playbackFadeInSettings)
        touch()
        return true
    }

    public func dismissPlaybackFadeInRecoveryWarning() {
        playbackFadeInRecoveryWarningText = nil
    }

    private func applyPlaybackFadeInSettings() {
        controller.setPlaybackFadeInSettings(playbackFadeInSettings)
        playbackFadeInStore?.savePlaybackFadeInSettings(playbackFadeInSettings)
        touch()
    }
}
