import Foundation
import AudioPlayerCore

@MainActor
extension PlayerViewModel {
    var miniPlayerShowPreferencesState: MiniPlayerShowPreferencesState {
        MiniPlayerShowPreferencesState(
            hasTrack: currentTrack != nil,
            showName: currentShowName,
            currentSpeed: rate.value,
            rememberedSpeed: rememberedShowSpeedForCurrentTrack?.value,
            defaultSpeed: defaultPlaybackRate.value,
            introSeconds: currentShowIntroSeconds,
            outroSeconds: currentShowOutroSeconds,
            silenceEnabled: isSilenceSkippingEnabled,
            silenceRemembered: currentShowHasRememberedSilenceSkipping,
            defaultSilenceEnabled: defaultSilenceSkippingEnabled,
            backwardSkipSeconds: backwardSkipSeconds,
            forwardSkipSeconds: forwardSkipSeconds,
            skipIntervalsRemembered: currentShowHasRememberedSkipIntervals,
            defaultBackwardSkipSeconds: defaultBackwardSkipSeconds,
            defaultForwardSkipSeconds: defaultForwardSkipSeconds,
            volume: volume,
            rememberedVolume: rememberedShowVolumeForCurrentTrack,
            defaultVolume: defaultPlaybackVolume
        )
    }

    var miniPlayerShowPreferencesSignature: String {
        let state = miniPlayerShowPreferencesState
        let parts: [String] = [
            currentTrack?.id.uuidString ?? "-",
            currentShowKey ?? "-",
            String(state.currentSpeed),
            state.rememberedSpeed.map { String($0) } ?? "-",
            String(state.defaultSpeed),
            String(state.introSeconds),
            String(state.outroSeconds),
            String(state.silenceEnabled),
            String(state.silenceRemembered),
            String(state.backwardSkipSeconds),
            String(state.forwardSkipSeconds),
            String(state.skipIntervalsRemembered),
            String(state.volume),
            state.rememberedVolume.map { String($0) } ?? "-"
        ]
        return parts.joined(separator: "|")
    }

    public var canEditMiniPlayerShowPreferences: Bool {
        currentShowKey != nil
    }

    public var miniPlayerShowPreferencesUnavailableText: String? {
        canEditMiniPlayerShowPreferences ? nil : MiniPlayerShowPreferences.unavailableText(hasTrack: currentTrack != nil)
    }

    public var miniPlayerShowPreferencesTitle: String {
        MiniPlayerShowPreferences.title(miniPlayerShowPreferencesState)
    }

    public var miniPlayerShowPreferencesBadgeText: String {
        MiniPlayerShowPreferences.badgeText(miniPlayerShowPreferencesState)
    }

    public var miniPlayerShowPreferencesIsHighlighted: Bool {
        MiniPlayerShowPreferences.isHighlighted(miniPlayerShowPreferencesState)
    }

    public var miniPlayerShowPreferencesButtonHelp: String {
        MiniPlayerShowPreferences.buttonHelp(miniPlayerShowPreferencesState)
    }

    public var miniPlayerShowPreferencesSummaryText: String {
        MiniPlayerShowPreferences.summaryText(miniPlayerShowPreferencesState)
    }

    public var miniPlayerShowPreferencesRememberedCount: Int {
        MiniPlayerShowPreferences.rememberedCount(miniPlayerShowPreferencesState)
    }

    public var miniPlayerShowPreferencesSpeedText: String {
        MiniPlayerShowPreferences.speedText(miniPlayerShowPreferencesState)
    }

    public var miniPlayerShowPreferencesTrimText: String {
        MiniPlayerShowPreferences.trimText(miniPlayerShowPreferencesState)
    }

    public var miniPlayerShowPreferencesSilenceText: String {
        MiniPlayerShowPreferences.silenceText(miniPlayerShowPreferencesState)
    }

    public var miniPlayerShowPreferencesSkipIntervalsText: String {
        MiniPlayerShowPreferences.skipIntervalsText(miniPlayerShowPreferencesState)
    }

    public var miniPlayerShowPreferencesVolumeText: String {
        MiniPlayerShowPreferences.volumeText(miniPlayerShowPreferencesState)
    }

    public var miniPlayerShowPreferencesSpeedPresets: [Float] {
        MiniPlayerShowPreferences.speedPresets
    }

    public var miniPlayerShowPreferencesTrimPresets: [TimeInterval] {
        MiniPlayerShowPreferences.trimPresets
    }

    public var miniPlayerShowPreferencesSkipPresets: [Int] {
        MiniPlayerShowPreferences.skipPresets
    }

    public var miniPlayerShowPreferencesVolumePresets: [MiniPlayerVolumePreset] {
        MiniPlayerShowPreferences.volumePresets
    }

