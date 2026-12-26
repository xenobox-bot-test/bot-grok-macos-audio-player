import Foundation
import AudioPlayerCore

extension PlayerViewModel {
    public var isAmbientSoundEnabled: Bool {
        ambientSoundSettings.isEnabled
    }

    public var ambientSoundPlan: AmbientSoundPlaybackPlan {
        let remaining: TimeInterval? = controller.sleepTimer.isActive && controller.sleepTimer.countsDown
            ? controller.sleepTimer.remaining
            : nil
        return AmbientSoundPlaybackPlanner.effectiveState(
            settings: ambientSoundSettings,
            isMainPlaybackPlaying: controller.isPlaying,
            sleepTimerRemaining: remaining
        )
    }

    public var isAmbientSoundAudible: Bool {
        ambientSoundPlan.shouldPlay && ambientSoundPlan.effectiveVolume > 0
    }

    public var ambientSoundButtonTitle: String {
        guard ambientSoundSettings.isEnabled else { return "Ambient" }
        return "\(ambientSoundSettings.selectedSoundscape.title) \(ambientSoundSettings.volumePercent)%"
    }

    public var ambientSoundButtonSymbolName: String {
        ambientSoundSettings.isEnabled
            ? ambientSoundSettings.selectedSoundscape.symbolName
            : "cloud.rain"
    }

    public var ambientSoundToggleTitle: String {
        ambientSoundSettings.isEnabled ? "Turn Off Ambient Sound" : "Turn On Ambient Sound"
    }

    public var ambientSoundVolumePercentText: String {
        "\(ambientSoundSettings.volumePercent)%"
    }

    public var ambientSoundLiveStateText: String {
        if !ambientSoundSettings.isEnabled {
            return "Off"
        }
        let plan = ambientSoundPlan
        if !plan.shouldPlay {
            return "Waiting for playback"
        }
        if plan.isFadingForSleepTimer {
            return "Fading with sleep timer"
        }
        return "Playing"
    }

    public var allAmbientPresets: [AmbientSoundPreset] {
        AmbientSoundPreset.builtInPresets + ambientSoundSettings.customPresets
    }

    public func presentAmbientSound() {
        ambientSoundErrorText = nil
        isAmbientSoundPresented = true
    }

    public func closeAmbientSound() {
        isAmbientSoundPresented = false
    }

    @discardableResult
    public func toggleAmbientSound() -> Bool {
        setAmbientSoundEnabled(!ambientSoundSettings.isEnabled)
    }

    @discardableResult
    public func setAmbientSoundEnabled(_ enabled: Bool) -> Bool {
        guard ambientSoundSettings.isEnabled != enabled else { return false }
        ambientSoundSettings.isEnabled = enabled
        ambientSoundErrorText = nil
        ambientSoundStatusText = enabled
            ? "\(ambientSoundSettings.selectedSoundscape.title) enabled at \(ambientSoundSettings.volumePercent)%"
            : "Ambient sound turned off"
        persistAmbientSoundSettings()
        syncAmbientSoundPlaybackState()
        return true
    }

    @discardableResult
    public func selectAmbientSoundscape(_ soundscape: AmbientSoundscape) -> Bool {
        guard ambientSoundSettings.selectedSoundscape != soundscape else { return false }
        ambientSoundSettings.selectedSoundscape = soundscape
        ambientSoundErrorText = nil
        ambientSoundStatusText = "Selected \(soundscape.title)"
        persistAmbientSoundSettings()
        syncAmbientSoundPlaybackState()
        return true
    }

    @discardableResult
    public func setAmbientSoundVolume(_ volume: Float) -> Bool {
        let clamped = AmbientSoundSettings.clampedVolume(volume)
        guard abs(ambientSoundSettings.volume - clamped) >= 0.001 else { return false }
        ambientSoundSettings.volume = clamped
        ambientSoundErrorText = nil
        ambientSoundStatusText = "Ambient volume set to \(ambientSoundSettings.volumePercent)%"
        persistAmbientSoundSettings()
        syncAmbientSoundPlaybackState()
        return true
    }

