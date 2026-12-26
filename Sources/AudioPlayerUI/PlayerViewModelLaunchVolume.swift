import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var launchVolumeButtonTitle: String {
        launchVolumeSettings.isCustomized ? "Launch Volume: \(launchVolumeSettings.mode.title)" : "Launch Volume"
    }

    public var launchVolumeSummaryText: String {
        launchVolumeSettings.summary
    }

    public var launchVolumePreviewOutcome: LaunchVolumeOutcome {
        LaunchVolumePlanner.outcome(
            settings: launchVolumeSettings,
            lastVolume: volume,
            lastMuted: isMuted,
            hasRememberedShowVolume: currentShowHasRememberedVolume
        )
    }

    public var launchVolumePreviewText: String {
        let outcome = launchVolumePreviewOutcome
        let muteText = outcome.isMuted ? ", muted" : ""
        return "Next launch would start at \(LaunchVolumePlanner.percentText(outcome.volume))\(muteText)"
    }

    public var launchVolumeFixedPercent: Int {
        Int((launchVolumeSettings.fixedLevel * 100).rounded())
    }

    public var launchVolumeMaximumPercent: Int {
        Int((launchVolumeSettings.maximumLevel * 100).rounded())
    }

    public func presentLaunchVolume() {
        isLaunchVolumePresented = true
    }

    public func closeLaunchVolume() {
        isLaunchVolumePresented = false
    }

    @discardableResult
    public func setLaunchVolumeMode(_ mode: LaunchVolumeMode) -> Bool {
        guard launchVolumeSettings.mode != mode else { return false }
        launchVolumeSettings.mode = mode
        launchVolumeErrorText = nil
        launchVolumeStatusText = "Launch volume set to: \(mode.title.lowercased())"
        persistLaunchVolumeSettings()
        touch()
        return true
    }

    @discardableResult
    public func setLaunchVolumeFixedLevel(_ level: Float) -> Bool {
        guard level.isFinite else {
            launchVolumeErrorText = "Enter a fixed volume between 0% and 100%"
            return false
        }
        let clamped = LaunchVolumeSettings.clampedLevel(level, fallback: launchVolumeSettings.fixedLevel)
        guard abs(clamped - launchVolumeSettings.fixedLevel) >= 0.001 else { return false }
        launchVolumeSettings.fixedLevel = clamped
        launchVolumeErrorText = nil
        launchVolumeStatusText = "Fixed launch volume set to \(LaunchVolumePlanner.percentText(clamped))"
        persistLaunchVolumeSettings()
        touch()
        return true
    }

    @discardableResult
    public func setLaunchVolumeMaximumLevel(_ level: Float) -> Bool {
        guard level.isFinite else {
            launchVolumeErrorText = "Enter a volume limit between 0% and 100%"
            return false
        }
        let clamped = LaunchVolumeSettings.clampedLevel(level, fallback: launchVolumeSettings.maximumLevel)
        guard abs(clamped - launchVolumeSettings.maximumLevel) >= 0.001 else { return false }
        launchVolumeSettings.maximumLevel = clamped
        launchVolumeErrorText = nil
        launchVolumeStatusText = "Launch volume limit set to \(LaunchVolumePlanner.percentText(clamped))"
        persistLaunchVolumeSettings()
        touch()
        return true
    }

    @discardableResult
    public func setLaunchVolumeFixedLevel(percentText: String) -> Bool {
        guard let level = LaunchVolumeInput.parsePercent(percentText) else {
            launchVolumeErrorText = "Enter the fixed volume as a percentage from 0 to 100"
            return false
        }
        launchVolumeErrorText = nil
        if !setLaunchVolumeFixedLevel(level) {
            launchVolumeStatusText = "Fixed launch volume is already \(LaunchVolumePlanner.percentText(level))"
        }
        return true
    }

    @discardableResult
    public func setLaunchVolumeRespectsShowVolume(_ respects: Bool) -> Bool {
        guard launchVolumeSettings.respectsShowVolume != respects else { return false }
        launchVolumeSettings.respectsShowVolume = respects
        launchVolumeErrorText = nil
        launchVolumeStatusText = respects
            ? "Shows with their own volume keep it at launch"
            : "Launch volume applies even to shows with their own volume"
        persistLaunchVolumeSettings()
        touch()
        return true
    }

    @discardableResult
    public func useCurrentVolumeAsLaunchVolume() -> Bool {
        if launchVolumeSettings.mode != .fixedLevel {
            launchVolumeSettings.mode = .fixedLevel
        }
        launchVolumeSettings.fixedLevel = LaunchVolumeSettings.clampedLevel(volume, fallback: 0.4)
        launchVolumeErrorText = nil
        launchVolumeStatusText = "Launch volume will always start at the current \(LaunchVolumePlanner.percentText(volume))"
        persistLaunchVolumeSettings()
        touch()
        return true
    }

    @discardableResult
    public func applyLaunchVolumeNow() -> Bool {
        let outcome = launchVolumePreviewOutcome
        guard outcome.didChange else {
            launchVolumeStatusText = outcome.keptShowVolume
                ? "Kept the remembered volume for the current show"
                : "Volume already matches the launch volume"
            return false
        }
        controller.setVolume(outcome.volume)
        controller.setMuted(outcome.isMuted)
        defaultPlaybackVolume = controller.volume
        if !noteManualVolumeChange() {
            persistPlaybackPreferences()
        }
        launchVolumeErrorText = nil
        launchVolumeStatusText = LaunchVolumePlanner.description(for: outcome, settings: launchVolumeSettings)
        touch()
        return true
    }

    @discardableResult
    public func resetLaunchVolumeSettings() -> Bool {
        guard launchVolumeSettings.isCustomized || (launchVolumeStatusText != nil && launchVolumeStatusText != "Launch Volume settings reset to defaults") || launchVolumeErrorText != nil || launchVolumeAppliedText != nil else { return false }
        launchVolumeSettings = .standard
        launchVolumeErrorText = nil
        launchVolumeAppliedText = nil
        launchVolumeStatusText = "Launch Volume settings reset to defaults"
        persistLaunchVolumeSettings()
        touch()
        return true
    }

    public func dismissLaunchVolumeRecoveryWarning() {
        launchVolumeRecoveryWarningText = nil
    }

    func applyLaunchVolumeAtStartup() {
        guard launchVolumeSettings.mode != .rememberLast else { return }
        let outcome = LaunchVolumePlanner.outcome(
            settings: launchVolumeSettings,
            lastVolume: controller.volume,
            lastMuted: controller.isMuted,
            hasRememberedShowVolume: currentShowHasRememberedVolume
        )
        if outcome.didChange {
            controller.setVolume(outcome.volume)
            controller.setMuted(outcome.isMuted)
            defaultPlaybackVolume = controller.volume
        }
        launchVolumeAppliedText = LaunchVolumePlanner.description(for: outcome, settings: launchVolumeSettings)
    }

    private func persistLaunchVolumeSettings() {
        launchVolumeStore?.saveLaunchVolumeSettings(launchVolumeSettings)
    }
}

public enum LaunchVolumeInput {
    public static func parsePercent(_ text: String) -> Float? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let value = Double(trimmed), value.isFinite else { return nil }
        guard value >= 0, value <= 100 else { return nil }
        return Float(value / 100)
    }
}