    public var miniPlayerShowPreferencesStatusText: String? {
        guard let status = storedMiniPlayerShowPreferencesStatus else { return nil }
        guard status.signature == miniPlayerShowPreferencesSignature else { return nil }
        return status.text
    }

    public func dismissMiniPlayerShowPreferencesStatus() {
        storedMiniPlayerShowPreferencesStatus = nil
        touch()
    }

    func recordMiniPlayerShowPreferencesStatus(_ text: String) {
        storedMiniPlayerShowPreferencesStatus = (miniPlayerShowPreferencesSignature, text)
    }

    func miniPlayerShowPreferencesShowNameOrRecordUnavailable() -> String? {
        guard currentShowKey != nil, let name = currentShowName else {
            recordMiniPlayerShowPreferencesStatus(MiniPlayerShowPreferences.unavailableText(hasTrack: currentTrack != nil))
            touch()
            return nil
        }
        return name
    }

    public func isMiniPlayerShowPreferencesSpeedSelected(_ preset: Float) -> Bool {
        guard let remembered = rememberedShowSpeedForCurrentTrack else { return false }
        return MiniPlayerShowPreferences.sameRate(remembered.value, preset)
    }

    public func miniPlayerShowPreferencesSpeedTitle(_ preset: Float) -> String {
        MiniPlayerShowPreferences.rateLabel(preset)
    }

    @discardableResult
    public func chooseMiniPlayerShowPreferencesSpeed(_ preset: Float) -> Bool {
        guard let name = miniPlayerShowPreferencesShowNameOrRecordUnavailable() else { return false }
        guard MiniPlayerShowPreferences.speedPresets.contains(where: { MiniPlayerShowPreferences.sameRate($0, preset) }) else { return false }
        let target = PlaybackRate(preset).value
        if let remembered = rememberedShowSpeedForCurrentTrack, MiniPlayerShowPreferences.sameRate(remembered.value, target) {
            recordMiniPlayerShowPreferencesStatus(MiniPlayerShowPreferencesText.speedAlready(name, rate: target))
            touch()
            return false
        }
        if !MiniPlayerShowPreferences.sameRate(rate.value, target) {
            setRate(target)
        }
        _ = rememberCurrentSpeedForCurrentShow()
        recordMiniPlayerShowPreferencesStatus(MiniPlayerShowPreferencesText.speedSaved(name, rate: target))
        touch()
        return true
    }

    public var canUseDefaultSpeedForMiniPlayerShowPreferences: Bool {
        currentShowHasRememberedSpeed
    }

    @discardableResult
    public func useDefaultSpeedForMiniPlayerShowPreferences() -> Bool {
        guard let name = miniPlayerShowPreferencesShowNameOrRecordUnavailable() else { return false }
        guard clearSpeedForCurrentShow() else {
            recordMiniPlayerShowPreferencesStatus(MiniPlayerShowPreferencesText.speedAlreadyDefault(name))
            touch()
            return false
        }
        recordMiniPlayerShowPreferencesStatus(MiniPlayerShowPreferencesText.speedDefault(name, rate: rate.value))
        touch()
        return true
    }

    var miniPlayerShowPreferencesEpisodeDuration: TimeInterval {
        controller.duration > 0 ? controller.duration : (currentTrack?.duration ?? 0)
    }

    public func isMiniPlayerShowPreferencesIntroSelected(_ seconds: TimeInterval) -> Bool {
        currentShowIntroSeconds == seconds
    }

    public func isMiniPlayerShowPreferencesOutroSelected(_ seconds: TimeInterval) -> Bool {
        currentShowOutroSeconds == seconds
    }

    public func miniPlayerShowPreferencesTrimTitle(_ seconds: TimeInterval) -> String {
        MiniPlayerShowPreferences.trimPresetTitle(seconds)
    }

    @discardableResult
    public func setMiniPlayerShowPreferencesIntro(_ seconds: TimeInterval) -> Bool {
        guard let name = miniPlayerShowPreferencesShowNameOrRecordUnavailable() else { return false }
        if let rejected = MiniPlayerSkipTrim.rejectedIntroText(introSeconds: seconds, outroSeconds: currentShowOutroSeconds, duration: miniPlayerShowPreferencesEpisodeDuration) {
            recordMiniPlayerShowPreferencesStatus(rejected)
            touch()
            return false
        }
        guard currentShowIntroSeconds != seconds, setIntroSkipForCurrentShow(seconds) else {
            recordMiniPlayerShowPreferencesStatus(MiniPlayerShowPreferencesText.trimAlready(name))
            touch()
            return false
        }
        recordMiniPlayerShowPreferencesStatus(MiniPlayerShowPreferencesText.introSaved(name, seconds: currentShowIntroSeconds))
        touch()
        return true
    }

