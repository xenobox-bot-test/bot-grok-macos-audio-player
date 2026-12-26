import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var volumeStepButtonTitle: String {
        volumeStepSettings.isCustomized ? "Volume Step \(volumeStepSettings.stepSize.title)" : "Volume Step"
    }

    public var volumeStepSummaryText: String {
        volumeStepSettings.summary
    }

    public var volumeStepUpPreviewText: String {
        let target = VolumeStepCalculator.target(from: volume, direction: .up, settings: volumeStepSettings)
        return "Volume up: \(VolumeStepCalculator.percentText(volume)) to \(VolumeStepCalculator.percentText(target))"
    }

    public var volumeStepDownPreviewText: String {
        let target = VolumeStepCalculator.target(from: volume, direction: .down, settings: volumeStepSettings)
        return "Volume down: \(VolumeStepCalculator.percentText(volume)) to \(VolumeStepCalculator.percentText(target))"
    }

    public var canSnapVolumeToStep: Bool {
        abs(VolumeStepCalculator.snapped(volume, to: volumeStepSettings.stepSize) - volume) >= 0.001
    }

    public func presentVolumeStep() {
        isVolumeStepPresented = true
    }

    public func closeVolumeStep() {
        isVolumeStepPresented = false
    }

    @discardableResult
    public func setVolumeStepSize(_ size: VolumeStepSize) -> Bool {
        guard volumeStepSettings.stepSize != size else { return false }
        volumeStepSettings.stepSize = size
        volumeStepErrorText = nil
        volumeStepStatusText = "Volume step set to \(size.title)"
        persistVolumeStepSettings()
        touch()
        return true
    }

    @discardableResult
    public func setVolumeStepSize(percentText: String) -> Bool {
        let trimmed = percentText.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "%", with: "")
        guard let value = Int(trimmed) else {
            volumeStepErrorText = "Enter the step as a whole percentage"
            return false
        }
        guard let size = VolumeStepSize(rawValue: value) else {
            let choices = VolumeStepSize.allCases.map(\.title).joined(separator: ", ")
            volumeStepErrorText = "Choose a step of \(choices)"
            return false
        }
        volumeStepErrorText = nil
        if !setVolumeStepSize(size) {
            volumeStepStatusText = "Volume step is already \(size.title)"
        }
        return true
    }

    @discardableResult
    public func setVolumeSliderSnapsToStep(_ enabled: Bool) -> Bool {
        guard volumeStepSettings.snapsSliderToStep != enabled else { return false }
        volumeStepSettings.snapsSliderToStep = enabled
        volumeStepErrorText = nil
        volumeStepStatusText = enabled ? "Volume slider snaps to the step" : "Volume slider moves freely"
        persistVolumeStepSettings()
        touch()
        return true
    }

    @discardableResult
    public func setVolumeUpUnmutes(_ enabled: Bool) -> Bool {
        guard volumeStepSettings.unmutesOnVolumeUp != enabled else { return false }
        volumeStepSettings.unmutesOnVolumeUp = enabled
        volumeStepErrorText = nil
        volumeStepStatusText = enabled ? "Volume up unmutes playback" : "Volume up keeps playback muted"
        persistVolumeStepSettings()
        touch()
        return true
    }

    @discardableResult
    public func setVolumeStepLandsOnGrid(_ enabled: Bool) -> Bool {
        guard volumeStepSettings.stopsAtStepGrid != enabled else { return false }
        volumeStepSettings.stopsAtStepGrid = enabled
        volumeStepErrorText = nil
        volumeStepStatusText = enabled ? "Volume keys land on multiples of the step" : "Volume keys move by the step from the current volume"
        persistVolumeStepSettings()
        touch()
        return true
    }

    @discardableResult
    public func snapVolumeToStep() -> Bool {
        let target = VolumeStepCalculator.snapped(volume, to: volumeStepSettings.stepSize)
        guard abs(target - volume) >= 0.001 else {
            volumeStepErrorText = "Volume is already on a \(volumeStepSettings.stepSize.title) step"
            return false
        }
        controller.setVolume(target)
        if !noteManualVolumeChange() {
            persistPlaybackPreferences()
        }
        volumeStepErrorText = nil
        volumeStepStatusText = "Volume snapped to \(VolumeStepCalculator.percentText(target))"
        touch()
        return true
    }

    @discardableResult
    public func resetVolumeStepSettings() -> Bool {
        guard volumeStepSettings.isCustomized || (volumeStepStatusText != nil && volumeStepStatusText != "Volume Step settings reset to defaults") || volumeStepErrorText != nil else { return false }
        volumeStepSettings = .standard
        volumeStepErrorText = nil
        volumeStepStatusText = "Volume Step settings reset to defaults"
        persistVolumeStepSettings()
        touch()
        return true
    }

    public func dismissVolumeStepRecoveryWarning() {
        volumeStepRecoveryWarningText = nil
    }

    func applyVolumeStep(_ direction: VolumeStepDirection) -> Bool {
        let wasMuted = controller.isMuted
        let target = VolumeStepCalculator.target(from: controller.volume, direction: direction, settings: volumeStepSettings)
        let keepsMute = wasMuted && (direction == .down || !volumeStepSettings.unmutesOnVolumeUp)
        guard target != controller.volume || (wasMuted && !keepsMute) else { return false }
        controller.setVolume(target)
        if wasMuted && !keepsMute {
            controller.setMuted(false)
        }
        if !noteManualVolumeChange() {
            persistPlaybackPreferences()
        }
        touch()
        return true
    }

    private func persistVolumeStepSettings() {
        volumeStepStore?.saveVolumeStepSettings(volumeStepSettings)
    }
}
