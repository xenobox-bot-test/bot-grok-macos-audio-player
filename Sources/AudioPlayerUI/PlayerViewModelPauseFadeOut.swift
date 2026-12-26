import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var isPauseFadeOutEnabled: Bool {
        pauseFadeOutSettings.isEnabled
    }

    public var isPauseFadingOut: Bool {
        controller.isPauseFadingOut
    }

    public var pauseFadeOutDurationChoices: [PauseFadeOutDuration] {
        PauseFadeOutDuration.allCases
    }

    public var pauseFadeOutSecondPressChoices: [PauseFadeOutSecondPress] {
        PauseFadeOutSecondPress.allCases
    }

    public var pauseFadeOutButtonTitle: String {
        guard pauseFadeOutSettings.isEnabled else { return "Pause Fade" }
        return "Pause Fade \(pauseFadeOutSettings.duration.title)"
    }

    public var pauseFadeOutToggleTitle: String {
        pauseFadeOutSettings.isEnabled ? "Turn Off Pause Fade-Out" : "Turn On Pause Fade-Out"
    }

    public var pauseFadeOutSummaryText: String {
        pauseFadeOutSettings.summary
    }

    public var pauseFadeOutGainPercent: Int {
        Int((controller.pauseFadeOutGain * 100).rounded())
    }

    public var pauseFadeOutLiveStateText: String {
        if controller.isPauseFadingOut {
            return PauseFadeOutFormatting.countdownText(remaining: controller.pauseFadeOutRemainingSeconds)
        }
        return pauseFadeOutSettings.isEnabled ? "Ready" : "Off"
    }

    public var playPauseButtonHelp: String {
        if controller.isPauseFadingOut {
            switch pauseFadeOutSettings.secondPress {
            case .pauseNow: return "Pausing with a fade-out. Press again to pause right away"
            case .keepPlaying: return "Pausing with a fade-out. Press again to keep playing"
            }
        }
        return controller.isPlaying ? "Pause" : "Play"
    }

    public var playPauseButtonSystemImage: String {
        if controller.isPauseFadingOut {
            return "pause.circle"
        }
        return controller.isPlaying ? "pause.circle.fill" : "play.circle.fill"
    }

    public func presentPauseFadeOut() {
        isPauseFadeOutPresented = true
    }

    public func closePauseFadeOut() {
        isPauseFadeOutPresented = false
    }

    @discardableResult
    public func togglePauseFadeOut() -> Bool {
        setPauseFadeOutEnabled(!pauseFadeOutSettings.isEnabled)
    }

    @discardableResult
    public func setPauseFadeOutEnabled(_ enabled: Bool) -> Bool {
        guard pauseFadeOutSettings.isEnabled != enabled else { return false }
        pauseFadeOutSettings.isEnabled = enabled
        pauseFadeOutStatusText = enabled
            ? "Pause Fade-Out on, pauses fade out over \(pauseFadeOutSettings.duration.title)"
            : "Pause Fade-Out turned off"
        applyPauseFadeOutSettings()
        return true
    }

    @discardableResult
    public func setPauseFadeOutDuration(_ duration: PauseFadeOutDuration) -> Bool {
        guard pauseFadeOutSettings.duration != duration else { return false }
        pauseFadeOutSettings.duration = duration
        pauseFadeOutStatusText = "Pause fade-out length set to \(duration.title)"
        applyPauseFadeOutSettings()
        return true
    }

    @discardableResult
    public func setPauseFadeOutSecondPress(_ choice: PauseFadeOutSecondPress) -> Bool {
        guard pauseFadeOutSettings.secondPress != choice else { return false }
        pauseFadeOutSettings.secondPress = choice
        pauseFadeOutStatusText = "Pressing pause again will \(choice.title.lowercased())"
        applyPauseFadeOutSettings()
        return true
    }

    @discardableResult
    public func pauseNowEndingPauseFadeOut() -> Bool {
        guard controller.isPauseFadingOut else { return false }
        let paused = controller.pauseNowEndingFadeOut()
        pauseFadeOutStatusText = "Paused right away"
        touch()
        return paused
    }

    @discardableResult
    public func keepPlayingEndingPauseFadeOut() -> Bool {
        guard controller.isPauseFadingOut else { return false }
        let playing = controller.keepPlayingEndingFadeOut()
        pauseFadeOutStatusText = "Kept playing at full volume"
        touch()
        return playing
    }

    @discardableResult
    public func resetPauseFadeOutSettings() -> Bool {
        guard pauseFadeOutSettings != .standard || pauseFadeOutStatusText != nil else { return false }
        let wasFading = controller.isPauseFadingOut
        pauseFadeOutSettings = .standard
        controller.setPauseFadeOutSettings(pauseFadeOutSettings)
        pauseFadeOutStore?.savePauseFadeOutSettings(pauseFadeOutSettings)
        pauseFadeOutStatusText = wasFading
            ? "Pause Fade-Out settings reset to defaults and playback paused"
            : "Pause Fade-Out settings reset to defaults"
        touch()
        return true
    }

    public func dismissPauseFadeOutRecoveryWarning() {
        pauseFadeOutRecoveryWarningText = nil
        touch()
    }

    private func applyPauseFadeOutSettings() {
        controller.setPauseFadeOutSettings(pauseFadeOutSettings)
        pauseFadeOutStore?.savePauseFadeOutSettings(pauseFadeOutSettings)
        touch()
    }
}