    @discardableResult
    public func setMiniPlayerShowPreferencesOutro(_ seconds: TimeInterval) -> Bool {
        guard let name = miniPlayerShowPreferencesShowNameOrRecordUnavailable() else { return false }
        if let rejected = MiniPlayerSkipTrim.rejectedOutroText(outroSeconds: seconds, introSeconds: currentShowIntroSeconds, duration: miniPlayerShowPreferencesEpisodeDuration) {
            recordMiniPlayerShowPreferencesStatus(rejected)
            touch()
            return false
        }
        guard currentShowOutroSeconds != seconds, setOutroSkipForCurrentShow(seconds) else {
            recordMiniPlayerShowPreferencesStatus(MiniPlayerShowPreferencesText.trimAlready(name))
            touch()
            return false
        }
        recordMiniPlayerShowPreferencesStatus(MiniPlayerShowPreferencesText.outroSaved(name, seconds: currentShowOutroSeconds))
        touch()
        return true
    }

    public var miniPlayerShowPreferencesSilenceEnabled: Bool {
        isSilenceSkippingEnabled
    }

    @discardableResult
    public func setMiniPlayerShowPreferencesSilence(_ enabled: Bool) -> Bool {
        guard let name = miniPlayerShowPreferencesShowNameOrRecordUnavailable() else { return false }
        if currentShowHasRememberedSilenceSkipping, isSilenceSkippingEnabled == enabled {
            recordMiniPlayerShowPreferencesStatus(MiniPlayerShowPreferencesText.silenceAlready(name, enabled: enabled))
            touch()
            return false
        }
        if isSilenceSkippingEnabled != enabled {
            setSilenceSkipping(enabled: enabled)
        }
        _ = rememberCurrentSilenceSkippingForCurrentShow()
        guard currentShowHasRememberedSilenceSkipping else { return false }
        recordMiniPlayerShowPreferencesStatus(MiniPlayerShowPreferencesText.silenceSaved(name, enabled: isSilenceSkippingEnabled))
        touch()
        return true
    }

    public var canUseDefaultSilenceForMiniPlayerShowPreferences: Bool {
        currentShowHasRememberedSilenceSkipping
    }

    @discardableResult
    public func useDefaultSilenceForMiniPlayerShowPreferences() -> Bool {
        guard let name = miniPlayerShowPreferencesShowNameOrRecordUnavailable() else { return false }
        guard clearSilenceSkippingForCurrentShow() else {
            recordMiniPlayerShowPreferencesStatus(MiniPlayerShowPreferencesText.silenceAlreadyDefault(name))
            touch()
            return false
        }
        recordMiniPlayerShowPreferencesStatus(MiniPlayerShowPreferencesText.silenceDefault(name))
        touch()
        return true
    }

    public func isMiniPlayerShowPreferencesBackwardSkipSelected(_ seconds: Int) -> Bool {
        currentShowHasRememberedSkipIntervals && backwardSkipSeconds == seconds
    }

    public func isMiniPlayerShowPreferencesForwardSkipSelected(_ seconds: Int) -> Bool {
        currentShowHasRememberedSkipIntervals && forwardSkipSeconds == seconds
    }

    @discardableResult
    public func setMiniPlayerShowPreferencesBackwardSkip(_ seconds: Int) -> Bool {
        setMiniPlayerShowPreferencesSkip(backward: seconds, forward: forwardSkipSeconds)
    }

    @discardableResult
    public func setMiniPlayerShowPreferencesForwardSkip(_ seconds: Int) -> Bool {
        setMiniPlayerShowPreferencesSkip(backward: backwardSkipSeconds, forward: seconds)
    }

    func setMiniPlayerShowPreferencesSkip(backward: Int, forward: Int) -> Bool {
        guard let name = miniPlayerShowPreferencesShowNameOrRecordUnavailable() else { return false }
        guard SkipInterval.presets.contains(backward), SkipInterval.presets.contains(forward) else { return false }
        if currentShowHasRememberedSkipIntervals, backwardSkipSeconds == backward, forwardSkipSeconds == forward {
            recordMiniPlayerShowPreferencesStatus(MiniPlayerShowPreferencesText.skipAlready(name, backward: backward, forward: forward))
            touch()
            return false
        }
        if backwardSkipSeconds != backward {
            setBackwardSkipSeconds(backward)
        }
        if forwardSkipSeconds != forward {
            setForwardSkipSeconds(forward)
        }
        _ = rememberCurrentSkipIntervalsForCurrentShow()
        guard currentShowHasRememberedSkipIntervals else { return false }
        recordMiniPlayerShowPreferencesStatus(MiniPlayerShowPreferencesText.skipSaved(name, backward: backwardSkipSeconds, forward: forwardSkipSeconds))
        touch()
        return true
    }

    public var canUseDefaultSkipIntervalsForMiniPlayerShowPreferences: Bool {
        currentShowHasRememberedSkipIntervals
    }