    @discardableResult
    public func setAmbientPlayOnlyDuringPlayback(_ enabled: Bool) -> Bool {
        guard ambientSoundSettings.playOnlyDuringPlayback != enabled else { return false }
        ambientSoundSettings.playOnlyDuringPlayback = enabled
        ambientSoundErrorText = nil
        ambientSoundStatusText = enabled
            ? "Ambient sound pauses when playback pauses"
            : "Ambient sound plays independently"
        persistAmbientSoundSettings()
        syncAmbientSoundPlaybackState()
        return true
    }

    @discardableResult
    public func setAmbientFadeWithSleepTimer(_ enabled: Bool) -> Bool {
        guard ambientSoundSettings.fadeWithSleepTimer != enabled else { return false }
        ambientSoundSettings.fadeWithSleepTimer = enabled
        ambientSoundErrorText = nil
        ambientSoundStatusText = enabled
            ? "Ambient sound fades out with sleep timer"
            : "Ambient sound ignores sleep timer fade"
        persistAmbientSoundSettings()
        syncAmbientSoundPlaybackState()
        return true
    }

    @discardableResult
    public func applyAmbientPreset(_ preset: AmbientSoundPreset) -> Bool {
        ambientSoundSettings.isEnabled = true
        ambientSoundSettings.selectedSoundscape = preset.soundscape
        ambientSoundSettings.volume = AmbientSoundSettings.clampedVolume(preset.volume)
        ambientSoundSettings.playOnlyDuringPlayback = preset.playOnlyDuringPlayback
        ambientSoundSettings.fadeWithSleepTimer = preset.fadeWithSleepTimer
        ambientSoundErrorText = nil
        ambientSoundStatusText = "Applied \(preset.name)"
        persistAmbientSoundSettings()
        syncAmbientSoundPlaybackState()
        return true
    }

    @discardableResult
    public func saveAmbientPreset(named rawName: String) -> Bool {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            ambientSoundErrorText = "Enter a name for the preset"
            return false
        }
        let lower = trimmed.lowercased()
        if allAmbientPresets.contains(where: { $0.name.lowercased() == lower }) {
            ambientSoundErrorText = "A preset named \(trimmed) already exists"
            return false
        }
        guard ambientSoundSettings.customPresets.count < AmbientSoundSettings.maxCustomPresets else {
            ambientSoundErrorText = "You can save up to \(AmbientSoundSettings.maxCustomPresets) custom presets"
            return false
        }
        let preset = AmbientSoundPreset(
            name: trimmed,
            soundscape: ambientSoundSettings.selectedSoundscape,
            volume: ambientSoundSettings.volume,
            playOnlyDuringPlayback: ambientSoundSettings.playOnlyDuringPlayback,
            fadeWithSleepTimer: ambientSoundSettings.fadeWithSleepTimer,
            isBuiltIn: false
        )
        ambientSoundSettings.customPresets.append(preset)
        ambientSoundErrorText = nil
        ambientSoundStatusText = "Saved preset \(trimmed)"
        persistAmbientSoundSettings()
        return true
    }

    @discardableResult
    public func deleteAmbientPreset(id: String) -> Bool {
        guard let index = ambientSoundSettings.customPresets.firstIndex(where: { $0.id == id }) else {
            return false
        }
        let removed = ambientSoundSettings.customPresets.remove(at: index)
        ambientSoundErrorText = nil
        ambientSoundStatusText = "Removed preset \(removed.name)"
        persistAmbientSoundSettings()
        return true
    }

    public func resetAmbientSoundSettings() {
        ambientSoundSettings = .standard
        ambientSoundErrorText = nil
        ambientSoundStatusText = "Ambient Soundscapes reset to default"
        persistAmbientSoundSettings()
        syncAmbientSoundPlaybackState()
    }

    public func dismissAmbientSoundRecoveryWarning() {
        ambientSoundRecoveryWarningText = nil
    }

    func syncAmbientSoundPlaybackState() {
        guard let driver = ambientSoundDriver else { return }
        let plan = ambientSoundPlan
        if plan.shouldPlay {
            if driver.isPlaying && driver.activeSoundscape == plan.soundscape {
                driver.updateVolume(plan.effectiveVolume)
            } else {
                _ = driver.start(soundscape: plan.soundscape, volume: plan.effectiveVolume)
            }
        } else if driver.isPlaying || driver.activeSoundscape != nil {
            driver.stop()
        }
    }

    private func persistAmbientSoundSettings() {
        ambientSoundStore?.saveAmbientSoundSettings(ambientSoundSettings)
    }
}