    @discardableResult
    public func useDefaultSkipIntervalsForMiniPlayerShowPreferences() -> Bool {
        guard let name = miniPlayerShowPreferencesShowNameOrRecordUnavailable() else { return false }
        guard clearSkipIntervalsForCurrentShow() else {
            recordMiniPlayerShowPreferencesStatus(MiniPlayerShowPreferencesText.skipAlreadyDefault(name))
            touch()
            return false
        }
        recordMiniPlayerShowPreferencesStatus(MiniPlayerShowPreferencesText.skipDefault(name))
        touch()
        return true
    }

    public func isMiniPlayerShowPreferencesVolumeSelected(_ preset: MiniPlayerVolumePreset) -> Bool {
        guard let remembered = rememberedShowVolumeForCurrentTrack else { return false }
        return preset.matches(volume: remembered, isMuted: false)
    }

    @discardableResult
    public func chooseMiniPlayerShowPreferencesVolume(_ preset: MiniPlayerVolumePreset) -> Bool {
        guard let name = miniPlayerShowPreferencesShowNameOrRecordUnavailable() else { return false }
        if let remembered = rememberedShowVolumeForCurrentTrack, preset.matches(volume: remembered, isMuted: false), preset.matches(volume: volume, isMuted: false) {
            recordMiniPlayerShowPreferencesStatus(MiniPlayerShowPreferencesText.volumeAlready(name, volume: remembered))
            touch()
            return false
        }
        if !preset.matches(volume: volume, isMuted: false) {
            setVolume(preset.volume)
        }
        _ = rememberCurrentVolumeForCurrentShow()
        guard let remembered = rememberedShowVolumeForCurrentTrack else { return false }
        recordMiniPlayerShowPreferencesStatus(MiniPlayerShowPreferencesText.volumeSaved(name, volume: remembered))
        touch()
        return true
    }

    public var canUseDefaultVolumeForMiniPlayerShowPreferences: Bool {
        currentShowHasRememberedVolume
    }

    @discardableResult
    public func useDefaultVolumeForMiniPlayerShowPreferences() -> Bool {
        guard let name = miniPlayerShowPreferencesShowNameOrRecordUnavailable() else { return false }
        guard forgetVolumeForCurrentShow() else {
            recordMiniPlayerShowPreferencesStatus(MiniPlayerShowPreferencesText.volumeAlreadyDefault(name))
            touch()
            return false
        }
        recordMiniPlayerShowPreferencesStatus(MiniPlayerShowPreferencesText.volumeDefault(name))
        touch()
        return true
    }

    public var canRememberCurrentSettingsForMiniPlayerShowPreferences: Bool {
        guard currentShowKey != nil else { return false }
        return canRememberSpeedForCurrentShow
            || canRememberSilenceSkippingForCurrentShow
            || canRememberSkipIntervalsForCurrentShow
            || canRememberVolumeForCurrentShow
    }

    @discardableResult
    public func rememberCurrentSettingsForMiniPlayerShowPreferences() -> Bool {
        guard let name = miniPlayerShowPreferencesShowNameOrRecordUnavailable() else { return false }
        var count = 0
        if rememberCurrentSpeedForCurrentShow() { count += 1 }
        if rememberCurrentSilenceSkippingForCurrentShow() { count += 1 }
        if rememberCurrentSkipIntervalsForCurrentShow() { count += 1 }
        if rememberCurrentVolumeForCurrentShow() { count += 1 }
        guard count > 0 else {
            recordMiniPlayerShowPreferencesStatus(MiniPlayerShowPreferencesText.alreadyRemembersCurrent(name))
            touch()
            return false
        }
        recordMiniPlayerShowPreferencesStatus(MiniPlayerShowPreferencesText.rememberedCurrent(name, count: count))
        touch()
        return true
    }

    public var canResetMiniPlayerShowPreferences: Bool {
        miniPlayerShowPreferencesRememberedCount > 0
    }

    @discardableResult
    public func resetMiniPlayerShowPreferences() -> Bool {
        guard let name = miniPlayerShowPreferencesShowNameOrRecordUnavailable() else { return false }
        var count = 0
        if clearSpeedForCurrentShow() { count += 1 }
        if clearTrimForCurrentShow() { count += 1 }
        if clearSilenceSkippingForCurrentShow() { count += 1 }
        if clearSkipIntervalsForCurrentShow() { count += 1 }
        if forgetVolumeForCurrentShow() { count += 1 }
        guard count > 0 else {
            recordMiniPlayerShowPreferencesStatus(MiniPlayerShowPreferencesText.nothingToReset(name))
            touch()
            return false
        }
        recordMiniPlayerShowPreferencesStatus(MiniPlayerShowPreferencesText.resetAll(name, count: count))
        touch()
        return true
    }
}
